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

// `--profil disque… [--enregistrer nom]` : profil copié de ces disques, écrit en JSON ou ajouté aux profils de ce Mac.
if let i = CommandLine.arguments.firstIndex(of: "--profil"), i + 1 < CommandLine.arguments.count {
    var args = Array(CommandLine.arguments[(i + 1)...]), name: String?
    if let j = args.firstIndex(of: "--enregistrer"), j + 1 < args.count { name = args[j + 1]; args.removeSubrange(j...(j + 1)) }
    let roots = args.map { URL(fileURLWithPath: $0) }
    if let n = name {
        var p = Profile.copy(of: roots, name: n)
        if let old = ProfileStore.shared.all.first(where: { $0.name == n && $0.builtin == nil }) { p.id = old.id }
        ProfileStore.shared.save(p); print("\(n) : \(p.shelves.count) dossiers"); exit(0)
    }
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    print(String(data: try! e.encode(Profile.copy(of: roots, name: roots.map { $0.lastPathComponent }.joined(separator: " + "))), encoding: .utf8)!)
    exit(0)
}

// `--ranger dossier` : aperçu du rangement en mode texte, sans rien déplacer.
if let i = CommandLine.arguments.firstIndex(of: "--ranger"), i + 1 < CommandLine.arguments.count {
    let u = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let n = CommandLine.arguments.dropFirst(i + 2).first, p = ProfileStore.shared.all.first { $0.name == n } ?? ProfileStore.shared.current(downloads: false)
    guard Sorter.canSort(u), let e = try? Sorter.read(u, p) else { print("Dossier refusé ou illisible"); exit(1) }
    for m in Sorter.plan(e, p) { print("\(m.folder)\t\(m.entry.isFolder ? "[dossier] " : "")\(m.entry.name)") }
    exit(0)
}

// `--epurer`, `--apps` : ce qui pourrait partir à la corbeille, en mode texte et sans rien supprimer.
if let mode = CommandLine.arguments.contains("--epurer") ? PurgeMode.downloads : CommandLine.arguments.contains("--apps") ? .apps : nil {
    let r = mode.make().scan() ?? []
    for k in PurgeKind.allCases {
        let i = r.filter { $0.kind == k }
        if i.isEmpty { continue }
        print("\n\(k.title) (\(i.count), \(octets(i.reduce(0) { $0 + $1.size })))")
        for x in i { 
            print("  \(octets(x.size))\t\((x.path as NSString).lastPathComponent)\t\(x.reason)")
            if CommandLine.arguments.contains("--residus") { for r in x.residues { print("      \(octets(r.size))\t\(r.path)\(r.note.map { "  [\($0)]" } ?? "")") } }
        }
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
