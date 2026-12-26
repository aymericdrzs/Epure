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
    let s = AppScan(roots: [root], home: home)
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
}
