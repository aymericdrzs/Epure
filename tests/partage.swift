import Foundation

/// Règles et exemples communs aux versions Mac et Windows, dans `partage/`.
/// Ce test échoue si le Mac s'en écarte ; `EPURE_PARTAGE=1 ./build.sh test` les met à jour.
private struct SharedRules: Encodable {
    struct Kind: Encodable { let name: String, exts: [String] }
    struct Known: Encodable { let names: [String], exts: [String], words: [String], type: Bool, wallpaper: Bool }
    let images = Shelf.images, videos = Shelf.videos, fonts = Shelf.fonts, raw = Profile.raw.sorted()
    let projects = Sorter.projects.sorted(), partial = Sorter.partial.sorted(), leave = Sorter.leave.sorted()
    let kinds = DiskScan.kinds.map { Kind(name: $0.0, exts: $0.1.sorted()) }
    let projectExts = DiskScan.projectExts.sorted(), packageExts = DiskScan.packageExts.sorted(), drafts = DiskScan.drafts
    let machine = Profile.machine.pattern, sensitive = DiskScan.sensitiveNames.pattern, card = DiskScan.card.pattern
    let vague = Profile.vague.sorted(), known = Profile.known.map { Known(names: $0.names.sorted(), exts: $0.exts, words: $0.words, type: $0.type, wallpaper: $0.wallpaper) }
    let builtins = Profile.builtins
}
private struct Example: Encodable { let name: String, folder: Bool, hosts: [String], wallpaper: Bool, date: String, written: String, to: [String: String] }

func testShared() {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("partage")
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
    func day(_ s: String) -> Date { f.date(from: s + " 12:00")! }
    func text(_ d: Date) -> String { String(f.string(from: d).prefix(10)) }

    // nom, dossier ?, type du dossier, sites d'origine, fond d'écran ?, date
    var list: [(String, Bool, String, [String], Bool, String)] = []
    func add(_ names: [String], _ date: String = "2026-10-14") { names.forEach { list.append(($0, false, "", [], false, date)) } }
    add(["film.MKV", "Facture EDF.pdf", "cours.pdf", "funny meme.jpg", "moi-même.jpg", "Capture d’écran 2026-01-02 à 10.png", "Capture d'ecran.png", "cool wallpaper.png", "a.otf", "x.zip", "inconnu.zzz", "sans extension", "cvs.txt", "photo.jpg",
         "Super Font.zip", "logo.icns", "RELEVÉ de compte.PDF", "relevé_de_notes_S1.pdf", "Attestation_de_domicile.pdf", "impots 2025.pdf", "impôts.pdf", "avis d'imposition.pdf", "CV-Camille.docx", "cv.zip", "lettre-de-motivation.odt",
         "livre.epub", "budget.xlsx", "soutenance.pptx", "maquette.psd", "affiche expo.ai", "book.indd", "piece.stl", "jeu.nds", "Setup.EXE", "installeur.msi", "archive.tar.gz", "script.py", "page.html", "son.wav", "musique.mp3", "chanson.flac"])
    add(["Rapport de stage final.pdf", "Convention de stage signée.pdf", "Bulletin semestre 2.pdf", "bulletin de paie juin.pdf", "TD3 maths.pdf", "exposé anglais.pptx", "JPO affiche.png", "Portfolio 2026.pdf", "scan carnet.jpg", "Numérisation 12.pdf", "qr code site.png",
         "commande 4481.pdf", "Reçu taxi.jpg", "certificat médical.pdf", "Ticket concert.pdf", "livret de famille.pdf", "passeport.jpg", "Carte d'identité recto.png", "inscription fac.pdf", "bail studio.pdf", "état des lieux.pdf", "mutuelle.pdf", "signature.png",
         "billet SNCF.pdf", "e-ticket.pdf", "DSC_0042.NEF", "IMG_1.CR3", "mariage Léa.jpg", "portrait noir et blanc.tif", "retouche ciel.psd", "istockphoto-12.jpg", "poster mockup.psd", "grunge texture.png", "plug-in flou.zip", "LUT cinéma.cube",
         "exposition Monet.pdf", "histoire de l'art chap 2.pdf", "moodboard été.pdf", "sortie voile.jpg", "ski 2025.mp4", "logo club.svg", "montage v3.prproj", "fiche de paie.pdf", "dessin.af", "scène.blend", "polices.rar", "wallhaven-abc.jpg", "Fond_d’écran.webp"])
    add(["Rapport 2025-02-03.docx", "2024.12.31 inventaire.xlsx", "scan_20260301_1012.pdf", "scan_20260301101259.pdf", "Bail 14.03.2023.pdf", "15-08-2024 note.md", "ref 20991231.xlsx", "ref 1234567890.pdf", "31-02-2024.pdf", "20240229.txt", "20230229.txt", "v1.2.3.pptx", "mail.eml", "agenda.ics", "données.csv", "1989-05-01.pdf"], "2026-10-31")
    add(["janvier.pdf"], "2027-01-01"); add(["dimanche.pdf"], "2026-03-01"); add(["fevrier.pdf"], "2024-02-29"); add(["saint-sylvestre.pdf"], "2024-12-31"); add(["lundi.pdf"], "2026-06-01")
    for (n, x) in [("Typo Libre", "otf"), ("Série", "mkv"), ("Mélange", ""), ("Projet", "indd"), ("Dossier client", "pdf"), ("Facture 2025", "pdf"), ("Vacances 2024", "jpg"), ("Portfolio", "psd")] { list.append((n, true, x, [], false, "2025-07-01")) }
    list.append(("source.jpg", false, "", ["i", "redd", "it"], false, "2026-10-14")); list.append(("abc.png", false, "", ["images", "unsplash", "com"], false, "2026-10-14"))
    list.append(("grand.jpg", false, "", [], true, "2026-10-14")); list.append(("grand meme.png", false, "", [], true, "2026-10-14")); list.append(("e\u{301}tude.pdf", false, "", [], false, "2026-10-14"))

    let examples = list.map { n, isFolder, type, hosts, wall, date -> Example in
        let name = n.precomposedStringWithCanonicalMapping, d = day(date), w = Sorter.dateInName(name) ?? d
        let x = Entry(url: URL(fileURLWithPath: "/x"), name: name, ext: isFolder ? type : (name as NSString).pathExtension.lowercased(), isFolder: isFolder, size: 1, date: d, hosts: hosts, wallpaper: wall, written: w)
        var to: [String: String] = isFolder ? ["type": type] : [:]
        for p in Profile.builtins { if let m = Sorter.plan([x], p).first { to[p.id] = m.folder } }
        return Example(name: n, folder: isFolder, hosts: hosts, wallpaper: wall, date: date, written: text(w), to: to)
    }
    for (file, data) in [("regles.json", try! e.encode(SharedRules())), ("exemples.json", try! e.encode(examples))] {
        let u = dir.appendingPathComponent(file)
        if ProcessInfo.processInfo.environment["EPURE_PARTAGE"] == "1" {
            try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try! data.write(to: u)
        }
        check((try? Data(contentsOf: u)) == data, "partage/\(file) est à jour (\(examples.count) exemples)")
    }
}
