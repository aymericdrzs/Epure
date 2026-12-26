import AppKit

private final class PurgeBlock { let kind: PurgeKind; var items: [Purgeable]; init(_ k: PurgeKind, _ i: [Purgeable]) { kind = k; items = i } }

/// Ce qui change d'une liste à l'autre : textes et analyse.
struct PurgeMode {
    let title: String, hint: ([Purgeable]) -> String, empty: String, searching: String, unit: String, note: String
    /// Appelé hors de l'interface.
    let make: () -> PurgeSource

    private static func total(_ i: [Purgeable]) -> String { octets(i.reduce(0) { $0 + $1.size }) }

    static let downloads = PurgeMode(
        title: "Épurer Téléchargements", hint: { "\(total($0)) repérés. Seules les copies vérifiées sont cochées d’avance." },
        empty: "Rien à épurer : aucun doublon ni installateur inutile.", searching: "Recherche dans vos dossiers…", unit: "élément",
        note: "Si un projet Premiere ou InDesign utilise un de ces fichiers, il faudra le relier à l’autre exemplaire.") {
        let s = PurgeScan(downloads: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path, shelves: ProfileStore.shared.current(downloads: true).shelves + Shelf.defaults, apps: installedApps())
        s.appLocation = { id in
            NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).map { $0.path }.first { $0.contains("/Applications/") && !$0.contains("/.Trash/") }
        }
        return s
    }
    static let apps = PurgeMode(
        title: "Applications", hint: { all in
            "\(all.count) applications, \(total(all)), dont \(total(all.filter { $0.kind == .app })) pas ouvertes depuis 3 mois."
        },
        empty: "Aucune application trouvée.", searching: "Lecture des applications…", unit: "application",
        note: "Vos documents ne sont pas touchés. Pour une app payante, vérifiez que vous pourrez la réinstaller.") { AppScan() }
}

