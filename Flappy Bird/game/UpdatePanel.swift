//
//  UpdatePanel.swift
//  Flappy Bird
//

import SpriteKit

/// Tells about a newer version of the game.
final class UpdatePanel: PixelPanel {

    static let backButtonName = "updateBack"
    private static let actionPrefix = "update."

    enum Action: String, CaseIterable {
        case update, later, skip, never

        var label: String {
            switch self {
            case .update: return localized("UPDATE")
            case .later: return localized("REMIND ME LATER")
            case .skip: return localized("SKIP THIS VERSION")
            case .never: return localized("DON'T SHOW AGAIN")
            }
        }

        static var available: [Action] {
            allCases.filter { $0 != .update || Platform.canOpenLinks }
        }
    }

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        static let headerY: CGFloat = 25
        static let versionY: CGFloat = 74
        static let currentY: CGFloat = 106
        static let firstRowY: CGFloat = 150
        static let rowHeight: CGFloat = 36
        static let lastRowY: CGFloat = 32

        static let backX: CGFloat = -92
        static let titleX: CGFloat = -72
        static let labelX: CGFloat = -98
    }

    let version: String

    /// Everything that can be chosen with a remote or keyboard.
    private(set) var buttons = [SKNode]()

    init(version: String) {
        self.version = version

        let actions = Action.available
        super.init(
            height: Layout.firstRowY +
                CGFloat(actions.count - 1) * Layout.rowHeight +
                Layout.lastRowY
        )

        // First, so that it's what a key chooses that was meant for the menu.
        let arrow = CGPoint(x: Layout.backX, y: y(Layout.headerY))
        addChild(makeArrow(at: arrow, scale: 1))
        addButton(Self.backButtonName, at: arrow, size: CGSize(width: 30, height: 30))

        for (index, action) in actions.enumerated() {
            let y = y(Layout.firstRowY + CGFloat(index) * Layout.rowHeight)

            addLabel(
                "> " + action.label,
                x: Layout.labelX,
                y: y,
                width: -2 * Layout.labelX,
                style: index == 0 ? .dark : .panel
            )
            addButton(
                Self.actionPrefix + action.rawValue,
                at: CGPoint(x: 0, y: y),
                size: CGSize(width: Self.width - 12, height: Layout.rowHeight - 2)
            )
        }

        addLabel(localized("NEW VERSION"), x: Layout.titleX, y: arrow.y, width: 172)
        addLabel(version, x: 0, y: y(Layout.versionY), anchorX: 0.5, scale: 2, style: .dark)
        addLabel(
            localized("YOU HAVE %@", UpdateCheck.currentVersion),
            x: 0,
            y: y(Layout.currentY),
            anchorX: 0.5
        )
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func action(buttonName: String) -> Action? {
        guard buttonName.hasPrefix(actionPrefix) else {
            return nil
        }

        return Action(rawValue: String(buttonName.dropFirst(actionPrefix.count)))
    }

    private func y(_ distance: CGFloat) -> CGFloat {
        panelHeight / 2 - distance
    }

    private func addButton(_ name: String, at position: CGPoint, size: CGSize) {
        let touchBox = makeTouchBox(named: name, at: position, size: size)
        buttons.append(touchBox)
        addChild(touchBox)
    }

    /// Shrinks to fit.
    private func addLabel(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        anchorX: CGFloat = 0,
        width: CGFloat = 208,
        scale: CGFloat = 1,
        style: PixelText.Style = .panel
    ) {
        let label = PixelText.makeLabel([text], style: style)
        label.anchorPoint.x = anchorX
        label.position = CGPoint(x: x, y: y)
        label.zPosition = 1
        label.setScale(min(scale, width / label.size.width))
        addChild(label)
    }
}
