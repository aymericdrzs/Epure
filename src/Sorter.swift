import Foundation
import ImageIO

/// Un dossier de l'arborescence et ce qui doit y aller. « / » crée un sous-dossier.
struct Shelf: Codable, Equatable {
    var path: String
    var exts: [String] = []
    var words: [String] = []
    var wallpaper = false       // accepte aussi les grandes images au format écran

    static let images = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "avif", "bmp", "tif", "tiff", "svg", "jfif"]
    static let videos = ["mkv", "mp4", "mov", "avi", "webm", "m4v", "mpg", "mpeg", "wmv", "flv", "ts", "srt", "vtt"]
    static let fonts = ["otf", "ttf", "ttc", "woff", "woff2", "dfont", "glyphs", "ufo"]
    static let texts = ["pdf", "doc", "docx", "pages", "odt", "rtf", "txt", "md", "epub", "xls", "xlsx", "numbers", "csv", "ods", "ppt", "pptx", "key", "odp"]

    static let defaults: [Shelf] = [
        Shelf(path: "Important", exts: texts + images, words: ["facture", "factures", "contrat", "passeport", "impots", "impôts", "attestation", "diplome", "diplôme", "releve", "relevé", "bulletin", "quittance", "assurance", "cv", "rib", "ordonnance", "certificat", "codes de récupération", "recovery codes", "lettre de motivation"]),
        Shelf(path: "Memes", exts: images + videos, words: ["meme", "memes", "shitpost", "9gag", "imgflip", "ifunny", "knowyourmeme", "reddit", "redd", "tenor", "giphy"]),
        Shelf(path: "Images/Captures d’écran", exts: images + videos, words: ["capture d’écran", "screenshot", "screen shot", "enregistrement de l’écran", "screen recording"]),
        Shelf(path: "Fonds d’écran", exts: images, words: ["wallpaper", "wallpapers", "fond d’écran", "wallhaven", "unsplash"], wallpaper: true),
        Shelf(path: "Typographies", exts: fonts),
        Shelf(path: "Typographies/À décompresser", exts: ["zip", "rar", "7z"], words: ["font", "fonts", "police", "polices", "typeface", "typo", "typos", "typographie"]),
        Shelf(path: "Films et vidéos", exts: videos),
        Shelf(path: "Images", exts: images),
        Shelf(path: "Images/Icônes", exts: ["icns", "ico"]),
        Shelf(path: "Images/Photos RAW", exts: ["cr2", "cr3", "nef", "arw", "dng", "raf", "orf", "rw2"]),
        Shelf(path: "Musique et sons", exts: ["mp3", "wav", "aif", "aiff", "flac", "m4a", "ogg", "opus", "aac", "mid", "midi"]),
        Shelf(path: "Documents", exts: ["doc", "docx", "pages", "odt", "rtf", "txt", "md", "ics", "vcf"]),
        Shelf(path: "Documents/PDF", exts: ["pdf"]),
        Shelf(path: "Documents/Livres", exts: ["epub", "mobi", "azw3", "cbz", "cbr"]),
        Shelf(path: "Documents/Tableurs", exts: ["xls", "xlsx", "numbers", "csv", "ods"]),
        Shelf(path: "Documents/Présentations", exts: ["ppt", "pptx", "key", "odp"]),
        Shelf(path: "Créations", exts: ["psd", "psb", "ai", "eps", "indd", "idml", "aep", "prproj", "afdesign", "afphoto", "afpub", "af", "fig", "sketch", "xd", "toe", "tox", "drp", "lrcat", "abr", "atn", "cube", "logicx", "als"]),
        Shelf(path: "Modèles 3D", exts: ["stl", "obj", "fbx", "3mf", "step", "stp", "blend", "blend1", "igs", "iges", "glb", "gltf", "usdz", "fcstd", "gcode", "dxf"]),
        Shelf(path: "Jeux et ROM", exts: ["nds", "gba", "gb", "gbc", "3ds", "cia", "nsp", "xci", "sfc", "smc", "n64", "z64", "wbfs", "rvz", "jar"]),
        Shelf(path: "Installateurs", exts: ["dmg", "pkg", "mpkg", "iso", "exe", "msi", "apk", "app", "xip"]),
        Shelf(path: "Archives", exts: ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"]),
        Shelf(path: "Code", exts: ["html", "css", "js", "ts", "tsx", "py", "swift", "c", "h", "cpp", "java", "json", "xml", "sh", "command", "ino", "pde"]),
    ]

    /// Nom de dossier sûr, ou nil : ni « .. », ni chemin absolu, ni partie vide ou cachée.
    static func clean(_ s: String) -> String? {
        let parts = s.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "-") }
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") }) else { return nil }
        return parts.joined(separator: "/")
    }
}

enum DateMode: Int, CaseIterable {
    case none, year, month
    var title: String { ["Sans date", "Par année", "Par mois"][rawValue] }
}

