import AppKit

private final class Line {
    let title: String, detail: String, size: UInt64, path: String?, dup: Duplicate?
    init(_ t: String, _ d: String, _ s: UInt64, _ p: String? = nil, _ dup: Duplicate? = nil) { title = t; detail = d; size = s; path = p; self.dup = dup }
}
private final class Block { let title: String, symbol: String, lines: [Line]; init(_ t: String, _ s: String, _ l: [Line]) { title = t; symbol = s; lines = l } }

/// Disques branchés, d'après la table du système : aucune question n'est posée aux disques, qui peuvent être lents ou occupés.
private func pluggedDisks() -> [(url: URL, used: UInt64)] {
    let n = getfsstat(nil, 0, MNT_NOWAIT)
    guard n > 0 else { return [] }
    var list = Array(repeating: Darwin.statfs(), count: Int(n) + 4)
    let got = getfsstat(&list, Int32(MemoryLayout.stride(ofValue: list[0]) * list.count), MNT_NOWAIT)
    return list.prefix(Int(max(0, got))).compactMap { f in
        var f = f
        let path = withUnsafeBytes(of: &f.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        let flags = Int32(bitPattern: f.f_flags)
        guard path.hasPrefix("/Volumes/"), flags & MNT_LOCAL != 0, flags & MNT_DONTBROWSE == 0 else { return nil }
        return (URL(fileURLWithPath: path, isDirectory: true), (f.f_blocks - min(f.f_bfree, f.f_blocks)) * UInt64(f.f_bsize))
    }
}

final class DiskWindow: NSObject, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private(set) var moving = false
    var whenIdle: (() -> Void)?
    var sort: ((URL) -> Void)?

    private var root: URL?, scanner: DiskScan?, report: DiskReport?, dups: [Duplicate]?, blocks: [Block] = []
    private var timer: Timer?
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    private let headline = NSTextField(labelWithString: "Disque dur"), subtitle = NSTextField(labelWithString: "")
    private let picker = NSPopUpButton(), bar = Bar(), outline = NSOutlineView()
    private let scanButton = PrimaryButton("Analyser"), dupMain = PrimaryButton("Chercher les doublons")
    private let empty = NSStackView(), advice = NSTextField(wrappingLabelWithString: "")
    private let dupButton = NSButton(title: "Chercher les doublons", target: nil, action: nil)
    private let moveButton = PrimaryButton("Mettre les doublons de côté…")
    private let sortButton = NSButton(title: "Ranger…", target: nil, action: nil)
    private let undoButton = NSButton(title: "Remettre les doublons", target: nil, action: nil)

    override init() { super.init(); build() }

    func show() {
        window.makeKeyAndOrderFront(nil)
        if timer == nil && !moving { fillPicker(); refresh() }
    }

    private func build() {
        window.title = "Disque dur"; window.delegate = self; window.minSize = NSSize(width: 700, height: 500); window.center(); window.dress(headline, subtitle)
        bar.isHidden = true
        let col = NSTableColumn(identifier: .init("d")); outline.addTableColumn(col); outline.outlineTableColumn = col
        outline.headerView = nil; outline.style = .inset; outline.backgroundColor = .clear; outline.selectionHighlightStyle = .none
        outline.dataSource = self; outline.delegate = self
        let scroll = NSScrollView(); scroll.documentView = outline; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        for (b, a) in [(scanButton, #selector(scan)), (dupButton, #selector(findDuplicates)), (dupMain, #selector(findDuplicates)), (moveButton, #selector(confirmMove)), (sortButton, #selector(sortRoot)), (undoButton, #selector(undo))] as [(NSButton, Selector)] {
            b.target = self; b.action = a; if !(b is PrimaryButton) { b.bezelStyle = .rounded }
        }
        picker.target = self; picker.action = #selector(picked); picker.setAccessibilityLabel("Disque ou dossier")
        let top = NSStackView(views: [picker, scanButton]); top.spacing = 10
        let drive = NSImageView(image: NSImage(systemSymbolName: "externaldrive", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 46, weight: .light))!); drive.contentTintColor = Theme.green
        advice.alignment = .center; advice.font = .systemFont(ofSize: 13); advice.textColor = .secondaryLabelColor; advice.preferredMaxLayoutWidth = 400; advice.isSelectable = false
        empty.setViews([drive, advice], in: .center); empty.orientation = .vertical; empty.spacing = 14
        let foot = footer(nil, [undoButton, sortButton, dupButton, dupMain, moveButton]), c = window.contentView!
        for v in [top, bar, scroll, empty, foot] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(v) }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 14), top.centerXAnchor.constraint(equalTo: c.centerXAnchor), picker.widthAnchor.constraint(equalToConstant: 250),
            bar.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 12), bar.centerXAnchor.constraint(equalTo: c.centerXAnchor), bar.widthAnchor.constraint(equalToConstant: 350),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8), scroll.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12), scroll.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -12),
            empty.centerXAnchor.constraint(equalTo: c.centerXAnchor), empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor), empty.widthAnchor.constraint(equalToConstant: 420),
            foot.centerXAnchor.constraint(equalTo: c.centerXAnchor), foot.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -20),
        ])
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !moving }
    func windowWillClose(_ n: Notification) { scanner?.progress.pointee.cancel = true }   // rien ne continue fenêtre fermée

    private func alert(_ t: String, _ d: String) { let a = NSAlert(); a.messageText = t; a.informativeText = d; a.beginSheetModal(for: window) }

    // MARK: Choix du disque

    private func fillPicker() {
        let disks = pluggedDisks().map { $0.url }
        picker.removeAllItems()
        for d in disks { picker.addItem(withTitle: d.lastPathComponent); picker.lastItem!.representedObject = d }
        if let r = root, !disks.contains(r), !r.path.hasPrefix("/Volumes/") || disks.contains(where: { r.path.hasPrefix($0.path + "/") }) {
            picker.addItem(withTitle: r.lastPathComponent); picker.lastItem!.representedObject = r
        }
        if picker.numberOfItems == 0 { picker.addItem(withTitle: "Aucun disque branché") }
        picker.menu!.addItem(.separator()); picker.addItem(withTitle: "Choisir un dossier…"); picker.lastItem!.tag = 1
        if let r = root, let i = picker.itemArray.firstIndex(where: { $0.representedObject as? URL == r }) { picker.selectItem(at: i) }
        else { clear(picker.itemArray.first?.representedObject as? URL) }
    }

    private func clear(_ r: URL?) { root = r; scanner = nil; report = nil; dups = nil; rebuild() }

    @objc private func picked() {
        guard picker.selectedItem?.tag == 1 else { clear(picker.selectedItem?.representedObject as? URL); return refresh() }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Choisir"
        if p.runModal() == .OK, let u = p.url {
            if Sorter.canSort(u) { clear(u) } else { alert("Ce dossier ne peut pas être analysé ici", "Pour le disque de ce Mac, utilisez « Lancer l’analyse » à l’accueil.") }
        }
        fillPicker(); refresh()
    }

    // MARK: Analyse

    private func run<T>(_ title: String, _ s: DiskScan, total: @escaping () -> UInt64, _ work: @escaping () -> T, _ done: @escaping (T) -> Void) {
        headline.stringValue = title; bar.doubleValue = 0; bar.isHidden = false
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            let b = s.progress.pointee.bytes, t = total()
            self?.bar.doubleValue = t > 0 ? min(0.99, Double(b) / Double(t)) : 0
            self?.subtitle.stringValue = t > 0 ? "\(octets(b)) sur \(octets(t))" : "Préparation…"
        }
        refresh()
        DispatchQueue.global(qos: .utility).async {
            let r = work()
            DispatchQueue.main.async { self.timer?.invalidate(); self.timer = nil; self.bar.isHidden = true; done(r); self.refresh() }
        }
    }

    @objc private func scan() {
        guard let r = root, timer == nil, !moving else { return }
        report = nil; dups = nil; rebuild()
        let s = DiskScan(r.path); scanner = s
        let used = pluggedDisks().first { $0.url == r }?.used ?? 0
        run("Analyse en cours", s, total: { used }, { s.scan() }) {
            self.report = $0?.files == 0 && $0?.denied == 0 && $0?.folders.isEmpty == true ? nil : $0
            self.rebuild()
            if $0 != nil && self.report == nil { self.alert("Rien à analyser", "Ce disque est vide, débranché, ou macOS a refusé l’accès : Réglages Système > Confidentialité et sécurité > Fichiers et dossiers.") }
        }
    }

    @objc private func findDuplicates() {
        guard let s = scanner, report != nil, timer == nil, !moving else { return }
        run("Recherche des doublons", s, total: { s.toRead }, { s.duplicates() }) { d in
            self.dups = d; self.rebuild()
            if d?.isEmpty == true { self.alert("Aucun doublon", "Seuls les fichiers de plus de 1 Mo sont comparés. Les projets, applications et cartes photo ne sont jamais touchés.") }
        }
    }

    private var chosen: [Duplicate] { (dups ?? []).filter { $0.selected } }

    private func rebuild() {
        var b: [Block] = []
        func rel(_ p: String) -> String { String(p.dropFirst((root?.path.count ?? 0) + 1)) }
        if let d = dups, !d.isEmpty { b.append(Block("Doublons", "doc.on.doc", d.map { Line(rel($0.path), "Identique à : " + rel($0.twin), $0.size, $0.path, $0) })) }
        if let r = report {
            if !r.sensitive.isEmpty { b.append(Block("Fichiers peut-être sensibles", "exclamationmark.shield", r.sensitive.map { Line(rel($0), "Mots de passe ou codes, d’après son nom", 0, $0) })) }
            b.append(Block("Par type", "square.grid.2x2", r.kinds.map { Line($0.name, "\($0.count.formatted()) fichier\($0.count > 1 ? "s" : "")", $0.size) }))
            b.append(Block("Dossiers principaux", "folder", r.folders.map { Line(rel($0.path), "", $0.size, $0.path) }))
            b.append(Block("Plus gros fichiers", "arrow.up.doc", r.biggest.map { Line(($0.path as NSString).lastPathComponent, rel(($0.path as NSString).deletingLastPathComponent), $0.size, $0.path) }))
        }
        blocks = b; outline.reloadData()
        for x in blocks.prefix(3) { outline.expandItem(x) }
    }

    private func refresh() {
        let idle = timer == nil && !moving
        if idle {
            headline.stringValue = root?.lastPathComponent ?? "Disque dur"
            if let d = dups, !d.isEmpty { subtitle.stringValue = "\(chosen.count.formatted()) doublons cochés, \(octets(chosen.reduce(0) { $0 + $1.size })). Un exemplaire de chacun reste en place." }
            else if let r = report { subtitle.stringValue = "\(r.files.formatted()) fichiers, \(octets(r.total))" + (r.denied > 0 ? ", \(r.denied) dossiers illisibles" : "") }
            else { subtitle.stringValue = root == nil ? "Aucun disque branché." : "Prêt à analyser." }
        }
        // Une seule action principale : analyser, puis chercher les doublons, puis les mettre de côté.
        let found = dups?.isEmpty == false
        empty.isHidden = report != nil || !idle
        advice.stringValue = root == nil ? "Branchez un disque externe, ou choisissez un dossier dans la liste ci-dessus." : "Épure vous montrera ce qu’il contient, ses plus gros dossiers et ses doublons. L’analyse ne modifie rien."
        dupMain.isHidden = report == nil || found; dupButton.isHidden = !found; moveButton.isHidden = !found; undoButton.isHidden = report == nil && root == nil
        dupMain.isEnabled = idle
        picker.isEnabled = idle; scanButton.isEnabled = idle && root != nil; dupButton.isEnabled = idle && report != nil
        moveButton.isEnabled = idle && !chosen.isEmpty; sortButton.isEnabled = idle && root != nil
        undoButton.isEnabled = idle && root != nil
    }

    // MARK: Actions

    @objc private func sortRoot() { if let r = root { sort?(r) } }

    private func move(_ title: String, _ work: @escaping () -> (String, [String])) {
        moving = true; headline.stringValue = title; refresh()
        DispatchQueue.global(qos: .userInitiated).async {
            let (t, e) = work()
            DispatchQueue.main.async {
                self.moving = false; self.report = nil; self.dups = nil; self.scanner = nil; self.rebuild(); self.refresh()
                if let w = self.whenIdle { return w() }
                self.alert(t, e.isEmpty ? "Relancez l’analyse pour voir le nouvel état du disque." : "Non déplacés (\(e.count)) :\n" + e.prefix(5).joined(separator: "\n"))
            }
        }
    }

    @objc private func confirmMove() {
        guard let s = scanner, !chosen.isEmpty, timer == nil, !moving else { return }
        let items = chosen, a = NSAlert()
        a.messageText = "Mettre \(items.count.formatted()) doublons de côté ?"
        a.informativeText = "Ils iront dans « \(DiskScan.quarantine)/Doublons » sur le même disque. Rien n’est supprimé : l’espace ne sera libéré que si vous supprimez ce dossier vous-même."
        a.addButton(withTitle: "Mettre de côté"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { r in
            if r == .alertFirstButtonReturn { self.move("Déplacement en cours") { let (n, e) = s.setAside(items); return ("\(n.formatted()) doublons mis de côté", e) } }
        }
    }

    @objc private func undo() {
        guard let r = root, timer == nil, !moving else { return }
        let a = NSAlert(); a.messageText = "Remettre les doublons à leur place ?"
        a.informativeText = "Ceux que vous avez déjà supprimés ne peuvent pas revenir."
        a.addButton(withTitle: "Remettre en place"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { x in if x == .alertFirstButtonReturn { self.move("Remise en place") {
            DiskScan.canUndo(r.path) ? ("Doublons remis en place", DiskScan.undo(r.path)) : ("Rien à remettre en place sur ce disque", [])
        } } }
    }

    // MARK: Liste

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { i == nil ? blocks.count : (i as? Block)?.lines.count ?? 0 }
    func outlineView(_ v: NSOutlineView, child n: Int, ofItem i: Any?) -> Any { i == nil ? blocks[n] : (i as! Block).lines[n] }
    func outlineView(_ v: NSOutlineView, isItemExpandable i: Any) -> Bool { i is Block }
    func outlineView(_ v: NSOutlineView, heightOfRowByItem i: Any) -> CGFloat { i is Block ? 36 : 40 }
    func outlineView(_ v: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
        let head = item is Block
        let row = v.makeView(withIdentifier: .init(head ? "header" : "item"), owner: nil) as? RowView ?? RowView(header: head)
        row.check.target = self; row.check.action = #selector(toggle(_:)); row.reveal.target = self; row.reveal.action = #selector(revealItem(_:)); row.badge.stringValue = ""
        if let b = item as? Block {
            row.title.stringValue = "\(b.title)  (\(b.lines.count.formatted()))"; row.icon.image = NSImage(systemSymbolName: b.symbol, accessibilityDescription: nil)
            let d = b.lines.compactMap { $0.dup }, n = d.filter { $0.selected }.count
            row.size.stringValue = d.isEmpty ? "" : octets(d.reduce(0) { $0 + $1.size })
            row.check.isHidden = d.isEmpty; row.check.allowsMixedState = true; row.check.state = n == 0 ? .off : n == d.count ? .on : .mixed
            row.check.setAccessibilityLabel("Tout cocher : " + b.title); row.reveal.isHidden = true
        } else if let l = item as? Line {
            row.title.stringValue = l.title; row.title.toolTip = l.path; row.detail.stringValue = l.detail; row.size.stringValue = l.size > 0 ? octets(l.size) : ""
            row.check.isHidden = l.dup == nil; row.check.state = l.dup?.selected == true ? .on : .off; row.check.setAccessibilityLabel(l.title)
            row.reveal.isHidden = l.path == nil
        }
        return row
    }
    @objc private func toggle(_ b: NSButton) {
        let i = outline.item(atRow: outline.row(for: b))
        if timer == nil && !moving {
            if let l = i as? Line { l.dup?.selected.toggle() }
            if let k = i as? Block { let d = k.lines.compactMap { $0.dup }, on = !d.allSatisfy { $0.selected }; d.forEach { $0.selected = on } }
        }
        let r = outline.rows(in: outline.visibleRect)
        outline.reloadData(forRowIndexes: IndexSet(integersIn: Range(r)!), columnIndexes: [0]); refresh()
    }
    @objc private func revealItem(_ b: NSButton) {
        if let p = (outline.item(atRow: outline.row(for: b)) as? Line)?.path { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
    }
}
