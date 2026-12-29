//
//  SettingsPanel.swift
//  FlappyBird
//
//  Created by Thatcher Clough on 3/30/20.
//  Copyright © 2020 Brandon Plank. All rights reserved.
//
import SpriteKit

/// The settings panel. It has a row for each setting and grows to fit them,
/// up to `Layout.rowsPerPage`. Any more go on further pages.
final class SettingsPanel: SKNode {

    static let backButtonName = "settingsBack"
    static let nextPageButtonName = "settingsNextPage"

    private enum Layout {
        static let width: CGFloat = 230

        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        // Fewer, taller rows, with everything touchable at double size.
        static let rowsPerPage = 3
        static let controlScale: CGFloat = 2

        static let headerY: CGFloat = 32
        static let firstRowY: CGFloat = 80
        static let rowHeight: CGFloat = 52
        static let lastRowY: CGFloat = 38

        static let arrowX: CGFloat = 88
        static let labelX: CGFloat = -98
        static let toggleX: CGFloat = 66
        static let versionX: CGFloat = 0
        #else
        static let rowsPerPage = 6
        static let controlScale: CGFloat = 1

        static let headerY: CGFloat = 25
        static let firstRowY: CGFloat = 52
        static let rowHeight: CGFloat = 36
        static let lastRowY: CGFloat = 42

        static let arrowX: CGFloat = 92
        static let labelX: CGFloat = -72
        static let toggleX: CGFloat = 57
        static let versionX: CGFloat = 57
        #endif
    }

    private let panelHeight: CGFloat
    private let rows: [SettingRow]
    private var page = 0

    private var pageCount: Int {
        (rows.count + Layout.rowsPerPage - 1) / Layout.rowsPerPage
    }

    private var visibleRows: [SettingRow] {
        rows.filter { !$0.isHidden }
    }

    init(settings: GameSettings, showing options: [GameSetting] = GameSetting.available) {
        panelHeight = Layout.firstRowY +
            CGFloat(max(min(options.count, Layout.rowsPerPage) - 1, 0)) * Layout.rowHeight +
            Layout.lastRowY

        rows = options.map {
            SettingRow(
                setting: $0,
                isOn: settings[$0],
                labelX: Layout.labelX,
                toggleX: Layout.toggleX,
                controlScale: Layout.controlScale
            )
        }

        super.init()

        addBackground()

        addChild(backButton)
        addChild(backButtonTouchBox)
        addChild(versionLabel)

        for (index, row) in rows.enumerated() {
            row.position.y = panelHeight / 2 - Layout.firstRowY -
                CGFloat(index % Layout.rowsPerPage) * Layout.rowHeight
            row.zPosition = 1
            addChild(row)
        }

        if pageCount > 1 {
            addChild(nextPageButton)
            addChild(nextPageTouchBox)
        }

        showPage(0)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Everything that can be chosen with a remote or keyboard.
    var buttons: [SKNode] {
        visibleRows.map(\.touchBox) +
            [backButtonTouchBox, nextPageTouchBox].filter { $0.parent != nil }
    }

    func showFirstPage() {
        showPage(0)
    }

    /// Goes back to the first page after the last one.
    func showNextPage() {
        showPage((page + 1) % max(pageCount, 1))
    }

    private func showPage(_ newPage: Int) {
        page = newPage

        for (index, row) in rows.enumerated() {
            row.isHidden = index / Layout.rowsPerPage != page
        }
    }

    func setToggle(_ setting: GameSetting, isOn: Bool) {
        rows.first { $0.setting == setting }?.animateToggle(isOn: isOn)
    }

    /// The name of the control nearest to a point, for small screens where
    /// the controls themselves are hard to hit. The whole row counts.
    func controlName(near point: CGPoint) -> String? {
        let headerBottom = panelHeight / 2 - Layout.firstRowY +
            Layout.rowHeight / 2

        if point.y > headerBottom {
            if point.x < -Layout.arrowX / 3 {
                return Self.backButtonName
            }

            return pageCount > 1 && point.x > Layout.arrowX / 3
                ? Self.nextPageButtonName
                : nil
        }

        return visibleRows
            .first { abs($0.position.y - point.y) <= Layout.rowHeight / 2 }?
            .touchBox.name
    }

    // MARK: Nodes

    /// A fixed top and bottom, with the plain middle stretched between them.
    private func addBackground() {
        let top = SKSpriteNode.pixelArt("settings-panel-top")
        let middle = SKSpriteNode.pixelArt("settings-panel-middle")
        let bottom = SKSpriteNode.pixelArt("settings-panel-bottom")

        top.anchorPoint.y = 1
        top.position.y = panelHeight / 2

        bottom.anchorPoint.y = 0
        bottom.position.y = -panelHeight / 2

        middle.anchorPoint.y = 0
        middle.position.y = bottom.position.y + bottom.size.height
        middle.size = CGSize(
            width: Layout.width,
            height: panelHeight - top.size.height - bottom.size.height
        )

        [top, middle, bottom].forEach(addChild)
    }

    private lazy var versionLabel = PixelText.makeLabel([
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    ]).then {
        $0.name = "versionLabel"
        $0.anchorPoint.x = 0.5
        $0.position = CGPoint(x: Layout.versionX, y: panelHeight / 2 - Layout.headerY)
        $0.zPosition = 1
    }

    private(set) lazy var backButton = SKSpriteNode.pixelArt("back-button").then {
        $0.size *= Layout.controlScale
        $0.position = CGPoint(x: -Layout.arrowX, y: panelHeight / 2 - Layout.headerY)
        $0.zPosition = 1
    }

    /// The back arrow, pointing the other way.
    private lazy var nextPageButton = SKSpriteNode.pixelArt("back-button").then {
        $0.size *= Layout.controlScale
        $0.xScale = -1
        $0.position = CGPoint(x: Layout.arrowX, y: panelHeight / 2 - Layout.headerY)
        $0.zPosition = 1
    }

    private lazy var backButtonTouchBox =
        makeTouchBox(named: Self.backButtonName, over: backButton)

    private lazy var nextPageTouchBox =
        makeTouchBox(named: Self.nextPageButtonName, over: nextPageButton)

    private func makeTouchBox(
        named name: String,
        over button: SKNode
    ) -> SKSpriteNode {
        SKSpriteNode(
            color: .clear,
            size: CGSize(width: 30, height: 30) * Layout.controlScale
        ).then {
            $0.name = name
            $0.position = button.position
            $0.zPosition = 2
        }
    }
}

/// A label and an on/off toggle.
private final class SettingRow: SKNode {

