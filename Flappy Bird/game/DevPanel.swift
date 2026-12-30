//
//  DevPanel.swift
//  Flappy Bird
//

import SpriteKit

/// The switches in the developer menu, in the order they are shown.
enum DevOption: String, CaseIterable {
    case autopilot
    case invincible
    case movingPipes
    case endgame
    case lateStart
    case boss
    case fixedSeed
    case hitboxes
    case performance

    var label: String {
        switch self {
        case .autopilot: return "AUTOPILOT"
        case .invincible: return "INVINCIBLE"
        case .movingPipes: return "MOVING FROM 0"
        case .endgame: return "ENDGAME"
        case .lateStart: return "START AT 910"
        case .boss: return "START AT 995"
        case .fixedSeed: return "FIXED SEED"
        case .hitboxes: return "HITBOXES"
        case .performance: return "FPS"
        }
    }

    /// Whether rounds played with it are too different to count.
    var changesRound: Bool {
        switch self {
        case .invincible, .movingPipes, .endgame, .lateStart, .boss, .fixedSeed: return true
        // Autopilot rounds are already kept apart.
        case .autopilot, .hitboxes, .performance: return false
        }
    }

    static var available: [DevOption] {
        #if os(watchOS)
        // The last two are drawn by `SKView`, which a watch doesn't have, and
        // there is only room for one of the endgame options.
        return [.autopilot, .invincible, .movingPipes, .lateStart, .fixedSeed]
        #else
        return allCases
        #endif
    }

    private static let buttonPrefix = "dev.toggle."

    var buttonName: String { Self.buttonPrefix + rawValue }

    init?(buttonName: String) {
        guard buttonName.hasPrefix(Self.buttonPrefix) else {
            return nil
        }

        self.init(rawValue: String(buttonName.dropFirst(Self.buttonPrefix.count)))
    }
}

/// What is chosen in the developer menu. Not saved: every launch starts clean.
struct DevOptions {
    /// Only debug builds have the menu.
    static var isAvailable: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    var enabled = Set<DevOption>()

    /// The level that `fixedSeed` plays every round.
    var seed: UInt64 = 123456789

    /// The level of the last round, to play it again.
    var lastSeed: UInt64?

    /// The pipe that rounds start with.
    var startPipe: Int {
        self[.boss] ? 995 : self[.lateStart] ? 910 : 0
    }

    /// Off unless asked for, because the endgame isn't finished. Starting late is only for trying the endgame.
    var hasEndgame: Bool { self[.endgame] || startPipe > 0 }

    var changesRound: Bool { enabled.contains(where: \.changesRound) }

    subscript(option: DevOption) -> Bool {
        get { enabled.contains(option) }
        set {
            if newValue {
                enabled.insert(option)
            } else {
                enabled.remove(option)
            }
        }
    }
}

/// A button on the seed keypad.
enum DevKey: Equatable {
    case digit(UInt64)
    case delete, clear, random, last, done

    /// From left to right, top to bottom.
    static let rows: [[DevKey]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.delete, .digit(0), .clear],
        [.random, .last, .done]
    ]

    var title: String {
        switch self {
        case .digit(let digit): return "\(digit)"
        case .delete: return "DEL"
        case .clear: return "CLEAR"
        case .random: return "RAND"
        case .last: return "LAST"
        case .done: return "DONE"
        }
    }

    private static let buttonPrefix = "dev.key."

    var buttonName: String { Self.buttonPrefix + title }

    init?(buttonName: String) {
        guard let key = Self.rows.joined().first(where: { $0.buttonName == buttonName }) else {
            return nil
        }

        self = key
    }
}

/// The developer menu: a page of switches, or the keypad for the seed.
final class DevPanel: PixelPanel {

    static let openButtonName = "devMenu"
    static let backButtonName = "dev.back"
    static let seedButtonName = "dev.seed"

    enum Page {
        case options, seed
    }

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        static let controlScale: CGFloat = 2
        static let headerY: CGFloat = 30
        static let firstRowY: CGFloat = 76
        static let rowHeight: CGFloat = 44
        static let lastRowY: CGFloat = 32
        /// Extra room above the row with two lines.
        static let seedGap: CGFloat = 0
        static let backX: CGFloat = -88
        static let titleX: CGFloat = -56
        static let toggleX: CGFloat = 72

        static let valueY: CGFloat = 60
        static let firstKeyY: CGFloat = 90
        static let keyHeight: CGFloat = 37
        static let lastKeyY: CGFloat = 28
        #else
        static let controlScale: CGFloat = 1
        static let headerY: CGFloat = 25
        static let firstRowY: CGFloat = 60
        static let rowHeight: CGFloat = 28
        static let lastRowY: CGFloat = 30
        /// Extra room above the row with two lines.
        static let seedGap: CGFloat = 6
        static let backX: CGFloat = -92
        static let titleX: CGFloat = -72
        static let toggleX: CGFloat = 80

        static let valueY: CGFloat = 57
        static let firstKeyY: CGFloat = 92
        static let keyHeight: CGFloat = 41
        static let lastKeyY: CGFloat = 32
        #endif

