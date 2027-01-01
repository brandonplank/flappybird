//
//  BirdPanel.swift
//  Flappy Bird
//

import SpriteKit

/// For choosing a bird, and painting new ones. Every change is saved at once.
final class BirdPanel: PixelPanel {

    static let openButtonName = "birds"

    /// The scene takes care of these, because they need the system's dialogs.
    static let shareButtonName = prefix + "share"
    static let codeButtonName = prefix + "code"

    private static let prefix = "bird."
    private static let choicePrefix = prefix + "choose."
    private static let colorPrefix = prefix + "color."

    private enum Button {
        static let back = prefix + "back"
        static let previousPage = prefix + "previousPage"
        static let nextPage = prefix + "nextPage"
        static let new = prefix + "new"
        static let edit = prefix + "edit"
        static let delete = prefix + "delete"
        static let shuffle = prefix + "shuffle"
        static let previousPart = prefix + "previousPart"
        static let nextPart = prefix + "nextPart"
    }

    private enum Layout {
        // Distances from the edges of the panel to the center of a row.
        #if os(watchOS)
        static let height: CGFloat = 222
        static let controlScale: CGFloat = 2
        static let headerY: CGFloat = 32

        static let tilesPerRow = 3
        static let rowsPerPage = 2
        static let firstTileY: CGFloat = 84
        static let tileSize = CGSize(width: 68, height: 52)
        static let birdScale: CGFloat = 1.4
        static let footerY: CGFloat = 32

        static let previewY = headerY
        static let previewScale: CGFloat = 1.5
        static let partY: CGFloat = 74
        static let firstColorY: CGFloat = 112
        static let colorSize = CGSize(width: 26, height: 28)

        static let arrowX: CGFloat = 88
        #else
        static let height: CGFloat = 290
        static let controlScale: CGFloat = 1
        static let headerY: CGFloat = 25

        static let tilesPerRow = 4
        static let rowsPerPage = 4
        static let firstTileY: CGFloat = 68
        static let tileSize = CGSize(width: 52, height: 46)
        static let birdScale: CGFloat = 1.2
        static let footerY: CGFloat = 32

        static let previewY: CGFloat = 66
        static let previewScale: CGFloat = 2
        static let partY: CGFloat = 110
        static let firstColorY: CGFloat = 138
        static let colorSize = CGSize(width: 25, height: 21)

        static let arrowX: CGFloat = 92
        static let titleX: CGFloat = -72
        static let previousX: CGFloat = 33
        static let pageX: CGFloat = 63
        #endif

        static let sideX: CGFloat = 98
        static let tilesPerPage = tilesPerRow * rowsPerPage
    }

    /// Rows of colors to paint with, from light to dark. The last one has no hue.
    private static let palette: [[PixelColor]] = {
        #if os(watchOS)
        let shades = [(0.4, 1.0), (0.8, 0.97), (0.85, 0.65)]
        #else
        let shades = [(0.25, 1.0), (0.5, 1.0), (0.8, 0.97), (0.85, 0.72), (0.8, 0.45)]
        #endif
        let hues = [0.01, 0.07, 0.125, 0.33, 0.5, 0.58, 0.76, 0.9]

        return shades.map { saturation, brightness in
            hues.map { PixelColor(hue: $0, saturation: saturation, brightness: brightness) }
        } + [
            [0xFAFAFA, 0xC8C8C8, 0x969696, 0x5A5757, 0x2D2D2D, 0x111111, 0x533846, 0x825A1E]
        ]
    }()

    /// Changes as buttons are pressed.
    private(set) var birds: BirdCollection

    private var page = 0
    private var isEditing = false
    private var part = BirdPart.body
    /// Whether the delete button was tapped once.
    private var isConfirmingDeletion = false

    private let content = SKNode()

    /// Everything that can be chosen with a remote or keyboard.
    private(set) var buttons = [SKNode]()

