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

enum DateMode: Int, CaseIterable, Codable {
    case none, year, month, week
    var title: String { ["Sans date", "Par année", "Par mois", "Par semaine"][rawValue] }
}

struct Entry {
    let url: URL, name: String, ext: String, isFolder: Bool
    let size: UInt64, date: Date, hosts: [String], wallpaper: Bool
    /// Date du document lui-même : celle écrite dans son nom, sinon sa dernière modification.
    let written: Date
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

    static func read(_ root: URL, _ profile: Profile) throws -> [Entry] {
        let shelves = profile.shelves
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey,
                                         .addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey]
        let own = Set((shelves.map { $0.path } + [other, mixed]).map { String($0.split(separator: "/").first ?? "").lowercased() })
        let all = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        return all.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.isSymbolicLink != true, v.isAliasFile != true else { return nil }
            let name = u.lastPathComponent.precomposedStringWithCanonicalMapping
            var ext = u.pathExtension.lowercased(), size = UInt64(v.fileSize ?? 0), modified = v.contentModificationDate
            if partial.contains(ext) { return nil }                    // téléchargement en cours
            let dir = v.isDirectory == true, plainDir = dir && v.isPackage != true
            if plainDir {
                if leave.contains(name.lowercased()) || own.contains(name.lowercased()) { return nil }      // déjà rangé
                // Une carte photo ou une « fournée » garde son contexte : elle n'est jamais déplacée.
                if DiskScan.isPhotoCard(name) { return nil }
                if profile.kind == .calendar && name.range(of: "^[0-9]{4}$", options: .regularExpression) != nil { return nil }
                (ext, size, modified) = dominant(u, shelves)
            }
            let date = v.addedToDirectoryDate ?? [v.creationDate, v.contentModificationDate].compactMap { $0 }.min() ?? Date()
            return Entry(url: u, name: name, ext: ext, isFolder: plainDir, size: size, date: date,
                         hosts: dir ? [] : sources(u), wallpaper: !dir && isWallpaper(u, ext),
                         written: dateInName(name) ?? modified ?? date)
        }
    }

    /// Type principal d'un dossier : il est déplacé entier, jamais éclaté.
    private static func dominant(_ dir: URL, _ shelves: [Shelf]) -> (String, UInt64, Date?) {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { return ("", 0, nil) }
        var bytes: [String: UInt64] = [:], sample: [String: String] = [:], fonts = 0, project = "", count = 0, total: UInt64 = 0, last: Date?
        for case let u as URL in e {
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey]), v.isRegularFile == true else { continue }
            if let m = v.contentModificationDate { last = max(last ?? m, m) }
            let x = u.pathExtension.lowercased(), s = UInt64(v.fileSize ?? 0)
            count += 1; total += s
            if Shelf.fonts.contains(x) { fonts += 1 }
            if projects.contains(x) { project = x }
            let k = byType(x, shelves) ?? other
            bytes[k, default: 0] += s; sample[k] = x
            if count >= 5000 { break }
        }
        // Un projet assemblé (InDesign, After Effects…) embarque ses polices : ce n'est pas une typo.
        if !project.isEmpty && byType(project, shelves) != nil && fonts > 0 { return (project, total, last) }
        // Une typo arrive souvent avec des images d'exemple plus lourdes qu'elle.
        if fonts > 0 && fonts * 5 >= count { return ("otf", total, last) }
        guard let top = bytes.max(by: { $0.value < $1.value }), top.key != other, top.value * 10 >= total * 6 else { return ("", total, last) }
        return (sample[top.key]!, total, last)
    }

    /// « Facture 2026-03-14.pdf », « scan_20260314_1012.pdf », « 14.03.2026 » : la date écrite dans le nom, si elle est plausible.
    static func dateInName(_ name: String, now: Date = Date()) -> Date? {
        let forms = [("(?<![0-9])((?:19|20)[0-9]{2})([-_.]?)(0[1-9]|1[0-2])\\2(0[1-9]|[12][0-9]|3[01])(?=$|[^0-9]|[0-9]{4}(?:[0-9]{2})?(?:$|[^0-9]))", [1, 3, 4]),
                     ("(?<![0-9])(0[1-9]|[12][0-9]|3[01])([-_.])(0[1-9]|1[0-2])\\2((?:19|20)[0-9]{2})(?![0-9])", [4, 3, 1])]
        for (pattern, order) in forms {
            let r = try! NSRegularExpression(pattern: pattern)
            for m in r.matches(in: name, range: NSRange(name.startIndex..., in: name)) {
                let n = order.compactMap { Range(m.range(at: $0), in: name).flatMap { Int(name[$0]) } }
                let c = DateComponents(year: n[0], month: n[1], day: n[2], hour: 12), cal = Calendar(identifier: .gregorian)
                if n[0] >= 1990, c.isValidDate(in: cal), let d = cal.date(from: c), d.timeIntervalSince(now) < 86_400 { return d }
            }
        }
        return nil
    }

    /// Sites d'où vient le fichier, notés par le navigateur.
    static func sources(_ u: URL) -> [String] {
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

    /// Sans accents ni ponctuation : « Capture_d’écran-2 » → « capture d ecran 2 ».
    static func spaced(_ s: String) -> String {
        plain(s).lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// « meme » ne doit pas trouver « même » : l'accent n'est ignoré que si le mot-clé en porte un.
    static func matches(_ word: String, name: String, hosts: [String]) -> Bool {
        let w = word.lowercased().precomposedStringWithCanonicalMapping
        guard !w.isEmpty else { return false }
        if w.contains(where: { !$0.isLetter && !$0.isNumber }) { return " \(spaced(name)) ".contains(" \(spaced(w)) ") }
        if hosts.contains(w) { return true }
        let tokens = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if tokens.contains(w) { return true }
        let p = plain(w)
        return p != w && tokens.contains { plain($0) == p }
    }

    private static func byType(_ ext: String, _ shelves: [Shelf]) -> String? {
        ext.isEmpty ? nil : shelves.first { $0.words.isEmpty && !$0.wallpaper && $0.exts.contains(ext) }?.path
    }

    /// Dans la copie d'un disque, le nom le plus long l'emporte, puis le dossier le moins profond ; les types servent en dernier.
    private static func mirrored(_ e: Entry, _ shelves: [Shelf]) -> String? {
        var best: (length: Int, depth: Int, path: String)?
        for s in shelves where !s.words.isEmpty || s.wallpaper {
            // Un dossier d'appareil photo a un nom et des types RAW : l'un ou l'autre suffit.
            let camera = !s.exts.isEmpty && s.exts.allSatisfy { ["cr2", "cr3", "nef", "arw", "dng", "raf", "orf", "rw2"].contains($0) }
            guard s.exts.isEmpty || camera || s.exts.contains(e.ext) else { continue }
            var length = s.words.filter { matches($0, name: e.name, hosts: e.hosts) }.map { $0.count }.max() ?? 0
            if length == 0 && (s.wallpaper && e.wallpaper || camera && s.exts.contains(e.ext)) { length = 1 }
            let depth = s.path.filter { $0 == "/" }.count
            if length > 0, best == nil || (length, -depth) > (best!.length, -best!.depth) { best = (length, depth, s.path) }
        }
        return best?.path ?? byType(e.ext, shelves)
    }

    /// Dossier d'arrivée, ou nil si l'élément n'a pas de place dans ce profil et reste où il est.
    static func shelf(for e: Entry, _ p: Profile) -> String? {
        switch p.kind {
        case .rules: return shelf(for: e, p.shelves)
        case .mirror: return mirrored(e, p.shelves)
        case .calendar:
            guard p.shelves.contains(where: { $0.exts.contains(e.ext) }) else { return nil }
            let s = shelf(for: e, p.shelves)
            return s == other || s == mixed ? "" : s
        }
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

    private static let months = ["Janvier", "Février", "Mars", "Avril", "Mai", "Juin", "Juillet", "Août", "Septembre", "Octobre", "Novembre", "Décembre"]

    /// « Du 21 au 27 (semaine 52) » : du lundi au dimanche, sans sortir du mois, pour que l'ordre alphabétique suive le calendrier.
    static func week(_ d: Date) -> String {
        var cal = Calendar(identifier: .iso8601); cal.timeZone = .current
        let day = cal.component(.day, from: d), monday = (cal.component(.weekday, from: d) + 5) % 7
        let last = cal.range(of: .day, in: .month, for: d)!.count, from = max(1, day - monday), to = min(last, day - monday + 6)
        let span = from == to ? String(format: "Le %02d", from) : String(format: "Du %02d au %02d", from, to)
        return span + " (semaine \(cal.component(.weekOfYear, from: d)))"
    }

    static func plan(_ entries: [Entry], _ p: Profile) -> [Move] {
        let cal = Calendar(identifier: .gregorian)
        return entries.compactMap { e -> Move? in
            guard let s = shelf(for: e, p) else { return nil }
            var f: [String] = []
            if p.kind == .calendar {
                let c = cal.dateComponents([.year, .month], from: e.written)
                f = [String(format: "%04d", c.year!)]
                if p.dates != .year { f.append(String(format: "%02d ", c.month!) + months[c.month! - 1]) }
                if p.dates == .week { f.append(week(e.written)) }
                if !s.isEmpty { f.append(s) }
            } else {
                let c = cal.dateComponents([.year, .month], from: e.date)
                f = [s]
                if p.dates != .none { f.append(String(format: "%04d", c.year!)) }
                if p.dates == .month || p.dates == .week { f.append(String(format: "%04d-%02d", c.year!, c.month!)) }
                if p.dates == .week { f.append(week(e.date)) }
            }
            return Move(e, f.joined(separator: "/"))
        }.sorted { ($0.folder, $1.entry.date) < ($1.folder, $0.entry.date) }
    }

    /// Crée les dossiers du profil qui manquent, vides. Renvoie leur nombre et les refus.
    static func createTree(_ p: Profile, in root: URL) -> (Int, [String]) {
        let fm = FileManager.default
        var n = 0, errors: [String] = []
        for s in p.shelves where Shelf.clean(s.path) == s.path {
            var dir = root
            for part in s.path.split(separator: "/") {
                dir.appendPathComponent(String(part), isDirectory: true)
                if fm.fileExists(atPath: dir.path) { continue }
                do { try fm.createDirectory(at: dir, withIntermediateDirectories: false); n += 1 }
                catch { errors.append("\(s.path) : \(error.localizedDescription)"); break }
            }
        }
        return (n, errors)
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
