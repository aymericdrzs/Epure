import Foundation

enum PurgeKind: Int, CaseIterable {
    case copy, extracted, installer, leftover, forgotten, app, usedApp
    var title: String {
        ["Déjà présents ailleurs", "Archives déjà décompressées", "Installateurs et applications",
         "Restes de téléchargements", "Pas rouverts depuis 6 mois",
         "Pas ouvertes depuis 3 mois", "Autres applications"][rawValue]
    }
    var symbol: String { ["doc.on.doc", "archivebox", "shippingbox", "xmark.bin", "clock", "app.dashed", "app"][rawValue] }
    /// Vérifié octet par octet, donc coché d'avance. Le reste n'est qu'une probabilité.
    var proven: Bool { self == .copy || self == .extracted }
    /// Une case pour toute la catégorie : pas pour les apps qui servent encore.
    var bulk: Bool { self != .usedApp }
}

/// Un élément de Téléchargements dont on peut sans doute se passer.
final class Purgeable {
    let kind: PurgeKind, path: String, reason: String, size: UInt64, isFolder: Bool
    var selected: Bool
    /// Seulement signalé : Épure ne peut pas le retirer proprement, `reason` dit comment faire.
    let locked: Bool
    /// Ce qui doit être resté identique pour que la proposition soit encore valable.
    let own: [Stamp], twins: [Stamp]
    /// Réglages, caches et données qu'une application garde hors de son propre fichier.
    var residues: [Residue] = []
    init(_ k: PurgeKind, _ p: String, _ r: String, _ s: UInt64, folder: Bool, own: [Stamp], twins: [Stamp] = [], locked: Bool = false) {
        kind = k; path = p; reason = r; size = s; isFolder = folder; self.own = own; self.twins = twins; self.locked = locked; selected = k.proven && !locked
    }
}

/// Ce que l'on savait d'un fichier au moment de l'analyse.
struct Stamp {
    let path: String, size: UInt64, time: timespec
    init?(_ p: String) { guard let (s, t) = Content.info(p) else { return nil }; path = p; size = s; time = t }
    var holds: Bool {
        guard let (s, t) = Content.info(path) else { return false }
        return s == size && t.tv_sec == time.tv_sec && t.tv_nsec == time.tv_nsec
    }
}

/// Une analyse qui propose des éléments à mettre à la corbeille.
protocol PurgeSource: AnyObject {
    var progress: UnsafeMutablePointer<cs_progress> { get }
    /// nil si l'analyse a été interrompue.
    func scan() -> [Purgeable]?
    /// Nombre d'éléments retirés, taille, et raisons de ceux qui sont restés.
    func discard(_ items: [Purgeable]) -> (Int, UInt64, [String])
    /// Après le retrait : ce qui a été vérifié, à dire à l'utilisateur, et ce qui est encore là.
    var report: (text: String, left: [String])? { get }
}
extension PurgeSource { var report: (text: String, left: [String])? { nil } }

/// Table des matières d'un .zip : noms, tailles et sommes de contrôle, sans rien décompresser.
enum ZipIndex {
    struct Entry { let name: String, size: UInt64, crc: UInt32 }

