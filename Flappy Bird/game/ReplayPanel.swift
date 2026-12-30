//
//  ReplayPanel.swift
//  Flappy Bird
//

import SpriteKit

/// The list of saved replays: favorites, then the rest, newest first.
final class ReplayPanel: PixelPanel {

    static let backButtonName = "replaysBack"
    static let previousButtonName = "replaysPrevious"
    static let nextButtonName = "replaysNext"
    static let importButtonName = "replaysImport"

    /// What tapping part of a row does.
    enum RowAction {
        case play(UUID)
        case favorite(UUID)
        case delete(UUID)

        private static let playPrefix = "replay.play."
        private static let favoritePrefix = "replay.favorite."
        private static let deletePrefix = "replay.delete."

        var buttonName: String {
            switch self {
            case .play(let id): return Self.playPrefix + id.uuidString
            case .favorite(let id): return Self.favoritePrefix + id.uuidString
            case .delete(let id): return Self.deletePrefix + id.uuidString
            }
        }

        init?(buttonName: String) {
            func id(after prefix: String) -> UUID? {
                buttonName.hasPrefix(prefix)
                    ? UUID(uuidString: String(buttonName.dropFirst(prefix.count)))
                    : nil
            }

            if let id = id(after: Self.playPrefix) {
                self = .play(id)
            } else if let id = id(after: Self.favoritePrefix) {
                self = .favorite(id)
            } else if let id = id(after: Self.deletePrefix) {
                self = .delete(id)
            } else {
                return nil
            }
        }
    }

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        static let rowsPerPage = 3
        static let arrowScale: CGFloat = 2
        static let iconScale: CGFloat = 2.5

        static let headerY: CGFloat = 32
        static let firstRowY: CGFloat = 80
        static let rowHeight: CGFloat = 52
        static let lastRowY: CGFloat = 38

        static let showsTitle = false
        static let labelX: CGFloat = -104
        // No room for a play button: tapping the text plays.
        static let playX: CGFloat? = nil
        static let favoriteX: CGFloat = 46
        static let deleteX: CGFloat = 90
        static let backX: CGFloat = -88
        static let previousX: CGFloat = 0
        static let pageX: CGFloat = 44
        static let nextX: CGFloat = 88
        #else
        static let rowsPerPage = 6
        static let arrowScale: CGFloat = 1
        static let iconScale: CGFloat = 1.5

        static let headerY: CGFloat = 25
        static let firstRowY: CGFloat = 60
        static let rowHeight: CGFloat = 36
        /// Includes the import button, where there is one.
        static let lastRowY: CGFloat = Platform.canShare ? 62 : 30
        static let importY: CGFloat = 25

        static let showsTitle = true
        static let labelX: CGFloat = -104
        static let playX: CGFloat? = 28
        static let favoriteX: CGFloat = 60
        static let deleteX: CGFloat = 92
        static let backX: CGFloat = -92
        static let previousX: CGFloat = 24
        static let pageX: CGFloat = 58
        static let nextX: CGFloat = 92
        #endif

