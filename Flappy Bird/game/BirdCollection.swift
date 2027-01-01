//
//  BirdCollection.swift
//  Flappy Bird
//
//  Which bird flies, and the birds that the player made.
//

import SpriteKit

/// The bird for the next rounds.
enum BirdChoice: Equatable {
    /// Another one each round, by chance. Follows the settings.
    case random
    /// One of the game's birds.
    case named(String)
    /// One of the player's.
    case custom(UUID)

    /// In the order they are shown. The rare one only comes by chance.
    static let names = ["yellow", "red", "blue", "green", "peach", "purple"]

    private static let customPrefix = "custom."

    /// For saving, and for the names of buttons.
    var text: String {
        switch self {
        case .random: return "random"
        case .named(let name): return name
        case .custom(let id): return Self.customPrefix + id.uuidString
        }
    }

    init?(text: String) {
        if text == "random" {
            self = .random
        } else if Self.names.contains(text) {
            self = .named(text)
        } else if text.hasPrefix(Self.customPrefix),
                  let id = UUID(uuidString: String(text.dropFirst(Self.customPrefix.count))) {
            self = .custom(id)
        } else {
            return nil
        }
    }
}

/// Saved to UserDefaults with every change.
struct BirdCollection {

    struct CustomBird: Codable {
        let id: UUID
        var colors: BirdColors
    }

    static let limit = 24

    private static let choiceKey = "birdChoice"
    private static let birdsKey = "customBirds"

    private(set) var birds: [CustomBird]

    var choice: BirdChoice {
        didSet { UserDefaults.standard.set(choice.text, forKey: Self.choiceKey) }
    }

    init() {
        let defaults = UserDefaults.standard
        let birds = defaults.data(forKey: Self.birdsKey).flatMap {
            try? JSONDecoder().decode([CustomBird].self, from: $0)
        } ?? []
        let choice = defaults.string(forKey: Self.choiceKey).flatMap(BirdChoice.init(text:))

        self.birds = birds

        if case .custom(let id) = choice, !birds.contains(where: { $0.id == id }) {
            self.choice = .random
        } else {
            self.choice = choice ?? .random
        }
    }

    var isFull: Bool { birds.count >= Self.limit }

    /// Everything that can be chosen.
    var choices: [BirdChoice] {
        [.random] + BirdChoice.names.map(BirdChoice.named) + birds.map { .custom($0.id) }
    }

    /// Nil for a random bird.
    func colors(of choice: BirdChoice) -> BirdColors? {
        switch choice {
        case .random: return nil
        case .named(let name): return Theme.birdColors(name)
        case .custom(let id): return birds.first { $0.id == id }?.colors
        }
    }

    /// Nil for a random bird.
    func textures(of choice: BirdChoice) -> [SKTexture]? {
        if case .named(let name) = choice {
            return BirdArt.textures(named: name)
        }

        return colors(of: choice).map { BirdArt.textures($0) }
    }

    /// Adds a bird, and chooses it. Starts with random colors, or those of a friend's.
    mutating func addBird(_ colors: BirdColors = .random()) {
        if let bird = birds.first(where: { $0.colors == colors }) {
            choice = .custom(bird.id)
            return
        }

        guard !isFull else {
            return
        }

        let bird = CustomBird(id: UUID(), colors: colors)
        birds.append(bird)
        saveBirds()
        choice = .custom(bird.id)
    }

    /// Does nothing if the chosen bird isn't the player's.
    mutating func changeChosenBird(_ change: (inout BirdColors) -> Void) {
        guard case .custom(let id) = choice,
              let index = birds.firstIndex(where: { $0.id == id }) else {
            return
        }

        change(&birds[index].colors)
        saveBirds()
    }

    mutating func deleteChosenBird() {
        guard case .custom(let id) = choice else {
            return
        }

        birds.removeAll { $0.id == id }
        saveBirds()
        choice = .random
    }

    private func saveBirds() {
        if let data = try? JSONEncoder().encode(birds) {
            UserDefaults.standard.set(data, forKey: Self.birdsKey)
        }
    }
}

// MARK: - Editing

/// What the player can paint. Some are more than one part of the drawing.
enum BirdPart: CaseIterable {
    case body, head, face, belly, wing, beak, eyes, pupils, outline

    var label: String {
        switch self {
        case .body: return localized("BODY")
        case .head: return localized("HEAD")
        case .face: return localized("FACE")
        case .belly: return localized("BELLY")
        case .wing: return localized("WING")
        case .beak: return localized("BEAK")
        case .eyes: return localized("EYE")
        case .pupils: return localized("PUPIL")
        case .outline: return localized("OUTLINE")
        }
    }
}

extension BirdColors {
    subscript(part: BirdPart) -> PixelColor {
        get {
            switch part {
            case .body: return body
            case .head: return highlight
            case .face: return face
            case .belly: return belly
            case .wing: return wing
            case .beak: return beak
            case .eyes: return eye
            case .pupils: return pupil
            case .outline: return outline
            }
        }
        set {
            switch part {
            case .body: setBody(newValue)
            case .head: highlight = newValue
            case .face: face = newValue
            case .belly:
                belly = newValue
                throat = newValue
            case .wing:
                wing = newValue
                wingShade = newValue.mixed(with: body, 0.25)
            case .beak: beak = newValue
            case .eyes:
                eye = newValue
                eyeShade = newValue.mixed(with: 0x000000, 0.12)
            case .pupils: pupil = newValue
            case .outline: outline = newValue
            }
        }
    }

    /// The shading follows the body, except for parts that were painted.
    private mutating func setBody(_ color: PixelColor) {
        let old = BirdColors(body: body, beak: beak, wing: wing)
        let new = BirdColors(body: color, beak: beak, wing: wing)

        for part in [\BirdColors.highlight, \.face, \.belly, \.throat, \.wingShade]
        where self[keyPath: part] == old[keyPath: part] {
            self[keyPath: part] = new[keyPath: part]
        }

        body = color
    }
}
