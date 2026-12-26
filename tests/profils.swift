import Foundation

func testProfiles(_ dir: String) {
    let fm = FileManager.default
    func put(_ rel: String, _ n: Int = 100, date: String? = nil) {
        let p = dir + "/" + rel
        try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(repeating: 7, count: n).write(to: URL(fileURLWithPath: p))
        if let d = date { try! fm.setAttributes([.modificationDate: day(d)], ofItemAtPath: p) }
    }
    func day(_ s: String) -> Date { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; f.locale = Locale(identifier: "en_US_POSIX"); return f.date(from: s + " 12:00")! }

    // Copie de l'arborescence de deux disques
    for f in ["01_ECOLE/01_PROJETS/01_AFFICHE THEATRE/x.psd", "02_PORTFOLIO/GRAND VOYAGE/Adobe Premiere Pro Auto-Save/a.prproj", "02_PORTFOLIO/GRAND VOYAGE/SON DESIGN.logicx/a", "03_DOCUMENTS/FACTURES/a.pdf",
              "04_BOITIER/FOURNEE/100ABCDE/1.arw", "04_BOITIER/FOURNEE/2.arw", "05_BIBLIO/TYPOTHÈQUE/a.otf", "05_BIBLIO/FILMS/a.mkv", "05_BIBLIO/FOND D'ÉCRAN/a.jpg", "09_MEME/a.jpg", "10_PROJETS/VOILE/a.ai",
              "12_STAGES 2027/STUDIO BLEU/a.pdf", "Livret/Document fonts/a.otf", "Livret/Links/a.jpg", "SORTIE 26\u{F02B}10/a.jpg", ".cache/x", "$RECYCLE.BIN/x"] { put("A/" + f) }
    for f in ["03_DOCUMENTS/TICKETS/a.pdf", "11_CV/a.pdf", "11_CV/CV 2026/a.pdf", "13_STUDIOS/23 RUE HAUTE/a.pdf", "02_PORTFOLIO/GRAND VOYAGE/PHOTOS/a.jpg", "02_PORTFOLIO/GRAND VOYAGE/z.nef", "02_PORTFOLIO/GRAND VOYAGE/1.png", "02_PORTFOLIO/GRAND VOYAGE/2.png", "02_PORTFOLIO/GRAND VOYAGE/3.png", "03_documents/x/a.pdf"] { put("B/" + f) }
    let p = Profile.copy(of: ["A", "B"].map { URL(fileURLWithPath: dir + "/" + $0) }, name: "Disques")
    let paths = p.shelves.map { $0.path }
    check(paths == ["01_ECOLE", "01_ECOLE/01_PROJETS", "01_ECOLE/01_PROJETS/01_AFFICHE THEATRE", "02_PORTFOLIO", "02_PORTFOLIO/GRAND VOYAGE", "02_PORTFOLIO/GRAND VOYAGE/PHOTOS", "03_DOCUMENTS", "03_DOCUMENTS/FACTURES", "03_DOCUMENTS/TICKETS",
                    "03_DOCUMENTS/x", "04_BOITIER", "04_BOITIER/FOURNEE", "04_BOITIER/FOURNEE/100ABCDE", "05_BIBLIO", "05_BIBLIO/FILMS", "05_BIBLIO/FOND D'ÉCRAN", "05_BIBLIO/TYPOTHÈQUE", "09_MEME", "10_PROJETS",
                    "10_PROJETS/VOILE", "11_CV", "11_CV/CV 2026", "12_STAGES 2027", "12_STAGES 2027/STUDIO BLEU", "13_STUDIOS", "13_STUDIOS/23 RUE HAUTE", "SORTIE 26-10"], "arborescence copiée, deux disques réunis : \(paths.count) dossiers")
    check(!paths.contains { $0.contains("Livret") || $0.contains("Auto-Save") || $0.contains("logicx") || $0.contains("RECYCLE") || $0.hasPrefix(".") }, "dossiers de logiciels et InDesign assemblés écartés")

    for f in ["police.otf", "cool wallpaper.png", "funny meme.jpg", "Facture_EDF.pdf", "cours.pdf", "clip.mp4", "affiche_theatre_v2.psd", "grand voyage affiche.png", "logo.ai", "DSC1.arw", "x.nef",
              "CV Camille.pdf", "cv 2026 camille.pdf", "23 rue haute.pdf", "Studio Bleu - lettre de motivation.pdf", "vacances.jpg", "Fournée 3/1.nef", "Voile/plan.psd", "02_PORTFOLIO/ancien.png"] { put("Vrac/" + f) }
    let vrac = URL(fileURLWithPath: dir + "/Vrac")
    let to = Dictionary(uniqueKeysWithValues: Sorter.plan(try! Sorter.read(vrac, p), p).map { ($0.entry.name, $0.folder) })
    for (n, f) in ["police.otf": "05_BIBLIO/TYPOTHÈQUE", "cool wallpaper.png": "05_BIBLIO/FOND D'ÉCRAN", "funny meme.jpg": "09_MEME", "Facture_EDF.pdf": "03_DOCUMENTS/FACTURES", "cours.pdf": "03_DOCUMENTS",
                   "clip.mp4": "05_BIBLIO/FILMS", "affiche_theatre_v2.psd": "01_ECOLE/01_PROJETS/01_AFFICHE THEATRE", "grand voyage affiche.png": "02_PORTFOLIO/GRAND VOYAGE", "logo.ai": "10_PROJETS",
                   "DSC1.arw": "04_BOITIER", "CV Camille.pdf": "11_CV", "cv 2026 camille.pdf": "11_CV/CV 2026", "23 rue haute.pdf": "13_STUDIOS/23 RUE HAUTE", "Studio Bleu - lettre de motivation.pdf": "12_STAGES 2027", "Voile": "10_PROJETS/VOILE"] {
        check(to[n]?.precomposedStringWithCanonicalMapping == f, "copie de disque : \(n) → \(to[n] ?? "reste en place")")
    }
    check(["x.nef", "vacances.jpg", "Fournée 3", "02_PORTFOLIO"].allSatisfy { to[$0] == nil }, "sans place dans le profil, ou lot de carte photo : reste où il est")
    try! fm.createDirectory(atPath: dir + "/Neuf", withIntermediateDirectories: true)
    let made = Sorter.createTree(p, in: URL(fileURLWithPath: dir + "/Neuf"))
    check(made.1.isEmpty && fm.fileExists(atPath: dir + "/Neuf/01_ECOLE/01_PROJETS/01_AFFICHE THEATRE") && Sorter.createTree(p, in: URL(fileURLWithPath: dir + "/Neuf")).0 == 0, "dossiers vides créés (\(made.0)), une seule fois")

    // Profil commun
    let all = Profile.builtins.first { $0.id == "etudes" }!, names = all.shelves.map { $0.path }
    check(Set(names.map { $0.lowercased() }).count == names.count && names.allSatisfy { Shelf.clean($0) == $0 } && names.allSatisfy { n in !n.contains("/") || names.contains((n as NSString).deletingLastPathComponent) }, "profil commun : \(names.count) dossiers, noms sûrs, chaque sous-dossier suit son parent")
    let sample = ["Rapport de stage.pdf": "11 Stages et emploi/Conventions et rapports", "lettre de motivation.docx": "11 Stages et emploi/Candidatures", "cv_2026.pdf": "10 CV", "Bulletin semestre 1.pdf": "01 École/Bulletins", "bulletin de paie mars.pdf": "11 Stages et emploi",
                  "Facture internet.pdf": "03 Documents/Factures", "e-ticket Lyon.pdf": "03 Documents/Voyages", "notes.txt": "03 Documents", "DSC1.nef": "04 Photos", "film.mkv": "05 Bibliothèque/Films", "a.otf": "05 Bibliothèque/Typographies",
                  "super font.zip": "05 Bibliothèque/Typographies/À décompresser", "drole meme.jpg": "08 Memes", "chat.jpg": "05 Bibliothèque/Images", "logo asso.ai": "09 Projets personnels/Logos", "x.psd": "09 Projets personnels", "affiche tote bag mockup.psd": "09 Projets personnels/Affiches et flyers",
                  "Affiche histoire de l'art.pdf": "06 Culture/Histoire de l’art", "données.zip": "reste"]
    for f in sample.keys { put("Commun/" + f) }
    let com = URL(fileURLWithPath: dir + "/Commun"), dest = Dictionary(uniqueKeysWithValues: Sorter.plan(try! Sorter.read(com, all), all).map { ($0.entry.name, $0.folder) })
    for (n, f) in sample.sorted(by: { $0.key < $1.key }) { check((dest[n.precomposedStringWithCanonicalMapping] ?? "reste") == f, "profil commun : \(n) → \(dest[n.precomposedStringWithCanonicalMapping] ?? "reste")") }

    // Archives de bureau par date
    let week = Profile.builtins.first { $0.id == "bureau-semaine" }!
    put("Bureau/Rapport.docx", date: "2025-02-03"); put("Bureau/Facture 2024-12-31.pdf", date: "2026-01-05"); put("Bureau/scan_20260301_1012.pdf", date: "2026-05-05"); put("Bureau/Bail 14.03.2023.pdf", date: "2026-05-05")
    put("Bureau/ref 20991231.xlsx", date: "2026-10-31"); put("Bureau/photo.jpg"); put("Bureau/2024/01 Janvier/a.pdf"); put("Bureau/Dossier client/a.pdf", date: "2025-06-10"); put("Bureau/Dossier client/b.docx", date: "2025-07-01")
    let desk = URL(fileURLWithPath: dir + "/Bureau"), before = (fm.enumerator(atPath: desk.path)!.allObjects as! [String]).sorted()
    func dated(_ id: String) -> [String: String] {
        let q = Profile.builtins.first { $0.id == id }!
        return Dictionary(uniqueKeysWithValues: Sorter.plan(try! Sorter.read(desk, q), q).map { ($0.entry.name, $0.folder.precomposedStringWithCanonicalMapping) })
    }
    check(dated("bureau-mois") == ["Rapport.docx": "2025/02 Février", "Facture 2024-12-31.pdf": "2024/12 Décembre", "scan_20260301_1012.pdf": "2026/03 Mars", "Bail 14.03.2023.pdf": "2023/03 Mars",
                                   "ref 20991231.xlsx": "2026/10 Octobre", "Dossier client": "2025/07 Juillet"], "bureautique, année et mois : \(dated("bureau-mois"))")
    check(dated("bureau-semaine")["Rapport.docx"] == "2025/02 Février/Du 03 au 09 (semaine 6)" && dated("bureau-semaine")["scan_20260301_1012.pdf"] == "2026/03 Mars/Le 01 (semaine 9)"
          && dated("bureau-semaine")["Facture 2024-12-31.pdf"] == "2024/12 Décembre/Du 30 au 31 (semaine 1)", "bureautique, semaines : \(dated("bureau-semaine"))")
    var sub = Profile.builtins.first { $0.id == "bureau-mois" }!; sub.shelves.append(Shelf(path: "Factures", words: ["facture"]))
    check(Sorter.plan(try! Sorter.read(desk, sub), sub).first { $0.entry.name.hasPrefix("Facture") }?.folder.precomposedStringWithCanonicalMapping == "2024/12 Décembre/Factures", "sous-dossier dans la période")
    let (j, e) = Sorter.run(Sorter.plan(try! Sorter.read(desk, week), week), to: desk) { _ in }
    check(e.isEmpty && Sorter.plan(try! Sorter.read(desk, week), week).isEmpty, "un second rangement ne trouve plus rien")
    check(Sorter.undo(j).isEmpty && (fm.enumerator(atPath: desk.path)!.allObjects as! [String]).filter { !$0.hasSuffix(".DS_Store") }.sorted() == before, "annulation à l'identique")

    // Enregistrement
    let u = URL(fileURLWithPath: dir + "/r/profils.json"), s = ProfileStore(u)
    s.save(p); s.select(p.id, downloads: false); var mine = Profile.builtins[0]; mine.shelves.removeLast(); s.save(mine)
    let t = ProfileStore(u)
    check(t.all.count == Profile.builtins.count + 1 && t.current(downloads: false) == p && t.current(downloads: true) == mine, "profils relus, un choix pour Téléchargements et un pour les disques")
    t.save(Profile.builtins[0]); t.delete(p.id)
    check(t.all == Profile.builtins && t.current(downloads: false).id == "epure", "profil supprimé, profil d'origine rétabli")
    try! Data("abîmé".utf8).write(to: u); _ = ProfileStore(u)
    check(fm.fileExists(atPath: dir + "/r/profils.illisible.json"), "fichier de profils abîmé mis de côté, jamais écrasé")
}
