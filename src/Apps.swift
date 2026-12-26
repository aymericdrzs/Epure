import Foundation

/// Toutes les applications installées, avec leur taille et leur dernière ouverture.
final class AppScan: PurgeSource {
    static let minDays = 90.0
    let progress: UnsafeMutablePointer<cs_progress>
    private let roots: [String], home: String, now: Date
    /// Injectés pour les tests.
    var lastUsed: (String) -> Date? = { AppScan.date($0, kMDItemLastUsedDate) }
    var added: (String) -> Date? = { p in
        AppScan.date(p, "kMDItemDateAdded" as CFString)
            ?? (try? URL(fileURLWithPath: p).resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate
    }
    var running: () -> [String] = AppScan.runningPaths
    /// Fichiers résiduels montrés à l'utilisateur et acceptés par lui : rien d'autre ne part.
    var approved: Set<String> = []
    private let system: String
    private var identities: [String: AppIdentity] = [:]
    private(set) var report: (text: String, left: [String])?

    init(roots: [String] = ["/Applications", NSHomeDirectory() + "/Applications"], home: String = NSHomeDirectory(), system: String = "", now: Date = Date()) {
        self.roots = roots; self.home = home; self.system = system; self.now = now
        progress = .allocate(capacity: 1); progress.initialize(to: cs_progress())
    }
    deinit { progress.deallocate() }

    private static func date(_ p: String, _ key: CFString) -> Date? {
        guard let i = MDItemCreate(nil, p as CFString) else { return nil }
        return MDItemCopyAttribute(i, key) as? Date
    }

    /// Chemins de tous les programmes en cours, y compris ceux d'arrière-plan.
    static func runningPaths() -> [String] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return pids.prefix(Int(max(0, got))).compactMap { proc_pidpath($0, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil }
    }

    private func size(_ p: String) -> UInt64 {
        var g = cs_progress()
        return cs_scan(p, .max, .max, &g, { _, _, _, _ in }, nil)
    }

    private func find() -> [String] {
        var out: [String] = []
        func visit(_ d: String, _ depth: Int) {
            for n in ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).sorted() where !n.hasPrefix(".") {
                let p = d + "/" + n
                var st = stat()
                guard lstat(p, &st) == 0, st.st_mode & S_IFMT == S_IFDIR else { continue }
                if n.hasSuffix(".app") { if st.st_flags & UInt32(SF_RESTRICTED) == 0 { out.append(p) } }   // apps de macOS : intouchables
                else if depth < 2 { visit(p, depth + 1) }
            }
        }
        roots.forEach { visit($0, 0) }
        return out
    }