struct Entry {
    let url: URL, name: String, ext: String, isFolder: Bool
    let size: UInt64, date: Date, hosts: [String], wallpaper: Bool
}

final class Move {
    let entry: Entry, folder: String      // dossier relatif à la destination
    var selected = true
    init(_ e: Entry, _ f: String) { entry = e; folder = f }
}

struct Journal: Codable {
    struct Step: Codable { var from: String, to: String }
    var steps: [Step] = [], created: [String] = []
}

enum Sorter {
    static let other = "Autres", mixed = "Dossiers"
    /// Dossiers techniques ou volontairement laissés de côté, jamais rangés.
    private static let leave: Set<String> = ["$recycle.bin", "system volume information", "recovery", "_à vérifier", "dcim", "private"]
    private static let projects: Set<String> = ["indd", "idml", "aep", "prproj", "ai", "psd", "afdesign", "afpub"]
    private static let partial: Set<String> = ["crdownload", "download", "part", "opdownload", "partial", "tmp", "aria2"]

    // MARK: Lecture

    /// Un dossier à ranger ne peut pas être un emplacement dont dépend macOS ou une app.
    static func canSort(_ url: URL) -> Bool {
        let p = url.resolvingSymlinksInPath().path, home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
        if p == "/" || p == home || p == "/Volumes" || p == "/Users" { return false }
        for bad in ["/System", "/Library", "/Applications", "/private/etc", "/private/var/db", "/usr", "/bin", "/sbin", "/opt", home + "/Library", home + "/Applications"]
            where p == bad || p.hasPrefix(bad + "/") { return false }
        let bundles = ["app", "photoslibrary", "bundle", "logicx", "fcpbundle", "musiclibrary"]
        return !url.pathComponents.contains { bundles.contains(($0 as NSString).pathExtension.lowercased()) }
    }

