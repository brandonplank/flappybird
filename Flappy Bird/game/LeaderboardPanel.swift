//
//  LeaderboardPanel.swift
//  Flappy Bird
//

import SpriteKit

/// The best scores of everyone, and what they were played with.
final class LeaderboardPanel: PixelPanel {

    static let openButtonName = "leaderboard"
    static let backButtonName = "leaderboardBack"
    static let filtersButtonName = "leaderboardFilters"
    static let resetButtonName = "leaderboardReset"
    static let windowButtonName = "leaderboardWindow"
    static let previousPageButtonName = "leaderboardPreviousPage"
    static let nextPageButtonName = "leaderboardNextPage"
    static let playerButtonName = "leaderboardPlayer"
    private static let entryPrefix = "leaderboard.watch."
    private static let optionPrefix = "leaderboard.filter."

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        // No room for pages and times. The first few of all time are there.
        static let rowsPerPage = 4
        static let arrowScale: CGFloat = 2
        static let headerY: CGFloat = 32
        static let backX: CGFloat = -88
        static let filtersY = headerY
        static let firstRowY: CGFloat = 72
        static let rowHeight: CGFloat = 36
        static let firstOptionY: CGFloat = 74
        static let optionHeight: CGFloat = 30
        static let footerY: CGFloat = 24
        static let height: CGFloat = 284
        #else
        static let rowsPerPage = 7
        static let arrowScale: CGFloat = 1
        static let headerY: CGFloat = 25
        static let backX: CGFloat = -92
        static let titleX: CGFloat = -72
        static let filtersY: CGFloat = 54
        static let firstRowY: CGFloat = 86
        static let rowHeight: CGFloat = 36
        static let firstOptionY: CGFloat = 76
        static let optionHeight: CGFloat = 36
        static let footerY: CGFloat = 25
        static let previousPageX: CGFloat = 24
        static let pageX: CGFloat = 58
        static let height: CGFloat = 398
        #endif