    static func read(_ path: String) -> [Entry]? {
        guard let f = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? f.close() }
        guard let end = try? f.seekToEnd(), end >= 22 else { return nil }
        let span = min(end, 65_557)
        guard (try? f.seek(toOffset: end - span)) != nil, let tail = try? f.read(upToCount: Int(span)) else { return nil }
        let t = [UInt8](tail)
        func u16(_ b: [UInt8], _ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ b: [UInt8], _ i: Int) -> UInt32 { UInt32(u16(b, i)) | UInt32(u16(b, i + 2)) << 16 }
        guard let e = stride(from: t.count - 22, through: 0, by: -1).first(where: { u32(t, $0) == 0x0605_4b50 }) else { return nil }
        let count = u16(t, e + 10), size = u32(t, e + 12), offset = u32(t, e + 16)
        guard count > 0, count < 0xFFFF, size < 64 << 20, offset != .max, UInt64(offset) + UInt64(size) <= end,
              (try? f.seek(toOffset: UInt64(offset))) != nil, let d = try? f.read(upToCount: Int(size)), d.count == Int(size) else { return nil }
        let c = [UInt8](d)
        var out: [Entry] = [], i = 0
        for _ in 0..<count {
            guard i + 46 <= c.count, u32(c, i) == 0x0201_4b50 else { return nil }
            let n = u16(c, i + 28), next = i + 46 + n + u16(c, i + 30) + u16(c, i + 32), bytes = u32(c, i + 24)
            guard next <= c.count, bytes != .max else { return nil }
            let raw = Data(c[(i + 46)..<(i + 46 + n)])
            guard let name = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatinUS.rawValue)))) else { return nil }
            if name.hasPrefix("/") || name.split(separator: "/").contains("..") { return nil }
            out.append(Entry(name: name, size: UInt64(bytes), crc: u32(c, i + 16)))
            i = next
        }
        return out
    }
}

final class PurgeScan: PurgeSource {
    let home: String, downloads: String
    let progress: UnsafeMutablePointer<cs_progress>
    private let shelves: Set<String>, apps: Installed, now: Date
    var owner = NSFullUserName().split(separator: " ").map(String.init).filter { $0.count >= 3 }
    /// Injectés pour les tests : app installée pour un identifiant, date de dernière ouverture.
    var appLocation: (String) -> String? = { _ in nil }
    var lastUsed: (String) -> Date? = { p in
        guard let i = MDItemCreate(nil, p as CFString) else { return nil }
        return MDItemCopyAttribute(i, kMDItemLastUsedDate) as? Date
    }

    init(home: String = NSHomeDirectory(), downloads: String, shelves: [Shelf], apps: Installed, now: Date = Date()) {
        self.home = home; self.downloads = downloads; self.apps = apps; self.now = now
        var s: Set<String> = [Sorter.other.lowercased(), Sorter.mixed.lowercased()]
        for x in shelves {
            var p = ""
            for c in x.path.precomposedStringWithCanonicalMapping.lowercased().split(separator: "/") { p += (p.isEmpty ? "" : "/") + c; s.insert(p) }
        }
        self.shelves = s
        progress = .allocate(capacity: 1); progress.initialize(to: cs_progress())
    }
    deinit { progress.deallocate() }

    private var cancelled: Bool { progress.pointee.cancel }

    // MARK: Inventaire

    private final class Sink {
        var files: [(String, UInt64)] = []
        let want: Set<UInt64>?
        init(_ w: Set<UInt64>?) { want = w }
    }

    /// Fichiers visibles sous `root`. Avec `only`, on ne retient que les tailles déjà vues dans Téléchargements.
    private func files(_ root: String, only: Set<UInt64>? = nil) -> [(String, UInt64)] {
        let sink = Sink(only)
        _ = cs_scan(root, .max, 1, progress, { ctx, kind, p, size in
            guard kind == CS_FILE else { return }
            let s = Unmanaged<Sink>.fromOpaque(ctx!).takeUnretainedValue()
            if s.want?.contains(size) != false { s.files.append((String(cString: p!), size)) }
        }, Unmanaged.passUnretained(sink).toOpaque())
        return sink.files
    }

    private static func junk(_ name: String) -> Bool { name.hasPrefix(".") || name == "Icon\r" || name == "Thumbs.db" || name == "desktop.ini" }
    private static let packages: Set<String> = ["app", "bundle", "logicx", "band", "fcpbundle", "library", "musiclibrary", "tvlibrary", "aplibrary", "lrdata", "download", "framework"]

