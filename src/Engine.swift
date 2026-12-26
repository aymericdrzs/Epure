import Foundation

enum Safety { case safe, check, info }

enum Category: Int, CaseIterable {
    case trash, caches, logs, backups, leftovers, games, dev, files, info
    var title: String {
        switch self {
        case .trash: return "Corbeille"
        case .caches: return "Caches"
        case .logs: return "Journaux"
        case .backups: return "Sauvegardes iPhone et iPad"
        case .leftovers: return "Résidus d’applications désinstallées"
        case .games: return "Jeux"
        case .dev: return "Développement"
        case .files: return "Gros fichiers et dossiers"
        case .info: return "À gérer ailleurs"
        }
    }
    var symbol: String {
        switch self {
        case .trash: return "trash"
        case .caches: return "bolt.horizontal"
        case .logs: return "doc.text"
        case .backups: return "iphone"
        case .leftovers: return "shippingbox"
        case .games: return "gamecontroller"
        case .dev: return "hammer"
        case .files: return "folder"
        case .info: return "lock"
        }
    }
}

final class Item {
    let category: Category, name: String, detail: String, safety: Safety
    let paths: [String]
    let owner: String
    var size: UInt64
    var selected = false
    /// Faux si l'élément peut contenir des données personnelles : à cocher un par un.
    var bulk = true
    init(_ c: Category, _ name: String, _ detail: String, _ s: Safety, _ paths: [String], _ size: UInt64, owner: String = "") {
        category = c; self.name = name; self.detail = detail; safety = s
        self.paths = paths; self.size = size; self.owner = owner
    }
}

struct ScanResult {
    var items: [Item] = []
    var used: UInt64 = 0, scanned: UInt64 = 0
    var denied: [String] = []
}

/// Applications installées, pour repérer les données dont l'app a disparu.
struct Installed {
    var names: [String] = [], ids: [String] = []
    /// Question posée à macOS : cet identifiant correspond-il à une app présente, où qu'elle soit ?
    var known: (String) -> Bool = { _ in false }

    static func norm(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
    mutating func add(name: String, id: String?) {
        names.append(Installed.norm(name))
        if let id = id { ids.append(id.lowercased()) }
    }
    static func load(from roots: [String]) -> Installed {
        var r = Installed()
        let fm = FileManager.default
        func visit(_ dir: String, _ depth: Int) {
            for n in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
                let p = dir + "/" + n
                if n.hasSuffix(".app") {
                    let plist = NSDictionary(contentsOfFile: p + "/Contents/Info.plist")
                    r.add(name: String(n.dropLast(4)), id: plist?["CFBundleIdentifier"] as? String)
                    if let b = plist?["CFBundleName"] as? String { r.names.append(norm(b)) }
                } else if depth < 2, !n.hasPrefix(".") {
                    var d: ObjCBool = false
                    if fm.fileExists(atPath: p, isDirectory: &d), d.boolValue { visit(p, depth + 1) }
                }
            }
        }
        roots.forEach { visit($0, 0) }
        return r
    }
    /// Présents dans trop d'identifiants pour relier deux apps entre elles.
    private static let vague: Set<String> = ["desktop", "client", "helper", "launcher", "agent", "macos", "mobile", "player", "browser", "studio", "editor", "electron"]
    /// Volontairement large : au moindre doute, l'app est considérée comme présente.
    func owns(_ folder: String) -> Bool {
        let low = folder.lowercased()
        let parts = low.split(separator: ".")
        if parts.count >= 3 {
            let vendor = parts[0] + "." + parts[1] + "."
            if ids.contains(where: { $0.hasPrefix(vendor) }) { return true }
        }
        let n = Installed.norm(folder)
        guard n.count >= 2 else { return true }
        for a in names where a.count >= 3 {
            if a.hasPrefix(n) || n.hasPrefix(a) { return true }
            if (n.count >= 4 && a.contains(n)) || (a.count >= 5 && n.contains(a)) { return true }
        }
        return ids.contains { $0.split(separator: ".").contains { c in
            let c = Installed.norm(String(c)); return c == n || (c.count >= 5 && !Installed.vague.contains(c) && n.contains(c)) } }
    }
}

