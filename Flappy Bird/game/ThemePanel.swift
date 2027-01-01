//
//  ThemePanel.swift
//  Flappy Bird
//

import SpriteKit

/// The themes, and the places they come from.
final class ThemePanel: PixelPanel {

    static let openButtonName = "themes"

    private static let prefix = "theme."
    private static let usePrefix = prefix + "use."
    private static let removePrefix = prefix + "remove."

    private enum Button {
        static let back = prefix + "back"
        static let previousPage = prefix + "previousPage"
        static let nextPage = prefix + "nextPage"
        static let sources = prefix + "sources"
        static let add = prefix + "add"
    }

    /// What is left to do for the scene after a button.
    enum Request {
        case close
        /// Ask for the address of a source, and give it to `add`.
        case askAddress
    }

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        static let height: CGFloat = 222
        static let controlScale: CGFloat = 2
        static let headerY: CGFloat = 32
        static let rowsPerPage = 3
        static let firstRowY: CGFloat = 82
        static let rowHeight: CGFloat = 48
        static let arrowX: CGFloat = 88
        #else
        static let height: CGFloat = 290
        static let controlScale: CGFloat = 1
        static let headerY: CGFloat = 25
        static let rowsPerPage = 5
        static let firstRowY: CGFloat = 64
        static let rowHeight: CGFloat = 38
        static let footerY: CGFloat = 32
        static let arrowX: CGFloat = 92
        static let titleX: CGFloat = -72
        static let previousX: CGFloat = 33
        static let pageX: CGFloat = 63
        #endif

