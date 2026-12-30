//
//  SettingsPanel.swift
//  FlappyBird
//
//  Created by Thatcher Clough on 3/30/20.
//  Copyright © 2020 Brandon Plank. All rights reserved.
//
import SpriteKit

/// The settings panel. Each section has its own page, as long as its rows. A
/// watch fills its few rows before going to the next page instead, and only
/// starts a new one for the challenge settings.
final class SettingsPanel: PixelPanel {

    static let backButtonName = "settingsBack"
    static let previousPageButtonName = "settingsPreviousPage"
    static let nextPageButtonName = "settingsNextPage"
    static let replaysButtonName = "replays"
    static let statsButtonName = "stats"
    static let closeInfoButtonName = "settingsInfoClose"

    #if os(watchOS)
    /// Left of this, a tap on a row opens its tooltip.
    static let infoMaxX: CGFloat = 27
    #endif

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        // Fewer, taller rows, with everything touchable at double size.
        static let rowsPerPage = 3
        static let controlScale: CGFloat = 2

        static let headerY: CGFloat = 32
        static let firstRowY: CGFloat = 80
        static let rowHeight: CGFloat = 52
        static let tallRowHeight = rowHeight
        static let lastRowY: CGFloat = 38

        static let arrowX: CGFloat = 88
        static let labelX: CGFloat = -98
        static let toggleX: CGFloat = 66
        static let infoX: CGFloat = 13
        static let infoScale: CGFloat = 1.5
        #else
        static let rowsPerPage = 8
        static let controlScale: CGFloat = 1

        static let headerY: CGFloat = 25
        static let firstRowY: CGFloat = 62
        static let rowHeight: CGFloat = 32
        /// For labels with two lines. Accents need a bit more room.
        static let tallRowHeight: CGFloat = Localization.language == "en" ? 40 : 43
        static let lastRowY: CGFloat = 35

        static let arrowX: CGFloat = 92
        static let labelX: CGFloat = -72
        static let toggleX: CGFloat = 57
        static let infoX: CGFloat = -92
        static let infoScale: CGFloat = 1

