//
//  StatsPanel.swift
//  Flappy Bird
//

import SpriteKit

final class StatsPanel: PixelPanel {

    static let backButtonName = "statsBack"
    static let shareButtonName = "statsShare"

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        static let arrowScale: CGFloat = 2
        static let headerY: CGFloat = 32
        static let firstRowY: CGFloat = 76
        static let rowHeight: CGFloat = 26
        static let lastRowY: CGFloat = 24
        static let backX: CGFloat = -88
        static let titleX: CGFloat = -56
        #else
        static let arrowScale: CGFloat = 1
        static let headerY: CGFloat = 25
        static let firstRowY: CGFloat = 62
        static let rowHeight: CGFloat = 30
        static let lastRowY: CGFloat = 30
        static let backX: CGFloat = -92
        static let titleX: CGFloat = -72
        #endif

        static let labelX: CGFloat = -98
        static let valueX: CGFloat = 98
    }

    private var touchBoxes = [SKSpriteNode]()

    /// The parts that don't belong in a picture of the panel.
    private(set) var controls = [SKNode]()

    /// Everything that can be chosen with a remote or keyboard.
    var buttons: [SKNode] { touchBoxes }

    private let values: [String]

    init(stats: GameStats, bestScore: Int, bestMovingScore: Int) {
        let rows = [
            (localized("BEST SCORE"), "\(bestScore)"),
            (localized("BEST MOVING"), "\(bestMovingScore)"),
            (localized("AVERAGE"), stats.averageText),
            (localized("ROUNDS"), "\(stats.rounds)"),
            (localized("PIPES"), "\(stats.points)"),
            (localized("FLAPS"), "\(stats.flaps)"),
            (localized("TIME"), stats.timeText)
        ]

        values = rows.map(\.1)

        super.init(
            height: Layout.firstRowY +
                CGFloat(rows.count - 1) * Layout.rowHeight +
                Layout.lastRowY
        )

        addHeader()

        for (index, row) in rows.enumerated() {
            addLabel(row.0, x: Layout.labelX, y: rowY(index))
            addLabel(row.1, x: Layout.valueX, y: rowY(index), anchorX: 1)
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// For a row whose score was checked. That can take a moment.
    func showVerified(_ row: Int) {
        let width = PixelText.makeLabel([values[row]]).size.width
        addVerifiedMark(at: CGPoint(x: Layout.valueX - width - 16, y: rowY(row)))
    }

    /// For small screens, where the arrow itself is hard to hit.
    func controlName(near point: CGPoint) -> String? {
        point.x < 0 && point.y > panelHeight / 2 - Layout.firstRowY + 10
            ? Self.backButtonName
            : nil
    }

    private func rowY(_ index: Int) -> CGFloat {
        panelHeight / 2 - Layout.firstRowY - CGFloat(index) * Layout.rowHeight
    }

    private func addHeader() {
        let position = CGPoint(
            x: Layout.backX,
            y: panelHeight / 2 - Layout.headerY
        )

        let arrow = makeArrow(at: position, scale: Layout.arrowScale)
        addChild(arrow)
        controls.append(arrow)
        addLabel(localized("STATS"), x: Layout.titleX, y: position.y)
        addTouchBox(
            named: Self.backButtonName,
            at: position,
            size: CGSize(width: 30, height: 30) * Layout.arrowScale
        )

        guard Platform.canShare else {
            return
        }

        let shareButton = PixelButton(.send)
        shareButton.setScale(1.5)
        shareButton.position = CGPoint(x: -Layout.backX, y: position.y)
        shareButton.zPosition = 1
        addChild(shareButton)
        controls.append(shareButton)
        addTouchBox(
            named: Self.shareButtonName,
            at: shareButton.position,
            size: CGSize(width: 34, height: 34)
        )
    }

    private func addTouchBox(named name: String, at position: CGPoint, size: CGSize) {
        let touchBox = makeTouchBox(named: name, at: position, size: size)
        touchBoxes.append(touchBox)
        addChild(touchBox)
    }

    private func addLabel(_ text: String, x: CGFloat, y: CGFloat, anchorX: CGFloat = 0) {
        addChild(
            PixelText.makeLabel([text]).then {
                $0.anchorPoint.x = anchorX
                $0.position = CGPoint(x: x, y: y)
                $0.zPosition = 1
            }
        )
    }
}