final class Engine {
    let home: String, root: String, prefix: String
    let minDir: UInt64, scale: UInt64
    let progress: UnsafeMutablePointer<cs_progress>
    private(set) var used: UInt64 = 0

    /// `scale` permet aux tests d'utiliser de petits fichiers.
    init(home: String = NSHomeDirectory(), root: String = "/System/Volumes/Data",
         prefix: String = "/System/Volumes/Data", scale: UInt64 = 1_000_000) {
        self.home = home; self.root = root; self.prefix = prefix
        self.scale = scale; minDir = 5 * scale
        progress = .allocate(capacity: 1)
        progress.initialize(to: cs_progress())
        used = cs_volume_used(root)
    }
    deinit { progress.deallocate() }

    private final class Sink {
        var dirs: [String: UInt64] = [:], files: [(String, UInt64)] = [], denied: [String] = []
        let strip: Int
        init(strip: Int) { self.strip = strip }
    }

    func scan(installed: Installed) -> ScanResult {
        progress.pointee.bytes = 0; progress.pointee.files = 0; progress.pointee.cancel = false
        used = cs_volume_used(root)
        let sink = Sink(strip: prefix.utf8.count)
        let total = cs_scan(root, minDir, 200 * scale, progress, { ctx, kind, path, size in
            let s = Unmanaged<Sink>.fromOpaque(ctx!).takeUnretainedValue()
            let p = String(cString: path! + s.strip)
            switch kind {
            case CS_DIR: s.dirs[p] = size
            case CS_FILE: s.files.append((p, size))
            default: s.denied.append(p)
            }
        }, Unmanaged.passUnretained(sink).toOpaque())
        var r = ScanResult()
        r.used = used; r.scanned = total; r.denied = sink.denied
        r.items = classify(sink.dirs, sink.files, installed, r)
        return r
    }

    // MARK: Classement

    private static let cacheNames: Set<String> = [
        "Code Cache", "GPUCache", "DawnCache", "GraphiteDawnCache", "DawnWebGPUCache", "DawnGraphiteCache",
        "component_crx_cache", "extensions_crx_cache", "ShaderCache", "GrShaderCache", "CachedData",
        "CachedExtensionVSIXs", "CacheStorage", "Media Cache Files", "Media Cache", "Peak Files", "htmlcache",
    ]
    private static let keepCaches: Set<String> = ["CloudKit", "com.apple.bird", "com.apple.HomeKit", "FamilyCircle"]
    private static let appleSupport: Set<String> = [
        "MobileSync", "CloudDocs", "Knowledge", "FileProvider", "AddressBook", "CallHistoryDB", "FaceTime",
        "CallHistoryTransactions", "DifferentialPrivacy", "Caches", "Dock", "CrashReporter", "Animoji", "icdd", "SyncServices",
        "Music", "TV", "App Store", "Automator", "ControlCenter", "Spotlight", "DiskImages", "SESStorage",
        "IntelligenceFlow", "CampoUIInternal", "contactsd", "appplaceholdersyncd", "Chromium", "CEF", "Temp", "networkserviceproxy",
    ]
    private static let standardHome: Set<String> = [
        "Library", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Applications", ".Trash",
    ]
    private static let packages = [".app", ".photoslibrary", ".bundle", ".logicx", ".band", ".fcpbundle", ".musiclibrary", ".tvlibrary", ".aplibrary", ".lrdata"]