        static let titleX: CGFloat = -72
        static let previousX: CGFloat = 33
        static let pageX: CGFloat = 63
        /// From the bottom of the first page, which is a bit longer for it.
        static let versionY: CGFloat = 20
        static let versionHeight: CGFloat = 16
        #endif
    }

    private let rows: [PanelRow]
    /// The page that each row is on.
    private let rowPages: [Int]
    private let pageHeights: [CGFloat]
    private var page = 0

    private var pageCount: Int { pageHeights.count }

    private var visibleRows: [PanelRow] {
        rows.filter { !$0.isHidden }
    }

    /// - Parameter showsLinks: Whether a watch gets the rows that lead to the
    ///   replays and stats.
    init(
        settings: GameSettings,
        showing options: [GameSetting] = GameSetting.available,
        showsLinks: Bool = true
    ) {
        var rows: [PanelRow] = options.map {
            SettingRow(
                setting: $0,
                isOn: settings[$0],
                choice: settings.choiceLabel(for: $0),
                labelX: Layout.labelX,
                toggleX: Layout.toggleX,
                infoX: Layout.infoX,
                infoScale: Layout.infoScale,
                controlScale: Layout.controlScale
            )
        }

        // A watch has no room for these buttons outside of the panel.
        #if os(watchOS)
        rows = (!showsLinks ? [] : [
            (localizedLines("WATCH\nREPLAYS"), Self.replaysButtonName),
            (localizedLines("STATS"), Self.statsButtonName),
            (localizedLines("LEADERBOARD"), LeaderboardPanel.openButtonName)
        ]).filter {
            $0.1 != LeaderboardPanel.openButtonName || Leaderboard.isConfigured
        }.map {
            LinkRow(
                label: $0.0,
                buttonName: $0.1,
                labelX: Layout.labelX,
                iconX: Layout.toggleX
            )
        } + rows
        #endif

        self.rows = rows
        let pages = Self.pages(of: rows)
        let offsets = Self.rowOffsets(rows, pages: pages)
        rowPages = pages
        pageHeights = (0...(pages.last ?? 0)).map { page in
            let lastOffset = pages.lastIndex(of: page).map { offsets[$0] } ?? 0
            let height = Layout.firstRowY + lastOffset + Layout.lastRowY
            #if os(watchOS)
            return height
            #else
            return page == 0 ? height + Layout.versionHeight : height
            #endif
        }

        super.init(height: pageHeights.max() ?? 0)

        addChild(backButton)
        addChild(backButtonTouchBox)
        addChild(header)
        addChild(versionLabel)

        for (row, offset) in zip(rows, offsets) {
            row.position.y = panelHeight / 2 - Layout.firstRowY - offset
            row.zPosition = 1
            addChild(row)
        }

        if pageCount > 1 {
            addChild(nextPageButton)
            addChild(nextPageTouchBox)

            #if !os(watchOS)
            addChild(previousPageButton)
            addChild(previousPageTouchBox)
            #endif
        }

        setLeaderboardLink(isOn: Leaderboard.isOn)
        showPage(0)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func pages(of rows: [PanelRow]) -> [Int] {
        var pages = [Int]()
        var rowsOnPage = 0

        for (index, row) in rows.enumerated() {
            let isNewSection = index > 0 && startsPage(row, after: rows[index - 1])

            if isNewSection || rowsOnPage == Layout.rowsPerPage {
                pages.append(pages[index - 1] + 1)
                rowsOnPage = 1
            } else {
                pages.append(pages.last ?? 0)
                rowsOnPage += 1
            }
        }

        return pages
    }

    private static func startsPage(_ row: PanelRow, after previous: PanelRow) -> Bool {
        #if os(watchOS)
        return (row.section == .challenge) != (previous.section == .challenge)
        #else
        return row.section != previous.section
        #endif
    }

    /// How far each row is below the first one on its page.
    private static func rowOffsets(_ rows: [PanelRow], pages: [Int]) -> [CGFloat] {
        var offsets = [CGFloat]()

        for (index, row) in rows.enumerated() {
            if index == 0 || pages[index] != pages[index - 1] {
                offsets.append(0)
            } else {
                offsets.append(
                    offsets[index - 1] +
                        (height(of: rows[index - 1]) + height(of: row)) / 2
                )
            }
        }

        return offsets
    }

    private static func height(of row: PanelRow) -> CGFloat {
        row.lineCount > 1 ? Layout.tallRowHeight : Layout.rowHeight
    }

    /// Everything that can be chosen with a remote or keyboard.
    var buttons: [SKNode] {
        if let tooltip {
            return [tooltip.touchBox]
        }

        return visibleRows.flatMap(\.buttons) +
            [backButtonTouchBox, previousPageTouchBox, nextPageTouchBox].filter { $0.parent != nil }
    }

    func showFirstPage() {
        showPage(0)
    }

    /// Goes back to the first page after the last one.
    func showNextPage() {
        showPage((page + 1) % max(pageCount, 1))
    }

    func showPreviousPage() {
        showPage((page + pageCount - 1) % max(pageCount, 1))
    }

    private func showPage(_ newPage: Int) {
        hideInfo()
        page = newPage

        for (row, rowPage) in zip(rows, rowPages) {
            row.isHidden = rowPage != page
        }

        showHeader()
        setVisibleHeight(pageHeights[page])
    }

    func setToggle(_ setting: GameSetting, isOn: Bool) {
        rows.lazy
            .compactMap { $0 as? SettingRow }
            .first { $0.setting == setting }?
            .animateToggle(isOn: isOn)
    }

    /// Fades the row that leads to the leaderboard, on a watch.
    func setLeaderboardLink(isOn: Bool) {
        rows.first { $0 is LinkRow && $0.buttonName(atX: 0) == LeaderboardPanel.openButtonName }?
            .alpha = isOn ? 1 : 0.3
    }

    func setChoice(_ setting: GameSetting, to choice: String) {
        rows.lazy
            .compactMap { $0 as? SettingRow }
            .first { $0.setting == setting }?
            .showChoice(choice)
    }

    // MARK: Tooltips

    private var tooltip: Tooltip?

    var isShowingInfo: Bool {
        tooltip != nil
    }

    func showInfo(for setting: GameSetting) {
        hideInfo()

        guard let row = rows.lazy
            .compactMap({ $0 as? SettingRow })
            .first(where: { $0.setting == setting }) else {
            return
        }

        let tooltip = Tooltip(
            text: setting.details,
            target: CGPoint(x: Layout.infoX, y: row.position.y),
            gap: 9 * Layout.infoScale,
            in: CGRect(
                x: -PixelPanel.width / 2 + 6,
                y: panelHeight / 2 - pageHeights[page],
                width: PixelPanel.width - 12,
                height: pageHeights[page]
            ),
            buttonName: Self.closeInfoButtonName
        )
        tooltip.zPosition = 10
        addChild(tooltip)
        addChild(tooltipBackdrop)
        self.tooltip = tooltip
    }

    func hideInfo() {
        tooltip?.removeFromParent()
        tooltip = nil
        tooltipBackdrop.removeFromParent()
    }

    /// Fills the screen, so that a tap anywhere closes the tooltip.
    private lazy var tooltipBackdrop = makeTouchBox(
        named: Self.closeInfoButtonName,
        at: .zero,
        size: CGSize(width: 10_000, height: 10_000)
    ).then {
        $0.zPosition = 9
    }

    /// The name of the control nearest to a point, for small screens where
    /// the controls themselves are hard to hit. The whole row counts.
    func controlName(near point: CGPoint) -> String? {
        if isShowingInfo {
            return Self.closeInfoButtonName
        }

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
            .buttonName(atX: point.x)
    }

    // MARK: Nodes

    private lazy var versionLabel = PixelText.makeLabel([
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    ]).then {
        $0.name = "versionLabel"
        $0.anchorPoint.x = 0.5
        #if os(watchOS)
        $0.position.y = panelHeight / 2 - Layout.headerY
        #else
        $0.position.y = panelHeight / 2 - pageHeights[0] + Layout.versionY
        #endif
        $0.zPosition = 1
    }

    /// The title and number of the page.
    private let header = SKNode()

    private func showHeader() {
        header.removeAllChildren()

        let section = visibleRows.first?.section
        let y = panelHeight / 2 - Layout.headerY

        func add(_ text: String, x: CGFloat, anchorX: CGFloat) {
            header.addChild(
                PixelText.makeLabel([text]).then {
                    $0.anchorPoint.x = anchorX
                    $0.position = CGPoint(x: x, y: y)
                    $0.zPosition = 1
                }
            )
        }

        #if os(watchOS)
        // The other pages mix sections.
        versionLabel.isHidden = section == .challenge

        if section == .challenge {
            add(GameSetting.Section.challenge.title, x: 0, anchorX: 0.5)
        }
        #else
        versionLabel.isHidden = page != 0
        section.map { add($0.title, x: Layout.titleX, anchorX: 0) }

        if pageCount > 1 {
            add("\(page + 1)/\(pageCount)", x: Layout.pageX, anchorX: 0.5)
        }
        #endif
    }

    private(set) lazy var backButton = makeArrow(
        at: CGPoint(x: -Layout.arrowX, y: panelHeight / 2 - Layout.headerY),
        scale: Layout.controlScale
    )

    private lazy var previousPageButton = makeArrow(
        at: CGPoint(x: previousPageX, y: panelHeight / 2 - Layout.headerY),
        scale: Layout.controlScale
    )

    private var previousPageX: CGFloat {
        #if os(watchOS)
        return 0
        #else
        return Layout.previousX
        #endif
    }

    private lazy var nextPageButton = makeArrow(
        at: CGPoint(x: Layout.arrowX, y: panelHeight / 2 - Layout.headerY),
        scale: Layout.controlScale,
        pointsRight: true
    )

    private lazy var backButtonTouchBox =
        makeTouchBox(named: Self.backButtonName, over: backButton)

    /// Not on a watch, which has no room for it.
    private lazy var previousPageTouchBox =
        makeTouchBox(named: Self.previousPageButtonName, over: previousPageButton)

    private lazy var nextPageTouchBox =
        makeTouchBox(named: Self.nextPageButtonName, over: nextPageButton)

    private func makeTouchBox(
        named name: String,
        over button: SKNode
    ) -> SKSpriteNode {
        makeTouchBox(
            named: name,
            at: button.position,
            size: CGSize(width: 30, height: 30) * Layout.controlScale
        )
    }
}

