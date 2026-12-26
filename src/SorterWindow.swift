import AppKit

final class Group { let folder: String; var moves: [Move]; init(_ f: String, _ m: [Move]) { folder = f; moves = m } }

final class SorterWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
                          NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
    private(set) var busy = false
    var whenIdle: (() -> Void)?

    private var source = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    private var destination: URL?
    private var shelves: [Shelf], entries: [Entry] = [], groups: [Group] = []

    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    private let headline = NSTextField(labelWithString: ""), subtitle = NSTextField(labelWithString: "")
    private let table = NSTableView(), outline = NSOutlineView()
    private let nameField = NSTextField(), extField = NSTextField(), wordField = NSTextField()
    private let datePopup = NSPopUpButton()
    private let wallpaperCheck = NSButton(checkboxWithTitle: "Grandes images au format écran", target: nil, action: nil)
    private let undoButton = NSButton(title: "Annuler le dernier rangement", target: nil, action: nil)
    private let sortButton = NSButton(title: "Ranger", target: nil, action: nil)
    private let destButton = NSButton(title: "", target: nil, action: nil)
    private let removeButton = NSButton(title: "Retirer", target: nil, action: nil)
    private let subButton = NSButton(title: "Sous-dossier", target: nil, action: nil)

    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Épure")
    private static let journalURL = folder.appendingPathComponent("dernier-rangement.json")

    override init() {
        shelves = SorterWindow.savedShelves
        super.init()
        build()
    }

    static var savedShelves: [Shelf] {
        UserDefaults.standard.data(forKey: "arborescence").flatMap { try? JSONDecoder().decode([Shelf].self, from: $0) } ?? Shelf.defaults
    }

    static var automatic: Bool {
        get { UserDefaults.standard.bool(forKey: "rangementAutomatique") }
        set { UserDefaults.standard.set(newValue, forKey: "rangementAutomatique") }
    }

    /// Rangement sans fenêtre, demandé par l'utilisateur à chaque ouverture. Les fichiers très récents attendent.
    func sortDownloadsSilently(_ done: @escaping (Int, [String]) -> Void) {
        guard !busy else { return }
        let src = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0], list = shelves, m = mode
        setBusy(true, "Rangement en cours")
        DispatchQueue.global(qos: .utility).async {
            let found = (try? Sorter.read(src, shelves: list)) ?? []
            let moves = Sorter.plan(found.filter { $0.date.timeIntervalSinceNow < -120 }, list, m)
            var n = 0, errors: [String] = []
            if !moves.isEmpty {
                do {
                    try FileManager.default.createDirectory(at: SorterWindow.folder, withIntermediateDirectories: true)
                    let r = Sorter.run(moves, to: src) { try? JSONEncoder().encode($0).write(to: SorterWindow.journalURL, options: .atomic) }
                    n = r.0.steps.count; errors = r.1
                } catch { errors = [error.localizedDescription] }
            }
            DispatchQueue.main.async {
                self.setBusy(false); if self.window.isVisible { self.reload() }
                done(n, errors)
            }
        }
    }

    func show(_ url: URL? = nil) {
        window.makeKeyAndOrderFront(nil)
        if busy { return }
        if let u = url { source = u; destination = nil }
        reload()
    }

    @objc func chooseSource() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Choisir"
        p.message = "Quel dossier voulez-vous ranger ? Rien n’est déplacé avant votre accord."
        guard p.runModal() == .OK, let u = p.url else { return }
        guard Sorter.canSort(u) else { return alert("Ce dossier ne peut pas être rangé", "Il est utilisé par macOS ou par une application.") }
        show(u)
    }

    // MARK: Construction

    private func build() {
        window.title = "Ranger"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.delegate = self
        window.minSize = NSSize(width: 820, height: 560); window.center()
        headline.font = .systemFont(ofSize: 28, weight: .semibold); headline.lineBreakMode = .byTruncatingMiddle
        subtitle.font = .systemFont(ofSize: 13); subtitle.textColor = .secondaryLabelColor
        for f in [headline, subtitle] { f.setContentCompressionResistancePriority(.init(1), for: .horizontal) }

        table.addTableColumn(NSTableColumn(identifier: .init("s"))); table.headerView = nil; table.style = .inset
        table.rowHeight = 26; table.dataSource = self; table.delegate = self; table.backgroundColor = .clear
        let col = NSTableColumn(identifier: .init("m")); outline.addTableColumn(col); outline.outlineTableColumn = col
        outline.headerView = nil; outline.style = .inset; outline.backgroundColor = .clear
        outline.selectionHighlightStyle = .none; outline.dataSource = self; outline.delegate = self
        func scroller(_ v: NSView) -> NSScrollView {
            let s = NSScrollView(); s.documentView = v; s.hasVerticalScroller = true; s.drawsBackground = false
            s.setContentHuggingPriority(.init(1), for: .vertical); return s
        }
        let left = scroller(table), right = scroller(outline)

        func button(_ b: NSButton, _ a: Selector) { b.target = self; b.action = a; b.bezelStyle = .rounded }
        let add = NSButton(title: "Ajouter", target: nil, action: nil), reset = NSButton(title: "Rétablir", target: nil, action: nil)
        button(add, #selector(addShelf)); button(subButton, #selector(addSub)); button(removeButton, #selector(removeShelf)); button(reset, #selector(resetShelves))
        for b in [add, subButton, removeButton, reset] { b.controlSize = .small; b.font = .systemFont(ofSize: 11) }
        button(undoButton, #selector(undoLast)); button(sortButton, #selector(confirmSort)); button(destButton, #selector(chooseDestination))
        DateMode.allCases.forEach { datePopup.addItem(withTitle: $0.title) }
        datePopup.selectItem(at: UserDefaults.standard.integer(forKey: "dates"))
        datePopup.target = self; datePopup.action = #selector(dateChanged)
        wallpaperCheck.target = self; wallpaperCheck.action = #selector(edited)

        func labelled(_ t: String, _ f: NSTextField, _ hint: String) -> NSView {
            let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: 11); l.textColor = .secondaryLabelColor
            f.placeholderString = hint; f.target = self; f.action = #selector(edited); f.delegate = self
            f.cell?.isScrollable = true; f.setAccessibilityLabel(t)
            let s = NSStackView(views: [l, f]); s.orientation = .vertical; s.alignment = .leading; s.spacing = 2
            f.widthAnchor.constraint(equalToConstant: 300).isActive = true
            return s
        }
        let treeTitle = NSTextField(labelWithString: "Arborescence"); treeTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        let editor = NSStackView(views: [treeTitle, left, NSStackView(views: [add, subButton, removeButton, reset]),
                                         labelled("Nom du dossier", nameField, "Ex. Images/Affiches"),
                                         labelled("Types de fichiers", extField, "Ex. jpg, png"),
                                         labelled("Mots-clés dans le nom ou le site d’origine", wordField, "Ex. affiche, poster"), wallpaperCheck])
        editor.orientation = .vertical; editor.alignment = .leading; editor.spacing = 8
        let footer = NSStackView(views: [undoButton, NSView(), destButton, datePopup, sortButton])
        let c = window.contentView!
        for v in [headline, subtitle, editor, right, footer] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(v) }
        NSLayoutConstraint.activate([
            headline.topAnchor.constraint(equalTo: c.topAnchor, constant: 40),
            headline.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 28),
            headline.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -28),
            subtitle.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 4),
            subtitle.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: headline.trailingAnchor),
            editor.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 20),
            editor.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            editor.widthAnchor.constraint(equalToConstant: 300),
            left.widthAnchor.constraint(equalToConstant: 300),
            right.topAnchor.constraint(equalTo: editor.topAnchor),
            right.leadingAnchor.constraint(equalTo: editor.trailingAnchor, constant: 20),
            right.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12),
            right.bottomAnchor.constraint(equalTo: editor.bottomAnchor),
            footer.topAnchor.constraint(equalTo: editor.bottomAnchor, constant: 14),
            footer.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: headline.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -18),
        ])
        table.reloadData(); table.selectRowIndexes([0], byExtendingSelection: false); fillEditor()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !busy }

    private func alert(_ t: String, _ d: String) {
        let a = NSAlert(); a.messageText = t; a.informativeText = d
        a.beginSheetModal(for: window)
    }

    // MARK: Aperçu

    private func setBusy(_ b: Bool, _ text: String = "") {
        busy = b
        if b { headline.stringValue = text }
        refreshButtons()
        if !b { whenIdle?() }
    }

    private func reload() {
        let src = source, list = shelves
        setBusy(true, "Lecture de \(name(src))")
        subtitle.stringValue = src.path
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try Sorter.read(src, shelves: list) }
            DispatchQueue.main.async {
                self.entries = (try? r.get()) ?? []
                self.setBusy(false); self.replan()
                if case .failure(let e) = r { self.alert("Impossible de lire ce dossier", e.localizedDescription) }
            }
        }
    }

    private func name(_ u: URL) -> String { FileManager.default.displayName(atPath: u.path) }
    private var mode: DateMode { DateMode(rawValue: datePopup.indexOfSelectedItem) ?? .none }

    private func replan() {
        let off = Set(groups.flatMap { $0.moves }.filter { !$0.selected }.map { $0.entry.url })
        let moves = Sorter.plan(entries, shelves, mode)
        moves.forEach { if off.contains($0.entry.url) { $0.selected = false } }
        groups = Dictionary(grouping: moves) { $0.folder }.map { Group($0.key, $0.value) }.sorted { $0.folder < $1.folder }
        outline.reloadData()
        if moves.count <= 60 { outline.expandItem(nil, expandChildren: true) }
        headline.stringValue = "Ranger \(name(source))"
        refreshButtons()
    }

    private var chosen: [Move] { groups.flatMap { $0.moves }.filter { $0.selected } }

    private func refreshButtons() {
        let c = chosen
        if !busy {
            subtitle.stringValue = entries.isEmpty ? "Rien à ranger dans ce dossier"
                : "\(c.count) élément\(c.count > 1 ? "s" : "") à ranger, \(octets(c.reduce(0) { $0 + $1.entry.size })). Décochez ce qui doit rester en place."
        }
        sortButton.isEnabled = !busy && !c.isEmpty
        undoButton.isEnabled = !busy && FileManager.default.fileExists(atPath: SorterWindow.journalURL.path)
        destButton.title = destination.map { "Vers : \(name($0))" } ?? "Vers : même dossier"
        for b in [destButton, removeButton, subButton] as [NSControl] { b.isEnabled = !busy }
        datePopup.isEnabled = !busy; table.isEnabled = !busy
        for f in [nameField, extField, wordField] { f.isEnabled = !busy }
    }

    @objc private func dateChanged() { UserDefaults.standard.set(datePopup.indexOfSelectedItem, forKey: "dates"); replan() }

    @objc private func chooseDestination() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Ranger ici"
        p.directoryURL = source
        guard p.runModal() == .OK, let u = p.url else { return }
        guard Sorter.canSort(u) else { return alert("Destination refusée", "Ce dossier est utilisé par macOS ou par une application.") }
        destination = u.standardizedFileURL == source.standardizedFileURL ? nil : u
        refreshButtons()
    }

    // MARK: Arborescence

    private func store() {
        if let d = try? JSONEncoder().encode(shelves) { UserDefaults.standard.set(d, forKey: "arborescence") }
        replan()
    }

    private func fillEditor() {
        let r = table.selectedRow, s = shelves.indices.contains(r) ? shelves[r] : nil
        nameField.stringValue = s?.path ?? ""; extField.stringValue = s?.exts.joined(separator: ", ") ?? ""
        wordField.stringValue = s?.words.joined(separator: ", ") ?? ""; wallpaperCheck.state = s?.wallpaper == true ? .on : .off
    }

    private func list(_ f: NSTextField) -> [String] {
        f.stringValue.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    }

    func controlTextDidEndEditing(_ n: Notification) { edited() }

    @objc private func edited() {
        let r = table.selectedRow
        guard !busy, shelves.indices.contains(r) else { return }
        guard let path = Shelf.clean(nameField.stringValue),
              !shelves.enumerated().contains(where: { $0.offset != r && $0.element.path.lowercased() == path.lowercased() }) else {
            NSSound.beep(); fillEditor(); return
        }
        let exts = list(extField).map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
        let new = Shelf(path: path, exts: exts, words: list(wordField), wallpaper: wallpaperCheck.state == .on)
        guard new != shelves[r] else { return }
        let old = shelves[r].path
        shelves[r] = new
        if old != path { for i in shelves.indices where shelves[i].path.hasPrefix(old + "/") { shelves[i].path = path + shelves[i].path.dropFirst(old.count) } }
        table.reloadData(); table.selectRowIndexes([r], byExtendingSelection: false)
        store()
    }

    private func insert(_ base: String, at i: Int) {
        var p = base, n = 2
        while shelves.contains(where: { $0.path.lowercased() == p.lowercased() }) { p = "\(base) \(n)"; n += 1 }
        shelves.insert(Shelf(path: p), at: i)
        table.reloadData(); table.selectRowIndexes([i], byExtendingSelection: false); table.scrollRowToVisible(i)
        fillEditor(); store(); window.makeFirstResponder(nameField)
    }
    @objc private func addShelf() { window.makeFirstResponder(nil); insert("Nouveau dossier", at: shelves.count) }
    @objc private func addSub() {
        window.makeFirstResponder(nil)
        let r = table.selectedRow; guard shelves.indices.contains(r) else { return }
        insert(shelves[r].path + "/Nouveau dossier", at: r + 1)
    }
    @objc private func removeShelf() {
        let r = table.selectedRow; guard shelves.indices.contains(r), shelves.count > 1 else { return }
        shelves.remove(at: r)
        table.reloadData(); table.selectRowIndexes([min(r, shelves.count - 1)], byExtendingSelection: false); fillEditor(); store()
    }
    @objc private func resetShelves() {
        let a = NSAlert(); a.messageText = "Rétablir l’arborescence d’origine ?"
        a.informativeText = "Vos dossiers personnalisés seront retirés de la liste. Aucun fichier n’est touché."
        a.addButton(withTitle: "Rétablir"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { r in
            guard r == .alertFirstButtonReturn else { return }
            self.shelves = Shelf.defaults
            self.table.reloadData(); self.table.selectRowIndexes([0], byExtendingSelection: false); self.fillEditor(); self.store()
        }
    }

    // MARK: Rangement

    @objc private func confirmSort() {
        window.makeFirstResponder(nil)
        let moves = chosen, root = destination ?? source
        guard !busy, !moves.isEmpty else { return }
        let a = NSAlert(); a.messageText = "Ranger \(moves.count) élément\(moves.count > 1 ? "s" : "") ?"
        a.informativeText = "Ils seront déplacés dans \(root.path). Rien n’est supprimé ni remplacé, et vous pourrez annuler le dernier rangement."
        a.addButton(withTitle: "Ranger"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { r in if r == .alertFirstButtonReturn { self.sort(moves, root) } }
    }

    private func sort(_ moves: [Move], _ root: URL) {
        setBusy(true, "Rangement en cours")
        DispatchQueue.global(qos: .userInitiated).async {
            try? FileManager.default.createDirectory(at: SorterWindow.folder, withIntermediateDirectories: true)
            let (j, errors) = Sorter.run(moves, to: root) { try? JSONEncoder().encode($0).write(to: SorterWindow.journalURL, options: .atomic) }
            DispatchQueue.main.async { self.finished("\(j.steps.count) élément\(j.steps.count > 1 ? "s" : "") rangé\(j.steps.count > 1 ? "s" : "")", errors) }
        }
    }

    @objc private func undoLast() {
        guard !busy, let d = try? Data(contentsOf: SorterWindow.journalURL), let j = try? JSONDecoder().decode(Journal.self, from: d) else { return }
        let a = NSAlert(); a.messageText = "Annuler le dernier rangement ?"
        a.informativeText = "\(j.steps.count) éléments retourneront à leur emplacement d’origine."
        a.addButton(withTitle: "Remettre en place"); a.addButton(withTitle: "Garder le rangement")
        a.beginSheetModal(for: window) { r in
            guard r == .alertFirstButtonReturn else { return }
            self.setBusy(true, "Remise en place")
            DispatchQueue.global(qos: .userInitiated).async {
                let errors = Sorter.undo(j)
                if errors.isEmpty { try? FileManager.default.removeItem(at: SorterWindow.journalURL) }
                DispatchQueue.main.async { self.finished("Rangement annulé", errors) }
            }
        }
    }

    private func finished(_ t: String, _ errors: [String]) {
        setBusy(false); reload()
        alert(t, errors.isEmpty ? "Tout s’est bien passé." : "Non déplacés (\(errors.count)) :\n" + errors.prefix(5).joined(separator: "\n"))
    }

    // MARK: Listes

    func numberOfRows(in t: NSTableView) -> Int { shelves.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("shelf")
        let cell = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
            let c = NSTableCellView(), f = NSTextField(labelWithString: "")
            c.identifier = id; f.lineBreakMode = .byTruncatingTail; f.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(f); c.textField = f
            NSLayoutConstraint.activate([f.centerYAnchor.constraint(equalTo: c.centerYAnchor),
                                         f.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2),
                                         f.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -2)])
            return c
        }()
        let f = cell.textField!
        let parts = shelves[row].path.split(separator: "/")
        // Un sous-dossier s'affiche en retrait s'il suit son parent, sinon avec son chemin complet.
        let parent = parts.dropLast().joined(separator: "/")
        let near = parts.count > 1 && row > 0 && (shelves[row - 1].path == parent || shelves[row - 1].path.hasPrefix(parent + "/"))
        f.stringValue = near ? String(repeating: "     ", count: parts.count - 1) + parts.last! : shelves[row].path.replacingOccurrences(of: "/", with: " › ")
        return cell
    }
    func tableViewSelectionDidChange(_ n: Notification) { if (n.object as? NSTableView) === table { fillEditor() } }

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { i == nil ? groups.count : (i as? Group)?.moves.count ?? 0 }
    func outlineView(_ v: NSOutlineView, child n: Int, ofItem i: Any?) -> Any { i == nil ? groups[n] : (i as! Group).moves[n] }
    func outlineView(_ v: NSOutlineView, isItemExpandable i: Any) -> Bool { i is Group }
    func outlineView(_ v: NSOutlineView, heightOfRowByItem i: Any) -> CGFloat { i is Group ? 34 : 40 }
    private static let day: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateStyle = .medium; return f }()

    func outlineView(_ v: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
        let header = item is Group
        let row = v.makeView(withIdentifier: .init(header ? "header" : "item"), owner: nil) as? RowView ?? RowView(header: header)
        row.check.target = self; row.check.action = #selector(toggle(_:)); row.badge.stringValue = ""
        row.reveal.target = self; row.reveal.action = #selector(revealItem(_:)); row.reveal.isHidden = header
        if let g = item as? Group {
            row.title.stringValue = "\(g.folder.replacingOccurrences(of: "/", with: " › "))  (\(g.moves.count))"
            row.icon.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            row.size.stringValue = octets(g.moves.reduce(0) { $0 + $1.entry.size })
            let n = g.moves.filter { $0.selected }.count
            row.check.allowsMixedState = true; row.check.state = n == 0 ? .off : n == g.moves.count ? .on : .mixed
            row.check.setAccessibilityLabel("Tout cocher : " + g.folder)
        } else if let m = item as? Move {
            row.title.stringValue = m.entry.name; row.title.toolTip = m.entry.name
            row.detail.stringValue = (m.entry.isFolder ? "Dossier, " : "") + "ajouté le " + SorterWindow.day.string(from: m.entry.date)
            row.size.stringValue = octets(m.entry.size); row.check.state = m.selected ? .on : .off
            row.check.setAccessibilityLabel(m.entry.name)
        }
        return row
    }

    @objc private func toggle(_ b: NSButton) {
        let i = outline.item(atRow: outline.row(for: b))
        if !busy {
            if let m = i as? Move { m.selected.toggle() }
            if let g = i as? Group { let on = !g.moves.allSatisfy { $0.selected }; g.moves.forEach { $0.selected = on } }
        }
        outline.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outline.numberOfRows), columnIndexes: [0]); refreshButtons()
    }
    @objc private func revealItem(_ b: NSButton) {
        if let m = outline.item(atRow: outline.row(for: b)) as? Move { NSWorkspace.shared.activateFileViewerSelecting([m.entry.url]) }
    }
}
