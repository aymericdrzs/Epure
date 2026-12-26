import Foundation

/// Une façon de ranger : une arborescence et la manière de s'en servir.
struct Profile: Codable, Equatable {
    enum Kind: String, Codable {
        case rules        // dossiers par type et mots-clés, « Autres » pour le reste
        case mirror       // copie d'un disque : règle la plus précise d'abord, ce qui n'a pas de place reste où il est
        case calendar     // la date d'abord ; seuls les types listés sont rangés
    }
    var id: String, name: String, kind = Kind.rules, shelves: [Shelf], dates = DateMode.none

    static let office = ["pdf", "doc", "docx", "docm", "dot", "dotx", "pages", "odt", "rtf", "txt", "md", "xls", "xlsx", "xlsm", "xltx", "numbers", "csv", "tsv", "ods",
                         "ppt", "pptx", "pptm", "potx", "key", "odp", "eml", "msg", "ics", "vcf"]

    /// Un disque entier, des études aux loisirs : numéroté pour garder l'ordre partout.
    private static let complete: [Shelf] = [
        Shelf(path: "01 École"),
        Shelf(path: "01 École/Projets", words: ["workshop", "sujet", "rendu", "projet école"]),
        Shelf(path: "01 École/Cours", words: ["cours", "leçon", "td", "tp", "polycopié", "exposé", "dissertation", "devoir", "fiche de révision", "corrigé"]),
        Shelf(path: "01 École/Langues", words: ["anglais", "espagnol", "allemand", "italien", "english", "toeic", "toefl"]),
        Shelf(path: "01 École/Bulletins", words: ["bulletin", "bulletins", "relevé de notes", "semestre", "trimestre"]),
        Shelf(path: "01 École/Portes ouvertes", words: ["jpo", "portes ouvertes"]),
        Shelf(path: "01 École/Années précédentes"),
        Shelf(path: "02 Portfolio", words: ["portfolio", "portofolio", "book"]),
        Shelf(path: "02 Portfolio/Projets"),
        Shelf(path: "02 Portfolio/Scans", exts: Shelf.images + ["pdf"], words: ["scan", "scans", "numérisation", "numérisé"]),
        Shelf(path: "02 Portfolio/Site internet", words: ["site internet", "site web", "website"]),
        Shelf(path: "02 Portfolio/Réseaux sociaux", words: ["instagram", "insta", "linkedin", "behance", "qr code"]),
        Shelf(path: "02 Portfolio/Versions finales", words: ["portfolio final"]),
        Shelf(path: "03 Documents", exts: Shelf.texts),
        Shelf(path: "03 Documents/Achats", words: ["achat", "commande", "reçu", "receipt", "garantie", "bon de livraison"]),
        Shelf(path: "03 Documents/Attestations", words: ["justificatif", "justificatifs", "attestation", "certificat", "récépissé"]),
        Shelf(path: "03 Documents/Billets et spectacles", words: ["ticket", "tickets", "concert", "spectacle", "festival"]),
        Shelf(path: "03 Documents/Factures", words: ["facture", "factures", "invoice", "quittance", "devis"]),
        Shelf(path: "03 Documents/Famille", words: ["livret de famille", "acte de naissance", "famille"]),
        Shelf(path: "03 Documents/Identité", words: ["cni", "passeport", "carte d’identité", "permis"]),
        Shelf(path: "03 Documents/Inscriptions", words: ["inscription", "parcoursup", "candidature école", "dossier d’inscription"]),
        Shelf(path: "03 Documents/Logement", words: ["bail", "loyer", "état des lieux", "edf"]),
        Shelf(path: "03 Documents/Santé et assurance", words: ["ordonnance", "mutuelle", "assurance", "médical", "vaccin"]),
        Shelf(path: "03 Documents/Signatures", words: ["signature", "signatures"]),
        Shelf(path: "03 Documents/Voyages", words: ["billet", "billets", "sncf", "ouigo", "e-ticket", "boarding", "réservation"]),
        Shelf(path: "04 Photos", exts: ["cr2", "cr3", "nef", "arw", "dng", "raf", "orf", "rw2"]),
        Shelf(path: "04 Photos/Cartes mémoire"),
        Shelf(path: "04 Photos/Événements", words: ["mariage", "anniversaire", "soirée", "vacances"]),
        Shelf(path: "04 Photos/Portraits", words: ["portrait", "portraits", "autoportrait", "photo d’identité", "trombinoscope"]),
        Shelf(path: "04 Photos/Retouches", words: ["retouche", "retouches"]),
        Shelf(path: "05 Bibliothèque"),
        Shelf(path: "05 Bibliothèque/Banque d’images", words: ["adobestock", "shutterstock", "freepik", "istockphoto", "pexels"]),
        Shelf(path: "05 Bibliothèque/Films", exts: Shelf.videos),
        Shelf(path: "05 Bibliothèque/Fonds d’écran", exts: Shelf.images, words: ["wallpaper", "wallpapers", "fond d’écran", "wallhaven", "unsplash"], wallpaper: true),
        Shelf(path: "05 Bibliothèque/Images", exts: Shelf.images),
        Shelf(path: "05 Bibliothèque/Livres", exts: ["epub", "mobi", "azw3", "cbz", "cbr"]),
        Shelf(path: "05 Bibliothèque/Logiciels", exts: ["dmg", "pkg", "mpkg", "iso", "exe", "msi", "apk", "xip"]),
        Shelf(path: "05 Bibliothèque/Mockups", words: ["mockup", "mockups", "mock-up", "maquette"]),
        Shelf(path: "05 Bibliothèque/Modules et extensions", words: ["plugin", "plugins", "plug-in", "preset", "presets", "lut", "luts"]),
        Shelf(path: "05 Bibliothèque/Musique", exts: ["mp3", "flac", "m4a", "ogg", "opus", "aac", "wma"]),
        Shelf(path: "05 Bibliothèque/Sons", exts: ["wav", "aif", "aiff", "mid", "midi"], words: []),
        Shelf(path: "05 Bibliothèque/Textures", words: ["texture", "textures", "grunge"]),
        Shelf(path: "05 Bibliothèque/Typographies", exts: Shelf.fonts),
        Shelf(path: "05 Bibliothèque/Typographies/À décompresser", exts: ["zip", "rar", "7z"], words: ["font", "fonts", "police", "polices", "typeface", "typo"]),
        Shelf(path: "06 Culture"),
        Shelf(path: "06 Culture/Expositions", words: ["exposition", "expo", "musée", "vernissage"]),
        Shelf(path: "06 Culture/Histoire de l’art", words: ["histoire de l’art", "art history", "mouvement artistique"]),
        Shelf(path: "06 Culture/Moodboards", words: ["moodboard", "moodboards", "planche de tendance"]),
        Shelf(path: "07 Loisirs"),
        Shelf(path: "07 Loisirs/Sorties", words: ["randonnée", "sortie", "week-end"]),
        Shelf(path: "07 Loisirs/Sport", words: ["sport", "voile", "ski", "football", "marathon", "licence sportive"]),
        Shelf(path: "08 Memes", exts: Shelf.images + Shelf.videos, words: ["meme", "memes", "shitpost", "9gag", "imgflip", "ifunny", "knowyourmeme", "reddit", "redd", "tenor", "giphy"]),
        Shelf(path: "09 Projets personnels", exts: ["psd", "psb", "ai", "eps", "indd", "idml", "aep", "prproj", "afdesign", "afphoto", "afpub", "af", "fig", "sketch", "xd", "toe", "tox", "drp", "sesx", "logicx", "als", "blend"]),
        Shelf(path: "09 Projets personnels/Affiches et flyers", words: ["affiche", "affiches", "flyer", "flyers", "poster"]),
        Shelf(path: "09 Projets personnels/Illustrations", words: ["illustration", "illustrations", "dessin", "tatouage"]),
        Shelf(path: "09 Projets personnels/Logos", words: ["logo", "logos", "logotype"]),
        Shelf(path: "09 Projets personnels/Vidéos", words: ["montage", "rush", "rushs", "motion design"]),
        Shelf(path: "10 CV", words: ["cv", "curriculum", "curriculum vitae"]),
        Shelf(path: "11 Stages et emploi", words: ["stage", "stages", "contrat de travail", "fiche de paie", "bulletin de paie"]),
        Shelf(path: "11 Stages et emploi/Candidatures", words: ["lettre de motivation", "candidature", "entretien"]),
        Shelf(path: "11 Stages et emploi/Conventions et rapports", words: ["convention de stage", "rapport de stage"]),
    ]