        static let height = firstRowY +
            CGFloat(rowsPerPage - 1) * rowHeight + lastRowY
    }

    private var replays = [Replay.Summary]()
    private var isLoading = true
    /// The ones whose scores are being checked.
    private var checking = Set<UUID>()
    private var page = 0

    /// The replay whose delete button was tapped once.
    private(set) var pendingDeletion: UUID?

    /// Everything that depends on the page.
    private let content = SKNode()
    private var touchBoxes = [SKSpriteNode]()

    private static let dateFormatter = DateFormatter().then {
        $0.locale = Localization.locale
        // Always the same calendar and 24 hours, which the format is made for.
        $0.calendar = Calendar(identifier: .gregorian)
        $0.dateFormat = localized("MMM d HH:mm")
    }

    private var headerY: CGFloat { panelHeight / 2 - Layout.headerY }

    private var pageCount: Int {
        max((replays.count + Layout.rowsPerPage - 1) / Layout.rowsPerPage, 1)
    }

    private lazy var backTouchBox = makeHeaderTouchBox(
        named: Self.backButtonName,
        x: Layout.backX
    )

    /// Call `show` once the replays are there.
    init() {
        super.init(height: Layout.height)

        addChild(
            makeArrow(
                at: CGPoint(x: Layout.backX, y: headerY),
                scale: Layout.arrowScale
            )
        )
        addChild(backTouchBox)

        if Layout.showsTitle {
            addLabel([localized("REPLAYS")], at: CGPoint(x: -72, y: headerY), to: self)
        }

        #if !os(watchOS)
        if Platform.canShare {
            addImportButton()
        }
        #endif

        addChild(content)
        showContent()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ replays: [Replay.Summary]) {
        self.replays = replays.filter(\.isFavorite) + replays.filter { !$0.isFavorite }
        isLoading = false
        showContent()
    }

    /// Everything that can be chosen with a remote or keyboard.
    var buttons: [SKNode] {
        touchBoxes + [backTouchBox] + [importTouchBox].compactMap { $0 }
    }

    private(set) var importTouchBox: SKSpriteNode?

    #if !os(watchOS)
    /// An icon and its label, centered at the bottom.
    private func addImportButton() {
        let y = -panelHeight / 2 + Layout.importY
        let iconSize = 16 * Layout.iconScale
        let gap: CGFloat = 8

        let label = PixelText.makeLabel([localized("IMPORT")])
        let width = iconSize + gap + label.size.width

        let icon = PixelButton(.load)
        icon.setScale(Layout.iconScale)
        icon.position = CGPoint(x: (iconSize - width) / 2, y: y)
        label.position = CGPoint(x: width / 2 - label.size.width, y: y)

        let touchBox = makeTouchBox(
            named: Self.importButtonName,
            at: CGPoint(x: 0, y: y),
            size: CGSize(width: width + 16, height: 30)
        )
        importTouchBox = touchBox

        [icon, label].forEach { $0.zPosition = 1 }
        [icon, label, touchBox].forEach(addChild)
    }
    #endif

    func turnPage(by offset: Int) {
        page = (page + offset + pageCount) % pageCount
        pendingDeletion = nil
        showContent()
    }

    /// Asks to confirm deleting a replay, or stops asking.
    func setPendingDeletion(_ id: UUID?) {
        pendingDeletion = id
        showContent()
    }

    func remove(_ id: UUID) {
        replays.removeAll { $0.id == id }
        pendingDeletion = nil
        page = min(page, pageCount - 1)
        showContent()
    }

    /// Favorites only move to the top the next time the list is opened, so
    /// that rows don't jump around under your finger.
    func toggleFavorite(_ id: UUID) -> Bool {
        guard let index = replays.firstIndex(where: { $0.id == id }) else {
            return false
        }

        replays[index].isFavorite.toggle()
        pendingDeletion = nil
        showContent()
        return replays[index].isFavorite
    }

    /// The name of the control nearest to a point, for small screens where
    /// the controls themselves are hard to hit.
    func controlName(near point: CGPoint) -> String? {
        let headerBottom = panelHeight / 2 - Layout.firstRowY +
            Layout.rowHeight / 2

        let isInHeader = point.y > headerBottom

        return buttons
            .filter { ($0.position.y > headerBottom) == isInHeader }
            .filter {
                isInHeader || abs($0.position.y - point.y) <= Layout.rowHeight / 2
            }
            .min { distance(from: point, to: $0) < distance(from: point, to: $1) }
            .flatMap { distance(from: point, to: $0) < 25 ? $0.name : nil }
    }

    private func distance(from point: CGPoint, to button: SKNode) -> CGFloat {
        max(abs(point.x - button.position.x) - button.frame.width / 2, 0)
    }

    // MARK: Content

    private func showContent() {
        content.removeAllChildren()
        touchBoxes = []

        let first = page * Layout.rowsPerPage

        for (index, replay) in replays.dropFirst(first)
            .prefix(Layout.rowsPerPage).enumerated() {
            addRow(
                replay,
                y: panelHeight / 2 - Layout.firstRowY -
                    CGFloat(index) * Layout.rowHeight
            )
        }

        if replays.isEmpty {
            addLabel([localized(isLoading ? "LOADING" : "NO REPLAYS YET")], at: .zero, to: content, isCentered: true)
        }

        if pageCount > 1 {
            addPageControls()
        }
    }

    /// Short enough to leave room for a big score.
    private static func title(of replay: Replay.Summary) -> String {
        guard !replay.isImported else {
            return localized("FRIEND")
        }

        switch (replay.category, replay.isAutopilot) {
        case (.still, false): return localized("SCORE")
        case (.still, true): return localized("AUTO")
        case (.moving, false): return localized("MOVING")
        case (.moving, true): return localized("AUTO-M")
        }
    }

    private func addRow(_ replay: Replay.Summary, y: CGFloat) {
        let isPending = replay.id == pendingDeletion
        let score = (Layout.playX == nil ? "> " : "") + 
            "\(Self.title(of: replay)) \(replay.score)"

        addLabel(
            [
                isPending ? localized("DELETE?") : score,
                Self.dateFormatter.string(from: replay.date)
            ],
            at: CGPoint(x: Layout.labelX, y: y),
            to: content
        )

        let isVerified = ReplayStore.shared.isVerified(replay.id)

        if isVerified == nil, checking.insert(replay.id).inserted {
            ReplayStore.shared.check(replay.id) { [weak self] isVerified in
                if isVerified {
                    self?.showContent()
                }
            }
        }

        if !isPending, isVerified == true {
            content.addVerifiedMark(
                at: CGPoint(
                    x: Layout.labelX + PixelText.makeLabel([score]).size.width + 3,
                    y: y + PixelText.makeLabel([score, score]).size.height / 4
                )
            )
        }

        if isPending {
            addIcon(.close, x: Layout.favoriteX, y: y)
            addIcon(.confirm, x: Layout.deleteX, y: y)
        } else {
            if let playX = Layout.playX {
                addIcon(.resume, x: playX, y: y)
            }

            addIcon(
                .star,
                tint: replay.isFavorite ? PixelButton.starOnColor : PixelButton.starOffColor,
                x: Layout.favoriteX,
                y: y
            )
            addIcon(.trash, x: Layout.deleteX, y: y)
        }

        // The rest of the row, left of the last two buttons, plays.
        let buttonWidth = Layout.deleteX - Layout.favoriteX
        let left = -Self.width / 2 + 6
        let right = Layout.favoriteX - buttonWidth / 2

        addRowTouchBox(.play(replay.id), from: left, to: right, y: y)
        addRowTouchBox(.favorite(replay.id), from: right, to: right + buttonWidth, y: y)
        addRowTouchBox(
            .delete(replay.id),
            from: right + buttonWidth,
            to: right + buttonWidth * 2,
            y: y
        )
    }

    private func addRowTouchBox(
        _ action: RowAction,
        from left: CGFloat,
        to right: CGFloat,
        y: CGFloat
    ) {
        addTouchBox(
            makeTouchBox(
                named: action.buttonName,
                at: CGPoint(x: (left + right) / 2, y: y),
                size: CGSize(width: right - left, height: Layout.rowHeight - 4)
            )
        )
    }

    private func addPageControls() {
        content.addChild(
            makeArrow(
                at: CGPoint(x: Layout.previousX, y: headerY),
                scale: Layout.arrowScale
            )
        )
        content.addChild(
            makeArrow(
                at: CGPoint(x: Layout.nextX, y: headerY),
                scale: Layout.arrowScale,
                pointsRight: true
            )
        )
        addLabel(
            ["\(page + 1)/\(pageCount)"],
            at: CGPoint(x: Layout.pageX, y: headerY),
            to: content,
            isCentered: true
        )

        addTouchBox(makeHeaderTouchBox(named: Self.previousButtonName, x: Layout.previousX))
        addTouchBox(makeHeaderTouchBox(named: Self.nextButtonName, x: Layout.nextX))
    }

    private func addTouchBox(_ touchBox: SKSpriteNode) {
        touchBoxes.append(touchBox)
        content.addChild(touchBox)
    }

    private func makeHeaderTouchBox(named name: String, x: CGFloat) -> SKSpriteNode {
        makeTouchBox(
            named: name,
            at: CGPoint(x: x, y: headerY),
            size: CGSize(width: 30, height: 30) * min(Layout.arrowScale, 1.4)
        )
    }

    private func addIcon(
        _ icon: PixelButton.Icon,
        tint: SKColor? = nil,
        x: CGFloat,
        y: CGFloat
    ) {
        content.addChild(
            PixelButton(icon, tint: tint).then {
                $0.setScale(Layout.iconScale)
                $0.position = CGPoint(x: x, y: y)
                $0.zPosition = 1
            }
        )
    }

    private func addLabel(
        _ lines: [String],
        at position: CGPoint,
        to parent: SKNode,
        isCentered: Bool = false
    ) {
        parent.addChild(
            PixelText.makeLabel(lines).then {
                $0.position = position
                $0.zPosition = 1
                if isCentered { $0.anchorPoint.x = 0.5 }
            }
        )
    }
}
