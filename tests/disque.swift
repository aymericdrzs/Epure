import Foundation

func testDisk(_ dir: String) {
    let fm = FileManager.default
    func put(_ rel: String, _ byte: UInt8, _ n: Int = 200_000, tail: UInt8? = nil) {
        let u = URL(fileURLWithPath: dir + "/" + rel)
        try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(repeating: byte, count: n); if let t = tail { d[60_000] = t }
        try! d.write(to: u)
    }
    put("Vidéos/film.mp4", 1); put("a supprimer/film.mp4", 1)
    put("Projet/montage.prproj", 2, 100); put("Projet/rush.mov", 3); put("vrac/rush.mov", 3)
    put("Cartes/DCIM/100NCD80/a.nef", 4); put("Photos/a.nef", 4); put("Fournée 1/b.nef", 5); put("Fournée 2/b.nef", 5)
    put("x/c.bin", 6); put("y/c.bin", 6, tail: 9)          // même taille, un octet différent hors des extraits
    put("Mots de passe.csv", 7, 10); put("_À vérifier/film.mp4", 1); put("petit/1.txt", 8, 10); put("petit2/1.txt", 8, 10)
    func tree() -> [String] { (fm.enumerator(atPath: dir)!.allObjects as! [String]).filter { !$0.hasSuffix(".DS_Store") }.sorted() }
    let before = tree(), s = DiskScan(dir, minSize: 100_000)
    guard let r = s.scan() else { return check(false, "analyse du disque") }
    check(r.files == 14 && r.sensitive.map { ($0 as NSString).lastPathComponent } == ["Mots de passe.csv"], "disque : \(r.files) fichiers, nom sensible repéré, « _À vérifier » ignoré")
    let d = s.duplicates() ?? []
    let got = Set(d.map { String($0.path.dropFirst(dir.count + 1)) })
    check(got == ["a supprimer/film.mp4", "vrac/rush.mov", "Photos/a.nef"], "doublons : \(got.sorted())")
    check(d.first { $0.path.contains("rush") }?.twin.contains("Projet") == true, "l'exemplaire du projet est gardé")
    check(!got.contains { $0.contains("Fournée") || $0.contains("DCIM") }, "cartes photo jamais touchées")
    put("Vidéos/film.mp4", 9)                               // l'exemplaire gardé change après l'analyse
    let (n, e) = s.setAside(d)
    check(n == 2 && e.count == 1 && fm.fileExists(atPath: dir + "/a supprimer/film.mp4"), "jumeau modifié : la copie reste en place")
    check(fm.fileExists(atPath: dir + "/_À vérifier/Doublons/vrac/rush.mov") && DiskScan.canUndo(dir), "doublons mis de côté")
    check(DiskScan.undo(dir).isEmpty && !DiskScan.canUndo(dir), "remise en place")
    check(tree().filter { !$0.hasPrefix("_") } == before.filter { !$0.hasPrefix("_") }, "disque identique après annulation")
    s.progress.pointee.cancel = true
    check(s.scan() != nil, "nouvelle analyse possible après une annulation")
}