    static let builtins: [Profile] = [
        Profile(id: "epure", name: "Épure", shelves: Shelf.defaults),
        Profile(id: "etudes", name: "Études et création", kind: .mirror, shelves: complete),
        Profile(id: "bureau-mois", name: "Bureautique : année, mois", kind: .calendar, shelves: [Shelf(path: "", exts: office)], dates: .month),
        Profile(id: "bureau-semaine", name: "Bureautique : année, mois, semaine", kind: .calendar, shelves: [Shelf(path: "", exts: office)], dates: .week),
    ]
    /// Une phrase pour choisir sans avoir à essayer.
    var about: String {
        switch (id, kind) {
        case ("epure", _): return "Des dossiers par type et par sujet. Le reste va dans « Autres »."
        case ("etudes", _): return "Un disque complet : école, portfolio, papiers, photos, ressources. Ce qui n’a pas sa place ne bouge pas."
        case (_, .calendar): return "Vos documents de bureau, classés par date. Les autres fichiers ne bougent pas."
        case (_, .mirror): return "L’arborescence de votre disque : tri par nom de projet, puis par type."
        default: return "Votre propre façon de ranger."
        }
    }
    var builtin: Profile? { Profile.builtins.first { $0.id == id } }

    // MARK: Copie d'un disque

