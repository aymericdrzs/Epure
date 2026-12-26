import AppKit

// `--scan` : même analyse en mode texte, sans fenêtre et sans rien supprimer.
if CommandLine.arguments.contains("--scan") {
    let e = Engine(), t = Date()
    let r = e.scan(installed: installedApps())
    let f = ByteCountFormatter()
    for c in Category.allCases {
        let items = r.items.filter { $0.category == c }
        if items.isEmpty { continue }
        print("\n\(c.title)  \(f.string(fromByteCount: Int64(items.reduce(0) { $0 + $1.size })))")
        for i in items { print("  \(f.string(fromByteCount: Int64(i.size)))\t[\(i.safety)] \(i.name) — \(i.detail)") }
    }
    print("\nUtilisé \(f.string(fromByteCount: Int64(r.used))), mesuré \(f.string(fromByteCount: Int64(r.scanned))), \(e.progress.pointee.files) fichiers, \(String(format: "%.1f", -t.timeIntervalSinceNow)) s, \(r.denied.count) zones refusées")
    exit(0)
}

// `--ranger dossier` : aperçu du rangement en mode texte, sans rien déplacer.
if let i = CommandLine.arguments.firstIndex(of: "--ranger"), i + 1 < CommandLine.arguments.count {
    let u = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    guard Sorter.canSort(u), let e = try? Sorter.read(u, shelves: Shelf.defaults) else { print("Dossier refusé ou illisible"); exit(1) }
    for m in Sorter.plan(e, Shelf.defaults, .none) { print("\(m.folder)\t\(m.entry.isFolder ? "[dossier] " : "")\(m.entry.name)") }
    exit(0)
}

// `--epurer` : ce qui pourrait quitter Téléchargements, en mode texte et sans rien supprimer.
if CommandLine.arguments.contains("--epurer") {
    let d = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path
    let s = PurgeScan(downloads: d, shelves: SorterWindow.savedShelves, apps: installedApps())
    s.appLocation = { id in NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).map { $0.path }.first { $0.contains("/Applications/") } }
    let r = s.scan() ?? []
    for k in PurgeKind.allCases {
        let i = r.filter { $0.kind == k }
        print("\n\(k.title) (\(i.count), \(octets(i.reduce(0) { $0 + $1.size })))")
        for x in i { print("  \(octets(x.size))\t\((x.path as NSString).lastPathComponent)\t\(x.reason)") }
    }
    exit(0)
}

// `--disque dossier` : analyse d'un disque en mode texte, sans rien modifier.
if let i = CommandLine.arguments.firstIndex(of: "--disque"), i + 1 < CommandLine.arguments.count {
    let s = DiskScan(CommandLine.arguments[i + 1])
    guard let r = s.scan() else { exit(1) }
    print("\(r.files) fichiers, \(octets(r.total)), \(r.sensitive.count) noms sensibles, \(r.denied) dossiers illisibles")
    for k in r.kinds { print("  \(octets(k.size))\t\(k.name) (\(k.count))") }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
