//
//  LeaderboardPanel.swift
//  Flappy Bird
//

import SpriteKit

/// The best scores of everyone, one board at a time.
final class LeaderboardPanel: PixelPanel {

    static let openButtonName = "leaderboard"
    static let backButtonName = "leaderboardBack"
    static let previousBoardButtonName = "leaderboardPreviousBoard"
    static let nextBoardButtonName = "leaderboardNextBoard"
    static let windowButtonName = "leaderboardWindow"
    static let previousPageButtonName = "leaderboardPreviousPage"
    static let nextPageButtonName = "leaderboardNextPage"
    static let playerButtonName = "leaderboardPlayer"
    private static let entryPrefix = "leaderboard.watch."

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        // No room for pages and times. The first few of all time are there.
        static let rowsPerPage = 4
        static let arrowScale: CGFloat = 2
        static let headerY: CGFloat = 32
        static let backX: CGFloat = -88
        static let boardY: CGFloat = 74
        static let boardArrowY = headerY
        static let previousBoardX: CGFloat = 20
        static let firstRowY: CGFloat = 110
        static let rowHeight: CGFloat = 25
        static let footerY: CGFloat = 26
        static let height: CGFloat = 270
        #else
        static let rowsPerPage = 7
        static let arrowScale: CGFloat = 1
        static let headerY: CGFloat = 25
        static let backX: CGFloat = -92
        static let titleX: CGFloat = -72
        static let boardY: CGFloat = 62
        static let boardArrowY = boardY
        static let previousBoardX: CGFloat = -92
        static let windowY: CGFloat = 92
        static let firstRowY: CGFloat = 120
        static let rowHeight: CGFloat = 23
        static let footerY: CGFloat = 25
        static let previousPageX: CGFloat = 24
        static let pageX: CGFloat = 58
        static let height: CGFloat = 346
        #endif

        static let nextBoardX = -backX
        static let nextPageX = -backX
        static let rankX: CGFloat = -104
        static let scoreX: CGFloat = 104
    }

    private enum State {
        case loading
        case message([String])
        case ranking(Leaderboard.Ranking)
    }

    /// The one that fits the settings, or the last round. It comes first if the
    /// server doesn't feature it.
    private let ownBoardID: String

    private var boards = [Leaderboard.Board]()
    private var boardIndex = 0
    private var window = Leaderboard.Window.all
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

    init(ownBoardID: String) {
        self.ownBoardID = ownBoardID
        super.init(height: Layout.height)
        addChild(content)
        showContent()
        reload()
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

        loading = Task { @MainActor [weak self, ownBoardID, window] in
            let leaderboard = Leaderboard.shared
            let state: State

            do {
                if self?.boards.isEmpty == true {
                    var boards = try await leaderboard.featuredBoards()

                    if !boards.contains(where: { $0.id == ownBoardID }) {
                        boards.insert(.init(id: ownBoardID, name: nil, group: nil), at: 0)
                    }

                    self?.boards = boards
                    self?.boardIndex = boards.firstIndex { $0.id == ownBoardID } ?? 0

                    // The scores don't wait for it.
                    Task { @MainActor in
                        await leaderboard.updatePlayer()
                        self?.showContent()
                    }
                }

                guard let self, !Task.isCancelled else {
                    return
                }

                let ranking = try await leaderboard.ranking(
                    of: self.boards[self.boardIndex],
                    window
                )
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

    func changeBoard(by offset: Int) {
        // Without a connection, it's a way to try again.
        if !boards.isEmpty {
            boardIndex = (boardIndex + offset + boards.count) % boards.count
        }

        reload()
    }

    func showNextWindow() {
        window = window.next
        reload()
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
        addText(localized("LEADERBOARD"), x: Layout.titleX, y: y(Layout.headerY), width: 170)
        #endif

        addBoard()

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

    private func addBoard() {
        let y = y(Layout.boardArrowY)
        addArrow(Self.previousBoardButtonName, x: Layout.previousBoardX, y: y)
        addArrow(Self.nextBoardButtonName, x: Layout.nextBoardX, y: y, pointsRight: true)

        if boards.indices.contains(boardIndex) {
            let label = PixelText.makeLabel(boards[boardIndex].title, style: .dark)
            label.position = CGPoint(x: 0, y: self.y(Layout.boardY))
            label.anchorPoint.x = 0.5
            label.setScale(min(1, 156 / label.size.width))
            label.zPosition = 1
            content.addChild(label)
        }

        #if !os(watchOS)
        let position = CGPoint(x: 0, y: self.y(Layout.windowY))
        let width = addText("> " + window.label, x: 0, y: position.y, anchorX: 0.5)
        addTouchBox(
            Self.windowButtonName,
            at: position,
            size: CGSize(width: width + 20, height: 24)
        )
        #endif
    }

    private func addMessage(_ lines: [String]) {
        let middle = Layout.firstRowY + CGFloat(Layout.rowsPerPage - 1) * Layout.rowHeight / 2

        for (index, line) in lines.enumerated() {
            addText(line, x: 0, y: y(middle + CGFloat(index) * 20), anchorX: 0.5, width: 208)
        }
    }

    private func addEntries(_ ranking: Leaderboard.Ranking) {
        let entries = ranking.entries.dropFirst(page * Layout.rowsPerPage).prefix(Layout.rowsPerPage)

        for (index, entry) in entries.enumerated() {
            addEntry(entry, row: index, isYou: entry.score_id == ranking.you?.score_id)
        }

        // Always there, below the others.
        if let you = ranking.you, !entries.contains(where: { $0.score_id == you.score_id }) {
            addEntry(you, row: Layout.rowsPerPage, isYou: true)
        }
    }

    private func addEntry(_ entry: Leaderboard.Entry, row: Int, isYou: Bool) {
        let y = y(Layout.firstRowY + CGFloat(row) * Layout.rowHeight)
        let style: PixelText.Style = isYou ? .dark : .panel

        let rankWidth = addText("\(entry.rank)", x: Layout.rankX, y: y, style: style)
        let scoreWidth = addText("\(entry.score)", x: Layout.scoreX, y: y, anchorX: 1, style: style)
        let nameX = Layout.rankX + max(rankWidth, 22) + 10

        addText(
            entry.name,
            x: nameX,
            y: y,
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