    /// Créés par des logiciels ou par un export : ce ne sont pas des dossiers d'organisation.
    private static let machine = try! NSRegularExpression(
        pattern: "^adobe .*(previews|auto-save|captured and generated)$|^enregistrement automatique|^(document fonts|links|backup|node_modules|crashbackup)$| masks$|_ame$|^(drive-download|wetransfer)[-_]|^(\\$recycle\\.bin|system volume information|_à vérifier|recovery|lost\\+found)$|\\.(logicx|band|app|bundle|photoslibrary|fcpbundle|library|lrdata|aep|download)$",
        options: .caseInsensitive)

    /// Trop vagues pour servir de mot-clé.
    private static let vague: Set<String> = ["projet", "projets", "project", "projects", "document", "documents", "image", "images", "photo", "photos", "video", "videos", "son", "sons",
        "musique", "film", "films", "livre", "livres", "bibliotheque", "bibliotheques", "archive", "archives", "divers", "autre", "autres", "vrac", "backups", "sauvegardes", "test", "tests",
        "essai", "essais", "ref", "refs", "reference", "references", "source", "sources", "rush", "rushs", "export", "exports", "rendu", "rendus", "final", "logo", "logos", "scan", "scans",
        "pdf", "png", "jpg", "psd", "typo", "typos", "retouches", "originales", "script", "network", "stock", "album", "perso", "ecole", "travail", "fournee", "fournees",
        "dossier sans titre", "untitled folder", "nouveau dossier", "animation", "images sources", "psd png", "archive photos"]

