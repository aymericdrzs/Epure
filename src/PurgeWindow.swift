import AppKit

private final class PurgeBlock { let kind: PurgeKind; var items: [Purgeable]; init(_ k: PurgeKind, _ i: [Purgeable]) { kind = k; items = i } }

/// Ce qui change d'une liste à l'autre : textes et analyse.
struct PurgeMode {
    let title: String, hint: String, empty: String, searching: String, unit: String, note: String
    /// Appelé hors de l'interface.
    let make: () -> PurgeSource

    static let downloads = PurgeMode(
        title: "Épurer Téléchargements", hint: "repérés. Seules les copies vérifiées sont cochées d’avance.",
        empty: "Rien à épurer : aucun doublon ni installateur inutile.", searching: "Recherche dans vos dossiers…", unit: "élément",
        note: "Si un projet Premiere ou InDesign utilise un de ces fichiers, il faudra le relier à l’autre exemplaire.") {
        let s = PurgeScan(downloads: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path, shelves: SorterWindow.savedShelves, apps: installedApps())
        s.appLocation = { id in
            NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).map { $0.path }.first { $0.contains("/Applications/") && !$0.contains("/.Trash/") }
        }
        return s
    }
    static let apps = PurgeMode(
        title: "Applications peu utilisées", hint: "d’applications que vous n’ouvrez plus. Rien n’est coché d’avance.",
        empty: "Aucune application lourde et inutilisée.", searching: "Lecture des applications…", unit: "application",
        note: "Vos documents ne sont pas touchés. Les réglages de ces apps restent sur le Mac : l’analyse principale les proposera ensuite comme résidus. Pour une app payante, vérifiez que vous pourrez la réinstaller.") {
        let s = AppScan(); s.readContainers = hasFullDiskAccess(); return s
    }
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
                : "\(octets(all.reduce(0) { $0 + $1.size })) \(mode.hint)"
        }
        selection.stringValue = c.isEmpty ? "Rien de coché" : "\(c.count) coché\(c.count > 1 ? "s" : ""), \(octets(c.reduce(0) { $0 + $1.size }))"
        scanButton.isEnabled = idle; trashButton.isEnabled = idle && !c.isEmpty
    }

    // MARK: Corbeille

    @objc private func confirm() {
        let items = chosen
        guard timer == nil, !trashing, !items.isEmpty, let source = scanner else { return }
        let a = NSAlert(), guesses = items.filter { !$0.kind.proven }.count
        a.messageText = "Mettre \(items.count) \(mode.unit)\(items.count > 1 ? "s" : "") à la corbeille ?"
        a.informativeText = "Vous pourrez les récupérer tant que la corbeille n’est pas vidée. L’espace ne sera libéré qu’à ce moment."
            + (guesses > 0 && !items.contains { $0.kind == .app } ? "\n\n\(guesses) n’\(guesses > 1 ? "ont" : "a") pas de copie connue sur ce Mac : vérifiez qu’\(guesses > 1 ? "ils ne vous servent" : "il ne vous sert") plus." : "")
            + "\n\n" + mode.note
        a.addButton(withTitle: "Mettre à la corbeille"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { r in
            guard r == .alertFirstButtonReturn else { return }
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
                    d.informativeText = errors.isEmpty ? "Videz la corbeille pour libérer l’espace." : "Restés en place (\(errors.count)) :\n" + errors.prefix(5).joined(separator: "\n")
                    d.beginSheetModal(for: self.window)
                }
            }
        }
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
            let n = b.items.filter { $0.selected }.count
            row.check.isHidden = !b.kind.selectable; row.check.allowsMixedState = true; row.check.state = n == 0 ? .off : n == b.items.count ? .on : .mixed
            row.check.setAccessibilityLabel("Tout cocher : " + b.kind.title)
        } else if let i = item as? Purgeable {
            row.title.stringValue = (i.path as NSString).lastPathComponent; row.title.toolTip = i.path
            row.detail.stringValue = i.reason; row.detail.toolTip = i.reason
            row.badge.stringValue = !i.kind.selectable ? "" : i.kind.proven ? "Copie vérifiée" : "À vérifier"
            row.check.isHidden = !i.kind.selectable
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
            if let k = i as? PurgeBlock { let on = !k.items.allSatisfy { $0.selected }; k.items.forEach { $0.selected = on } }
        }
        outline.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outline.numberOfRows), columnIndexes: [0]); refresh()
    }
    @objc private func revealItem(_ b: NSButton) {
        if let i = outline.item(atRow: outline.row(for: b)) as? Purgeable { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: i.path)]) }
    }
}