    init(birds: BirdCollection) {
        self.birds = birds
        super.init(height: Layout.height)
        addChild(content)
        showChosenPage()
        showContent()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Actions

    static func isButton(_ name: String) -> Bool {
        name.hasPrefix(prefix)
    }

    /// Returns false if the panel should close.
    func press(_ name: String) -> Bool {
        let wasConfirming = isConfirmingDeletion
        isConfirmingDeletion = false

        switch name {
        case Button.back:
            return goBack()
        case Button.previousPage:
            page = (page + pageCount - 1) % pageCount
        case Button.nextPage:
            page = (page + 1) % pageCount
        case Button.new:
            birds.addBird()
            startEditing()
        case Button.edit:
            startEditing()
        case Button.delete where wasConfirming:
            birds.deleteChosenBird()
            stopEditing()
        case Button.delete:
            isConfirmingDeletion = true
        case Button.shuffle:
            birds.changeChosenBird { $0 = .random() }
        case Button.previousPart:
            part = nextPart(in: BirdPart.allCases.reversed())
        case Button.nextPart:
            part = nextPart(in: BirdPart.allCases)
        default:
            if name.hasPrefix(Self.choicePrefix) {
                BirdChoice(text: String(name.dropFirst(Self.choicePrefix.count)))
                    .map { birds.choice = $0 }
            } else if let index = Int(name.dropFirst(Self.colorPrefix.count)) {
                let color = Self.palette.joined().dropFirst(index).first
                color.map { color in birds.changeChosenBird { $0[part] = color } }
            }
        }

        showContent()
        return true
    }

    /// Returns false if there is nothing to go back to.
    func goBack() -> Bool {
        guard isEditing else {
            return false
        }

        isConfirmingDeletion = false
        stopEditing()
        showContent()
        return true
    }

    /// A bird from a friend.
    func add(_ colors: BirdColors) {
        birds.addBird(colors)
        showChosenPage()
        showContent()
    }

    /// To send to a friend. Nil if the bird isn't the player's.
    var chosenCode: String? {
        guard case .custom = birds.choice else {
            return nil
        }

        return birds.colors(of: birds.choice).map(BirdCode.text)
    }

    private func startEditing() {
        isEditing = true
        part = .body
    }

    private func stopEditing() {
        isEditing = false
        showChosenPage()
    }

    private func nextPart(in parts: [BirdPart]) -> BirdPart {
        let index = parts.firstIndex(of: part) ?? 0
        return parts[(index + 1) % parts.count]
    }

    /// The name of the control nearest to a point, for small screens where the
    /// controls themselves are hard to hit.
    func controlName(near point: CGPoint) -> String? {
        Self.controlName(near: point, in: buttons)
    }

    // MARK: Content

    /// The last tiles are buttons: for a new bird, and for one from a friend. A watch
    /// has no way to type the code.
    private var tileButtons: [String] {
        #if os(watchOS)
        birds.isFull ? [] : [Button.new]
        #else
        birds.isFull ? [] : [Button.new, Self.codeButtonName]
        #endif
    }

    private var tileCount: Int { birds.choices.count + tileButtons.count }

    private var pageCount: Int {
        (tileCount + Layout.tilesPerPage - 1) / Layout.tilesPerPage
    }

    private func showChosenPage() {
        page = (birds.choices.firstIndex(of: birds.choice) ?? 0) / Layout.tilesPerPage
    }

    private func y(_ distance: CGFloat) -> CGFloat {
        panelHeight / 2 - distance
    }

    private func showContent() {
        content.removeAllChildren()
        buttons = []

        addArrow(Button.back, x: -Layout.arrowX, y: Layout.headerY)

        if isEditing, let colors = birds.colors(of: birds.choice) {
            addEditor(colors)
        } else {
            addChoices()
        }
    }

    private func addChoices() {
        #if !os(watchOS)
        addText(localized("BIRD"), x: Layout.titleX, y: y(Layout.headerY), width: 95)
        #endif

        if pageCount > 1 {
            #if !os(watchOS)
            addArrow(Button.previousPage, x: Layout.previousX, y: Layout.headerY)
            addText(
                "\(page + 1)/\(pageCount)",
                x: Layout.pageX,
                y: y(Layout.headerY),
                anchorX: 0.5,
                width: 36
            )
            #endif
            addArrow(Button.nextPage, x: Layout.arrowX, y: Layout.headerY, pointsRight: true)
        }

        let choices = birds.choices
        let first = page * Layout.tilesPerPage

        for index in first..<min(first + Layout.tilesPerPage, tileCount) {
            let column = (index - first) % Layout.tilesPerRow
            let row = (index - first) / Layout.tilesPerRow
            let position = CGPoint(
                x: (CGFloat(column) - CGFloat(Layout.tilesPerRow - 1) / 2) * Layout.tileSize.width,
                y: y(Layout.firstTileY + CGFloat(row) * Layout.tileSize.height)
            )

            if index < choices.count {
                addTile(choices[index], at: position)
            } else {
                addTile(button: tileButtons[index - choices.count], at: position)
            }
        }

        addFooter()
    }

    private func addTile(_ choice: BirdChoice, at position: CGPoint) {
        if choice == birds.choice {
            addFrame(at: position, size: Layout.tileSize, inset: 1)
        }

        content.addChild(
            Self.makeIcon(birds.textures(of: choice)).then {
                $0.setScale(Layout.birdScale)
                $0.position = position
                $0.zPosition = 1
            }
        )

        addTileTouchBox(Self.choicePrefix + choice.text, at: position)
    }

    private func addTile(button name: String, at position: CGPoint) {
        if name == Button.new {
            addText("+", x: position.x, y: position.y, anchorX: 0.5, width: 40, scale: 2, style: .dark)
        } else {
            content.addChild(
                PixelButton(.load).then {
                    $0.setScale(1.5)
                    $0.position = position
                    $0.zPosition = 1
                }
            )
        }

        addTileTouchBox(name, at: position)
    }

    private func addTileTouchBox(_ name: String, at position: CGPoint) {
        addTouchBox(
            name,
            at: position,
            size: CGSize(width: Layout.tileSize.width - 2, height: Layout.tileSize.height - 2)
        )
    }

    /// The name of the bird, and a button to paint it if it's the player's.
    private func addFooter() {
        let y = -panelHeight / 2 + Layout.footerY

        guard case .custom = birds.choice else {
            addText(Self.name(of: birds.choice), x: 0, y: y, anchorX: 0.5, width: 196)
            return
        }

        let width = addText(
            "> " + localized("EDIT"),
            x: Layout.sideX,
            y: y,
            anchorX: 1,
            width: 90,
            style: .dark
        )
        addText(Self.name(of: birds.choice), x: -Layout.sideX, y: y, width: 96)
        addTouchBox(
            Button.edit,
            at: CGPoint(x: Layout.sideX - width / 2, y: y),
            size: CGSize(width: width + 16, height: 30)
        )
    }

    private static func name(of choice: BirdChoice) -> String {
        switch choice {
        case .random: return localized("RANDOM")
        case .named("yellow"): return localized("YELLOW")
        case .named("red"): return localized("RED")
        case .named("blue"): return localized("BLUE")
        case .named("green"): return localized("GREEN")
        case .named("peach"): return localized("PEACH")
        case .named("purple"): return localized("PURPLE")
        case .named(let name): return name
        case .custom: return localized("YOUR BIRD")
        }
    }

    private func addEditor(_ colors: BirdColors) {
        #if !os(watchOS)
        addText(
            localized(isConfirmingDeletion ? "DELETE?" : "YOUR BIRD"),
            x: Layout.titleX,
            y: y(Layout.headerY),
            width: 140
        )
        #endif

        let trash = PixelButton(isConfirmingDeletion ? .confirm : .trash)
        trash.setScale(1.5 * (Layout.controlScale + 1) / 2)
        trash.position = CGPoint(x: Layout.arrowX, y: y(Layout.headerY))
        trash.zPosition = 1
        content.addChild(trash)
        addTouchBox(Button.delete, at: trash.position, size: CGSize(width: 34, height: 34))

        content.addChild(
            Self.makeIcon(BirdArt.textures(colors), isFlapping: true).then {
                $0.setScale(Layout.previewScale)
                $0.position = CGPoint(x: 0, y: y(Layout.previewY))
                $0.zPosition = 1
            }
        )

        addArrow(Button.previousPart, x: -Layout.arrowX, y: Layout.partY)
        addArrow(Button.nextPart, x: Layout.arrowX, y: Layout.partY, pointsRight: true)
        addText(part.label, x: 0, y: y(Layout.partY), anchorX: 0.5, width: 130, style: .dark)

        addColors(chosen: colors[part])

        #if !os(watchOS)
        let y = -panelHeight / 2 + 24
        let links = [(Button.shuffle, "RANDOM", 0.0), (Self.shareButtonName, "SHARE", 1.0)]

        for (name, text, anchorX) in links {
            let x = anchorX == 0 ? -Layout.sideX : Layout.sideX
            let width = addText("> " + localized(text), x: x, y: y, anchorX: anchorX, width: 94)
            addTouchBox(
                name,
                at: CGPoint(x: x + width * (0.5 - anchorX), y: y),
                size: CGSize(width: width + 12, height: 24)
            )
        }
        #endif
    }

    private func addColors(chosen: PixelColor) {
        var index = 0

        for (row, colors) in Self.palette.enumerated() {
            for (column, color) in colors.enumerated() {
                let position = CGPoint(
                    x: (CGFloat(column) - CGFloat(colors.count - 1) / 2) * Layout.colorSize.width,
                    y: y(Layout.firstColorY + CGFloat(row) * Layout.colorSize.height)
                )
                let isChosen = color == chosen

                if isChosen {
                    addFrame(at: position, size: Layout.colorSize, inset: -1)
                }

                addBox(color, at: position, size: Layout.colorSize, inset: isChosen ? 4 : 2, zPosition: 1)
                addTouchBox(Self.colorPrefix + "\(index)", at: position, size: Layout.colorSize)
                index += 1
            }
        }
    }

    // MARK: Nodes

    /// - Parameter textures: Nil for the outline of a bird with a question mark.
    static func makeIcon(_ textures: [SKTexture]?, isFlapping: Bool = false) -> SKSpriteNode {
        guard let textures else {
            return SKSpriteNode(texture: BirdArt.textures(.silhouette)[1]).then {
                let mark = PixelText.makeLabel(["?"], style: .tag)
                mark.anchorPoint.x = 0.5
                mark.zPosition = 0.1
                $0.addChild(mark)
            }
        }

        return SKSpriteNode(texture: textures[1]).then {
            if isFlapping {
                $0.run(
                    .repeatForever(
                        .animate(
                            with: BirdFlight.wingBeat.map { textures[$0] },
                            timePerFrame: BirdFlight.idleFrameDuration
                        )
                    )
                )
            }
        }
    }

    private func addArrow(_ name: String, x: CGFloat, y distance: CGFloat, pointsRight: Bool = false) {
        let position = CGPoint(x: x, y: y(distance))
        content.addChild(
            makeArrow(at: position, scale: Layout.controlScale, pointsRight: pointsRight)
        )
        #if os(watchOS)
        // The rows are close together.
        addTouchBox(name, at: position, size: CGSize(width: 50, height: 36))
        #else
        addTouchBox(name, at: position, size: CGSize(width: 30, height: 30))
        #endif
    }

    private func addTouchBox(_ name: String, at position: CGPoint, size: CGSize) {
        let touchBox = makeTouchBox(named: name, at: position, size: size)
        buttons.append(touchBox)
        content.addChild(touchBox)
    }

    /// Something chosen: a light box with an outline.
    private func addFrame(at position: CGPoint, size: CGSize, inset: CGFloat) {
        addBox(Theme.color(.bubbleOutline), at: position, size: size, inset: inset, zPosition: 0.3)
        addBox(Theme.color(.bubbleFill), at: position, size: size, inset: inset + 2, zPosition: 0.6)
    }

    private func addBox(
        _ color: PixelColor,
        at position: CGPoint,
        size: CGSize,
        inset: CGFloat,
        zPosition: CGFloat
    ) {
        content.addChild(
            SKSpriteNode(
                color: color.color,
                size: CGSize(width: size.width - inset * 2, height: size.height - inset * 2)
            ).then {
                $0.position = position
                $0.zPosition = zPosition
            }
        )
    }

    /// Shrinks to fit. Returns how wide it is.
    @discardableResult
    private func addText(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        anchorX: CGFloat = 0,
        width: CGFloat,
        scale: CGFloat = 1,
        style: PixelText.Style = .panel
    ) -> CGFloat {
        let label = PixelText.makeLabel([text], style: style)
        label.anchorPoint.x = anchorX
        label.position = CGPoint(x: x, y: y)
        label.zPosition = 1
        label.setScale(min(scale, width / label.size.width))
        content.addChild(label)
        return label.size.width
    }
}

private extension BirdColors {
    static let silhouette = BirdColors(
        highlight: 0x533846,
        body: 0x533846,
        face: 0x533846,
        belly: 0x533846,
        throat: 0x533846,
        wing: 0x533846,
        wingShade: 0x533846,
        eye: 0x533846,
        eyeShade: 0x533846,
        beak: 0x533846
    )
}