    /// Noms de dossiers courants et ce qu'on y range. `kind` : une règle par type de fichier, donnée au dossier le moins profond.
    private struct Known { let names: Set<String>, exts: [String], words: [String], type: Bool, wallpaper: Bool
        init(_ n: Set<String>, _ e: [String] = [], _ w: [String] = [], type: Bool = false, wallpaper: Bool = false) { names = n; exts = e; words = w; self.type = type; self.wallpaper = wallpaper } }
    private static let known: [Known] = [
        Known(["typotheque", "typographie", "typographies", "polices", "fonts", "typos"], Shelf.fonts, type: true),
        Known(["films", "film", "videos", "films et videos", "movies"], Shelf.videos, type: true),
        Known(["musique", "musiques", "music"], ["mp3", "flac", "m4a", "ogg", "opus", "aac", "wma"], type: true),
        Known(["sons", "son", "sounds", "samples", "sound design"], ["wav", "aif", "aiff", "mid", "midi"], type: true),
        Known(["livres", "books", "ebooks", "lectures"], ["epub", "mobi", "azw3", "cbz", "cbr"], type: true),
        Known(["documents", "document", "papiers", "administratif", "docs"], Shelf.texts, type: true),
        Known(["projets", "projects", "creations"], ["psd", "psb", "ai", "eps", "indd", "idml", "aep", "prproj", "afdesign", "afphoto", "afpub", "af", "fig", "sketch", "xd", "toe", "tox", "drp", "sesx", "logicx", "als"], type: true),
        Known(["images", "photos", "pictures"], Shelf.images, type: true),
        Known(["pc setup", "logiciels", "installateurs", "software", "applications"], ["dmg", "pkg", "mpkg", "iso", "exe", "msi", "apk", "xip"], type: true),
        Known(["jeux", "roms", "jeux et rom", "games"], ["nds", "gba", "gb", "gbc", "3ds", "cia", "nsp", "xci", "sfc", "smc", "n64", "z64", "wbfs", "rvz"], type: true),
        Known(["modeles 3d", "3d"], ["stl", "obj", "fbx", "3mf", "step", "stp", "blend", "glb", "gltf", "usdz", "fcstd"], type: true),
        Known(["wallpaper", "wallpapers", "fond d ecran", "fonds d ecran"], Shelf.images, ["wallpaper", "wallpapers", "fond d’écran", "wallhaven", "unsplash"], wallpaper: true),
        Known(["meme", "memes"], Shelf.images + Shelf.videos, ["meme", "memes", "shitpost", "9gag", "imgflip", "ifunny", "knowyourmeme", "reddit", "redd", "tenor", "giphy"]),
        Known(["mockup", "mockups", "maquettes"], [], ["mockup", "mockups", "mock-up", "maquette"]),
        Known(["texture", "textures"], [], ["texture", "textures", "grunge"]),
        Known(["plugin", "plugins"], [], ["plugin", "plugins", "plug-in"]),
        Known(["stock"], [], ["adobestock", "shutterstock", "freepik", "istockphoto"]),
        Known(["cv"], [], ["cv", "curriculum"]),
        Known(["stage", "stages"], [], ["stage", "stages", "convention de stage", "lettre de motivation"]),
        Known(["facture", "factures"], [], ["facture", "factures", "invoice", "quittance"]),
        Known(["achat", "achats", "commandes"], [], ["achat", "commande", "reçu", "receipt", "garantie"]),
        Known(["billets", "billet", "billets train", "billets de train", "voyages"], [], ["billet", "billets", "sncf", "ouigo", "e-ticket", "boarding"]),
        Known(["ticket", "tickets"], [], ["ticket", "tickets"]),
        Known(["justificatif", "justificatifs"], [], ["justificatif", "justificatifs", "attestation", "certificat"]),
        Known(["bulletin", "bulletins"], [], ["bulletin", "bulletins", "relevé de notes"]),
        Known(["signature", "signatures"], [], ["signature", "signatures"]),
        Known(["codes backup", "codes de secours", "codes"], [], ["codes de secours", "codes de récupération", "backup codes", "recovery codes", "mots de passe"]),
        Known(["contrat", "contrats"], [], ["contrat", "contrats"]),
        Known(["impots", "impot"], [], ["impôts", "avis d’imposition"]),
        Known(["sante", "medical"], [], ["ordonnance", "médical"]),
        Known(["captures", "captures d ecran", "screenshots"], [], ["capture d’écran", "screenshot", "screen shot"]),
    ]
    private static let raw: Set<String> = ["cr2", "cr3", "nef", "arw", "dng", "raf", "orf", "rw2"]