/// A row with one thing to tap.
private class PanelRow: SKNode {

    /// Invisible, and a little bigger than the control it covers.
    let touchBox: SKSpriteNode
    let lineCount: Int

    init(
        lineCount: Int,
        touchSize: CGSize,
        touchX: CGFloat,
        buttonName: String
    ) {
        self.lineCount = lineCount
        touchBox = SKSpriteNode(color: .clear, size: touchSize)
        super.init()

        touchBox.name = buttonName
        touchBox.position.x = touchX
        touchBox.zPosition = 2
        addChild(touchBox)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var buttons: [SKNode] { [touchBox] }

    /// Nil for links.
    var section: GameSetting.Section? { nil }

    /// What a tap on the row does, for small screens.
    func buttonName(atX x: CGFloat) -> String? {
        touchBox.name
    }
}

/// A label and a button that opens something.
private final class LinkRow: PanelRow {

    init(label: [String], buttonName: String, labelX: CGFloat, iconX: CGFloat) {
        super.init(
            lineCount: label.count,
            touchSize: CGSize(width: 50, height: 50),
            touchX: iconX,
            buttonName: buttonName
        )

        let text = PixelText.makeLabel(label)
        text.position.x = labelX

        let icon = PixelButton(.resume)
        icon.setScale(2.5)
        icon.position.x = iconX

        [text, icon].forEach(addChild)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// A label, an on/off toggle or the current choice, and a button that explains
/// them.
private final class SettingRow: PanelRow {

    let setting: GameSetting

    private let infoTouchBox: SKSpriteNode
    private let knob = SKSpriteNode.pixelArt("toggle")
    private let toggleX: CGFloat
    private let controlScale: CGFloat
    private var choiceLabel: SKSpriteNode?

    init(
        setting: GameSetting,
        isOn: Bool,
        choice: String?,
        labelX: CGFloat,
        toggleX: CGFloat,
        infoX: CGFloat,
        infoScale: CGFloat,
        controlScale: CGFloat
    ) {
        self.setting = setting
        self.toggleX = toggleX
        self.controlScale = controlScale
        infoTouchBox = SKSpriteNode(
            color: .clear,
            size: CGSize(width: 32, height: 24)
        )
        super.init(
            lineCount: setting.label.count,
            touchSize: choice == nil
                ? CGSize(width: 45, height: 24) * controlScale
                : CGSize(width: 80, height: 24 * controlScale),
            touchX: toggleX,
            buttonName: setting.buttonName
        )

        let label = PixelText.makeLabel(setting.label)
        label.position.x = labelX

        let track = SKSpriteNode.pixelArt("setting-toggle-background")
        track.size *= controlScale
        track.position.x = toggleX

        knob.size *= controlScale
        knob.position.x = knobX(isOn: isOn)
        knob.zPosition = 1

        let info = SKSpriteNode.pixelArt("info")
        info.size *= infoScale
        info.position.x = infoX

        infoTouchBox.name = setting.infoButtonName
        infoTouchBox.position.x = infoX
        infoTouchBox.zPosition = 2

        [label, info, infoTouchBox].forEach(addChild)

        if let choice {
            showChoice(choice)
        } else {
            [track, knob].forEach(addChild)
        }
    }

    override var buttons: [SKNode] { [touchBox, infoTouchBox] }

    override var section: GameSetting.Section? { setting.section }

    #if os(watchOS)
    override func buttonName(atX x: CGFloat) -> String? {
        x < SettingsPanel.infoMaxX ? infoTouchBox.name : touchBox.name
    }
    #endif

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func knobX(isOn: Bool) -> CGFloat {
        toggleX + (isOn ? 11 : -11) * controlScale
    }

    func showChoice(_ choice: String) {
        choiceLabel?.removeFromParent()
        choiceLabel = PixelText.makeLabel([choice], style: .dark).then {
            $0.anchorPoint.x = 0.5
            $0.position.x = toggleX
            addChild($0)
        }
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

    private static let infoButtonPrefix = "info."

    /// The node name of this setting's info button.
    var infoButtonName: String {
        Self.infoButtonPrefix + rawValue
    }

    init?(buttonName: String) {
        self.init(buttonName, prefix: Self.buttonPrefix)
    }

    init?(infoButtonName: String) {
        self.init(infoButtonName, prefix: Self.infoButtonPrefix)
    }

    private init?(_ name: String, prefix: String) {
        guard name.hasPrefix(prefix) else {
            return nil
        }

        self.init(rawValue: String(name.dropFirst(prefix.count)))
    }
}
