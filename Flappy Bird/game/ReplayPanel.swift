//
//  ReplayPanel.swift
//  Flappy Bird
//

import SpriteKit

/// The list of saved replays, newest first.
final class ReplayPanel: PixelPanel {

    static let backButtonName = "replaysBack"
    static let previousButtonName = "replaysPrevious"
    static let nextButtonName = "replaysNext"

    /// What tapping part of a row does.
    enum RowAction {
        case play(UUID)
        case delete(UUID)

        private static let playPrefix = "replay.play."
        private static let deletePrefix = "replay.delete."

        var buttonName: String {
            switch self {
            case .play(let id): return Self.playPrefix + id.uuidString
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
        static let playX: CGFloat = 46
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
        static let lastRowY: CGFloat = 30

        static let showsTitle = true
        static let labelX: CGFloat = -98
        static let playX: CGFloat = 60
        static let deleteX: CGFloat = 92
        static let backX: CGFloat = -92
        static let previousX: CGFloat = 24
        static let pageX: CGFloat = 58
        static let nextX: CGFloat = 92
        #endif

        static let height = firstRowY +
            CGFloat(rowsPerPage - 1) * rowHeight + lastRowY
    }

    private var replays: [Replay.Summary]
    private var page = 0

    /// The replay whose delete button was tapped once.
    private(set) var pendingDeletion: UUID?

    /// Everything that depends on the page.
    private let content = SKNode()
    private var touchBoxes = [SKSpriteNode]()

    /// PixelText only has English letters.
    private static let dateFormatter = DateFormatter().then {
        $0.locale = Locale(identifier: "en_US_POSIX")
        $0.dateFormat = "MMM d HH:mm"
    }

    private var headerY: CGFloat { panelHeight / 2 - Layout.headerY }

    private var pageCount: Int {
        max((replays.count + Layout.rowsPerPage - 1) / Layout.rowsPerPage, 1)
    }

    private lazy var backTouchBox = makeHeaderTouchBox(
        named: Self.backButtonName,
        x: Layout.backX
    )

    init(replays: [Replay.Summary]) {
        self.replays = replays
        super.init(height: Layout.height)

        addChild(
            makeArrow(
                at: CGPoint(x: Layout.backX, y: headerY),
                scale: Layout.arrowScale
            )
        )
        addChild(backTouchBox)

        if Layout.showsTitle {
            addLabel(["REPLAYS"], at: CGPoint(x: -72, y: headerY), to: self)
        }

        addChild(content)
        showContent()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Everything that can be chosen with a remote or keyboard.
    var buttons: [SKNode] {
        touchBoxes + [backTouchBox]
    }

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

    func update(replays: [Replay.Summary]) {
        self.replays = replays
        pendingDeletion = nil
        page = min(page, pageCount - 1)
        showContent()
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
            addLabel(["NO REPLAYS YET"], at: .zero, to: content, isCentered: true)
        }

        if pageCount > 1 {
            addPageControls()
        }
    }

    private func addRow(_ replay: Replay.Summary, y: CGFloat) {
        let isPending = replay.id == pendingDeletion

        addLabel(
            [
                isPending ? "DELETE?" : "SCORE \(replay.score)",
                Self.dateFormatter.string(from: replay.date)
            ],
            at: CGPoint(x: Layout.labelX, y: y),
            to: content
        )

        // While confirming, the first button cancels.
        addIcon(isPending ? "smallclose" : "smallresume", x: Layout.playX, y: y)
        addIcon(isPending ? "smallconfirm" : "smalltrash", x: Layout.deleteX, y: y)

        let boundary = (Layout.playX + Layout.deleteX) / 2
        let left = -Self.width / 2 + 6
        let height = Layout.rowHeight - 4

        addTouchBox(
            makeTouchBox(
                named: RowAction.play(replay.id).buttonName,
                at: CGPoint(x: (left + boundary) / 2, y: y),
                size: CGSize(width: boundary - left, height: height)
            )
        )
        addTouchBox(
            makeTouchBox(
                named: RowAction.delete(replay.id).buttonName,
                at: CGPoint(x: Layout.deleteX, y: y),
                size: CGSize(width: (Layout.deleteX - boundary) * 2, height: height)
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

    private func addIcon(_ name: String, x: CGFloat, y: CGFloat) {
        content.addChild(
            SKSpriteNode.pixelArt(name).then {
                $0.size *= Layout.iconScale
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