final class PurgeWindow: NSObject, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private(set) var trashing = false
    var whenIdle: (() -> Void)?

    private let mode: PurgeMode
    private var scanner: PurgeSource?, blocks: [PurgeBlock] = [], timer: Timer?, scanned = false
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    private let headline = NSTextField(labelWithString: ""), subtitle = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator(), outline = NSOutlineView(), selection = NSTextField(labelWithString: "")
    private let scanButton = NSButton(title: "Analyser", target: nil, action: nil)
    private let trashButton = NSButton(title: "Mettre à la corbeille…", target: nil, action: nil)

    init(_ m: PurgeMode) { mode = m; super.init(); build() }

    func show() {
        window.makeKeyAndOrderFront(nil)
        if !scanned && timer == nil { scan() }
    }

    private func build() {
        window.title = mode.title; headline.stringValue = mode.title; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.delegate = self; window.minSize = NSSize(width: 640, height: 440); window.center()
        headline.font = .systemFont(ofSize: 28, weight: .semibold)
        subtitle.font = .systemFont(ofSize: 13); subtitle.textColor = .secondaryLabelColor; subtitle.lineBreakMode = .byTruncatingTail
        selection.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular); selection.lineBreakMode = .byTruncatingTail
        for f in [subtitle, selection] { f.setContentCompressionResistancePriority(.init(1), for: .horizontal) }
        bar.isIndeterminate = false; bar.minValue = 0; bar.maxValue = 1; bar.isHidden = true
        let col = NSTableColumn(identifier: .init("p")); outline.addTableColumn(col); outline.outlineTableColumn = col
        outline.headerView = nil; outline.style = .inset; outline.backgroundColor = .clear; outline.selectionHighlightStyle = .none
        outline.dataSource = self; outline.delegate = self
        let scroll = NSScrollView(); scroll.documentView = outline; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        for (b, a) in [(scanButton, #selector(scan)), (trashButton, #selector(confirm))] { b.target = self; b.action = a; b.bezelStyle = .rounded }
        let footer = NSStackView(views: [selection, NSView(), scanButton, trashButton]), c = window.contentView!
        for v in [headline, subtitle, bar, scroll, footer] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(v) }
        NSLayoutConstraint.activate([
            headline.topAnchor.constraint(equalTo: c.topAnchor, constant: 40), headline.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 28),
            subtitle.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 4), subtitle.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -28),
            bar.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 8), bar.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: subtitle.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8), scroll.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12), scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            footer.leadingAnchor.constraint(equalTo: headline.leadingAnchor), footer.trailingAnchor.constraint(equalTo: subtitle.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -18),
        ])
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !trashing }
    func windowWillClose(_ n: Notification) { scanner?.progress.pointee.cancel = true }   // rien ne continue fenêtre fermée

    // MARK: Analyse

    @objc private func scan() {
        guard timer == nil, !trashing else { return }
        blocks = []; outline.reloadData(); scanned = false
        bar.doubleValue = 0; bar.isHidden = false
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let s = self, let p = s.scanner?.progress.pointee else { return }
            let comparing = p.files > 0 && p.bytes <= p.files
            s.bar.doubleValue = comparing ? Double(p.bytes) / Double(p.files) : 0
            s.subtitle.stringValue = comparing ? "\(p.bytes) \(s.mode.unit)s sur \(p.files)" : s.mode.searching
        }
        refresh()
        let make = mode.make
        DispatchQueue.global(qos: .utility).async {
            let s = make()
            DispatchQueue.main.sync { self.scanner = s }
            let r = s.scan()
            DispatchQueue.main.async {
                self.timer?.invalidate(); self.timer = nil; self.bar.isHidden = true
                self.scanned = r != nil
                self.blocks = PurgeKind.allCases.compactMap { k in
                    let i = (r ?? []).filter { $0.kind == k }
                    return i.isEmpty ? nil : PurgeBlock(k, i)
                }
                self.outline.reloadData(); self.blocks.forEach { self.outline.expandItem($0) }
                self.refresh()
            }
        }
    }

    private var chosen: [Purgeable] { blocks.flatMap { $0.items }.filter { $0.selected } }

    private func refresh() {
        let idle = timer == nil && !trashing, all = blocks.flatMap { $0.items }, c = chosen
        if idle {
            subtitle.stringValue = !scanned ? "Analyse interrompue." : all.isEmpty ? mode.empty
                : mode.hint(all)
        }
        selection.stringValue = c.isEmpty ? "Rien de coché" : "\(c.count) coché\(c.count > 1 ? "s" : ""), \(octets(c.reduce(0) { $0 + $1.size }))"
        scanButton.isEnabled = idle; trashButton.isEnabled = idle && !c.isEmpty
    }

    // MARK: Corbeille

    @objc private func confirm() {
        let items = chosen
        guard timer == nil, !trashing, !items.isEmpty, let source = scanner else { return }
        let a = NSAlert(), guesses = items.filter { !$0.kind.proven }.count, recent = items.filter { $0.kind == .usedApp }.count
        a.messageText = "Mettre \(items.count) \(mode.unit)\(items.count > 1 ? "s" : "") à la corbeille ?"
        a.informativeText = "Vous pourrez les récupérer tant que la corbeille n’est pas vidée. L’espace ne sera libéré qu’à ce moment."
            + (guesses > 0 && !items.contains { $0.kind == .app || $0.kind == .usedApp } ? "\n\n\(guesses) n’\(guesses > 1 ? "ont" : "a") pas de copie connue sur ce Mac : vérifiez qu’\(guesses > 1 ? "ils ne vous servent" : "il ne vous sert") plus." : "")
            + (recent > 0 ? "\n\n\(recent) \(recent > 1 ? "ont" : "a") servi ou été installée\(recent > 1 ? "s" : "") il y a moins de 3 mois." : "")
            + "\n\n" + mode.note
        a.addButton(withTitle: "Mettre à la corbeille"); a.addButton(withTitle: "Annuler")
        let apps = source as? AppScan, extra = apps?.residues(leaving: items) ?? []
        let also = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        if apps != nil { a.accessoryView = residueList(extra, also) }
        a.beginSheetModal(for: window) { r in
            guard r == .alertFirstButtonReturn else { return }
            apps?.approved = also.state == .on ? Set(extra.map { $0.path }) : []
            self.trashing = true; self.refresh(); self.subtitle.stringValue = "Mise à la corbeille…"
            DispatchQueue.global(qos: .userInitiated).async {
                let (n, size, errors) = source.discard(items)
                DispatchQueue.main.async {
                    self.trashing = false
                    for b in self.blocks { b.items.removeAll { !FileManager.default.fileExists(atPath: $0.path) } }
                    self.blocks.removeAll { $0.items.isEmpty }
                    self.outline.reloadData(); self.blocks.forEach { self.outline.expandItem($0) }
                    self.refresh()
                    if let w = self.whenIdle { return w() }
                    let d = NSAlert()
                    d.messageText = "\(n) \(self.mode.unit)\(n > 1 ? "s" : "") à la corbeille, \(octets(size))"
                    d.informativeText = [source.report?.text, errors.isEmpty ? "Videz la corbeille pour libérer l’espace." : "Restés en place (\(errors.count)) :\n" + errors.prefix(5).joined(separator: "\n")]
                        .compactMap { $0 }.joined(separator: "\n\n")
                    let left = source.report?.left ?? []
                    d.addButton(withTitle: "OK")
                    if !left.isEmpty { d.addButton(withTitle: "Montrer ce qui reste") }
                    d.beginSheetModal(for: self.window) { r in
                        if r == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting(left.map { URL(fileURLWithPath: $0) }) }
                    }
                }
            }
        }
    }

    /// Liste complète de ce que l'app laisse derrière elle, avec une case pour tout retirer.
    private func residueList(_ r: [Residue], _ also: NSButton) -> NSView {
        let free = r.filter { $0.removable }, home = NSHomeDirectory()
        also.title = free.isEmpty ? "Aucun fichier résiduel trouvé" : "Retirer aussi \(free.count) fichier\(free.count > 1 ? "s" : "") et dossier\(free.count > 1 ? "s" : "") résiduel\(free.count > 1 ? "s" : ""), \(octets(free.reduce(0) { $0 + $1.size }))"
        also.state = free.isEmpty ? .off : .on; also.isEnabled = !free.isEmpty; also.sizeToFit()
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: r.isEmpty ? 22 : 190))
        also.frame = NSRect(x: 0, y: box.frame.height - 20, width: 460, height: 20); box.addSubview(also)
        if r.isEmpty { return box }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 34, width: 460, height: 130)), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 440, height: 130))
        text.string = r.map { x in
            octets(x.size) + "   " + (x.path.hasPrefix(home + "/") ? "~" + x.path.dropFirst(home.count) : x.path) + (x.note.map { "   (\($0))" } ?? "")
        }.joined(separator: "\n")
        text.isEditable = false; text.font = .systemFont(ofSize: 11); text.textColor = .secondaryLabelColor; text.drawsBackground = false
        text.isVerticallyResizable = true; text.autoresizingMask = [.width]; text.setAccessibilityLabel("Fichiers résiduels")
        scroll.documentView = text; scroll.hasVerticalScroller = true; scroll.borderType = .lineBorder; scroll.drawsBackground = false
        box.addSubview(scroll)
        let warn = NSTextField(wrappingLabelWithString: "Ces dossiers peuvent contenir vos réglages, des sauvegardes de jeu ou des projets de l’app.")
        warn.font = .systemFont(ofSize: 11); warn.textColor = .secondaryLabelColor; warn.frame = NSRect(x: 0, y: 0, width: 460, height: 30)
        box.addSubview(warn)
        return box
    }

    // MARK: Liste

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { i == nil ? blocks.count : (i as? PurgeBlock)?.items.count ?? 0 }
    func outlineView(_ v: NSOutlineView, child n: Int, ofItem i: Any?) -> Any { i == nil ? blocks[n] : (i as! PurgeBlock).items[n] }
    func outlineView(_ v: NSOutlineView, isItemExpandable i: Any) -> Bool { i is PurgeBlock }
    func outlineView(_ v: NSOutlineView, heightOfRowByItem i: Any) -> CGFloat { i is PurgeBlock ? 36 : 40 }
    func outlineView(_ v: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
        let head = item is PurgeBlock
        let row = v.makeView(withIdentifier: .init(head ? "header" : "item"), owner: nil) as? RowView ?? RowView(header: head)
        row.check.target = self; row.check.action = #selector(toggle(_:)); row.reveal.target = self; row.reveal.action = #selector(revealItem(_:))
        row.reveal.isHidden = head; row.badge.stringValue = ""
        if let b = item as? PurgeBlock {
            row.title.stringValue = "\(b.kind.title)  (\(b.items.count))"
            row.icon.image = NSImage(systemSymbolName: b.kind.symbol, accessibilityDescription: nil)
            row.size.stringValue = octets(b.items.reduce(0) { $0 + $1.size })
            let n = b.items.filter { $0.selected }.count, free = b.items.filter { !$0.locked }.count
            row.check.isHidden = !b.kind.bulk || b.items.allSatisfy { $0.locked }; row.check.allowsMixedState = true; row.check.state = n == 0 ? .off : n == free ? .on : .mixed
            row.check.setAccessibilityLabel("Tout cocher : " + b.kind.title)
        } else if let i = item as? Purgeable {
            row.title.stringValue = (i.path as NSString).lastPathComponent; row.title.toolTip = i.path
            row.detail.stringValue = i.reason; row.detail.toolTip = i.reason
            row.badge.stringValue = i.locked || i.kind == .usedApp ? "" : i.kind.proven ? "Copie vérifiée" : "À vérifier"
            row.check.isHidden = i.locked
            row.badge.textColor = i.kind.proven ? .systemGreen : .systemOrange
            row.size.stringValue = octets(i.size); row.check.state = i.selected ? .on : .off
            row.check.setAccessibilityLabel(row.title.stringValue)
        }
        return row
    }
    @objc private func toggle(_ b: NSButton) {
        let i = outline.item(atRow: outline.row(for: b))
        if timer == nil && !trashing {
            if let p = i as? Purgeable { p.selected.toggle() }
            if let k = i as? PurgeBlock { let f = k.items.filter { !$0.locked }, on = !f.allSatisfy { $0.selected }; f.forEach { $0.selected = on } }
        }
        outline.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outline.numberOfRows), columnIndexes: [0]); refresh()
    }
    @objc private func revealItem(_ b: NSButton) {
        if let i = outline.item(atRow: outline.row(for: b)) as? Purgeable { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: i.path)]) }
    }
}