    private func classify(_ dirs: [String: UInt64], _ files: [(String, UInt64)], _ apps: Installed, _ r: ScanResult) -> [Item] {
        var items: [Item] = []
        var kids: [String: [String]] = [:]
        for p in dirs.keys { kids[(p as NSString).deletingLastPathComponent, default: []].append(p) }
        func base(_ p: String) -> String { (p as NSString).lastPathComponent }
        let lib = home + "/Library", support = lib + "/Application Support"
        // Les apps installées par Steam comptent aussi comme présentes.
        var apps = apps
        for p in kids[support + "/Steam/steamapps/common"] ?? [] { apps.add(name: base(p), id: nil) }

        // Corbeille
        if let s = dirs[home + "/.Trash"] {
            items.append(Item(.trash, "Contenu de la corbeille", "Suppression toujours définitive", .safe, [home + "/.Trash"], s))
        }

        // Caches
        for parent in [lib + "/Caches", support + "/Caches", home + "/.cache"] {
            for p in kids[parent] ?? [] where !Engine.keepCaches.contains(base(p)) {
                items.append(Item(.caches, pretty(base(p)), "Recréé automatiquement au besoin", .safe, [p], dirs[p]!, owner: base(p)))
            }
        }
        var nested: [String: [String]] = [:]
        for p in dirs.keys {
            let n = base(p)
            if p.hasPrefix(support + "/") {
                guard Engine.cacheNames.contains(n) || (n == "Cache" && dirs[p + "/Cache_Data"] != nil) else { continue }
                nested[String(p.dropFirst(support.count + 1).prefix { $0 != "/" }), default: []].append(p)
            } else if p.hasPrefix(lib + "/Containers/"), p.hasSuffix("/Data/Library/Caches") {
                nested[String(p.dropFirst(lib.count + 12).prefix { $0 != "/" }), default: []].append(p)
            }
        }
        for (app, ps) in nested where app != "Caches" {
            let top = ps.filter { p in !ps.contains { $0 != p && p.hasPrefix($0 + "/") } }.sorted()
            items.append(Item(.caches, pretty(app), "Cache interne de l’app, recréé au besoin", .safe, top,
                              top.reduce(0) { $0 + dirs[$1]! }, owner: app))
        }
        if let s = dirs[home + "/Movies/CacheClip"] {
            items.append(Item(.caches, "DaVinci Resolve", "Rendus temporaires", .safe, [home + "/Movies/CacheClip"], s, owner: "DaVinci Resolve"))
        }

        // Journaux
        for p in kids[lib + "/Logs"] ?? [] {
            items.append(Item(.logs, pretty(base(p)), "Historique technique", .safe, [p], dirs[p]!, owner: base(p)))
        }

        // Sauvegardes d'appareils
        for p in kids[support + "/MobileSync/Backup"] ?? [] {
            let info = NSDictionary(contentsOfFile: p + "/Info.plist")
            var detail = "Sauvegarde locale, impossible à recréer sans l’appareil"
            if let d = info?["Last Backup Date"] as? Date {
                let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateStyle = .long
                detail = "Sauvegarde du " + f.string(from: d)
            }
            items.append(Item(.backups, info?["Device Name"] as? String ?? "Appareil iOS", detail, .check, [p], dirs[p]!))
        }

        // Données volumineuses des apps installées : montrées, jamais supprimables ici
        for parent in [support, lib + "/Containers", lib + "/Group Containers"] {
            for p in kids[parent] ?? [] where dirs[p]! >= 300 * scale {
                let n = base(p)
                if parent == support && Engine.appleSupport.contains(n) { continue }
                if n.lowercased().contains("com.apple.") || apps.owns(n) {
                    items.append(Item(.info, pretty(n), "Données d’une app installée : à alléger depuis l’app", .info, [p], dirs[p]!, owner: n))
                }
            }
        }
        // Les petits dossiers ne sont pas mesurés par l'analyse : ils le sont ici.
        let listed = Set(kids[support] ?? [])
        let small = ((try? FileManager.default.contentsOfDirectory(atPath: support)) ?? []).map { support + "/" + $0 }
            .filter { !listed.contains($0) && !base($0).hasPrefix(".") && !apps.owns(base($0)) }
        items += leftovers(dirs, (kids[support] ?? []) + small, apps)

        // Jeux Steam, avec leur fiche d'installation
        let steam = support + "/Steam/steamapps"
        var manifests: [String: String] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(atPath: steam)) ?? [] where f.hasSuffix(".acf") {
            guard let t = try? String(contentsOfFile: steam + "/" + f, encoding: .utf8) else { continue }
            for line in t.split(separator: "\n") where line.contains("\"installdir\"") {
                let q = line.split(separator: "\"", omittingEmptySubsequences: true).map(String.init)
                if let v = q.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { manifests[v] = steam + "/" + f }
            }
        }
        for p in kids[steam + "/common"] ?? [] {
            items.append(Item(.games, base(p), "Jeu Steam, à retélécharger pour y rejouer", .check,
                              [p] + (manifests[base(p)].map { [$0] } ?? []), dirs[p]!, owner: "Steam"))
        }