        static let sideX: CGFloat = 98
        /// The names of themes, next to their pictures.
        static let nameX: CGFloat = -38
        static let nameWidth: CGFloat = 112
        static let markX: CGFloat = 90
    }

    /// Called with a theme that is ready to use.
    var use: (Theme) -> Void = { _ in }
    /// Called when a theme or source doesn't work.
    var showProblem: (Error) -> Void = { _ in }

    private var entries = [ThemeStore.Entry]()
    private var sources = [ThemeSource]()

    private var isShowingSources = false
    private var page = 0

    /// The theme that is on its way.
    private var loadingID: String?
    private var isAdding = false
    /// The theme that didn't work, on a watch, which has no dialogs.
    private var failedID: String?
    /// The source whose delete button was tapped once.
    private var pendingRemoval: String?

    private let content = SKNode()
    private var work: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?

    /// The empty pictures on this page, by the themes that they are for.
    private var emptyPreviews = [String: SKSpriteNode]()
    private var previewing: Task<Void, Never>?

    /// Everything that can be chosen with a remote or keyboard.
    private(set) var buttons = [SKNode]()

    init() {
        super.init(height: Layout.height)
        addChild(content)

        refreshing = Task { @MainActor [weak self] in
            self?.update()
            let index = self?.entries.firstIndex { $0.id == Theme.current.id } ?? 0
            self?.page = index / Layout.rowsPerPage
            self?.showContent()

            await ThemeStore.shared.refresh()

            guard !Task.isCancelled else {
                return
            }

            self?.update()
            await ThemeStore.shared.checkFiles()

            if !Task.isCancelled {
                self?.update()
            }
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        work?.cancel()
        refreshing?.cancel()
        previewing?.cancel()
    }

    @MainActor
    private func update() {
        entries = ThemeStore.shared.entries
        sources = ThemeStore.shared.sources
        page = min(page, pageCount - 1)
        showContent()
    }

    // MARK: Actions

    static func isButton(_ name: String) -> Bool {
        name.hasPrefix(prefix)
    }

    func press(_ name: String) -> Request? {
        let lastPending = pendingRemoval
        pendingRemoval = nil
        defer { showContent() }

        switch name {
        case Button.back:
            return goBack() ? nil : .close
        case Button.previousPage:
            page = (page + pageCount - 1) % pageCount
        case Button.nextPage:
            page = (page + 1) % pageCount
        case Button.sources:
            isShowingSources = true
            page = 0
        case Button.add:
            return isBusy ? nil : .askAddress
        default:
            guard !isBusy else {
                return nil
            }

            if name.hasPrefix(Self.usePrefix) {
                load(String(name.dropFirst(Self.usePrefix.count)))
            } else if name.hasPrefix(Self.removePrefix) {
                let id = String(name.dropFirst(Self.removePrefix.count))

                if id == lastPending {
                    remove(id)
                } else {
                    pendingRemoval = id
                }
            }
        }

        return nil
    }

    /// Returns false if there is nothing to go back to.
    func goBack() -> Bool {
        guard isShowingSources else {
            return false
        }

        isShowingSources = false
        pendingRemoval = nil
        page = 0
        showContent()
        return true
    }

    private var isBusy: Bool { loadingID != nil || isAdding }

    private func load(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }),
              id != Theme.current.id || entry.hasUpdate else {
            return
        }

        loadingID = id
        failedID = nil

        work = Task { @MainActor [weak self] in
            do {
                let theme = try await ThemeStore.shared.theme(for: entry)
                self?.loadingID = nil

                // The panel may be closed by now.
                if self?.parent != nil {
                    self?.use(theme)
                }
            } catch {
                self?.finish(error)

                // A broken update doesn't take the old version away.
                if self?.parent != nil, id != Theme.current.id,
                   let theme = ThemeStore.installedTheme(id) {
                    self?.use(theme)
                }
            }
        }
    }

    func add(_ source: ThemeSource) {
        isAdding = true
        showContent()

        work = Task { @MainActor [weak self] in
            do {
                try await ThemeStore.shared.add(source)
                self?.isShowingSources = false
                self?.finish(nil)
                self?.showTheme(from: source)
            } catch {
                self?.finish(error)
            }
        }
    }

    @MainActor
    private func finish(_ problem: Error?) {
        #if os(watchOS)
        failedID = problem == nil ? nil : loadingID
        #endif
        loadingID = nil
        isAdding = false
        update()

        if let problem, parent != nil {
            showProblem(problem)
        }
    }

    /// Goes to the page with the first theme of a source, which was just added.
    private func showTheme(from source: ThemeSource) {
        let index = entries.firstIndex {
            $0.folder?.url.absoluteString.hasPrefix(source.url.absoluteString) == true
        }
        page = (index ?? 0) / Layout.rowsPerPage
        showContent()
    }

    private func remove(_ id: String) {
        guard let source = sources.first(where: { $0.id == id }) else {
            return
        }

        Task { @MainActor [weak self] in
            let wasUsed = ThemeStore.shared.remove(source)
            self?.update()

            if wasUsed {
                self?.use(.classic)
            }
        }
    }

    func controlName(near point: CGPoint) -> String? {
        Self.controlName(near: point, in: buttons)
    }

    // MARK: Content

    private var rowCount: Int { isShowingSources ? sources.count : entries.count }

    private var pageCount: Int {
        max((rowCount + Layout.rowsPerPage - 1) / Layout.rowsPerPage, 1)
    }

    private func y(_ distance: CGFloat) -> CGFloat {
        panelHeight / 2 - distance
    }

    private func showContent() {
        content.removeAllChildren()
        buttons = []
        emptyPreviews = [:]

        addHeader()

        let first = page * Layout.rowsPerPage

        for index in first..<max(min(first + Layout.rowsPerPage, rowCount), first) {
            let y = y(Layout.firstRowY + CGFloat(index - first) * Layout.rowHeight)

            if isShowingSources {
                addRow(sources[index], y: y)
            } else {
                addRow(entries[index], y: y)
            }
        }

        #if !os(watchOS)
        addFooter()
        #endif

        loadPreviews()
    }

    /// Only those on this page. They appear one after another.
    private func loadPreviews() {
        previewing?.cancel()

        let missing = entries.filter { emptyPreviews[$0.id] != nil }

        guard !missing.isEmpty else {
            return
        }

        previewing = Task { @MainActor [weak self] in
            await withTaskGroup(of: (String, CGImage?).self) { group in
                for entry in missing {
                    group.addTask { (entry.id, await ThemeStore.shared.loadPreview(of: entry)) }
                }

                for await (id, image) in group {
                    guard !Task.isCancelled else {
                        return
                    }

                    if let image {
                        self?.emptyPreviews[id]?.texture = Self.texture(image)
                        self?.emptyPreviews[id] = nil
                    }
                }
            }
        }
    }

    private func addHeader() {
        addArrow(Button.back, x: -Layout.arrowX)

        #if !os(watchOS)
        addText(
            localized(isShowingSources ? "SOURCES" : "THEMES"),
            x: Layout.titleX,
            y: y(Layout.headerY),
            width: pageCount > 1 ? 92 : 170
        )
        #endif

        guard pageCount > 1 else {
            return
        }

        #if !os(watchOS)
        addArrow(Button.previousPage, x: Layout.previousX)
        addText(
            "\(page + 1)/\(pageCount)",
            x: Layout.pageX,
            y: y(Layout.headerY),
            anchorX: 0.5,
            width: 36
        )
        #endif
        addArrow(Button.nextPage, x: Layout.arrowX, pointsRight: true)
    }

    private func addRow(_ entry: ThemeStore.Entry, y: CGFloat) {
        let isCurrent = entry.id == Theme.current.id
        let details: String?

        if entry.id == loadingID {
            details = localized("LOADING")
        } else if entry.id == failedID {
            details = localized("TRY AGAIN LATER")
        } else if entry.hasUpdate {
            details = localized("UPDATE")
        } else {
            details = entry.manifest.author
        }

        addText(
            Self.short(entry.manifest.name),
            x: Layout.nameX,
            y: details == nil ? y : y + 8,
            width: Layout.nameWidth,
            style: .dark
        )

        if let details {
            addText(Self.short(details), x: Layout.nameX, y: y - 8, width: Layout.nameWidth)
        }

        addPreview(of: entry, y: y)

        if entry.hasUpdate || !entry.isInstalled {
            addIcon(.load, y: y)
        } else if isCurrent {
            addIcon(.confirm, y: y)
        }

        addTouchBox(
            Self.usePrefix + entry.id,
            at: CGPoint(x: 0, y: y),
            size: CGSize(width: Self.width - 14, height: Layout.rowHeight - 2)
        )
    }

    private func addRow(_ source: ThemeSource, y: CGFloat) {
        let isPending = source.id == pendingRemoval

        addText(
            isPending ? localized("DELETE?") : Self.short(source.label),
            x: -Layout.sideX,
            y: y,
            width: 164,
            style: isPending ? .panel : .dark
        )

        guard source != ThemeStore.mainSource else {
            return
        }

        addIcon(isPending ? .confirm : .trash, y: y)
        addTouchBox(
            Self.removePrefix + source.id,
            at: CGPoint(x: Layout.markX, y: y),
            size: CGSize(width: 34, height: Layout.rowHeight - 2)
        )
    }

    /// These come from strangers, and every letter takes time to draw.
    private static func short(_ text: String) -> String {
        let text = text.replacingOccurrences(of: "\n", with: " ")
        return text.count > 40 ? text.prefix(38) + ".." : text
    }

    #if !os(watchOS)
    private func addFooter() {
        let y = -panelHeight / 2 + Layout.footerY

        if isAdding {
            addText(localized("LOADING"), x: 0, y: y, anchorX: 0.5, width: 196)
            return
        }

        if !isShowingSources {
            addTextButton(Button.sources, localized("SOURCES"), x: -Layout.sideX, y: y, anchorX: 0)
        }

        addTextButton(Button.add, localized("ADD"), x: Layout.sideX, y: y, anchorX: 1)
    }

    private func addTextButton(_ name: String, _ text: String, x: CGFloat, y: CGFloat, anchorX: CGFloat) {
        let width = addText("> " + text, x: x, y: y, anchorX: anchorX, width: 94, style: .dark)
        addTouchBox(
            name,
            at: CGPoint(x: x + width * (0.5 - anchorX), y: y),
            size: CGSize(width: width + 12, height: 30)
        )
    }
    #endif

    // MARK: Nodes

    private func addPreview(of entry: ThemeStore.Entry, y: CGFloat) {
        let position = CGPoint(x: ThemePreview.size.width / 2 - Layout.sideX, y: y)

        content.addChild(
            SKSpriteNode(
                color: Theme.color(.panelOutline).color,
                size: CGSize(width: ThemePreview.size.width + 2, height: ThemePreview.size.height + 2)
            ).then {
                $0.position = position
                $0.zPosition = 0.5
            }
        )

        let picture = SKSpriteNode(color: Theme.color(.panelDent).color, size: ThemePreview.size)
        picture.position = position
        picture.zPosition = 1
        content.addChild(picture)

        if let image = MainActor.assumeIsolated({ ThemeStore.shared.preview(of: entry) }) {
            picture.texture = Self.texture(image)
        } else {
            emptyPreviews[entry.id] = picture
        }
    }

    private static func texture(_ image: CGImage) -> SKTexture {
        SKTexture(cgImage: image).then { $0.filteringMode = .linear }
    }

    private func addIcon(_ icon: PixelButton.Icon, y: CGFloat) {
        content.addChild(
            PixelButton(icon).then {
                $0.setScale(1.5)
                $0.position = CGPoint(x: Layout.markX, y: y)
                $0.zPosition = 1
            }
        )
    }

    private func addArrow(_ name: String, x: CGFloat, pointsRight: Bool = false) {
        let position = CGPoint(x: x, y: y(Layout.headerY))
        content.addChild(
            makeArrow(at: position, scale: Layout.controlScale, pointsRight: pointsRight)
        )
        addTouchBox(name, at: position, size: CGSize(width: 30, height: 30) * Layout.controlScale)
    }

    private func addTouchBox(_ name: String, at position: CGPoint, size: CGSize) {
        let touchBox = makeTouchBox(named: name, at: position, size: size)
        buttons.append(touchBox)
        content.addChild(touchBox)
    }

    /// Shrinks to fit. Returns how wide it is.
    @discardableResult
    private func addText(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        anchorX: CGFloat = 0,
        width: CGFloat,
        style: PixelText.Style = .panel
    ) -> CGFloat {
        let label = PixelText.makeLabel([text], style: style)
        label.anchorPoint.x = anchorX
        label.position = CGPoint(x: x, y: y)
        label.zPosition = 1
        label.setScale(min(1, width / label.size.width))
        content.addChild(label)
        return label.size.width
    }
}