    /// Un original peut être cité s'il est là où l'utilisateur irait le chercher : ni caché, ni enfoui dans un paquet.
    private func citable(_ path: String) -> Bool {
        for c in path.dropFirst(home.count + 1).split(separator: "/") {
            if c.hasPrefix(".") || c == "node_modules" { return false }
            if let dot = c.lastIndex(of: "."), PurgeScan.packages.contains(c[c.index(after: dot)...].lowercased()) { return false }
        }
        return true
    }

    /// Éléments posés dans Téléchargements, y compris dans les dossiers créés par le rangement d'Épure.
    private func units() -> [(path: String, folder: Bool)] {
        var out: [(String, Bool)] = []
        func visit(_ dir: String, _ rel: String) {
            for n in ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() where !PurgeScan.junk(n) {
                let p = dir + "/" + n
                var st = stat()
                guard lstat(p, &st) == 0 else { continue }
                if st.st_mode & S_IFMT == S_IFREG { out.append((p, false)) }
                guard st.st_mode & S_IFMT == S_IFDIR else { continue }
                let name = n.precomposedStringWithCanonicalMapping.lowercased(), r = rel.isEmpty ? name : rel + "/" + name
                let dated = !rel.isEmpty && name.range(of: "^[0-9]{4}(-[0-9]{2})?$", options: .regularExpression) != nil
                if shelves.contains(r) { visit(p, r) } else if dated { visit(p, rel) } else { out.append((p, true)) }
            }
        }
        visit(downloads, "")
        return out
    }

    // MARK: Comparaison

    private var samples: [String: Data] = [:], fulls: [String: Data] = [:]
    private func same(_ a: String, _ b: String, _ size: UInt64) -> Bool {
        func get(_ p: String, _ full: Bool) -> Data? {
            if let d = full ? fulls[p] : samples[p] { return d }
            let d = Content.digest(p, size, full: full, progress, count: false)
            if full { fulls[p] = d } else { samples[p] = d }
            return d
        }
        guard let x = get(a, false), let y = get(b, false), x == y, let u = get(a, true), let v = get(b, true) else { return false }
        return u == v
    }

    /// Chemin lisible, avec les noms du Finder : « Téléchargements › Pack ».
    private func short(_ p: String) -> String {
        guard p.hasPrefix(home + "/") else { return p }
        var c = p.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        c[0] = FileManager.default.displayName(atPath: home + "/" + c[0])
        return c.joined(separator: " › ")
    }

    /// « rapport (1).pdf », « photo copie.jpg », « dossier 2 » : plutôt la copie que l'original.
    private static func copyMark(_ path: String) -> Int {
        let n = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return n.range(of: "( \\([0-9]+\\)|[ _-](copie|copy)( [0-9]+)?| [2-9])$", options: [.regularExpression, .caseInsensitive]) != nil ? 1 : 0
    }

    // MARK: Analyse