    /// Nom lisible partout : les disques exFAT notent « / » et l'espace final avec des caractères invisibles.
    static func readable(_ s: String) -> String {
        var out = ""
        for u in s.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch u.value {
            case 0xF028, 0xF029: continue
            case 0xF000...0xF0FF: out += "-"
            default: if !CharacterSet.controlCharacters.contains(u) { out.unicodeScalars.append(u) }
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// « 05_FOND D'ÉCRAN 2026 » → « fond d ecran » : sans numéro, accents, ponctuation ni année.
    /// `loose` retire aussi un numéro suivi d'une espace : « 10 Projets » est un rang, mais « 23 Rue Haute » est un nom.
    private static func key(_ name: String, loose: Bool = true, year: Bool = false) -> String {
        var t = Sorter.spaced(name).split(separator: " ").map(String.init)
        let ranked = loose || name.range(of: "^([0-9]{1,2}[_.-]|0[0-9] )", options: .regularExpression) != nil
        if ranked, t.count > 1, name.first?.isNumber == true, let f = t.first, f.count <= 2, f.allSatisfy({ $0.isNumber }) { t.removeFirst() }
        if !year, t.count > 1, let l = t.last, l.count == 4, l.hasPrefix("20") || l.hasPrefix("19"), Int(l) != nil { t.removeLast() }
        return t.joined(separator: " ")
    }

    /// Même arborescence que celle des disques donnés, réunis en un seul profil. Lecture seule ; aucun nom de fichier n'est retenu.
    static func copy(of roots: [URL], name: String, depth: Int = 3) -> Profile {
        var paths: [String] = [], seen: [String: String] = [:], rawBytes: [String: [String: Int]] = [:], total: [String: Int] = [:]
        let fm = FileManager.default
        func dirs(_ d: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: d)) ?? []).filter { n in
                var st = stat()
                return !n.hasPrefix(".") && !DiskScan.matches(machine, n) && lstat(d + "/" + n, &st) == 0 && st.st_mode & S_IFMT == S_IFDIR
            }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        func visit(_ dir: String, _ rel: String, _ level: Int) {
            for n in dirs(dir) {
                let clean = readable(n)
                guard let c = Shelf.clean(clean), !c.contains("/") else { continue }
                // Un dossier InDesign assemblé est un document, pas un rangement.
                if fm.fileExists(atPath: "\(dir)/\(n)/Document fonts") && fm.fileExists(atPath: "\(dir)/\(n)/Links") && level == 1 { continue }
                var p = rel.isEmpty ? c : rel + "/" + c
                if let same = seen[p.lowercased()] { p = same } else { seen[p.lowercased()] = p; paths.append(p) }
                if level < depth { visit(dir + "/" + n, p, level + 1) }
                if level <= 2 {
                    for f in (try? fm.contentsOfDirectory(atPath: dir + "/" + n)) ?? [] { count(f, p) }
                    if level == 2 { for s in dirs(dir + "/" + n) { for f in (try? fm.contentsOfDirectory(atPath: "\(dir)/\(n)/\(s)")) ?? [] { count(f, p) } } }
                }
            }
        }
        func count(_ file: String, _ p: String) {
            let e = (file as NSString).pathExtension.lowercased()
            if file.hasPrefix(".") || e.isEmpty { return }
            let top = String(p.split(separator: "/")[0])
            total[top, default: 0] += 1
            if raw.contains(e) { rawBytes[e, default: [:]][top, default: 0] += 1 }
        }
        roots.forEach { visit($0.path, "", 1) }

        // Ordre du Finder, chaque dossier suivi de ses sous-dossiers
        paths.sort { a, b in
            let x = a.split(separator: "/"), y = b.split(separator: "/")
            for (i, j) in zip(x, y) where i != j { return i.localizedStandardCompare(j) == .orderedAscending }
            return x.count < y.count
        }
        var shelves = paths.map { Shelf(path: $0) }
        // Le dossier le moins profond l'emporte, puis le premier de la liste.
        let order = shelves.indices.sorted { (paths[$0].filter { $0 == "/" }.count, $0) < (paths[$1].filter { $0 == "/" }.count, $1) }
        var given: Set<Int> = [], words: Set<String> = []
        for i in order {
            let last = String(paths[i].split(separator: "/").last!), level = paths[i].filter { $0 == "/" }.count + 1, full = key(last, loose: false, year: true)
            var k = key(last, loose: false)
            if let r = known.firstIndex(where: { $0.names.contains(key(last)) }) {
                if (level <= 2 || !known[r].type), given.insert(r).inserted {
                    shelves[i].exts = known[r].exts; shelves[i].words = known[r].words; shelves[i].wallpaper = known[r].wallpaper
                    words.formUnion(known[r].words.map { Sorter.spaced($0) })
                    continue
                }
                k = full        // « CV 2026 » dans « CV » : l'année fait la différence
                if k == key(last) { continue }
            }
            if words.contains(k) { k = full }
            // Au troisième niveau, seuls les noms numérotés ou composés sont assez parlants.
            let phrase = k.contains(" ") || last.first?.isNumber == true
            guard k.count >= 3, k.contains(where: { $0.isLetter }), !vague.contains(k), level < 3 || phrase, words.insert(k).inserted else { continue }
            shelves[i].words = [k]
        }
        // Les photos RAW vont dans le dossier d'appareil photo, celui qui en contient le plus.
        for (e, by) in rawBytes {
            if let (top, n) = by.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), n * 3 >= total[top] ?? 0, let i = shelves.firstIndex(where: { $0.path == top }) { shelves[i].exts.append(e) }
        }
        return Profile(id: UUID().uuidString, name: name, kind: .mirror, shelves: shelves)
    }
}

