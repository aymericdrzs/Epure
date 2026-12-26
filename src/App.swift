import AppKit

func octets(_ n: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(clamping: n), countStyle: .file) }

final class Section {
    let category: Category
    var items: [Item]
    init(_ c: Category, _ i: [Item]) { category = c; items = i }
    var size: UInt64 { items.reduce(0) { $0 + $1.size } }
}

func hasFullDiskAccess() -> Bool {
    let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
    if fd >= 0 { close(fd); return true }
    return false
}

func installedApps() -> Installed {
    var i = Installed.load(from: ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"])
    i.known = { id in
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
        return !u.path.contains("/.Trash/")
    }
    return i
}

/// Barre d'espace disque : occupé, sélectionné, libre.
final class DiskBar: NSView {
    var used: CGFloat = 0 { didSet { needsDisplay = true } }
    var selected: CGFloat = 0 { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 8) }
    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).addClip()
        NSColor.quaternaryLabelColor.setFill(); bounds.fill()
        NSColor.secondaryLabelColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width * used, height: bounds.height).fill()
        NSColor.controlAccentColor.setFill()
        let w = bounds.width * min(selected, used)
        NSRect(x: bounds.width * used - w, y: 0, width: w, height: bounds.height).fill()
    }
}

final class RowView: NSTableCellView {
    let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let icon = NSImageView()
    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    let badge = NSTextField(labelWithString: "")
    let size = NSTextField(labelWithString: "")
    let reveal = NSButton(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Afficher dans le Finder")!, target: nil, action: nil)

    init(header: Bool) {
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier(header ? "header" : "item")
        title.font = .systemFont(ofSize: 13, weight: header ? .semibold : .regular)
        title.lineBreakMode = .byTruncatingMiddle
        detail.font = .systemFont(ofSize: 11); detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        badge.font = .systemFont(ofSize: 11)
        size.font = .monospacedDigitSystemFont(ofSize: 13, weight: header ? .semibold : .regular)
        size.alignment = .right
        reveal.isBordered = false; reveal.contentTintColor = .tertiaryLabelColor
        reveal.toolTip = "Afficher dans le Finder"
        icon.contentTintColor = .secondaryLabelColor

        let text = NSStackView(views: header ? [title] : [title, detail])
        text.orientation = .vertical; text.alignment = .leading; text.spacing = 1
        for v in [title, detail, text] as [NSView] {
            v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            v.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        let row = NSStackView(views: header ? [check, icon, text, size, reveal] : [check, text, badge, size, reveal])
        row.spacing = 8; row.translatesAutoresizingMaskIntoConstraints = false
        row.detachesHiddenViews = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            size.widthAnchor.constraint(equalToConstant: 84),
            check.widthAnchor.constraint(equalToConstant: 18),
            reveal.widthAnchor.constraint(equalToConstant: 18),
        ])
        if header { icon.widthAnchor.constraint(equalToConstant: 20).isActive = true }
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let engine = Engine()
    private var sections: [Section] = []
    private var sorterLoaded = false, diskLoaded = false, purgeLoaded = false
    private lazy var purge: PurgeWindow = { purgeLoaded = true; return PurgeWindow(.downloads) }()
    private var appsLoaded = false
    private lazy var unused: PurgeWindow = { appsLoaded = true; return PurgeWindow(.apps) }()
    private lazy var disk_: DiskWindow = {
        diskLoaded = true
        let w = DiskWindow(); w.sort = { [weak self] in self?.sorter.show($0) }
        return w
    }()
    private let autoItem = NSMenuItem(title: "Ranger à chaque ouverture d’Épure", action: #selector(toggleAutomatic), keyEquivalent: "")
    private lazy var sorter: SorterWindow = { sorterLoaded = true; return SorterWindow() }()
    private var timer: Timer?
    private var busy = false
    private var deleting = false
    private var quitWhenDone = false

    private var window: NSWindow!
    private let headline = NSTextField(labelWithString: "Épure")
    private let subtitle = NSTextField(labelWithString: "")
    private let bar = DiskBar()
    private let outline = NSOutlineView()
    private let scroll = NSScrollView()
    private let progress = NSProgressIndicator()
    private let selection = NSTextField(labelWithString: "Rien de coché")
    private let safeButton = NSButton(title: "Cocher le sans risque", target: nil, action: nil)
    private let rescanButton = NSButton(title: "Relancer", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Supprimer…", target: nil, action: nil)
    private let residueButton = NSButton(title: "Cocher les résidus", target: nil, action: nil)
    private let intro = NSTextField(wrappingLabelWithString: "")
    private let startButton = NSButton(title: "Lancer l’analyse", target: nil, action: nil)
    private let sortHomeButton = NSButton(title: "Ranger Téléchargements", target: nil, action: nil)
    private let diskHomeButton = NSButton(title: "Analyser un disque", target: nil, action: nil)
    private let purgeHomeButton = NSButton(title: "Épurer Téléchargements", target: nil, action: nil)
    private let appsHomeButton = NSButton(title: "Applications peu utilisées", target: nil, action: nil)
    private let settingsButton = NSButton(title: "Ouvrir les réglages", target: nil, action: nil)
    private var welcome: NSStackView!

    // MARK: Cycle de vie. Fermer la fenêtre quitte réellement l'app.

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if mustFinishDeleting() { return .terminateCancel }
        for w in (purgeLoaded ? [purge] : []) + (appsLoaded ? [unused] : []) where w.trashing {
            w.whenIdle = { NSApp.terminate(nil) }
            return .terminateCancel
        }
        if diskLoaded && disk_.moving {
            disk_.whenIdle = { NSApp.terminate(nil) }
            return .terminateCancel
        }
        if sorterLoaded && sorter.busy {   // finir le rangement en cours, puis quitter
            sorter.whenIdle = { NSApp.terminate(nil) }
            return .terminateCancel
        }
        return .terminateNow   // une analyse ne fait que lire : rien à terminer proprement
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { !mustFinishDeleting() }

    /// Pendant une suppression, la fenêtre reste visible et l'app quitte seule à la fin.
    private func mustFinishDeleting() -> Bool {
        guard deleting else { return false }
        quitWhenDone = true
        subtitle.stringValue = "Épure se fermera dès que la suppression sera terminée"
        return true
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu(); buildWindow()
        NSApp.activate(ignoringOtherApps: true)
        showWelcome()
        if SorterWindow.automatic { runAutomatic() }
    }
    func applicationDidBecomeActive(_ n: Notification) { if welcome?.isHidden == false { showWelcome() } }

    // MARK: Construction

    private func buildMenu() {
        let main = NSMenu(), appItem = NSMenuItem(), menu = NSMenu()
        menu.addItem(withTitle: "Relancer l’analyse", action: #selector(startScan), keyEquivalent: "r").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: "Quitter Épure", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = menu; main.addItem(appItem)
        // Sans ce menu, copier et coller ne marchent pas dans les champs de texte.
        let editItem = NSMenuItem(), edit = NSMenu(title: "Édition")
        for (t, a, k) in [("Couper", "cut:", "x"), ("Copier", "copy:", "c"), ("Coller", "paste:", "v"), ("Tout sélectionner", "selectAll:", "a")] {
            edit.addItem(withTitle: t, action: Selector((a)), keyEquivalent: k)
        }
        editItem.submenu = edit; main.addItem(editItem)
        let sortItem = NSMenuItem(), sort = NSMenu(title: "Rangement")
        sort.addItem(withTitle: "Ranger Téléchargements…", action: #selector(sortDownloads), keyEquivalent: "t").target = self
        sort.addItem(withTitle: "Ranger un autre dossier…", action: #selector(sortOther), keyEquivalent: "o").target = self
        sort.addItem(.separator())
        autoItem.target = self; autoItem.state = SorterWindow.automatic ? .on : .off
        sort.addItem(autoItem)
        sort.addItem(.separator())
        sort.addItem(withTitle: "Épurer Téléchargements…", action: #selector(openPurge), keyEquivalent: "e").target = self
        sort.addItem(withTitle: "Applications peu utilisées…", action: #selector(openUnused), keyEquivalent: "u").target = self
        sort.addItem(withTitle: "Analyser un disque dur…", action: #selector(openDisk), keyEquivalent: "d").target = self
        sortItem.submenu = sort; main.addItem(sortItem)
        NSApp.mainMenu = main
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 660),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Épure"; window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 620, height: 460)
        window.center()

        headline.font = .systemFont(ofSize: 28, weight: .semibold)
        subtitle.font = .systemFont(ofSize: 13); subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        progress.isIndeterminate = false; progress.minValue = 0; progress.maxValue = 1
        progress.isHidden = true

        let column = NSTableColumn(identifier: .init("c")); outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil; outline.style = .inset; outline.backgroundColor = .clear
        outline.selectionHighlightStyle = .none; outline.indentationPerLevel = 14
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.dataSource = self; outline.delegate = self
        scroll.documentView = outline; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.setContentHuggingPriority(.init(1), for: .vertical)

        for (b, s) in [(safeButton, #selector(selectSafe)), (residueButton, #selector(selectResidue)), (rescanButton, #selector(startScan)), (deleteButton, #selector(confirmDelete))] {
            b.target = self; b.action = s; b.bezelStyle = .rounded; b.isEnabled = false
        }
        selection.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        selection.lineBreakMode = .byTruncatingTail
        selection.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let footer = NSStackView(views: [selection, NSView(), rescanButton, safeButton, residueButton, deleteButton])

        intro.font = .systemFont(ofSize: 14); intro.preferredMaxLayoutWidth = 460
        startButton.target = self; startButton.action = #selector(startScan); startButton.keyEquivalent = "\r"
        settingsButton.target = self; settingsButton.action = #selector(openSettings)
        sortHomeButton.target = self; sortHomeButton.action = #selector(sortDownloads)
        diskHomeButton.target = self; diskHomeButton.action = #selector(openDisk)
        purgeHomeButton.target = self; purgeHomeButton.action = #selector(openPurge)
        appsHomeButton.target = self; appsHomeButton.action = #selector(openUnused)
        for b in [startButton, sortHomeButton, diskHomeButton, purgeHomeButton, appsHomeButton, settingsButton] { b.bezelStyle = .rounded; b.controlSize = .large }
        welcome = NSStackView(views: [intro, NSStackView(views: [startButton, diskHomeButton]), NSStackView(views: [sortHomeButton, purgeHomeButton]), appsHomeButton, settingsButton])
        welcome.orientation = .vertical; welcome.alignment = .leading; welcome.spacing = 22
        welcome.isHidden = true

        let content = window.contentView!
        for v in [headline, subtitle, bar, progress, scroll, footer, welcome!] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(v)
        }
        let m: CGFloat = 28
        NSLayoutConstraint.activate([
            headline.topAnchor.constraint(equalTo: content.topAnchor, constant: 40),
            headline.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            subtitle.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 4),
            subtitle.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            bar.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 14),
            bar.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            progress.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            progress.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            progress.widthAnchor.constraint(equalToConstant: 320),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            footer.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            welcome.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 48),
            welcome.centerXAnchor.constraint(equalTo: content.centerXAnchor),
        ])
        window.makeKeyAndOrderFront(nil)
        refreshDisk()
    }

    private func showWelcome() {
        let access = hasFullDiskAccess()
        headline.stringValue = "Prêt à analyser"
        intro.stringValue = "Épure mesure les caches, les journaux, les sauvegardes et les résidus d’applications désinstallées. Vous choisissez ensuite ce que vous supprimez."
            + (access ? "" : "\n\nPour voir aussi la corbeille, les sauvegardes d’iPhone et les autres dossiers masqués par macOS, activez d’abord Épure dans « Accès complet au disque », puis rouvrez l’app.")
        settingsButton.isHidden = access
        welcome.isHidden = false
    }

    @objc private func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    // MARK: Rangement

    @objc private func sortDownloads() { sorter.show(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]) }
    @objc private func sortOther() { sorter.chooseSource() }
    @objc private func openDisk() { disk_.show() }
    @objc private func openPurge() { purge.show() }
    @objc private func openUnused() { unused.show() }

    @objc private func toggleAutomatic() {
        if !SorterWindow.automatic {
            let a = NSAlert(); a.messageText = "Ranger Téléchargements à chaque ouverture d’Épure ?"
            a.informativeText = "Les fichiers seront rangés sans aperçu, selon votre arborescence. Rien n’est supprimé ni remplacé, et « Annuler le dernier rangement » reste disponible. Épure ne tourne toujours pas en arrière-plan."
            a.addButton(withTitle: "Activer"); a.addButton(withTitle: "Annuler")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        SorterWindow.automatic.toggle()
        autoItem.state = SorterWindow.automatic ? .on : .off
        if SorterWindow.automatic { runAutomatic() }
    }

    private func runAutomatic() {
        sorter.sortDownloadsSilently { [weak self] n, errors in
            guard let s = self, s.welcome.isHidden == false, n > 0 || !errors.isEmpty else { return }
            s.subtitle.stringValue = "\(n) élément\(n > 1 ? "s" : "") rangé\(n > 1 ? "s" : "") dans Téléchargements" + (errors.isEmpty ? "" : ", \(errors.count) non déplacés")
        }
    }

    // MARK: Analyse

    @objc private func startScan() {
        guard !busy else { return }
        busy = true
        welcome.isHidden = true
        sections = []; outline.reloadData(); updateSelection()
        headline.stringValue = "Analyse en cours"
        progress.doubleValue = 0; progress.isHidden = false
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let s = self else { return }
            let p = s.engine.progress.pointee
            s.progress.doubleValue = min(0.99, Double(p.bytes) / Double(max(1, s.engine.used)))
            s.subtitle.stringValue = "\(p.files.formatted()) fichiers, \(octets(p.bytes)) mesurés"
        }
        let e = engine
        DispatchQueue.global(qos: .utility).async {
            let r = e.scan(installed: installedApps())
            DispatchQueue.main.async { self.finishScan(r) }
        }
    }

    private func finishScan(_ r: ScanResult) {
        timer?.invalidate(); timer = nil; busy = false
        progress.isHidden = true
        sections = Category.allCases.compactMap { c in
            let i = r.items.filter { $0.category == c }
            return i.isEmpty ? nil : Section(c, i)
        }
        outline.reloadData()
        for s in sections where s.category != .info { outline.expandItem(s) }
        updateHeadline(); updateSelection(); refreshDisk()
    }

    private func updateHeadline() {
        let all = sections.flatMap { $0.items }
        let safe = all.filter { $0.safety == .safe }.reduce(0) { $0 + $1.size }
        let review = all.filter { $0.safety == .check }.reduce(0) { $0 + $1.size }
        headline.stringValue = "\(octets(safe)) sans risque, \(octets(review)) à vérifier"
    }

    private func disk() -> (total: Int64, free: Int64) {
        let v = try? URL(fileURLWithPath: "/System/Volumes/Data").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        return (Int64(v?.volumeTotalCapacity ?? 1), Int64(v?.volumeAvailableCapacity ?? 0))
    }

    private func refreshDisk() {
        let d = disk()
        bar.used = CGFloat(d.total - d.free) / CGFloat(max(1, d.total))
        subtitle.stringValue = "\(octets(UInt64(d.free))) libres sur \(octets(UInt64(d.total)))"
    }

    // MARK: Sélection

    private var chosen: [Item] { sections.flatMap { $0.items }.filter { $0.selected } }

    private func updateSelection() {
        let c = chosen, sum = c.reduce(0) { $0 + $1.size }
        selection.stringValue = c.isEmpty ? "Rien de coché" : "\(octets(sum)) sélectionnés"
        bar.selected = CGFloat(sum) / CGFloat(max(1, disk().total))
        deleteButton.isEnabled = !c.isEmpty && !busy
        rescanButton.isEnabled = !busy
        residueButton.isEnabled = !busy && sections.contains { $0.category == .leftovers && $0.items.contains { $0.bulk } }
        safeButton.isEnabled = !busy && sections.contains { $0.items.contains { $0.safety == .safe } }
    }

    private func refreshRows() {
        outline.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outline.numberOfRows), columnIndexes: [0])
        updateSelection()
    }

    @objc private func selectSafe() {
        sections.flatMap { $0.items }.filter { $0.safety == .safe }.forEach { $0.selected = true }
        refreshRows()
    }

    @objc private func selectResidue() {
        for s in sections where s.category == .leftovers {
            s.items.filter { $0.bulk }.forEach { $0.selected = true }
            outline.expandItem(s)
            outline.scrollRowToVisible(max(0, outline.row(forItem: s)))
        }
        refreshRows()
    }

    @objc private func toggle(_ sender: NSButton) {
        guard !busy else { refreshRows(); return }
        let o = outline.item(atRow: outline.row(for: sender))
        if let i = o as? Item { i.selected.toggle() }
        if let s = o as? Section {
            // Cocher une catégorie laisse de côté ce qui peut contenir des sauvegardes.
            let group = s.items.contains { $0.bulk } ? s.items.filter { $0.bulk } : []
            let on = !group.isEmpty && !group.allSatisfy { $0.selected }
            s.items.forEach { $0.selected = on && $0.bulk }
        }
        refreshRows()
    }

    @objc private func revealItem(_ sender: NSButton) {
        guard let i = outline.item(atRow: outline.row(for: sender)) as? Item else { return }
        NSWorkspace.shared.activateFileViewerSelecting(i.paths.prefix(5).map { URL(fileURLWithPath: $0) })
    }

    // MARK: Suppression

    @objc private func confirmDelete() {
        let items = chosen
        guard !busy, !items.isEmpty else { return }
        let sum = items.reduce(0) { $0 + $1.size }
        let onlyTrash = items.allSatisfy { $0.category == .trash }
        let hasTrash = items.contains { $0.category == .trash }

        var open = Installed()
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
            open.add(name: a.localizedName ?? "", id: a.bundleIdentifier)
        }
        let running = Set(items.filter { !$0.owner.isEmpty && !$0.owner.hasPrefix("com.apple.") && open.owns($0.owner) }.map { $0.name })

        var text = ""
        if !onlyTrash { text += "La corbeille permet de revenir en arrière, mais l’espace n’est libéré qu’une fois vidée." }
        if hasTrash { text += (text.isEmpty ? "" : "\n\n") + "Le contenu actuel de la corbeille sera effacé définitivement dans tous les cas." }
        if !running.isEmpty { text += "\n\nApps peut-être ouvertes, à quitter d’abord : " + running.sorted().prefix(6).joined(separator: ", ") }
        let review = items.filter { $0.safety == .check }
        if !review.isEmpty { text += "\n\nÀ vérifier, non recréés automatiquement : " + review.prefix(6).map { $0.name }.joined(separator: ", ") + (review.count > 6 ? " et \(review.count - 6) autres" : "") }

        let a = NSAlert()
        a.messageText = "Supprimer \(octets(sum)) ?"
        a.informativeText = text
        if !onlyTrash { a.addButton(withTitle: "Mettre à la corbeille") }
        let hard = a.addButton(withTitle: onlyTrash ? "Vider la corbeille" : "Supprimer définitivement")
        hard.hasDestructiveAction = true
        hard.keyEquivalent = ""
        a.addButton(withTitle: "Annuler").keyEquivalent = "\u{1b}"
        a.beginSheetModal(for: window) { r in
            if onlyTrash { if r == .alertFirstButtonReturn { self.delete(items, permanently: true) } }
            else if r == .alertFirstButtonReturn { self.delete(items, permanently: false) }
            else if r == .alertSecondButtonReturn { self.delete(items, permanently: true) }
        }
    }

    private func delete(_ items: [Item], permanently: Bool) {
        busy = true; deleting = true; updateSelection()
        headline.stringValue = "Suppression en cours"
        let before = disk().free, e = engine
        // La corbeille d'abord, pour ne pas effacer ce qu'on y dépose ensuite.
        let ordered = items.sorted { $0.category == .trash && $1.category != .trash }
        DispatchQueue.global(qos: .userInitiated).async {
            let errors = ordered.flatMap { e.remove($0, permanently: permanently) }
            DispatchQueue.main.async {
                self.busy = false; self.deleting = false
                if self.quitWhenDone && errors.isEmpty { NSApp.terminate(nil); return }
                self.quitWhenDone = false
                let freed = max(0, self.disk().free - before)
                let a = NSAlert()
                a.messageText = permanently ? "\(octets(UInt64(freed))) libérés" : "Éléments mis à la corbeille"
                a.informativeText = (permanently ? "macOS peut mettre quelques minutes à actualiser l’espace libre."
                                                 : "Videz la corbeille pour libérer l’espace.")
                    + (errors.isEmpty ? "" : "\n\nNon supprimés (\(errors.count)) :\n" + errors.prefix(5).joined(separator: "\n"))
                a.beginSheetModal(for: self.window) { _ in self.dropDeleted(items) }
            }
        }
    }

    /// Met la liste à jour sans relancer d'analyse.
    private func dropDeleted(_ items: [Item]) {
        for i in items {
            i.selected = false
            let gone = i.category == .trash
                ? (try? FileManager.default.contentsOfDirectory(atPath: i.paths[0]))?.isEmpty == true
                : !i.paths.contains { FileManager.default.fileExists(atPath: $0) }
            if gone { sections.forEach { s in s.items.removeAll { $0 === i } } }
        }
        sections.removeAll { $0.items.isEmpty }
        outline.reloadData()
        for s in sections where s.category != .info { outline.expandItem(s) }
        updateHeadline(); updateSelection(); refreshDisk()
    }

    // MARK: Liste

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? sections.count : (item as? Section)?.items.count ?? 0
    }
    func outlineView(_ v: NSOutlineView, child i: Int, ofItem item: Any?) -> Any {
        item == nil ? sections[i] : (item as! Section).items[i]
    }
    func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool { item is Section }
    func outlineView(_ v: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { item is Section ? 38 : 44 }

    func outlineView(_ v: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
        let header = item is Section
        let id = NSUserInterfaceItemIdentifier(header ? "header" : "item")
        let row = v.makeView(withIdentifier: id, owner: nil) as? RowView ?? RowView(header: header)
        row.check.target = self; row.check.action = #selector(toggle(_:))
        row.reveal.target = self; row.reveal.action = #selector(revealItem(_:))
        if let s = item as? Section {
            row.title.stringValue = s.category.title
            row.icon.image = NSImage(systemSymbolName: s.category.symbol, accessibilityDescription: nil)
            row.size.stringValue = s.category == .info ? "" : octets(s.size)
            row.reveal.isHidden = true
            row.check.isHidden = s.category == .info
            row.check.allowsMixedState = true
            let n = s.items.filter { $0.selected }.count
            row.check.state = n == 0 ? .off : n == s.items.count ? .on : .mixed
            row.check.setAccessibilityLabel("Tout cocher : " + s.category.title)
        } else if let i = item as? Item {
            row.title.stringValue = i.name; row.title.toolTip = i.paths.joined(separator: "\n")
            row.detail.stringValue = i.detail
            row.size.stringValue = octets(i.size)
            row.badge.stringValue = i.safety == .safe ? "Sans risque" : i.safety == .check ? "À vérifier" : ""
            row.badge.textColor = i.safety == .safe ? .systemGreen : .systemOrange
            row.check.isHidden = i.safety == .info
            row.check.state = i.selected ? .on : .off
            row.check.setAccessibilityLabel(i.name)
            row.reveal.isHidden = i.paths.isEmpty
        }
        return row
    }
}
