import AppKit

/// 메뉴 막대 앱에도 필드 편집기의 복사·붙여넣기 단축키를 제공한다.
private final class EditorWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let editor = firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "v": editor.paste(nil)
            case "x": editor.cut(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class ShortcutEditor: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private enum Row { case group(String), entry(ShortcutEntry) }

    private let store: ShortcutStore
    private let changed: () -> Void
    private let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 750, height: 510),
                                      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let search = NSSearchField()
    private lazy var scope = NSSegmentedControl(labels: ["전체", "내 목록"], trackingMode: .selectOne,
                                                 target: self, action: #selector(filterChanged))
    private let sidebar = NSTableView()
    private var appNames: [String] = []
    private var activeApp: String?
    private let functions = NSPopUpButton()
    private let formFunction = NSPopUpButton()
    private lazy var selectAll = NSButton(title: "전체 선택", target: self, action: #selector(bulk(_:)))
    private lazy var clearAll = NSButton(title: "전체 해제", target: self, action: #selector(bulk(_:)))
    private var visibleEntries: [ShortcutEntry] = []
    private let table = NSTableView()
    private let form = NSStackView()
    private let fields = ["앱·분류", "동작명", "키 조합"].map { title -> NSTextField in
        let field = NSTextField()
        field.placeholderString = title
        field.setAccessibilityLabel(title)
        return field
    }
    private var editingID: String?
    private var rows: [Row] = []
    private let empty = NSTextField(labelWithString: "")

    init(store: ShortcutStore, changed: @escaping () -> Void) {
        self.store = store
        self.changed = changed
        super.init()
        window.title = "단축키 편집"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 675, height: 390)
        window.center()
        configure()
    }

    func open() {
        if !window.isVisible {
            search.stringValue = ""
            scope.selectedSegment = 0
            form.isHidden = true
            reload()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(form.isHidden ? search : fields[0])
    }

    private func configure() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Broadcast.backgroundBottom.cgColor
        window.contentView = root
        let apps = NSScrollView()
        apps.drawsBackground = false
        apps.hasVerticalScroller = true
        apps.autohidesScrollers = true
        let appColumn = NSTableColumn(identifier: .init("apps"))
        sidebar.addTableColumn(appColumn)
        sidebar.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        sidebar.style = .sourceList
        sidebar.headerView = nil
        sidebar.rowHeight = 32
        sidebar.backgroundColor = .clear
        sidebar.allowsEmptySelection = false
        sidebar.dataSource = self
        sidebar.delegate = self
        sidebar.setAccessibilityLabel("앱·분류")
        apps.documentView = sidebar
        apps.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(apps)
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            apps.widthAnchor.constraint(equalToConstant: 120),
            apps.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            apps.topAnchor.constraint(equalTo: root.topAnchor, constant: 6),
            apps.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: apps.trailingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: apps.topAnchor),
            stack.bottomAnchor.constraint(equalTo: apps.bottomAnchor),
        ])
        let header = TitleBand(title: "단축키 편집", subtitle: nil)
        window.titleVisibility = .hidden
        stack.addArrangedSubview(header)
        search.placeholderString = "검색"
        search.setAccessibilityLabel("단축키 검색")
        search.delegate = self
        search.sendsSearchStringImmediately = true
        scope.selectedSegment = 0
        let plus = icon("plus", "단축키 추가", #selector(add))
        let tools = NSStackView(views: [scope, search, plus])
        stack.addArrangedSubview(tools)
        functions.target = self
        functions.action = #selector(filterChanged)
        functions.setAccessibilityLabel("기능 필터")
        for button in [selectAll, clearAll] {
            button.bezelStyle = .inline
            button.toolTip = "현재 목록에서 " + button.title
        }
        let filters = NSStackView(views: [functions, NSView(), selectAll, clearAll])
        stack.addArrangedSubview(filters)

        form.orientation = .vertical
        form.alignment = .leading
        let inputs = NSStackView(views: fields)
        inputs.distribution = .fillEqually
        for field in fields {
            field.target = self
            field.action = #selector(commit)
        }
        let save = NSButton(title: "저장", target: self, action: #selector(commit))
        let cancel = NSButton(title: "취소", target: self, action: #selector(cancelForm))
        formFunction.addItems(withTitles: Array(Set(ShortcutEntry.catalog.map(\.function))).sorted() + ["기타"])
        formFunction.setAccessibilityLabel("단축키 기능")
        form.addArrangedSubview(inputs)
        form.addArrangedSubview(NSStackView(views: [formFunction, save, cancel]))
        stack.addArrangedSubview(form)
        form.isHidden = true
        inputs.widthAnchor.constraint(equalTo: form.widthAnchor).isActive = true

        let column = NSTableColumn(identifier: .init("shortcut"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 30
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        empty.font = Broadcast.font(Broadcast.bodyFont, 13)
        empty.textColor = Broadcast.dim
        stack.addArrangedSubview(empty)
        stack.addArrangedSubview(scroll)
        for view in [header, tools, filters, form, scroll] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        window.initialFirstResponder = search
    }

    private func icon(_ symbol: String, _ title: String, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    private func reload() {
        let groups = ShortcutEntry.groups(store.entries(selectedOnly: false))
        let names = groups.map { $0.0 }
        if appNames != names {
            appNames = names
            if let activeApp, !names.contains(activeApp) { self.activeApp = nil }
            sidebar.reloadData()
            let index = activeApp.flatMap { names.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            sidebar.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        let available = groups.filter { activeApp == nil || $0.0 == activeApp }.flatMap { $0.1 }
        let options = ["모든 기능"] + Set(available.map(\.function)).sorted()
        if functions.itemTitles != options {
            let previous = functions.titleOfSelectedItem ?? options[0]
            functions.removeAllItems()
            functions.addItems(withTitles: options)
            functions.selectItem(withTitle: options.contains(previous) ? previous : options[0])
        }
        visibleEntries = store.entries(selectedOnly: scope.selectedSegment == 1, query: search.stringValue).filter {
            (activeApp == nil || $0.group == activeApp)
                && (functions.indexOfSelectedItem <= 0 || $0.function == functions.titleOfSelectedItem)
        }
        if activeApp == nil {
            rows = ShortcutEntry.groups(visibleEntries).flatMap { group, items in [.group(group)] + items.map(Row.entry) }
        } else {
            let sections = Dictionary(grouping: visibleEntries, by: \.function)
            rows = sections.keys.sorted().flatMap { key in [.group(key)] + (sections[key] ?? []).map(Row.entry) }
        }
        selectAll.isEnabled = visibleEntries.contains { !store.contains($0) }
        clearAll.isEnabled = visibleEntries.contains(where: store.contains)
        empty.stringValue = search.stringValue.isEmpty ? "표시할 단축키가 없어요" : "검색 결과가 없어요"
        empty.isHidden = !rows.isEmpty
        table.reloadData()
    }

    @objc private func bulk(_ button: NSButton) {
        store.select(visibleEntries, enabled: button === selectAll)
        reload()
        changed()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard notification.object as? NSTableView === sidebar, sidebar.selectedRow >= 0 else { return }
        let index = sidebar.selectedRow - 1
        let next = appNames.indices.contains(index) ? appNames[index] : nil
        guard activeApp != next else { return }
        activeApp = next
        functions.selectItem(at: 0)
        filterChanged()
    }

    @objc private func filterChanged() {
        reload()
        if !rows.isEmpty { table.scrollRowToVisible(0) }
    }
    func controlTextDidChange(_ obj: Notification) { filterChanged() }
    func numberOfRows(in tableView: NSTableView) -> Int { tableView === sidebar ? appNames.count + 1 : rows.count }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { tableView === sidebar }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === sidebar {
            let group = row == 0 ? nil : appNames[row - 1]
            let title = group == "맥·창" ? "맥" : (group ?? "모든 앱")
            let label = NSTextField(labelWithString: title)
            label.font = Broadcast.font(Broadcast.boldFont, 13)
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = title
            let cell = NSTableCellView()
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }
        let line = NSStackView()
        line.distribution = .fill
        line.spacing = 7
        line.edgeInsets = NSEdgeInsets(top: 0, left: 5, bottom: 0, right: 6)
        switch rows[row] {
        case .group(let title):
            let heading = NSTextField(labelWithString: title)
            heading.font = Broadcast.font(Broadcast.boldFont, 12)
            heading.textColor = Broadcast.teal
            line.addArrangedSubview(heading)
            line.addArrangedSubview(NSView())
        case .entry(let entry):
            let check = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            check.widthAnchor.constraint(equalToConstant: 20).isActive = true
            check.identifier = .init(entry.id)
            check.state = store.contains(entry) ? .on : .off
            check.contentTintColor = Broadcast.neon
            check.setAccessibilityLabel(entry.name + " 카드에 표시")
            let title = NSTextField(labelWithString: entry.name)
            title.font = Broadcast.font(Broadcast.bodyFont, 14)
            title.lineBreakMode = .byTruncatingTail
            title.setContentHuggingPriority(.defaultLow, for: .horizontal)
            title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            title.toolTip = entry.hint ?? entry.name
            let keys = NSTextField(labelWithString: entry.keys)
            keys.font = .systemFont(ofSize: 13, weight: .semibold)
            keys.textColor = Broadcast.text
            keys.lineBreakMode = .byTruncatingTail
            keys.toolTip = entry.keys
            keys.alignment = .left
            keys.widthAnchor.constraint(equalToConstant: 120).isActive = true
            for view in [check, title, keys] as [NSView] { line.addArrangedSubview(view) }
            line.toolTip = entry.hint
            let actions = NSStackView()
            actions.spacing = 4
            actions.widthAnchor.constraint(equalToConstant: 56).isActive = true
            line.addArrangedSubview(actions)
            if entry.isCustom {
                let edit = icon("pencil", "수정", #selector(edit(_:)))
                let trash = icon("trash", "삭제", #selector(deleteEntry(_:)))
                for button in [edit, trash] {
                    button.identifier = .init(entry.id)
                    actions.addArrangedSubview(button)
                }
            }
        }
        return line
    }

    private func entry(for button: NSButton) -> ShortcutEntry? {
        let row = table.row(for: button)
        guard rows.indices.contains(row), case let .entry(entry) = rows[row],
              entry.id == button.identifier?.rawValue else { return nil }
        return entry
    }

    @objc private func toggle(_ sender: NSButton) {
        guard let entry = entry(for: sender) else { return }
        store.select(entry, enabled: sender.state == .on)
        reload()
        changed()
    }
    @objc private func add() { showForm(nil) }
    @objc private func edit(_ sender: NSButton) {
        if let entry = entry(for: sender) { showForm(entry) }
    }
    private func showForm(_ entry: ShortcutEntry?) {
        editingID = entry?.id
        for (field, value) in zip(fields, [entry?.group ?? activeApp, entry?.name, entry?.keys]) {
            field.stringValue = value ?? ""
        }
        formFunction.selectItem(withTitle: entry?.function ?? (functions.indexOfSelectedItem > 0 ? functions.titleOfSelectedItem : nil) ?? "기타")
        form.isHidden = false
        window.makeFirstResponder(fields[0])
    }
    @objc private func cancelForm() {
        form.isHidden = true
        editingID = nil
        window.makeFirstResponder(search)
    }
    @objc private func commit() {
        if let blank = fields.first(where: { $0.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            window.makeFirstResponder(blank)
            return
        }
        guard store.put(id: editingID, group: fields[0].stringValue, name: fields[1].stringValue,
                        keys: fields[2].stringValue, feature: formFunction.titleOfSelectedItem) else { return }
        cancelForm()
        reload()
        changed()
    }
    @objc private func deleteEntry(_ sender: NSButton) {
        guard let entry = entry(for: sender) else { return }
        if editingID == entry.id { cancelForm() }
        store.remove(entry)
        reload()
        changed()
    }
}
