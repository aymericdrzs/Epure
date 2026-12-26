import CryptoKit
import Foundation

struct DiskReport {
    var kinds: [(name: String, count: Int, size: UInt64)] = []
    var folders: [(path: String, size: UInt64)] = []
    var biggest: [(path: String, size: UInt64)] = []
    var sensitive: [String] = []
    var files = 0, total: UInt64 = 0, denied = 0
}

/// Contenu d'un fichier, lu sans suivre les liens et sans rien télécharger du cloud.
enum Content {
    static func info(_ p: String) -> (UInt64, timespec)? {
        var st = stat()
        guard lstat(p, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        return (UInt64(st.st_size), st.st_mtimespec)
    }

    /// Empreinte de cinq extraits, ou du fichier entier. nil si illisible ou interrompu.
    static func digest(_ p: String, _ size: UInt64, full: Bool, _ progress: UnsafeMutablePointer<cs_progress>, count: Bool = true) -> Data? {
        let fd = open(p, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        _ = fcntl(fd, F_NOCACHE, 1)
        var h = SHA256(), chunk = [UInt8](repeating: 0, count: full ? 1 << 20 : 32768)
        if full {
            var seen: UInt64 = 0
            while true {
                if progress.pointee.cancel { return nil }
                let n = read(fd, &chunk, chunk.count)
                if n < 0 { return nil }
                if n == 0 { break }
                h.update(data: chunk[0..<n]); seen += UInt64(n)
                if count { progress.pointee.bytes += UInt64(n) }
            }
            if seen != size { return nil }
        } else {
            for o in Set([0, size / 4, size / 2, size / 4 * 3, size > 32768 ? size - 32768 : 0]).sorted() {
                let n = pread(fd, &chunk, chunk.count, off_t(o))
                if n < 0 { return nil }
                h.update(data: chunk[0..<n])
            }
        }
        return Data(h.finalize())
    }
}

/// Un fichier en trop et l'exemplaire identique qui reste en place.
final class Duplicate {
    let path: String, twin: String, size: UInt64
    fileprivate let stamp: timespec, twinStamp: timespec
    var selected = true
    fileprivate init(_ p: String, _ t: String, _ s: UInt64, _ a: timespec, _ b: timespec) { path = p; twin = t; size = s; stamp = a; twinStamp = b }
}

/// Analyse d'un disque ou d'un dossier. Tout reste sur ce Mac ; la lecture ne modifie rien.
final class DiskScan {
    static let quarantine = "_À vérifier"
    let root: String
    let minSize: UInt64
    let progress: UnsafeMutablePointer<cs_progress>
    private var large: [(String, UInt64)] = []       // candidats aux doublons
    private var wholes: Set<String> = []             // dossiers formant un tout

    init(_ root: String, minSize: UInt64 = 1_000_000) {
        self.root = root == "/" ? root : root.hasSuffix("/") ? String(root.dropLast()) : root
        self.minSize = minSize
        progress = .allocate(capacity: 1); progress.initialize(to: cs_progress())
    }
    deinit { progress.deallocate() }

    private static let kinds: [(String, Set<String>)] = [
        ("Photos et images", Set(Shelf.images + ["nef", "arw", "cr2", "cr3", "dng", "raf", "orf", "rw2", "jxl"])),
        ("Vidéos", Set(Shelf.videos + ["mts", "mxf"])),
        ("Musique et sons", ["mp3", "wav", "aif", "aiff", "flac", "m4a", "ogg", "opus", "aac", "mid"]),
        ("Projets et créations", ["psd", "psb", "ai", "eps", "indd", "idml", "aep", "prproj", "afdesign", "afphoto", "fig", "toe", "tox", "drp", "sesx", "blend", "lrcat"]),
        ("Documents", Set(Shelf.texts)), ("Typographies", Set(Shelf.fonts)),
        ("Archives et installateurs", ["zip", "rar", "7z", "tar", "gz", "iso", "dmg", "pkg", "exe", "msi"]),
        ("Jeux et ROM", ["nds", "3ds", "gba", "nsp", "xci", "cia", "pak"]),
    ]
    private static let kindOf: [String: Int] = {
        var d: [String: Int] = [:]
        for (i, k) in kinds.enumerated() { for e in k.1 where d[e] == nil { d[e] = i } }
        return d
    }()
    private static let projectExts: Set<String> = ["prproj", "indd", "idml", "aep", "toe", "sesx", "drp", "lrcat", "blend", "als", "flp", "exe", "dll", "jar"]
    private static let packageExts: Set<String> = ["app", "bundle", "photoslibrary", "logicx", "band", "library", "fcpbundle", "musiclibrary"]
    private static let sensitiveNames = try! NSRegularExpression(
        pattern: "mots?.de.passe|password|backup.?codes|recovery.?codes|codes?.de.(récup|secours|sauv)|\\.kdbx$|id_rsa|seed.?phrase", options: .caseInsensitive)
    private static let card = try! NSRegularExpression(pattern: "/(DCIM|[1-9][0-9]{2}[A-Z0-9_]{5}|[^/]*(fourn[ée]e|carte sd)[^/]*)(/|$)", options: .caseInsensitive)

    static func matches(_ r: NSRegularExpression, _ s: String) -> Bool {
        let s = s.precomposedStringWithCanonicalMapping      // « é » s'écrit de deux façons selon les disques
        return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Dossier de carte mémoire ou lot extrait d'une carte.
    static func isPhotoCard(_ name: String) -> Bool { matches(card, "/\(name)/") }
    static func isSensitive(_ name: String) -> Bool { matches(sensitiveNames, name) }

    private final class Sink {
        var kinds = [(Int, UInt64)](repeating: (0, 0), count: DiskScan.kinds.count + 1)
        var folders: [(String, UInt64)] = [], large: [(String, UInt64)] = [], sensitive: [String] = [], wholes: Set<String> = []
        var files = 0, total: UInt64 = 0, denied = 0
        let root: String, min: UInt64
        init(_ r: String, _ m: UInt64) { root = r; min = m }
    }

    private static func ignored(_ rel: Substring) -> Bool {
        let top = rel.prefix { $0 != "/" }
        return top.hasPrefix(".") || top == "$RECYCLE.BIN" || top == "System Volume Information"
            || top.precomposedStringWithCanonicalMapping == quarantine
    }

    func scan() -> DiskReport? {
        progress.pointee = cs_progress()
        let sink = Sink(root, minSize)
        _ = cs_scan(root, 0, 1, progress, { ctx, kind, cpath, size in
            let s = Unmanaged<Sink>.fromOpaque(ctx!).takeUnretainedValue()
            let path = String(cString: cpath!)
            guard path.utf8.count > s.root.utf8.count else { return }
            let rel = path.dropFirst(s.root.count + 1)
            if DiskScan.ignored(rel) { return }
            if kind == CS_DIR { if !rel.contains("/") { s.folders.append((path, size)) }; return }
            if kind == CS_DENIED { s.denied += 1; return }
            let name = (path as NSString).lastPathComponent
            if name.hasPrefix("._") || name == ".DS_Store" { return }
            let ext = (name as NSString).pathExtension.lowercased()
            s.files += 1; s.total += size
            let k = DiskScan.kindOf[ext] ?? DiskScan.kinds.count
            s.kinds[k].0 += 1; s.kinds[k].1 += size
            if DiskScan.projectExts.contains(ext), rel.contains("/") { s.wholes.insert((path as NSString).deletingLastPathComponent) }
            if size >= s.min { s.large.append((path, size)) }
            if DiskScan.matches(DiskScan.sensitiveNames, name) { s.sensitive.append(path) }
        }, Unmanaged.passUnretained(sink).toOpaque())
        if progress.pointee.cancel { return nil }
        large = sink.large; wholes = sink.wholes
        var r = DiskReport()
        r.files = sink.files; r.total = sink.total; r.denied = sink.denied
        r.kinds = sink.kinds.enumerated().filter { $0.element.0 > 0 }
            .map { ($0.offset < DiskScan.kinds.count ? DiskScan.kinds[$0.offset].0 : "Autres", $0.element.0, $0.element.1) }.sorted { $0.2 > $1.2 }
        r.folders = sink.folders.sorted { $0.1 > $1.1 }.prefix(30).map { ($0.0, $0.1) }
        r.biggest = sink.large.sorted { $0.1 > $1.1 }.prefix(30).map { ($0.0, $0.1) }
        r.sensitive = sink.sensitive.sorted()
        return r
    }

    // MARK: Doublons

    /// Projet, application ou carte photo : on n'en retire jamais un fichier isolé.
    func isProtected(_ path: String) -> Bool {
        let rel = String(path.dropFirst(root.count))
        if DiskScan.matches(DiskScan.card, (rel as NSString).deletingLastPathComponent + "/") { return true }
        var d = (path as NSString).deletingLastPathComponent
        while d.count > root.count {
            if wholes.contains(d) || DiskScan.packageExts.contains((d as NSString).pathExtension.lowercased()) { return true }
            d = (d as NSString).deletingLastPathComponent
        }
        return false
    }

    private(set) var toRead: UInt64 = 0

    /// Taille, puis extraits, puis contenu intégral : seul un fichier strictement identique est retenu.
    func duplicates() -> [Duplicate]? {
        progress.pointee = cs_progress(); toRead = 0
        var stamps: [String: timespec] = [:], sizes: [UInt64: [String]] = [:]
        for (p, _) in large { if let (s, t) = Content.info(p) { stamps[p] = t; sizes[s, default: []].append(p) } }
        var groups: [(UInt64, [String])] = []
        for (s, ps) in sizes where ps.count > 1 {
            var by: [Data: [String]] = [:]
            for p in ps {
                if progress.pointee.cancel { return nil }
                if let d = Content.digest(p, s, full: false, progress) { by[d, default: []].append(p) }
            }
            for g in by.values where g.count > 1 && g.contains(where: { !isProtected($0) }) { groups.append((s, g)) }
        }
        toRead = groups.reduce(0) { $0 + $1.0 * UInt64($1.1.count) }
        var out: [Duplicate] = []
        for (s, g) in groups {
            var by: [Data: [String]] = [:]
            for p in g {
                if let d = Content.digest(p, s, full: true, progress) { by[d, default: []].append(p) }
                if progress.pointee.cancel { return nil }
            }
            for same in by.values where same.count > 1 {
                let kept = same.filter { isProtected($0) }
                let free = same.filter { !isProtected($0) }.sorted { rank($0) < rank($1) }
                guard let twin = kept.first ?? free.first else { continue }
                for p in free where p != twin { out.append(Duplicate(p, twin, s, stamps[p]!, stamps[twin]!)) }
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    /// Plus c'est petit, plus l'exemplaire mérite de rester en place.
    private func rank(_ p: String) -> (Int, Int, String) {
        let rel = p.dropFirst(root.count).lowercased()
        let drafts = ["supprimer", "copie", "copy", "backup", "doublon", "nouveau dossier", "untitled", "ancien", "old", "corbeille", "vrac"]
        return (drafts.filter { rel.contains($0) }.count, rel.filter { $0 == "/" }.count, p)
    }

    // MARK: Mise à l'écart

    private static func journal(_ root: String) -> URL { URL(fileURLWithPath: root + "/" + quarantine + "/journal-epure.json") }
    static func canUndo(_ root: String) -> Bool { FileManager.default.fileExists(atPath: journal(root).path) }

    /// Déplace les copies dans « _À vérifier/Doublons » du même disque. Ne supprime et ne remplace rien.
    func setAside(_ items: [Duplicate]) -> (Int, [String]) {
        let fm = FileManager.default, base = root + "/" + DiskScan.quarantine
        var errors: [String] = [], done = 0
        var j = (try? JSONDecoder().decode(Journal.self, from: Data(contentsOf: DiskScan.journal(root)))) ?? Journal()
        func same(_ a: timespec, _ b: timespec) -> Bool { a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec }
        func save() throws { try JSONEncoder().encode(j).write(to: DiskScan.journal(root), options: .atomic) }
        do { try fm.createDirectory(atPath: base, withIntermediateDirectories: true); try save() }
        catch { return (0, ["Journal impossible à écrire : " + error.localizedDescription]) }
        for (i, d) in items.enumerated() {
            let rel = String(d.path.dropFirst(root.count + 1)), to = base + "/Doublons/" + rel
            guard let a = Content.info(d.path), a.0 == d.size, same(a.1, d.stamp),
                  let b = Content.info(d.twin), b.0 == d.size, same(b.1, d.twinStamp) else { errors.append("\(rel) : modifié depuis l’analyse"); continue }
            j.steps.append(.init(from: rel, to: DiskScan.quarantine + "/Doublons/" + rel))
            do {
                if i % 100 == 0 { try save() }
                try fm.createDirectory(atPath: (to as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                try fm.moveItem(atPath: d.path, toPath: to); done += 1
            } catch { j.steps.removeLast(); errors.append("\(rel) : \(error.localizedDescription)") }
        }
        do { try save() } catch { errors.append("Journal : " + error.localizedDescription) }
        return (done, errors)
    }

    static func undo(_ root: String) -> [String] {
        guard let d = try? Data(contentsOf: journal(root)), let j = try? JSONDecoder().decode(Journal.self, from: d) else { return ["Journal illisible"] }
        let steps = j.steps.map { Journal.Step(from: root + "/" + $0.from, to: root + "/" + $0.to) }
        for s in steps { try? FileManager.default.createDirectory(atPath: (s.from as NSString).deletingLastPathComponent, withIntermediateDirectories: true) }
        let e = Sorter.undo(Journal(steps: steps, created: []))
        if e.isEmpty { try? FileManager.default.removeItem(at: journal(root)) }
        return e
    }
}