        // Développement
        let dev: [(String, String, Safety)] = [
            ("Library/Developer/Xcode/DerivedData", "Xcode : compilations", .safe),
            ("Library/Developer/Xcode/iOS DeviceSupport", "Xcode : symboles d’appareils", .safe),
            ("Library/Developer/Xcode/Archives", "Xcode : archives d’apps", .check),
            ("Library/Developer/CoreSimulator/Caches", "Simulateur iOS : caches", .safe),
            (".npm/_cacache", "Cache npm", .safe), (".gradle/caches", "Cache Gradle", .safe),
            (".cargo/registry", "Cache Cargo", .safe),
        ]
        for (rel, name, s) in dev { if let size = dirs[home + "/" + rel] {
            items.append(Item(.dev, name, s == .safe ? "Recréé automatiquement au besoin" : "À vérifier avant suppression", s, [home + "/" + rel], size)) } }

        // Gros fichiers et dossiers personnels
        for p in kids[home + "/Downloads"] ?? [] where dirs[p]! >= 200 * scale {
            items.append(Item(.files, base(p), "Téléchargements", .check, [p], dirs[p]!))
        }
        for top in kids[home] ?? [] where !Engine.standardHome.contains(base(top)) && dirs[top]! >= 200 * scale {
            if base(top).hasPrefix(".") {
                items.append(Item(.info, base(top), "Dossier caché de votre session, utilisé par un outil", .info, [top], dirs[top]!))
            } else {
                for p in kids[top] ?? [] where dirs[p]! >= 200 * scale {
                    items.append(Item(.files, base(p), "Dossier " + base(top), .check, [p], dirs[p]!))
                }
            }
        }
        for (p, s) in files where p.hasPrefix(home + "/") {
            let rel = String(p.dropFirst(home.count + 1))
            if rel.hasPrefix("Library/") || rel.hasPrefix(".") || !rel.contains("/") { continue }
            if s < 500 * scale && !rel.hasPrefix("Downloads/") { continue }
            let parents = rel.split(separator: "/").dropLast()
            if parents.contains(where: { c in Engine.packages.contains { c.lowercased().hasSuffix($0) } }) { continue }
            items.append(Item(.files, base(p), (rel as NSString).deletingLastPathComponent, .check, [p], s))
        }

        // Ce que l'app montre sans y toucher
        func info(_ p: String, _ name: String, _ how: String, _ min: UInt64 = 300) {
            if let s = dirs[p], s >= min * scale { items.append(Item(.info, name, how, .info, [p], s)) }
        }
        info("/.Spotlight-V100", "Index de recherche Spotlight", "Se reconstruit via Réglages > Spotlight > Confidentialité")
        info("/.DocumentRevisions-V100", "Anciennes versions de documents", "Géré par macOS")
        info("/System/Library/AssetsV2", "Modèles Siri, langues et Apple Intelligence", "Géré par macOS")
        info("/private/var/vm", "Mémoire virtuelle et veille", "Se réduit après un redémarrage")
        info("/private/var/folders", "Fichiers temporaires de macOS", "Se vident après un redémarrage")
        info(lib + "/Messages", "Pièces jointes de Messages", "Réglages > Général > Stockage > Messages")
        info(lib + "/Mail", "Mail", "Se gère depuis l’app Mail")
        for p in kids[home + "/Pictures"] ?? [] where p.hasSuffix(".photoslibrary") {
            info(p, "Photothèque Photos", "Se gère depuis l’app Photos")
        }
        for p in kids["/Library/Application Support"] ?? [] {
            if base(p) == "Adobe" {
                for q in kids[p] ?? [] {
                    let beta = base(q).contains("(Beta)")
                    let known = apps.names.contains { $0.contains(Installed.norm(base(q))) }
                    info(q, "Adobe : " + base(q), beta && !known ? "Version bêta sans app trouvée : désinstallez-la via Creative Cloud" : "Partagé par les apps Adobe : via Creative Cloud", 500)
                }
            } else { info(p, base(p), "Données partagées, mot de passe administrateur requis", 500) }
        }
        if r.used > r.scanned, r.used - r.scanned >= 1000 * scale {
            items.append(Item(.info, "Espace non mesuré",
                              r.denied.isEmpty ? "Métadonnées du disque" : "Zones que macOS n’a pas laissé lire", .info, [], r.used - r.scanned))
        }