    let setting: GameSetting

    /// Invisible, and a little bigger than the toggle it covers.
    let touchBox: SKSpriteNode

    private let knob = SKSpriteNode.pixelArt("toggle")
    private let toggleX: CGFloat
    private let controlScale: CGFloat

    init(
        setting: GameSetting,
        isOn: Bool,
        labelX: CGFloat,
        toggleX: CGFloat,
        controlScale: CGFloat
    ) {
        self.setting = setting
        self.toggleX = toggleX
        self.controlScale = controlScale
        touchBox = SKSpriteNode(
            color: .clear,
            size: CGSize(width: 45, height: 25) * controlScale
        )
        super.init()

        let label = PixelText.makeLabel(setting.label)
        label.position.x = labelX

        let track = SKSpriteNode.pixelArt("setting-toggle-background")
        track.size *= controlScale
        track.position.x = toggleX

        knob.size *= controlScale
        knob.position.x = knobX(isOn: isOn)
        knob.zPosition = 1

        touchBox.name = setting.buttonName
        touchBox.position.x = toggleX
        touchBox.zPosition = 2

        [label, track, knob, touchBox].forEach(addChild)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func knobX(isOn: Bool) -> CGFloat {
        toggleX + (isOn ? 11 : -11) * controlScale
    }

    func animateToggle(isOn: Bool) {
        let targetX = knobX(isOn: isOn)

        knob.run(
            .sequence([
                .moveTo(x: targetX + (isOn ? -6 : 6) * controlScale, duration: 0.08),
                .moveTo(x: targetX, duration: 0.12)
            ]),
            withKey: "toggle"
        )
    }
}

extension GameSetting {
    private static let buttonPrefix = "toggle."

    /// The node name of this setting's toggle.
    var buttonName: String {
        Self.buttonPrefix + rawValue
    }

    init?(buttonName: String) {
        guard buttonName.hasPrefix(Self.buttonPrefix) else {
            return nil
        }

        self.init(rawValue: String(buttonName.dropFirst(Self.buttonPrefix.count)))
    }
}

private extension SKSpriteNode {
    static func pixelArt(_ name: String) -> SKSpriteNode {
        SKSpriteNode(
            texture: Assets.shared.sprites.textureNamed(name).then {
                $0.filteringMode = .nearest
            }
        )
    }
}

private extension CGSize {
    static func * (size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }

    static func *= (size: inout CGSize, scale: CGFloat) {
        size = size * scale
    }
}