    static func read(_ root: URL, shelves: [Shelf]) throws -> [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey,
                                         .addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey]
        let own = Set((shelves.map { $0.path } + [other, mixed]).map { String($0.split(separator: "/").first ?? "").lowercased() })
        let all = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        return all.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.isSymbolicLink != true, v.isAliasFile != true else { return nil }
            let name = u.lastPathComponent.precomposedStringWithCanonicalMapping
            var ext = u.pathExtension.lowercased(), size = UInt64(v.fileSize ?? 0)
            if partial.contains(ext) { return nil }                    // téléchargement en cours
            let dir = v.isDirectory == true, plainDir = dir && v.isPackage != true
            if plainDir {
                if leave.contains(name.lowercased()) || own.contains(name.lowercased()) { return nil }      // déjà rangé
                (ext, size) = dominant(u, shelves)
            }
            let date = v.addedToDirectoryDate ?? [v.creationDate, v.contentModificationDate].compactMap { $0 }.min() ?? Date()
            return Entry(url: u, name: name, ext: ext, isFolder: plainDir, size: size, date: date,
                         hosts: dir ? [] : sources(u), wallpaper: !dir && isWallpaper(u, ext))
        }
    }

    /// Type principal d'un dossier : il est déplacé entier, jamais éclaté.
    private static func dominant(_ dir: URL, _ shelves: [Shelf]) -> (String, UInt64) {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else { return ("", 0) }
        var bytes: [String: UInt64] = [:], sample: [String: String] = [:], fonts = 0, project = "", count = 0, total: UInt64 = 0
        for case let u as URL in e {
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
            let x = u.pathExtension.lowercased(), s = UInt64(v.fileSize ?? 0)
            count += 1; total += s
            if Shelf.fonts.contains(x) { fonts += 1 }
            if projects.contains(x) { project = x }
            let k = byType(x, shelves) ?? other
            bytes[k, default: 0] += s; sample[k] = x
            if count >= 5000 { break }
        }
        // Un projet assemblé (InDesign, After Effects…) embarque ses polices : ce n'est pas une typo.
        if !project.isEmpty && byType(project, shelves) != nil && fonts > 0 { return (project, total) }
        // Une typo arrive souvent avec des images d'exemple plus lourdes qu'elle.
        if fonts > 0 && fonts * 5 >= count { return ("otf", total) }
        guard let top = bytes.max(by: { $0.value < $1.value }), top.key != other, top.value * 10 >= total * 6 else { return ("", total) }
        return (sample[top.key]!, total)
    }

    /// Sites d'où vient le fichier, notés par le navigateur.
    private static func sources(_ u: URL) -> [String] {
        let key = "com.apple.metadata:kMDItemWhereFroms"
        let n = getxattr(u.path, key, nil, 0, 0, 0)
        guard n > 0, n < 65536 else { return [] }
        var d = Data(count: n)
        guard d.withUnsafeMutableBytes({ getxattr(u.path, key, $0.baseAddress, n, 0, 0) }) == n,
              let list = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String] else { return [] }
        return list.compactMap { URL(string: $0)?.host?.lowercased() }.flatMap { $0.split(separator: ".").map(String.init) }
    }

    /// Grande image au format écran, qui ne vient pas d'un appareil photo. Seul l'en-tête est lu.
    private static func isWallpaper(_ u: URL, _ ext: String) -> Bool {
        guard ["jpg", "jpeg", "png", "webp", "avif"].contains(ext),
              let s = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, h > 0 else { return false }
        if (p[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] != nil { return false }
        return w >= 2560 && (1.59...2.4).contains(w / h)
    }

    // MARK: Classement

    private static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "’", with: "'").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// « meme » ne doit pas trouver « même » : l'accent n'est ignoré que si le mot-clé en porte un.
    static func matches(_ word: String, name: String, hosts: [String]) -> Bool {
        let w = word.lowercased().precomposedStringWithCanonicalMapping
        guard !w.isEmpty else { return false }
        if w.contains(where: { !$0.isLetter && !$0.isNumber }) { return plain(name).contains(plain(w)) }
        if hosts.contains(w) { return true }
        let tokens = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if tokens.contains(w) { return true }
        let p = plain(w)
        return p != w && tokens.contains { plain($0) == p }
    }

    private static func byType(_ ext: String, _ shelves: [Shelf]) -> String? {
        ext.isEmpty ? nil : shelves.first { $0.words.isEmpty && !$0.wallpaper && $0.exts.contains(ext) }?.path
    }

    /// Les règles à mots-clés passent avant celles qui ne regardent que le type.
    static func shelf(for e: Entry, _ shelves: [Shelf]) -> String {
        for s in shelves where !s.words.isEmpty || s.wallpaper {
            guard s.exts.isEmpty || s.exts.contains(e.ext) else { continue }
            if s.wallpaper && e.wallpaper { return s.path }
            if s.words.contains(where: { matches($0, name: e.name, hosts: e.hosts) }) { return s.path }
        }
        return byType(e.ext, shelves) ?? (e.isFolder ? mixed : other)
    }

    static func plan(_ entries: [Entry], _ shelves: [Shelf], _ mode: DateMode) -> [Move] {
        let cal = Calendar(identifier: .gregorian)
        return entries.map { e in
            var f = shelf(for: e, shelves)
            let c = cal.dateComponents([.year, .month], from: e.date)
            if mode != .none { f += String(format: "/%04d", c.year!) }
            if mode == .month { f += String(format: "/%04d-%02d", c.year!, c.month!) }
            return Move(e, f)
        }.sorted { ($0.folder, $1.entry.date) < ($1.folder, $0.entry.date) }
    }

    // MARK: Déplacement

    /// Déplace sans jamais remplacer : en cas d'homonyme, un numéro est ajouté.
    /// `save` reçoit le journal avant chaque déplacement, pour pouvoir annuler même après un plantage.
    static func run(_ moves: [Move], to root: URL, save: (Journal) -> Void) -> (Journal, [String]) {
        let fm = FileManager.default
        var j = Journal(), errors: [String] = []
        for (i, m) in moves.enumerated() {
            var dir = root
            do {
                for part in m.folder.split(separator: "/") {
                    dir.appendPathComponent(String(part), isDirectory: true)
                    if !fm.fileExists(atPath: dir.path) {
                        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
                        j.created.append(dir.path)
                    }
                }
                let to = free(dir, m.entry.url.lastPathComponent)
                j.steps.append(.init(from: m.entry.url.path, to: to.path))
                if i % 50 == 0 { save(j) }
                do { try fm.moveItem(at: m.entry.url, to: to) } catch { j.steps.removeLast(); throw error }
            } catch { errors.append("\(m.entry.name) : \(error.localizedDescription)") }
        }
        save(j)
        return (j, errors)
    }

    private static func free(_ dir: URL, _ name: String) -> URL {
        var u = dir.appendingPathComponent(name), n = 2
        let b = (name as NSString).deletingPathExtension, x = (name as NSString).pathExtension
        while (try? FileManager.default.attributesOfItem(atPath: u.path)) != nil {
            u = dir.appendingPathComponent(x.isEmpty ? "\(b) \(n)" : "\(b) \(n).\(x)"); n += 1
        }
        return u
    }

    /// Remet tout en place, puis retire les dossiers créés s'ils sont redevenus vides.
    static func undo(_ j: Journal) -> [String] {
        let fm = FileManager.default
        var errors: [String] = []
        for s in j.steps.reversed() where fm.fileExists(atPath: s.to) {
            do { try fm.moveItem(atPath: s.to, toPath: s.from) }
            catch { errors.append("\((s.to as NSString).lastPathComponent) : \(error.localizedDescription)") }
        }
        for d in j.created.reversed() {
            let left = (try? fm.contentsOfDirectory(atPath: d)) ?? ["?"]
            if left.allSatisfy({ $0 == ".DS_Store" }) { try? fm.removeItem(atPath: d) }
        }
        return errors
    }
}