        // Jamais deux fois le même espace : un élément contenu dans un autre disparaît
        let selectable = items.filter { $0.safety != .info }
        return items.filter { it in
            it.safety == .info || !selectable.contains { o in
                o !== it && it.paths.allSatisfy { p in o.paths.contains { p.hasPrefix($0 + "/") } }
            }
        }.sorted { $0.size > $1.size }
    }

    // MARK: Résidus

    /// Identifiants partagés par plusieurs apps ou par macOS : jamais proposés.
    private static let sharedVendors: Set<String> = [
        "com.apple", "com.facebook", "is.workflow", "org.cups", "com.breakpad", "org.swift", "com.crashlytics", "org.python", "com.segment",
    ]

    /// « TEAMID.group.com.editeur.app.plist » → ["com", "editeur", "app"], ou nil si ce n'est pas un identifiant d'app.
    static func identifier(_ file: String) -> [String]? {
        var n = file
        for ext in [".plist", ".savedState", ".binarycookies"] where n.hasSuffix(ext) { n = String(n.dropLast(ext.count)) }
        var c = n.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if let t = c.first, t.count == 10, t.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) { c.removeFirst() }
        if let g = c.first, g == "group" || g == "groups" { c.removeFirst() }
        guard c.count >= 3, !c.contains(""), (2...10).contains(c[0].count),
              c[0].allSatisfy({ $0.isASCII && $0.isLowercase }) else { return nil }
        return c
    }

    private func measure(_ path: String) -> UInt64? {
        var st = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT != S_IFLNK else { return nil }
        guard st.st_mode & S_IFMT == S_IFDIR else { return UInt64(st.st_blocks) * 512 }
        guard let d = opendir(path) else { return nil }   // zone que macOS refuse de lire
        closedir(d)
        var p = cs_progress()
        return cs_scan(path, .max, .max, &p, { _, _, _, _ in }, nil)
    }

    /// Toutes les traces d'une app absente, réunies par éditeur en un seul élément.
    /// Une seule app de l'éditeur encore présente suffit à tout protéger.
    private func leftovers(_ dirs: [String: UInt64], _ supportDirs: [String], _ apps: Installed) -> [Item] {
        struct Trace { var paths: [String] = [], places: Set<String> = [], names: Set<String> = [], size: UInt64 = 0 }
        let fm = FileManager.default, lib = home + "/Library"
        var found: [String: Trace] = [:], safe: [String: Bool] = [:]

        let places = [("Application Support", "données"), ("Containers", "données"), ("Preferences", "préférences"),
                      ("Preferences/ByHost", "préférences"), ("Saved Application State", "état des fenêtres"),
                      ("HTTPStorages", "données web"), ("WebKit", "données web"), ("Application Scripts", "scripts"),
                      ("LaunchAgents", "lancement automatique"), ("Group Containers", "données partagées")]
        for (dir, label) in places {
            for n in ((try? fm.contentsOfDirectory(atPath: lib + "/" + dir)) ?? []).sorted() {
                guard let c = Engine.identifier(n) else { continue }
                let key = (c[0] + "." + c[1]).lowercased(), id = c.joined(separator: ".")
                if Engine.sharedVendors.contains(key) || id.lowercased().contains("com.apple.") { continue }
                if safe[key] == true { continue }
                if apps.owns(id) || apps.names.contains(Installed.norm(c[2])) || apps.known(id) { safe[key] = true; continue }
                safe[key] = false
                let path = lib + "/" + dir + "/" + n
                // Un groupe partagé seul ne prouve rien : il doit accompagner une autre trace.
                if dir == "Group Containers" && found[key] == nil { continue }
                if dir == "LaunchAgents" {
                    let d = NSDictionary(contentsOfFile: path)
                    guard let exe = d?["Program"] as? String ?? (d?["ProgramArguments"] as? [String])?.first,
                          exe.hasPrefix("/"), !exe.hasPrefix("/Volumes/"), !fm.fileExists(atPath: exe) else { safe[key] = true; continue }
                }
                guard let size = dirs[path] ?? measure(path) else { continue }
                found[key, default: Trace()].paths.append(path)
                found[key]!.places.insert(label); found[key]!.names.insert(c[2]); found[key]!.size += size
            }
        }
        for (key, ok) in safe where ok { found[key] = nil }

        // Dossiers au nom de l'app, sans identifiant
        var plain: [Item] = []
        for p in supportDirs {
            let n = (p as NSString).lastPathComponent, norm = Installed.norm(n)
            if Engine.identifier(n) != nil || n.lowercased().hasPrefix("com.apple") || Engine.appleSupport.contains(n) || apps.owns(n) { continue }
            guard let size = dirs[p] ?? measure(p) else { continue }
            let vendor = found.keys.first { let v = Installed.norm(String($0.split(separator: ".")[1])); return v.count >= 5 && norm.hasPrefix(v) }
            if norm.count >= 4, let key = found.first(where: { $0.value.names.contains { Installed.norm($0).hasPrefix(norm) } })?.key ?? vendor {
                found[key]!.paths.append(p); found[key]!.places.insert("données"); found[key]!.size += size
            } else if size >= scale {
                plain.append(Item(.leftovers, n, "App introuvable. Sauvegardes de jeu ou réglages possibles, à cocher vous-même", .check, [p], size, owner: n))
            }
        }
        plain.forEach { $0.bulk = false }
        let vague: Set<String> = ["mac", "app", "desktop", "product", "client", "macos"]
        return plain + found.filter { $0.value.size > 0 }.map { key, t in
            let vendor = String(key.split(separator: ".")[1])
            let name = t.names.count == 1 && !vague.contains(t.names.first!.lowercased()) ? t.names.first! : vendor
            let personal = t.paths.contains { $0.hasPrefix(lib + "/Application Support/") }
            let i = Item(.leftovers, name.prefix(1).uppercased() + name.dropFirst(),
                         personal ? "\(key) : peut contenir des sauvegardes de jeu ou réglages, à cocher vous-même"
                                  : "\(key) : " + t.places.sorted().joined(separator: ", "), .check, t.paths.sorted(), t.size)
            i.bulk = !personal
            return i
        }
    }

    private func pretty(_ n: String) -> String {
        let parts = n.split(separator: ".")
        guard parts.count >= 3, ["com", "org", "net", "io", "company", "app", "sh", "fr", "group"].contains(parts[0].lowercased()) else { return n }
        return parts.last!.count < 4 || parts.last! == "ShipIt" ? n : "\(parts.last!)  (\(n))"
    }

    // MARK: Suppression

    /// Dernier garde-fou, indépendant du classement.
    func allowed(_ path: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let rel = path.dropFirst(home.count + 1).split(separator: "/", omittingEmptySubsequences: false)
        if rel.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) { return false }
        guard rel.count >= (rel[0] == "Library" ? 3 : 2) else { return false }
        var st = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT != S_IFLNK else { return false }
        let parent = (path as NSString).deletingLastPathComponent
        guard let real = realpath(parent, nil) else { return false }
        defer { free(real) }
        return String(cString: real) == parent
    }

    /// Renvoie les messages d'erreur ; vide si tout a été supprimé.
    func remove(_ item: Item, permanently: Bool) -> [String] {
        guard item.safety != .info else { return ["\(item.name) : non supprimable ici"] }
        let fm = FileManager.default
        var errors: [String] = [], targets = item.paths
        let isTrash = item.category == .trash
        if isTrash {
            do { targets = try fm.contentsOfDirectory(atPath: home + "/.Trash").map { home + "/.Trash/" + $0 } }
            catch { return ["Corbeille : " + error.localizedDescription] }
        }
        for t in targets {
            var st = stat()
            if lstat(t, &st) != 0 && errno == ENOENT { continue }
            // Un lien dans la corbeille est retiré lui-même, jamais sa cible.
            guard isTrash || allowed(t) else { errors.append("\(item.name) : emplacement protégé"); continue }
            do {
                if permanently || isTrash { try fm.removeItem(atPath: t) }
                else { try fm.trashItem(at: URL(fileURLWithPath: t), resultingItemURL: nil) }
            } catch { errors.append("\(item.name) : " + error.localizedDescription) }
        }
        return errors
    }
}
