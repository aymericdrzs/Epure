import Foundation

func testApps(_ home: String) {
    let fm = FileManager.default, root = home + "/Applications", day = 86_400.0
    var used: [String: Double] = [:]
    func app(_ rel: String, _ id: String, kb: Int = 300, days: Double?) {
        let p = root + "/" + rel + ".app"
        try! fm.createDirectory(atPath: p + "/Contents/MacOS", withIntermediateDirectories: true)
        NSDictionary(dictionary: ["CFBundleIdentifier": id]).write(toFile: p + "/Contents/Info.plist", atomically: true)
        try! Data(repeating: 1, count: kb * 1024).write(to: URL(fileURLWithPath: p + "/Contents/MacOS/x"))
        if let d = days { used[p] = d }
    }
    app("Vieille", "com.a.vieille", days: 200); app("Récente", "com.a.recente", days: 5); app("Petite", "com.a.petite", kb: 4, days: 400)
    app("Légère", "com.a.legere", kb: 4, days: 400); app("Active", "com.a.active", days: 300); app("Inconnue", "com.a.inconnue", days: nil)
    app("Adobe Truc 2027/Adobe Truc 2027", "com.adobe.truc", days: 300); app("Studio/Studio", "com.b.studio", days: 300); app("Studio/Studio Outil", "com.b.outil", days: nil); app("Suite/Suite Pro", "com.e.pro", days: 3); app("Suite/Suite Vieil Outil", "com.e.vieil", days: 400)
    app("Boîte/Moteur", "com.f.moteur", days: 300); app("Boîte/Réglages", "com.f.reglages", days: 300); app("Pack/Pack Un", "com.g.un", days: 300); app("Pack/Pack_Uninstaller", "com.g.rm", days: 300)
    app("Studio/Uninstall Studio", "com.b.un", days: 300)
    app("Bloqueur", "com.c.bloqueur", days: 300); app("Verrouillée", "com.d.root", days: 300)
    let ext = root + "/Bloqueur.app/Contents/PlugIns/e.appex/Contents"
    try! fm.createDirectory(atPath: ext, withIntermediateDirectories: true)
    NSDictionary(dictionary: ["NSExtension": ["NSExtensionPointIdentifier": "com.apple.Safari.content-blocker"]]).write(toFile: ext + "/Info.plist", atomically: true)
    let data = home + "/Library/Application Support/Légère"
    try! fm.createDirectory(atPath: data, withIntermediateDirectories: true); try! Data(repeating: 1, count: 300_000).write(to: URL(fileURLWithPath: data + "/d"))
    chmod(root + "/Verrouillée.app", 0o555)

    var live = [root + "/Active.app/Contents/MacOS/x", root + "/Boîte/Moteur.app/Contents/MacOS/x"]
    let s = AppScan(roots: [root], home: home, system: home + "/systeme")
    s.lastUsed = { used[$0].map { Date(timeIntervalSinceNow: -$0 * day) } }
    s.added = { $0.contains("Inconnue") ? Date(timeIntervalSinceNow: -150 * day) : nil }
    s.running = { live }
    let r = s.scan() ?? []
    func names(_ k: PurgeKind) -> [String] { r.filter { $0.kind == k }.map { (($0.path as NSString).lastPathComponent as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping }.sorted() }
    check(names(.app) == ["Adobe Truc 2027", "Inconnue", "Légère", "Pack", "Petite", "Studio", "Verrouillée", "Vieille"], "pas ouvertes depuis 3 mois : \(names(.app))")
    check(names(.usedApp) == ["Active", "Bloqueur", "Moteur", "Récente", "Réglages", "Suite Pro", "Suite Vieil Outil"], "autres : en cours, extension Safari, récentes et suite active : \(names(.usedApp))")
    let locked = Set(r.filter { $0.locked }.map { (($0.path as NSString).lastPathComponent as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping })
    check(locked == ["Adobe Truc 2027", "Studio", "Verrouillée", "Active", "Moteur", "Pack"], "sans case à cocher : \(locked.sorted())")
    check(r.first { $0.path.contains("Légère") }?.reason.contains("données") == false && r.count == 15, "toutes les apps listées une seule fois (\(r.count))")
    check(r.allSatisfy { !$0.selected }, "aucune app cochée d'avance")
    check(s.discard(r.filter { $0.locked }) { _ in }.0 == 0, "Adobe, désinstalleur, mot de passe, app ouverte : jamais retirés ici")
    live.append(root + "/Vieille.app/Contents/MacOS/x")
    let (n, _, e) = s.discard(r.filter { !$0.locked && ($0.path.contains("Vieille") || $0.path.contains("Inconnue") || $0.path.contains("Petite")) }) { try fm.removeItem(at: $0) }
    check(n == 2 && e.count == 1 && fm.fileExists(atPath: root + "/Vieille.app") && fm.fileExists(atPath: data + "/d"), "app rouverte entre-temps : gardée ; données laissées")
    chmod(root + "/Verrouillée.app", 0o755)

    // Fichiers résiduels
    let h = home + "/r", apps = h + "/Applications"
    func make(_ name: String, _ id: String, plugin: String? = nil) {
        let p = "\(apps)/\(name).app/Contents"
        try! fm.createDirectory(atPath: p, withIntermediateDirectories: true)
        NSDictionary(dictionary: ["CFBundleIdentifier": id, "CFBundleName": name]).write(toFile: p + "/Info.plist", atomically: true)
        if let x = plugin {
            try! fm.createDirectory(atPath: p + "/PlugIns/W.appex/Contents", withIntermediateDirectories: true)
            NSDictionary(dictionary: ["CFBundleIdentifier": x]).write(toFile: p + "/PlugIns/W.appex/Contents/Info.plist", atomically: true)
        }
    }
    func lay(_ rel: String) {
        let p = h + "/" + rel
        try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(repeating: 1, count: 5000).write(to: URL(fileURLWithPath: p))
    }
    make("Nova Studio", "com.nova.studio", plugin: "com.nova.studio.widget"); make("Nova Studio Beta", "com.nova.studio.beta"); make("Orbite NAS", "com.orbite.desktop"); make("Voisine", "com.voisine.app"); make("Code", "com.edit.Code")
    let nova = ["Application Support/Nova Studio/x", "Caches/com.nova.studio/x", "Preferences/com.nova.studio.plist", "Preferences/ByHost/com.nova.studio.ABC.plist", "Containers/com.nova.studio.widget/x",
                "Saved Application State/com.nova.studio.savedState/x", "HTTPStorages/com.nova.studio/x", "WebKit/com.nova.studio/x", "Logs/Nova Studio/x", "Group Containers/ABCDE12345.com.nova.studio/x", "Application Scripts/com.nova.studio.widget/x"]
    let orbite = ["Application Support/ORBITE_Nas_Pro/x", "Application Support/com.orbite.desktop/x", "Preferences/com.orbite.pro.client.plist", "HTTPStorages/com.orbite.pro.client/x", "LaunchAgents/com.orbite.maj.plist"]
    let kept = ["Application Support/Nova Studio Beta/x", "Preferences/com.nova.studio.beta.plist", "Application Support/Voisine/x", "Preferences/com.voisine.app.plist", "Preferences/com.apple.finder.plist", "Application Support/Codeur/x",
                "Caches/com.novation.synth/x", "Group Containers/group.com.facebook.family/x", "Application Support/Google/x"]
    (nova + orbite + kept).forEach { lay("Library/" + $0) }
    lay("systeme/Library/LaunchDaemons/com.orbite.aide.plist"); lay("Documents/Nova Studio/projet"); lay(".nova studio/x")
    let z = AppScan(roots: [apps], home: h, system: h + "/systeme"); z.lastUsed = { _ in Date() }; z.running = { [] }
    let found = z.scan() ?? []
    func one(_ n: String) -> Purgeable { found.first { $0.path.hasSuffix("/\(n).app") }! }
    func short(_ i: Purgeable) -> Set<String> { Set(i.residues.filter { $0.removable }.map { String($0.path.dropFirst(h.count + 9)) }) }
    func tops(_ l: [String]) -> Set<String> { Set(l.map { $0.hasSuffix("/x") ? String($0.dropLast(2)) : $0 }) }
    check(short(one("Nova Studio")) == tops(nova), "résidus d'une app, sans ceux de sa version bêta : \(short(one("Nova Studio")).symmetricDifference(tops(nova)))")
    check(short(one("Nova Studio Beta")) == ["Application Support/Nova Studio Beta", "Preferences/com.nova.studio.beta.plist"], "résidus de la bêta seule")
    check(one("Orbite NAS").residues.filter { $0.removable }.count == 5 && one("Orbite NAS").residues.contains { !$0.removable && $0.path.contains("LaunchDaemons") }, "dernière app d'un éditeur : toutes ses traces, celles à mot de passe signalées")
    z.approved = Set(z.residues(leaving: [one("Nova Studio"), one("Orbite NAS")]).map { $0.path }).subtracting([h + "/Library/WebKit/com.nova.studio"])
    let refused = "WebKit/com.nova.studio/x"
    let done = z.discard([one("Nova Studio"), one("Orbite NAS")]) { try fm.removeItem(at: $0) }
    check(done.0 == 2 && done.2.isEmpty && (nova + orbite).allSatisfy { ($0 == refused) == fm.fileExists(atPath: h + "/Library/" + $0) }, "app et résidus acceptés retirés ensemble, celui refusé gardé : \(done.2)")
    check(kept.allSatisfy { fm.fileExists(atPath: h + "/Library/" + $0) } && fm.fileExists(atPath: h + "/Documents/Nova Studio/projet"), "autres apps, macOS et documents intacts")
    check(z.report?.left.count == 4 && fm.fileExists(atPath: h + "/.nova studio/x") && z.report?.left.contains { $0.contains("LaunchDaemons") } == true, "contrôle après retrait : \(z.report?.text ?? "absent")")
    let v = AppScan(roots: [apps], home: h, system: h + "/systeme"); v.lastUsed = { _ in Date() }; v.running = { [h + "/Library/Application Support/Voisine/x"] }
    let vo = (v.scan() ?? []).first { $0.path.contains("Voisine") }!
    lay("Library/Application Support/Voisine/x")
    v.approved = Set(v.residues(leaving: [vo]).map { $0.path })
    let keep = v.discard([vo]) { try fm.removeItem(at: $0) }
    check(keep.0 == 1 && fm.fileExists(atPath: h + "/Library/Application Support/Voisine/x") && v.report?.left.count == 1, "résidu utilisé par un programme ouvert : gardé et signalé")
    let w = AppScan(roots: [apps], home: h, system: h + "/systeme"); w.running = { [] }; w.lastUsed = { _ in Date() }
    _ = w.discard((w.scan() ?? []).filter { $0.path.contains("Beta") }) { _ in throw CocoaError(.fileWriteNoPermission) }
    check(fm.fileExists(atPath: h + "/Library/Application Support/Nova Studio Beta/x"), "app non retirée : ses fichiers restent")
}