    /// Lecture seule. Renvoie nil si l'analyse a été interrompue.
    func scan() -> [Purgeable]? {
        progress.pointee = cs_progress()
        samples = [:]; fulls = [:]
        let all = units()
        let mine = files(downloads).filter { !PurgeScan.junk(($0.0 as NSString).lastPathComponent) }
        let sizes = Set(mine.map { $0.1 })
        var others: [String] = []
        for n in (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [] {
            let p = home + "/" + n
            if n.hasPrefix(".") || ["Library", "Applications", "Public"].contains(n) || p == downloads || cancelled { continue }
            others += files(p, only: sizes).map { $0.0 }.filter(citable)
        }
        if cancelled { return nil }

        var outside: [UInt64: [String]] = [:], inside: [UInt64: [String]] = [:], real: [String: UInt64] = [:]
        for (p, _) in mine { if let (s, _) = Content.info(p) { real[p] = s; if s > 0 { inside[s, default: []].append(p) } } }
        let known = Set(inside.keys)
        for p in others { if let (s, _) = Content.info(p), known.contains(s) { outside[s, default: []].append(p) } }

        var content: [String: [String]] = [:]                       // dossier → ses fichiers
        let folders = Set(all.filter { $0.folder }.map { $0.path })
        for p in real.keys {
            var d = (p as NSString).deletingLastPathComponent
            while d.count > downloads.count { if folders.contains(d) { content[d, default: []].append(p); break }; d = (d as NSString).deletingLastPathComponent }
        }

        var out: [Purgeable] = [], gone: Set<String> = [], relied: Set<String> = []
        progress.pointee = cs_progress()
        progress.pointee.files = UInt64(all.count)
        func stamps(_ ps: [String]) -> [Stamp]? { let s = ps.compactMap { Stamp($0) }; return s.count == ps.count ? s : nil }
        func size(_ u: (path: String, folder: Bool)) -> UInt64 { u.folder ? (content[u.path] ?? []).reduce(0) { $0 + real[$1]! } : real[u.path] ?? 0 }
        func own(_ u: (path: String, folder: Bool)) -> [String] { u.folder ? content[u.path] ?? [] : [u.path] }

        // 1. Copies : les dossiers entiers d'abord, puis les fichiers. Le « (1) » passe avant l'original.
        let ordered = all.sorted { ($0.folder ? 0 : 1, -PurgeScan.copyMark($0.path), $0.path) < ($1.folder ? 0 : 1, -PurgeScan.copyMark($1.path), $1.path) }
        for u in ordered {
            if cancelled { return nil }
            progress.pointee.bytes += 1
            let ps = own(u)
            guard let first = ps.max(by: { real[$0]! < real[$1]! }), let s = real[first], s > 0, ps.allSatisfy({ !relied.contains($0) }) else { continue }
            func usable(_ q: String) -> Bool { !gone.contains(q) && q != first && !(u.folder && q.hasPrefix(u.path + "/")) }
            let twins = (outside[s] ?? []) + (inside[s] ?? []).sorted { (PurgeScan.copyMark($0), $0.count, $0) < (PurgeScan.copyMark($1), $1.count, $1) }
            if !u.folder {
                guard let t = twins.first(where: { usable($0) && same(first, $0, s) }), let a = stamps([first]), let b = stamps([t]) else { continue }
                out.append(Purgeable(.copy, first, "Identique à " + short(t), s, folder: false, own: a, twins: b))
                gone.insert(first); relied.insert(t)
            } else {
                // Un dossier n'est une copie que si un autre dossier contient les mêmes fichiers, aux mêmes endroits.
                let tail = String(first.dropFirst(u.path.count))
                for t in twins where usable(t) && t.hasSuffix(tail) {
                    let base = String(t.dropLast(tail.count))
                    let pairs = ps.map { ($0, base + $0.dropFirst(u.path.count)) }
                    guard base != u.path, pairs.allSatisfy({ a, b in !gone.contains(b) && Content.info(b)?.0 == real[a] && (real[a] == 0 || same(a, b, real[a]!)) }),
                          let a = stamps(ps), let b = stamps(pairs.map { $0.1 }) else { continue }
                    out.append(Purgeable(.copy, u.path, "Tout son contenu est déjà dans " + short(base), size(u), folder: true, own: a, twins: b))
                    gone.formUnion(ps); gone.insert(u.path); relied.formUnion(pairs.map { $0.1 }); break
                }
            }
        }

        // 2. Archives dont chaque fichier est déjà extrait, somme de contrôle à l'appui
        var named: [String: Set<String>] = [:]
        for p in real.keys {
            var d = (p as NSString).deletingLastPathComponent
            while d.count > downloads.count, named[(d as NSString).lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()]?.contains(d) != true {
                named[(d as NSString).lastPathComponent.precomposedStringWithCanonicalMapping.lowercased(), default: []].insert(d)
                d = (d as NSString).deletingLastPathComponent
            }
        }
        var zips: [String: [ZipIndex.Entry]] = [:]
        for u in all where !u.folder && !gone.contains(u.path) && !relied.contains(u.path) && (u.path as NSString).pathExtension.lowercased() == "zip" {
            if cancelled { return nil }
            guard let index = ZipIndex.read(u.path) else { continue }
            zips[u.path] = index
            let entries = index.filter { !$0.name.hasSuffix("/") && !$0.name.hasPrefix("__MACOSX/") && !PurgeScan.junk(($0.name as NSString).lastPathComponent) }
            guard entries.contains(where: { $0.size > 0 }) else { continue }
            let stem = ((u.path as NSString).lastPathComponent as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping.lowercased()
            let plain = stem.replacingOccurrences(of: " \\([0-9]+\\)$", with: "", options: .regularExpression)
            var bases = [(u.path as NSString).deletingLastPathComponent] + [stem, plain, stem + " 2"].flatMap { named[$0] ?? [] }.sorted()
            if let top = entries[0].name.split(separator: "/").first, entries[0].name.contains("/") {
                bases += (named[top.precomposedStringWithCanonicalMapping.lowercased()] ?? []).sorted().map { ($0 as NSString).deletingLastPathComponent }
            }
            for b in bases {
                let ps = entries.map { b + "/" + $0.name }
                guard zip(ps, entries).allSatisfy({ !gone.contains($0) && Content.info($0)?.0 == $1.size }),
                      zip(ps, entries).allSatisfy({ p, e in e.size == 0 || { var ok = false; let c = cs_crc32(p, &ok, progress); return ok && c == e.crc }() }),
                      let a = stamps([u.path]), let t = stamps(ps) else { continue }
                let whereTo = entries.count == 1 ? ps[0] : entries[0].name.contains("/") && b == bases[0] ? b + "/" + entries[0].name.split(separator: "/")[0] : b
                out.append(Purgeable(.extracted, u.path, "Déjà décompressée dans " + short(whereTo), real[u.path] ?? 0, folder: false, own: a, twins: t))
                gone.insert(u.path); relied.formUnion(ps); break
            }
        }

        // 3. Le reste n'est que probable
        for u in all where !gone.contains(u.path) {
            if cancelled { return nil }
            let name = (u.path as NSString).lastPathComponent, ext = (name as NSString).pathExtension.lowercased()
            guard let (kind, reason) = guess(u, name, ext, size(u), zips[u.path], content[u.path] ?? []), let a = stamps(own(u)) else { continue }
            out.append(Purgeable(kind, u.path, reason, size(u), folder: u.folder, own: a))
        }
        return out.sorted { $0.size > $1.size }
    }

    private static let day: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateStyle = .long; return f }()
    private static let personal: Set<String> = ["wetransfer", "we", "drive", "docs", "mail", "dropbox", "dropboxusercontent", "icloud", "outlook", "whatsapp", "messenger", "swisstransfer", "smash", "onedrive", "sharepoint", "classroom", "photos",
                                                "google", "education", "ent", "monlycee", "synology", "quickconnect", "myqnapcloud", "discordapp"]

    private func installed(_ file: String) -> Bool {
        let n = Installed.norm((file as NSString).deletingPathExtension)
        return apps.names.contains { ($0.count >= 4 && n.hasPrefix($0)) || ($0.count >= 7 && n.contains($0)) }
    }

    private func guess(_ u: (path: String, folder: Bool), _ name: String, _ ext: String, _ size: UInt64,
                       _ zip: [ZipIndex.Entry]?, _ inside: [String]) -> (PurgeKind, String)? {
        let v = try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
        let added = [v?.addedToDirectoryDate, v?.contentModificationDate].compactMap { $0 }.max() ?? now
        let days = now.timeIntervalSince(added) / 86_400

        if ["crdownload", "download", "part", "opdownload", "partial", "aria2"].contains(ext) {
            return days > 7 ? (.leftover, "Téléchargement interrompu") : nil
        }
        if ext == "app" {
            guard u.folder else { return nil }
            let id = NSDictionary(contentsOfFile: u.path + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String
            if let i = id, let p = appLocation(i), !p.hasPrefix(downloads + "/") { return (.installer, "Déjà installée : " + short(p)) }
            let used = lastUsed(u.path) ?? added
            return now.timeIntervalSince(used) > 90 * 86_400 ? (.installer, "Application pas ouverte depuis le " + PurgeScan.day.string(from: used)) : nil
        }
        if u.folder { return inside.isEmpty && days > 1 ? (.leftover, "Dossier vide") : nil }
        if size == 0 { return days > 1 ? (.leftover, "Fichier vide") : nil }
        if name.hasPrefix("~$") { return (.leftover, "Fichier temporaire de Microsoft Office") }
        if ext == "torrent" { return (.leftover, "Fichier de téléchargement torrent") }
        if ["dmg", "pkg", "mpkg", "xip"].contains(ext) {
            return (.installer, installed(name) ? "Application déjà installée" : "Installateur, à retélécharger au besoin")
        }
        if ["exe", "msi", "msix", "appx"].contains(ext) { return (.installer, "Programme Windows : à garder seulement si vous avez aussi un PC") }
        if let top = zip?.first(where: { $0.name.range(of: "^([^/]+/)?[^/]+\\.app/", options: .regularExpression) != nil })?.name {
            let app = top.split(separator: "/").first { $0.hasSuffix(".app") } ?? ""
            return (.installer, installed(String(app)) ? "Contient \(app), déjà installée" : "Contient l’application \(app)")
        }

        // Oublié : récupéré sur le web, pas ouvert depuis six mois, et rien n'indique un papier ou un fichier personnel.
        guard size >= 5_000_000, days > 180 else { return nil }
        let used = max(lastUsed(u.path) ?? added, added)
        guard now.timeIntervalSince(used) > 180 * 86_400 else { return nil }
        let hosts = Sorter.sources(URL(fileURLWithPath: u.path))
        guard !hosts.isEmpty, !hosts.contains(where: { PurgeScan.personal.contains($0) }) else { return nil }
        // Un fichier qui porte le nom de l'utilisateur est sans doute de lui, ou à propos de lui.
        if owner.contains(where: { Sorter.matches($0, name: name.replacingOccurrences(of: "_", with: " "), hosts: []) }) { return nil }
        let important = Shelf.defaults.first { $0.path == "Important" }?.words ?? []
        if important.contains(where: { Sorter.matches($0, name: name, hosts: []) }) || DiskScan.isSensitive(name) { return nil }
        let site = hosts.dropLast().last { $0.count > 3 } ?? hosts[0]
        return (.forgotten, "Vient de \(site), pas ouvert depuis le " + PurgeScan.day.string(from: used))
    }

    // MARK: Mise à la corbeille

    func discard(_ items: [Purgeable]) -> (Int, UInt64, [String]) { PurgeScan.discard(items, from: downloads) }

    /// Revérifie chaque élément juste avant : s'il a changé, ou si son original n'est plus là, il reste en place.
    static func discard(_ items: [Purgeable], from downloads: String,
                        trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> (Int, UInt64, [String]) {
        var n = 0, freed: UInt64 = 0, errors: [String] = []
        for i in items.sorted(by: { $0.kind.rawValue < $1.kind.rawValue }) {
            let name = (i.path as NSString).lastPathComponent
            guard i.path.hasPrefix(downloads + "/"), !i.path.contains("/../") else { errors.append("\(name) : hors de Téléchargements"); continue }
            guard i.own.allSatisfy({ $0.holds }) else { errors.append("\(name) : modifié depuis l’analyse"); continue }
            guard i.twins.allSatisfy({ $0.holds }) else { errors.append("\(name) : l’autre exemplaire a changé ou disparu"); continue }
            do { try trash(URL(fileURLWithPath: i.path)); n += 1; freed += i.size }
            catch { errors.append("\(name) : \(error.localizedDescription)") }
        }
        return (n, freed, errors)
    }
}