        static let labelX: CGFloat = -98
        static let keySpacing: CGFloat = 68
    }

    let page: Page

    private var knobs = [DevOption: SKSpriteNode]()
    private var seedLabel: SKSpriteNode?

    /// Everything that can be chosen with a remote or keyboard.
    private(set) var buttons = [SKNode]()

    init(options: DevOptions, page: Page = .options) {
        self.page = page

        switch page {
        case .options:
            // One more row, for the seed.
            super.init(
                height: Layout.firstRowY +
                    CGFloat(DevOption.available.count) * Layout.rowHeight +
                    Layout.seedGap +
                    Layout.lastRowY
            )
            addOptions(options)
        case .seed:
            super.init(
                height: Layout.firstKeyY +
                    CGFloat(DevKey.rows.count - 1) * Layout.keyHeight +
                    Layout.lastKeyY
            )
            addKeypad()
            showSeed(options.seed)
        }

        addHeader(page == .options ? "DEV MENU" : "SEED")
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setToggle(_ option: DevOption, isOn: Bool) {
        let targetX = knobX(isOn: isOn)

        knobs[option]?.run(
            .sequence([
                .moveTo(x: targetX + (isOn ? -6 : 6) * Layout.controlScale, duration: 0.08),
                .moveTo(x: targetX, duration: 0.12)
            ]),
            withKey: "toggle"
        )
    }

    /// Updates the number above the keypad.
    func showSeed(_ seed: UInt64) {
        seedLabel?.removeFromParent()
        seedLabel = addLabel(["\(seed)"], x: 0, y: y(Layout.valueY), anchorX: 0.5)
    }

    /// For small screens, where the controls themselves are hard to hit.
    func controlName(near point: CGPoint) -> String? {
        buttons.first { $0.frame.insetBy(dx: -4, dy: -2).contains(point) }?.name
    }

    // MARK: Nodes

    /// Turns a distance from the top into a position.
    private func y(_ distance: CGFloat) -> CGFloat {
        panelHeight / 2 - distance
    }

    private func knobX(isOn: Bool) -> CGFloat {
        Layout.toggleX + (isOn ? 11 : -11) * Layout.controlScale
    }

    private func addHeader(_ title: String) {
        let position = CGPoint(x: Layout.backX, y: y(Layout.headerY))

        addChild(makeArrow(at: position, scale: Layout.controlScale))
        addLabel([title], x: Layout.titleX, y: position.y)
        addButton(
            Self.backButtonName,
            at: position,
            size: CGSize(width: 30, height: 30) * min(Layout.controlScale, 1.4)
        )
    }

    private func addOptions(_ options: DevOptions) {
        for (index, option) in DevOption.available.enumerated() {
            let rowY = y(Layout.firstRowY + CGFloat(index) * Layout.rowHeight)

            addLabel([option.label], x: Layout.labelX, y: rowY)

            let track = SKSpriteNode.pixelArt("setting-toggle-background")
            track.size *= Layout.controlScale
            track.position = CGPoint(x: Layout.toggleX, y: rowY)
            track.zPosition = 1

            let knob = SKSpriteNode.pixelArt("toggle")
            knob.size *= Layout.controlScale
            knob.position = CGPoint(x: knobX(isOn: options[option]), y: rowY)
            knob.zPosition = 2
            knobs[option] = knob

            [track, knob].forEach(addChild)
            addRowButton(option.buttonName, y: rowY)
        }

        let seedY = y(
            Layout.firstRowY + CGFloat(DevOption.available.count) * Layout.rowHeight +
                Layout.seedGap
        )
        addLabel(["EDIT SEED >", "\(options.seed)"], x: Layout.labelX, y: seedY)
        addRowButton(Self.seedButtonName, y: seedY)
    }

    private func addKeypad() {
        for (rowIndex, row) in DevKey.rows.enumerated() {
            for (column, key) in row.enumerated() {
                let position = CGPoint(
                    x: CGFloat(column - 1) * Layout.keySpacing,
                    y: y(Layout.firstKeyY + CGFloat(rowIndex) * Layout.keyHeight)
                )
                let image = SKSpriteNode.pixelArt("button-blank")
                image.position = position
                image.zPosition = 1
                addChild(image)

                addLabel([key.title], x: position.x, y: position.y, anchorX: 0.5)
                addButton(key.buttonName, at: position, size: image.size)
            }
        }
    }

    /// The whole row can be tapped.
    private func addRowButton(_ name: String, y: CGFloat) {
        addButton(
            name,
            at: CGPoint(x: 0, y: y),
            size: CGSize(width: Self.width - 16, height: Layout.rowHeight - 2)
        )
    }

    private func addButton(_ name: String, at position: CGPoint, size: CGSize) {
        let touchBox = makeTouchBox(named: name, at: position, size: size)
        touchBox.zPosition = 3
        buttons.append(touchBox)
        addChild(touchBox)
    }

    @discardableResult
    private func addLabel(
        _ lines: [String],
        x: CGFloat,
        y: CGFloat,
        anchorX: CGFloat = 0
    ) -> SKSpriteNode {
        PixelText.makeLabel(lines).then {
            $0.anchorPoint.x = anchorX
            $0.position = CGPoint(x: x, y: y)
            $0.zPosition = 2
            addChild($0)
        }
    }
}
