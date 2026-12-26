import Foundation

func testPurge(_ home: String) {
    let fm = FileManager.default, dl = home + "/Downloads", old = Date(timeIntervalSinceNow: -300 * 86_400)
    @discardableResult func put(_ rel: String, _ s: String, _ n: Int = 1, date: Date? = nil, from: String? = nil) -> String {
        let p = home + "/" + rel
        try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(String(repeating: s, count: n).utf8).write(to: URL(fileURLWithPath: p))
        if let f = from {
            let d = try! PropertyListSerialization.data(fromPropertyList: [f], format: .binary, options: 0)
            _ = d.withUnsafeBytes { setxattr(p, "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, d.count, 0, 0) }
        }
        if let d = date { try! fm.setAttributes([.modificationDate: d], ofItemAtPath: p) }
        return p
    }
    func zip(_ name: String, in dir: String, _ what: [String]) {
        let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); t.currentDirectoryURL = URL(fileURLWithPath: home + "/" + dir)
        t.arguments = ["-qr", dl + "/" + name] + what; try! t.run(); t.waitUntilExit()
    }
    put("Downloads/cours.pdf", "cours"); put("Documents/École/cours.pdf", "cours")
    put("Downloads/releve.pdf", "releve"); put("Downloads/releve (1).pdf", "releve")
    put("Downloads/unique.pdf", "unique"); put("Documents/autre.pdf", "uniqqq")
    put("Downloads/Images/photo.jpg", "photo"); put("Pictures/photo.jpg", "photo")                // déjà rangé par Épure
    put("Downloads/Projet/x.indd", "indd"); put("Downloads/Projet/Links/logo.png", "logo"); put("Documents/logo.png", "logo")
    put("Downloads/Pack/a/1.txt", "un"); put("Downloads/Pack/2.txt", "deux"); put("Documents/Pack/a/1.txt", "un"); put("Documents/Pack/2.txt", "deux")
    put("Downloads/Presque/1.txt", "aa"); put("Downloads/Presque/2.txt", "bb"); put("Documents/Presque/1.txt", "aa"); put("Documents/Presque/2.txt", "bc")
    put("Downloads/cache.bin", "cache"); put(".cache/cache.bin", "cache"); put("Library/cache.bin", "cache"); put("Documents/P.logicx/cache.bin", "cache")
    put("Downloads/Police/r.otf", "otf"); put("Downloads/Police/été.txt", "licence"); zip("Police.zip", in: "Downloads", ["Police"])
    put("Downloads/Modifie/a.txt", "avant"); zip("Modifie.zip", in: "Downloads", ["Modifie"]); put("Downloads/Modifie/a.txt", "apres")
    put("tmp/Seul/a.txt", "seul"); zip("Seul.zip", in: "tmp", ["Seul"]); try! fm.removeItem(atPath: home + "/tmp")
    put("Downloads/FreeCAD_26.3-arm64.dmg", "dmg"); put("Downloads/Inconnu.dmg", "dmg2"); put("Downloads/setup.exe", "exe")
    put("Downloads/vieux.mkv.crdownload", "x", date: old); put("Downloads/recent.crdownload", "y"); put("Downloads/~$lettre.docx", "z")
    put("Downloads/clip.mp4", "clip", 1_500_000, date: old, from: "https://cdn.videos-libres.com/clip.mp4")
    put("Downloads/perso.mp4", "pers", 1_500_000, date: old, from: "https://wetransfer.com/x"); put("Downloads/sans origine.mp4", "sans", 1_500_000, date: old)
    put("Downloads/contrat.zip", "cont", 1_500_000, date: old, from: "https://site-pro.com/c")
    put("Downloads/VACANCES_Camille_2025.mp4", "cami", 1_500_000, date: old, from: "https://cdn.videos-libres.com/v.mp4")
    put("Downloads/film ecole.mp4", "ecol", 1_500_000, date: old, from: "https://nuage.education.fr/v.mp4")
    try! fm.createSymbolicLink(atPath: dl + "/lien.pdf", withDestinationPath: home + "/Documents/École/cours.pdf")

    var apps = Installed(); apps.add(name: "FreeCAD", id: "org.freecad.FreeCAD")
    // La date d'ajout au dossier est récente dans un test : on se place 200 jours plus tard.
    let s = PurgeScan(home: home, downloads: dl, shelves: Shelf.defaults, apps: apps, now: Date(timeIntervalSinceNow: 200 * 86_400))
    s.lastUsed = { _ in nil }; s.owner = ["Camille", "Martin"]
    let r = s.scan() ?? []
    func names(_ k: PurgeKind) -> [String] { r.filter { $0.kind == k }.map { String($0.path.dropFirst(dl.count + 1)) }.sorted() }
    check(names(.copy) == ["Images/photo.jpg", "Pack", "cours.pdf", "releve (1).pdf"], "épuration, copies : \(names(.copy))")
    check(names(.extracted) == ["Police.zip"], "archives déjà extraites, accents et contenu modifié compris : \(names(.extracted))")
    check(names(.installer) == ["FreeCAD_26.3-arm64.dmg", "Inconnu.dmg", "setup.exe"] && r.first { $0.path.contains("FreeCAD") }?.reason.contains("déjà installée") == true, "installateurs : \(names(.installer))")
    check(names(.leftover) == ["recent.crdownload", "vieux.mkv.crdownload", "~$lettre.docx"], "restes : \(names(.leftover))")
    check(names(.forgotten) == ["clip.mp4"], "oubliés : venus du web, ni personnels ni importants : \(names(.forgotten))")
    check(r.allSatisfy { $0.selected == $0.kind.proven }, "seules les copies vérifiées sont cochées")
    check(!r.contains { $0.path.contains("Projet") || $0.path.contains("Presque") || $0.path.contains("lien") }, "projet, dossier différent et lien épargnés")
    let today = PurgeScan(home: home, downloads: dl, shelves: Shelf.defaults, apps: apps); today.lastUsed = { _ in nil }
    check(today.scan()?.contains { $0.path.hasSuffix("recent.crdownload") } == false, "téléchargement en cours épargné")

    put("Documents/École/cours.pdf", "COURS")                  // l'original change après l'analyse
    let (n, _, e) = PurgeScan.discard(r.filter { $0.selected }, from: dl) { try fm.removeItem(at: $0) }
    check(n == 4 && e.count == 1 && fm.fileExists(atPath: dl + "/cours.pdf"), "original modifié : le fichier reste (\(n) retirés, \(e.count) gardé)")
    check(["releve.pdf", "Police/r.otf", "Projet/Links/logo.png", "unique.pdf"].allSatisfy { fm.fileExists(atPath: dl + "/" + $0) }
          && fm.fileExists(atPath: home + "/Documents/Pack/a/1.txt") && fm.fileExists(atPath: home + "/Pictures/photo.jpg"), "un exemplaire de chaque reste sur le Mac")
    check(PurgeScan.discard(r.filter { $0.path.hasSuffix("exe") }, from: home + "/Documents") { _ in }.0 == 0, "rien hors de Téléchargements")
    s.progress.pointee.cancel = true
    check(s.scan() != nil, "épuration relançable après une interruption")
}
