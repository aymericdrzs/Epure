import Foundation

func testSorter(_ dir: String) {
    let fm = FileManager.default, root = URL(fileURLWithPath: dir)
    func put(_ rel: String, _ n: Int = 100) {
        let u = root.appendingPathComponent(rel)
        try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(repeating: 7, count: n).write(to: u)
    }
    func tree() -> [String] { (fm.enumerator(atPath: dir)!.allObjects as! [String]).filter { !$0.hasSuffix(".DS_Store") }.sorted() }
    for f in ["film.MKV", "Facture EDF.pdf", "cours.pdf", "funny meme.jpg", "moi-même.jpg", "Capture d’écran 2026.png", "cool wallpaper.png",
              "a.otf", "x.zip", "inconnu.zzz", "sans extension", "encours.crdownload", ".cache", "cvs.txt", "photo.jpg", "source.jpg"] { put(f) }
    put("Typo Libre/a.otf"); put("Typo Libre/exemple.jpg", 9000); put("Série/e1.mkv", 9000); put("Série/lisez.txt")
    put("Projet/Fonts/a.otf"); put("Projet/x.indd"); put("Super Font.zip"); put("logo.icns")
    put("Mélange/a.jpg"); put("Mélange/b.pdf"); put("Typographies/ancienne.otf"); put("Typographies/a.otf", 5)
    try! fm.createSymbolicLink(atPath: dir + "/lien", withDestinationPath: dir + "/film.MKV")
    let from = try! PropertyListSerialization.data(fromPropertyList: ["https://i.redd.it/x.jpg"], format: .binary, options: 0)
    _ = from.withUnsafeBytes { setxattr(dir + "/source.jpg", "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, from.count, 0, 0) }

    let mine = Profile.builtins[0]
    var monthly = mine; monthly.dates = .month
    let entries = try! Sorter.read(root, mine)
    let moves = Sorter.plan(entries, mine)
    let to = Dictionary(uniqueKeysWithValues: moves.map { ($0.entry.name, $0.folder) })
    for (n, f) in ["film.MKV": "Films et vidéos", "Facture EDF.pdf": "Important", "cours.pdf": "Documents/PDF", "funny meme.jpg": "Memes",
                   "moi-même.jpg": "Images", "Capture d’écran 2026.png": "Images/Captures d’écran", "cool wallpaper.png": "Fonds d’écran",
                   "a.otf": "Typographies", "x.zip": "Archives", "inconnu.zzz": "Autres", "sans extension": "Autres", "cvs.txt": "Documents",
                   "photo.jpg": "Images", "source.jpg": "Memes", "Typo Libre": "Typographies", "Série": "Films et vidéos", "Mélange": "Dossiers",
                   "Projet": "Créations", "Super Font.zip": "Typographies/À décompresser", "logo.icns": "Images/Icônes"] {
        check(to[n] == f, "\(n) → \(to[n] ?? "rien")")
    }
    check(["encours.crdownload", ".cache", "lien", "Typographies"].allSatisfy { to[$0] == nil }, "téléchargement en cours, caché, lien et dossier déjà rangé ignorés")
    let y = Calendar.current.component(.year, from: Date()), mo = Calendar.current.component(.month, from: Date())
    check(Sorter.plan(entries, monthly).first { $0.entry.name == "x.zip" }?.folder == String(format: "Archives/%04d/%04d-%02d", y, y, mo), "sous-dossiers par mois")

    let before = tree()
    let (j, errors) = Sorter.run(moves, to: root) { _ in }
    check(errors.isEmpty && fm.fileExists(atPath: dir + "/Typographies/a 2.otf") && (try! Data(contentsOf: root.appendingPathComponent("Typographies/a.otf"))).count == 5, "homonyme numéroté, jamais remplacé")
    check(fm.fileExists(atPath: dir + "/Films et vidéos/Série/e1.mkv"), "dossier déplacé entier")
    check((try! Sorter.read(root, mine)).isEmpty, "un second rangement ne trouve plus rien")
    check(Sorter.undo(j).isEmpty && tree() == before, "annulation : tout revient à l'identique")
    check(Shelf.clean("../x") == nil && Shelf.clean("/a/b") == "a/b" && Shelf.clean(" ") == nil && Shelf.clean(".x") == nil, "noms de dossiers sûrs")
    for p in ["/", NSHomeDirectory(), NSHomeDirectory() + "/Library/Caches", "/Applications", "/System/Library", dir + "/X.photoslibrary/a"] {
        check(!Sorter.canSort(URL(fileURLWithPath: p)), "rangement refusé : " + p.replacingOccurrences(of: NSHomeDirectory(), with: "~").replacingOccurrences(of: dir, with: ""))
    }
    check(Sorter.canSort(URL(fileURLWithPath: "/Volumes/Disque")), "disque externe accepté")
}