/// Profils enregistrés sur ce Mac, jamais envoyés ailleurs.
final class ProfileStore {
    private struct File: Codable { var downloads = "epure", others = "epure", saved: [Profile] = [] }
    private let url: URL
    private var file: File

    static let shared = ProfileStore(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Épure/profils.json"))

    init(_ u: URL) {
        url = u
        if let d = try? Data(contentsOf: u) {
            if let f = try? JSONDecoder().decode(File.self, from: d) { file = f; return }
            try? FileManager.default.moveItem(at: u, to: u.deletingPathExtension().appendingPathExtension("illisible.json"))   // ne jamais écraser
        }
        file = File()
        // Reprise des réglages d'avant les profils
        if let d = UserDefaults.standard.data(forKey: "arborescence"), let s = try? JSONDecoder().decode([Shelf].self, from: d) {
            var p = Profile.builtins[0]; p.shelves = s; p.dates = DateMode(rawValue: UserDefaults.standard.integer(forKey: "dates")) ?? .none
            file.saved = [p]
        }
    }

    var all: [Profile] {
        Profile.builtins.map { b in file.saved.first { $0.id == b.id } ?? b } + file.saved.filter { $0.builtin == nil }
    }
    func current(downloads: Bool) -> Profile {
        let id = downloads ? file.downloads : file.others
        return all.first { $0.id == id } ?? all[0]
    }
    func select(_ id: String, downloads: Bool) { if downloads { file.downloads = id } else { file.others = id }; write() }
    func save(_ p: Profile) {
        file.saved.removeAll { $0.id == p.id }
        if p != p.builtin { file.saved.append(p) }
        file.saved.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        write()
    }
    func delete(_ id: String) {
        file.saved.removeAll { $0.id == id }
        if file.downloads == id { file.downloads = "epure" }
        if file.others == id { file.others = "epure" }
        write()
    }
    private func write() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(file).write(to: url, options: .atomic)
    }
}