    private static func hasSafariExtension(_ app: String) -> Bool {
        let dir = app + "/Contents/PlugIns"
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).contains { n in
            let e = NSDictionary(contentsOfFile: "\(dir)/\(n)/Contents/Info.plist")?["NSExtension"] as? [String: Any]
            return (e?["NSExtensionPointIdentifier"] as? String)?.hasPrefix("com.apple.Safari") == true
        }
    }

    /// « Uninstall Resolve.app » à côté de « DaVinci Resolve.app » : c'est lui qu'il faut utiliser.
    private func uninstaller(_ app: String) -> String? {
        let dir = (app as NSString).deletingLastPathComponent, own = Installed.norm(((app as NSString).lastPathComponent as NSString).deletingPathExtension)
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter {
            let l = $0.precomposedStringWithCanonicalMapping.lowercased(); return l.contains("uninstall") || l.contains("désinstall")
        }
        if !roots.contains(dir) { return all.first }
        return all.first { n in
            let what = Installed.norm((n as NSString).deletingPathExtension).replacingOccurrences(of: "uninstaller", with: "").replacingOccurrences(of: "uninstall", with: "")
            return what.count >= 3 && own.contains(what)
        }
    }

    private static let day: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateStyle = .long; return f }()

    func scan() -> [Purgeable]? {
        progress.pointee = cs_progress()
        let all = find(), live = running(), me = Bundle.main.bundleIdentifier ?? ""
        progress.pointee.files = UInt64(all.count)
        var out: [Purgeable] = []
        // Les apps d'un même dossier (« Adobe Acrobat DC », « DaVinci Resolve »…) forment une suite :
        // une seule encore utilisée protège les autres.
        func isUninstaller(_ p: String) -> Bool {
            let l = (p as NSString).lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
            return l.contains("uninstall") || l.contains("désinstall")
        }
        func suite(_ p: String) -> String? {
            let d = (p as NSString).deletingLastPathComponent
            return roots.contains(d) || ["Utilities", "Utilitaires"].contains((d as NSString).lastPathComponent) ? nil : d
        }
        let members = Dictionary(grouping: all.filter { !isUninstaller($0) }) { suite($0) ?? $0 }
        var reported: Set<String> = []
        // Apps de macOS et utilitaires compris : leurs fichiers ne sont jamais ceux d'une autre.
        identities = Dictionary(uniqueKeysWithValues: all.map { ($0, AppIdentity(apps: [$0])) })
        for p in all {
            if progress.pointee.cancel { return nil }
            progress.pointee.bytes += 1
            let folder = suite(p), peers = members[folder ?? p] ?? []
            if isUninstaller(p) { continue }
            guard let own = Stamp(p + "/Contents/Info.plist") else { continue }
            func isOpen(_ q: String) -> Bool { live.contains { $0.hasPrefix(q + "/") } }
            let open = isOpen(p), suiteOpen = open || peers.contains(where: isOpen)
            // Sans date d'ouverture connue, on se fie à la date d'installation.
            let used = peers.compactMap { lastUsed($0) }.max(), since = used ?? peers.compactMap { added($0) }.max()

            let info = NSDictionary(contentsOfFile: p + "/Contents/Info.plist"), id = info?["CFBundleIdentifier"] as? String ?? ""
            if !me.isEmpty && id == me { continue }
            let adobe = id.lowercased().hasPrefix("com.adobe."), parent = (p as NSString).deletingLastPathComponent
            let remover = uninstaller(p)
            // Une suite se désinstalle d'un bloc : une seule ligne, avec la taille de tout son dossier.
            let whole = folder != nil && (adobe || remover != nil) ? folder! : p
            guard reported.insert(whole).inserted else { continue }
            let bytes = size(whole)
            let left = residues(of: whole == p ? [p] : all.filter { $0.hasPrefix(whole + "/") }), data = left.filter { $0.note != Residue.personal }.reduce(0) { $0 + $1.size }
            var why = open ? "En cours d’utilisation, peut-être en arrière-plan"
                : suiteOpen ? "Une app du même dossier est en cours d’utilisation"
                : used.map { "Ouverte le " + AppScan.day.string(from: $0) }
                ?? since.map { "Ouverture inconnue, version installée le " + AppScan.day.string(from: $0) } ?? "Ouverture inconnue"
            if data >= 10_000_000 { why += ", et " + ByteCountFormatter.string(fromByteCount: Int64(data), countStyle: .file) + " de réglages et données" }
            let safari = AppScan.hasSafariExtension(p)          // peut servir dans Safari sans jamais être ouverte
            if safari { why += ", contient une extension Safari" }
            let how: String?
            if adobe { how = "À désinstaller depuis Creative Cloud" }
            else if let u = remover { how = "À désinstaller avec « \((u as NSString).deletingPathExtension) »" }
            else if access(p, W_OK) != 0 || access(parent, W_OK) != 0 { how = "À retirer dans le Finder, avec mot de passe" }
            else { how = nil }
            let idle = !suiteOpen && !safari && since.map { now.timeIntervalSince($0) > AppScan.minDays * 86_400 } == true
            let item = Purgeable(idle ? .app : .usedApp, whole, how.map { "\($0). \(why)" } ?? why, bytes, folder: true, own: [own], locked: how != nil || open || whole != p && suiteOpen)
            item.residues = left
            out.append(item)
        }
        return out.sorted { $0.size > $1.size }
    }

    /// Ce qui resterait si ces apps partaient ensemble.
    func residues(leaving items: [Purgeable]) -> [Residue] { residues(of: items.map { $0.path }) }

    /// Fichiers laissés par ces apps, compte tenu de toutes les autres.
    private func residues(of apps: [String]) -> [Residue] {
        var me = AppIdentity(apps: [])
        for a in apps { if let i = identities[a] { me.ids.formUnion(i.ids); me.names.formUnion(i.names); me.groups.formUnion(i.groups); me.paths += i.paths } }
        let others = identities.filter { !apps.contains($0.key) }.map { $0.value } + AppScan.systemApps
        return Residues(home: home, system: system, others: others).find(me)
    }
    private static let systemApps: [AppIdentity] = ["/System/Applications", "/System/Applications/Utilities"].flatMap { d in
        ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.map { AppIdentity(apps: [d + "/" + $0]) }
    }

    /// Revérifie juste avant que l'app est la même et qu'elle n'a pas été rouverte entre-temps.
    func discard(_ items: [Purgeable]) -> (Int, UInt64, [String]) { discard(items) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) } }
    func discard(_ items: [Purgeable], trash: (URL) throws -> Void) -> (Int, UInt64, [String]) {
        var n = 0, freed: UInt64 = 0, errors: [String] = [], gone: [String] = []
        let live = running()
        report = nil
        for i in items {
            let name = ((i.path as NSString).lastPathComponent as NSString).deletingPathExtension
            guard !i.locked, i.path.hasSuffix(".app"), !i.path.contains("/../"), roots.contains(where: { i.path.hasPrefix($0 + "/") }) else { errors.append("\(name) : à désinstaller autrement"); continue }
            guard !live.contains(where: { $0.hasPrefix(i.path + "/") }) else { errors.append("\(name) : l’app est ouverte"); continue }
            guard i.own.allSatisfy({ $0.holds }) else { errors.append("\(name) : modifiée depuis l’analyse"); continue }
            do { try trash(URL(fileURLWithPath: i.path)); n += 1; freed += i.size; gone.append(i.path) }
            catch { errors.append("\(name) : macOS a refusé. Glissez-la dans la corbeille depuis le Finder") }
        }
        guard !approved.isEmpty, n > 0 else { return (n, freed, errors) }
        // Les résidus partent seulement si leur app est bien partie. Une app restée garde aussi ce qu'elle partageait.
        var count = 0
        for r in residues(of: gone) where r.removable && approved.contains(r.path) {
            let name = (r.path as NSString).lastPathComponent
            if live.contains(where: { $0.hasPrefix(r.path + "/") }) { errors.append("\(name) : utilisé par un programme encore ouvert"); continue }
            do { try trash(URL(fileURLWithPath: r.path)); count += 1; freed += r.size }
            catch { errors.append("\(name) : \(error.localizedDescription)") }
        }
        // Nouvelle recherche complète, pour ne rien affirmer sans l'avoir vu
        let left = residues(of: gone)
        report = ("\(count) élément\(count > 1 ? "s" : "") résiduel\(count > 1 ? "s" : "") retiré\(count > 1 ? "s" : "") aussi. "
                  + (left.isEmpty ? "Vérifié : il ne reste rien de \(n > 1 ? "ces apps" : "cette app")." : "Encore là (\(left.count)) :\n" + left.prefix(6).map { r in
                      (r.path.hasPrefix(home + "/") ? "~" + r.path.dropFirst(home.count) : r.path) + " : " + (r.note ?? (approved.contains(r.path) ? "retenu par macOS ou par un programme ouvert" : "gardé"))
                  }.joined(separator: "\n")), left.map { $0.path })
        return (n, freed, errors)
    }
}