        static let nextPageX = -backX
        static let rankX: CGFloat = -104
        static let scoreX: CGFloat = 104
    }

    private enum State {
        case loading
        case message([String])
        case ranking(Leaderboard.Ranking)
    }

    /// Whether the filters are there instead of the scores.
    private(set) var isShowingFilters = false
    private var lastFilter = Leaderboard.Filter()

    private var page = 0
    private var state = State.loading

    /// Whether the watch asks to tap again, to delete the player.
    private(set) var isConfirmingDeletion = false

    private var loading: Task<Void, Never>?

    /// While a replay is on its way. Everything else keeps working.
    private var isOpeningReplay = false

    /// While the server is asked for a new name, for example.
    var isChangingPlayer = false {
        didSet { showContent() }
    }

    private let content = SKNode()
    private(set) var buttons = [SKNode]()

    init() {
        super.init(height: Layout.height)
        addChild(content)
        reload()

        // The scores don't wait for it.
        Task { @MainActor [weak self] in
            await Leaderboard.shared.updatePlayer()
            self?.showContent()
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loading?.cancel()
    }

    // MARK: Actions

    func reload() {
        page = 0
        isConfirmingDeletion = false
        isOpeningReplay = false
        state = .loading
        showContent()
        loading?.cancel()

        loading = Task { @MainActor [weak self] in
            let state: State

            do {
                let ranking = try await Leaderboard.shared.ranking()
                state = ranking.entries.isEmpty
                    ? .message([localized("NO SCORES YET")])
                    : .ranking(ranking)
            } catch {
                state = .message([Self.text(for: error)])
            }

            guard let self, !Task.isCancelled else {
                return
            }

            self.state = state
            self.showContent()
        }
    }

    private static func text(for error: Error) -> String {
        switch error as? Leaderboard.Failure {
        case .notOfficial: return localized("UPDATE THE GAME")
        case .offline: return localized("NO CONNECTION")
        default: return localized("TRY AGAIN LATER")
        }
    }

    func showNextWindow() {
        Leaderboard.onMain { $0.window = $0.window.next }
        reload()
    }

    func showFilters() {
        lastFilter = Leaderboard.onMain { $0.filter }
        isConfirmingDeletion = false
        isShowingFilters = true
        showContent()
    }

    /// Goes back to the scores.
    func hideFilters() {
        isShowingFilters = false

        // Without a connection, it's a way to try again.
        if case .ranking = state, lastFilter == Leaderboard.onMain({ $0.filter }) {
            showContent()
        } else {
            reload()
        }
    }

    func resetFilters() {
        Leaderboard.onMain { $0.filter = .init() }
        showContent()
    }

    func changeFilter(_ option: Leaderboard.Filter.Option) {
        Leaderboard.onMain { $0.filter.change(option) }
        showContent()
    }

    func filterOption(buttonName: String) -> Leaderboard.Filter.Option? {
        guard buttonName.hasPrefix(Self.optionPrefix) else {
            return nil
        }

        return .init(rawValue: String(buttonName.dropFirst(Self.optionPrefix.count)))
    }

    func turnPage(by offset: Int) {
        page = (page + offset + pageCount) % pageCount
        showContent()
    }

    func setOpeningReplay(_ isOpening: Bool) {
        removeAction(forKey: "problem")
        isOpeningReplay = isOpening
        showContent()
    }

    /// Says for a moment why there's no replay, and goes back to the scores.
    func showReplayProblem(_ error: Error) {
        isOpeningReplay = false
        showContent(problem: Self.text(for: error))
        run(
            .sequence([
                .wait(forDuration: 2),
                .run { [weak self] in self?.showContent() }
            ]),
            withKey: "problem"
        )
    }

    func askToDelete() {
        isConfirmingDeletion = true
        showContent()
    }

    /// After the name changed.
    func showPlayer() {
        isConfirmingDeletion = false
        showContent()
    }

    /// The score whose row was tapped.
    func entry(buttonName: String) -> Leaderboard.Entry? {
        guard buttonName.hasPrefix(Self.entryPrefix), case .ranking(let ranking) = state else {
            return nil
        }

        let id = Int(buttonName.dropFirst(Self.entryPrefix.count))
        return (ranking.entries + [ranking.you].compactMap { $0 }).first { $0.score_id == id }
    }

    /// The name of the control nearest to a point, for small screens where the
    /// controls themselves are hard to hit.
    func controlName(near point: CGPoint) -> String? {
        func distance(_ button: SKNode) -> CGFloat {
            hypot(
                max(abs(point.x - button.position.x) - button.frame.width / 2, 0),
                max(abs(point.y - button.position.y) - button.frame.height / 2, 0)
            )
        }

        return buttons
            .min { distance($0) < distance($1) }
            .flatMap { distance($0) < 15 ? $0.name : nil }
    }

    // MARK: Content

    private var pageCount: Int {
        guard case .ranking(let ranking) = state else {
            return 1
        }

        return max((ranking.entries.count + Layout.rowsPerPage - 1) / Layout.rowsPerPage, 1)
    }

    private func y(_ distance: CGFloat) -> CGFloat {
        panelHeight / 2 - distance
    }

    private func showContent(problem: String? = nil) {
        content.removeAllChildren()
        buttons = []

        addArrow(Self.backButtonName, x: Layout.backX, y: y(Layout.headerY))

        #if !os(watchOS)
        addText(
            localized(isShowingFilters ? "FILTERS" : "LEADERBOARD"),
            x: Layout.titleX,
            y: y(Layout.headerY),
            width: 170
        )
        #endif

        guard !isShowingFilters else {
            addOptions()
            return
        }

        addFilterButtons()

        if let problem {
            addMessage([problem])
        } else if isOpeningReplay {
            addMessage([localized("LOADING")])
        } else {
            switch state {
            case .loading:
                addMessage([localized("LOADING")])
            case .message(let lines):
                addMessage(lines)
            case .ranking(let ranking):
                addEntries(ranking)
            }
        }

        addFooter()
    }

    /// The time on the left, and the filters on the right.
    private func addFilterButtons() {
        let (filter, window) = Leaderboard.onMain { ($0.filter, $0.window) }
        let y = y(Layout.filtersY)
        let count = filter.count
        let title = localized("FILTERS") + (count > 0 ? ": \(count)" : "")

        addTextButton(
            Self.filtersButtonName,
            title,
            x: Layout.scoreX,
            y: y,
            anchorX: 1,
            style: count > 0 ? .dark : .panel
        )

        #if !os(watchOS)
        addTextButton(Self.windowButtonName, window.label, x: Layout.rankX, y: y)
        #endif
    }

    private func addOptions() {
        let filter = Leaderboard.onMain { $0.filter }

        for (index, option) in Leaderboard.Filter.Option.allCases.enumerated() {
            let y = y(Layout.firstOptionY + CGFloat(index) * Layout.optionHeight)
            let value = filter.value(of: option)
            let style: PixelText.Style = value == nil ? .panel : .dark

            let width = addText(
                "> " + (value ?? localized("ANY")),
                x: Layout.scoreX,
                y: y,
                anchorX: 1,
                width: 96,
                style: style
            )
            addText(
                option.label,
                x: Layout.rankX,
                y: y,
                width: Layout.scoreX - Layout.rankX - width - 10,
                style: style
            )
            addTouchBox(
                Self.optionPrefix + option.rawValue,
                at: CGPoint(x: 0, y: y),
                size: CGSize(width: Self.width - 12, height: Layout.optionHeight - 2)
            )
        }

        if filter.count > 0 {
            addTextButton(
                Self.resetButtonName,
                localized("RESET"),
                x: Layout.rankX,
                y: -panelHeight / 2 + Layout.footerY,
                style: .dark
            )
        }
    }

    private func addMessage(_ lines: [String]) {
        let middle = Layout.firstRowY + CGFloat(Layout.rowsPerPage - 1) * Layout.rowHeight / 2

        for (index, line) in lines.enumerated() {
            addText(line, x: 0, y: y(middle + CGFloat(index) * 20), anchorX: 0.5, width: 208)
        }
    }

    private func addEntries(_ ranking: Leaderboard.Ranking) {
        let entries = ranking.entries.dropFirst(page * Layout.rowsPerPage).prefix(Layout.rowsPerPage)

        var rows = entries.enumerated().map { (row: $0.offset, entry: $0.element) }

        // Always there, below the others.
        if let you = ranking.you, !entries.contains(where: { $0.score_id == you.score_id }) {
            rows.append((Layout.rowsPerPage, you))
        }

        let tags = rows.map { makeTags(Leaderboard.Mode(id: $0.entry.mode)?.tags ?? []) }
        // All the same size, so that the longest ones fit.
        let widest = tags.map(\.width).max() ?? 0
        let scale = min(0.8, (Layout.scoreX - Layout.rankX) / max(widest, 1))

        for (row, tags) in zip(rows, tags) {
            addEntry(row.entry, row: row.row, isYou: row.entry.score_id == ranking.you?.score_id)

            tags.node.setScale(scale)
            tags.node.position = CGPoint(
                x: Layout.rankX,
                y: y(Layout.firstRowY + CGFloat(row.row) * Layout.rowHeight) - 8
            )
            content.addChild(tags.node)
        }
    }

    private func addEntry(_ entry: Leaderboard.Entry, row: Int, isYou: Bool) {
        let y = y(Layout.firstRowY + CGFloat(row) * Layout.rowHeight)
        let style: PixelText.Style = isYou ? .dark : .panel

        // The tags are below the name.
        let nameY = y + 8
        let rankWidth = addText("\(entry.rank)", x: Layout.rankX, y: nameY, style: style)
        let scoreWidth = addText(
            "\(entry.score)",
            x: Layout.scoreX,
            y: nameY,
            anchorX: 1,
            style: style
        )
        let nameX = Layout.rankX + max(rankWidth, 22) + 10

        addText(
            entry.name,
            x: nameX,
            y: nameY,
            width: Layout.scoreX - scoreWidth - 10 - nameX,
            style: style
        )
        addTouchBox(
            Self.entryPrefix + "\(entry.score_id)",
            at: CGPoint(x: 0, y: y),
            size: CGSize(width: Self.width - 12, height: Layout.rowHeight - 1)
        )
    }

    private func addFooter() {
        let y = -panelHeight / 2 + Layout.footerY
        let (player, ban) = Leaderboard.onMain { ($0.playerName, $0.ban) }
        let text: String

        if isChangingPlayer {
            text = localized("LOADING")
        } else if isConfirmingDeletion {
            text = localized("DELETE?")
        } else if ban != nil {
            text = localized("BANNED")
        } else {
            text = player ?? localized("JOIN")
        }

        let maxWidth: CGFloat = pageCount > 1 ? 104 : 200
        let width = addText("> " + text, x: Layout.rankX, y: y, width: maxWidth, style: .dark)
        addTouchBox(
            Self.playerButtonName,
            at: CGPoint(x: Layout.rankX + width / 2, y: y),
            size: CGSize(width: width + 10, height: 28)
        )

        #if !os(watchOS)
        if pageCount > 1 {
            addArrow(Self.previousPageButtonName, x: Layout.previousPageX, y: y)
            addText("\(page + 1)/\(pageCount)", x: Layout.pageX, y: y, anchorX: 0.5)
            addArrow(Self.nextPageButtonName, x: Layout.nextPageX, y: y, pointsRight: true)
        }
        #endif
    }

    // MARK: Parts

    private func addArrow(_ name: String, x: CGFloat, y: CGFloat, pointsRight: Bool = false) {
        let position = CGPoint(x: x, y: y)
        content.addChild(
            makeArrow(at: position, scale: Layout.arrowScale, pointsRight: pointsRight)
        )
        addTouchBox(
            name,
            at: position,
            size: CGSize(width: 30, height: 30) * min(Layout.arrowScale, 1.4)
        )
    }

    /// The first one is the physics, which every score has.
    private func makeTags(_ tags: [String]) -> (node: SKNode, width: CGFloat) {
        let node = SKNode()
        node.zPosition = 1
        var end: CGFloat = 0

        for (index, tag) in tags.enumerated() {
            let label = PixelText.makeLabel([tag], style: .tag)
            let box = SKSpriteNode(
                color: index == 0 ? Self.tagColor : Self.optionTagColor,
                size: CGSize(width: label.size.width + 8, height: 16)
            )
            box.anchorPoint.x = 0
            box.position.x = end
            label.position = CGPoint(x: end + 4, y: 0)
            label.zPosition = 1
            [box, label].forEach(node.addChild)
            end += box.size.width + 4
        }

        return (node, max(end - 4, 0))
    }

    private static let tagColor = SKColor(red: 0.66, green: 0.49, blue: 0.37, alpha: 1)
    private static let optionTagColor = SKColor(red: 0.32, green: 0.23, blue: 0.28, alpha: 1)

    /// With an arrow in front, like everything that changes when it's tapped.
    private func addTextButton(
        _ name: String,
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        anchorX: CGFloat = 0,
        style: PixelText.Style = .panel
    ) {
        let width = addText("> " + text, x: x, y: y, anchorX: anchorX, width: 98, style: style)
        addTouchBox(
            name,
            at: CGPoint(x: x + width * (0.5 - anchorX), y: y),
            size: CGSize(width: width + 12, height: 28)
        )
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
        width: CGFloat = .infinity,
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
