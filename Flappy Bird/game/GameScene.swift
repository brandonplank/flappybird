//
//  GameScene.swift
//  FlappyBird
//
//  Created by Brandon Plank on 12/2/19.
//  Modified by Thatcher Clough on 4/1/20.
//  Copyright (c) 2020 Brandon Plank. All rights reserved.
//

import AVFoundation
import SpriteKit

// MARK: - Extensions

extension SKTexture {
    var width: CGFloat {
        size().width
    }

    var height: CGFloat {
        size().height
    }
}

extension SKNode {
    var width: CGFloat {
        frame.width
    }

    var height: CGFloat {
        frame.height
    }
}

// MARK: - Physics

struct PhysicsCategory {
    static let bird: UInt32 = 1 << 0
    static let land: UInt32 = 1 << 1
    static let pipe: UInt32 = 1 << 2
    static let score: UInt32 = 1 << 3
}

// Keep the original name available if other project files use it.
typealias PhysicsCatagory = PhysicsCategory

// MARK: - Z Positions

struct GameZPosition {
    static let sky: CGFloat = -3
    static let pipe: CGFloat = -2
    static let bird: CGFloat = -1
    static let land: CGFloat = 0
    static let score: CGFloat = 1
    static let result: CGFloat = 2
    static let resultText: CGFloat = 3
}

// Keep the original name available if other project files use it.
typealias GamezPosition = GameZPosition

// MARK: - Global Game Data

public final class ScreenData {
    static let shared = ScreenData()

    var height: CGFloat = 0
    var width: CGFloat = 0

    private init() {}
}


// Keep compatibility with existing project code.
typealias screenData = ScreenData

var canShowScore = true
var timeTook: Double = 0
var rosesCounter = 0
var hasRanFor1time = false

// MARK: - Game Scene

final class GameScene: SKScene {

    // MARK: Constants

    private enum Constants {
        static let superScore = 1000

        static let pipeScale: CGFloat = 2
        static let birdScale: CGFloat = 1.25

        // For `FlightStyle.legacy`.
        static let legacyFlapRotation: CGFloat = 0.45
        static let legacyFlapRotationHold: TimeInterval = 0.65

        // For legacy and classic.
        static let legacyWingFrameDuration: TimeInterval = 0.1
        static let legacyFloatDistance: CGFloat = 35
        static let legacyFloatDuration: TimeInterval = 1

        // For `FlightStyle.classic`.
        static let classicTiltDuration: TimeInterval = 0.08

        static let minimumBirdYOffset: CGFloat = 20

        static let groundMoveSpeed: TimeInterval = 0.005
        static let skyMoveSpeed: TimeInterval = 0.1

        // In scene units, and units per second.
        static let pipeSpeed = Course.pipeSpeed
        static let pipeGroupY = Course.pipeGroupY
        static let firstPipeDistance = Course.firstPipeDistance

        // For the pipes that are on a wide screen when the round starts. They
        // are in place well before the bird gets to the first one.
        static let pipeEntranceDuration: TimeInterval = 0.6
        static let pipeEntranceDelay: TimeInterval = 0.15

        // After a hitch, slow down rather than jump ahead.
        static let longestFrame = Course.longestFrame

        static let uiAnimationDuration: TimeInterval = 0.1

        /// Before a paused round goes on.
        static let countdownStart = 3
        static let countdownStep: TimeInterval = 0.7

        #if os(watchOS)
        // A watch shows the scene at under half size, so its buttons are
        // drawn much bigger to stay around 44 points tall.
        static let playButtonScale: CGFloat = 1.95
        static let settingsButtonScale = playButtonScale
        static let pauseButtonScale: CGFloat = 6
        static let settingsPanelScale: CGFloat = 1.9
        static let panelOffsetY: CGFloat = 15

        // Keeps the pause button out of the screen's rounded corner.
        static let pauseButtonMargin: CGFloat = 30
        #else
        static let playButtonScale: CGFloat = 1.2
        // Small enough for four in a row on the narrowest iPhone.
        static let settingsButtonScale: CGFloat = 1
        static let menuButtonSpacing: CGFloat = 72
        static let pauseButtonScale: CGFloat = 2.4
        static let settingsPanelScale: CGFloat = 1.2
        static let panelOffsetY: CGFloat = -12
        static let pauseButtonMargin: CGFloat = 12
        #endif

        /// How far a button shrinks while pressed.
        static let pressedScale: CGFloat = 0.96
        static let pauseButtonInset: CGFloat = 45

        /// Taller panels grow downward only, to stay clear of the title.
        static let centeredPanelHeight: CGFloat = 290

        static let gameOverDelay: TimeInterval = 0.8
        static let resultDelay: TimeInterval = 0.2
        static let quickRestartDelay: TimeInterval = 0.35
    }
    
    // MARK: Shared State

    static let shared = GameScene()
    
    // MARK: Level

    private struct Pipe {
        let index: Int
        let node: SKNode
        let up: SKNode
        let down: SKNode

        /// The position it had when the round started.
        let startX: CGFloat

        /// Where the gap starts while the pipe is still.
        let gapBottom: CGFloat

        /// Sticks out of one of the halves.
        var pipeEnemy: SKSpriteNode?
    }

    private var activePipes = [Pipe]()

    /// Nil if all pipes stay still.
    private var pipeMotion: PipeMotion?
    private var pipeCount = 0

    /// Nil in replays from before there was one.
    private var endgame: Endgame?

    /// The pipes of the endgame that are shut right now.
    private var shutPipes = Set<Int>()
    private var startPipe = 0

    private var boss: SKSpriteNode?
    private var projectiles = [Int: SKNode]()

    /// The name of the way the pipes move, for a moment.
    private var actLabel: SKNode?
    private var lastAnnouncedPipe = -1

    /// The pipes sliding in from the top and bottom at the start of a round.
    private var enteringPipes = [PipeEntrance]()
    private var entranceTime: TimeInterval = 0
    private var lastEntranceUpdate: TimeInterval?

    /// A half of a pipe on its way to its place.
    private struct PipeEntrance {
        let node: SKNode
        let finalY: CGFloat
        /// From the final place to just out of sight.
        let offset: CGFloat
        let delay: TimeInterval
    }
    private var pipeRandom = SeededRandomNumberGenerator(seed: 0)

    // MARK: Round Clock

    /// Seconds since the first flap, not counting pauses. Pipe positions follow
    /// from this and the seed alone, so that replays can rebuild the level.
    private var roundTime: TimeInterval = 0
    private var lastUpdateTime: TimeInterval?
    /// How far the last frame moved the round clock.
    private var frameDuration: TimeInterval = 0

    /// What this round or replay is played with. A change in the settings waits
    /// for the next one.
    private var difficulty = Difficulty.standard

    /// How fast the round clock runs, compared to a real one.
    private var clockSpeed: Double { difficulty.clockSpeed(score: score) }

    /// Seconds since the first flap on a real clock, not counting pauses.
    private var timerTime: TimeInterval = 0
    private var timerText = ""
    private lazy var timerLabel = makeStatusLabel(" ", alignment: .center).then {
        $0.position = CGPoint(x: width / 2, y: 3 * height / 4 + 90)
    }

    /// True from the first flap until the bird lands.
    private var isRoundRunning = false

    // MARK: Replays

    // MARK: Leaderboard

    /// Stays while a replay from it plays.
    private var leaderboardPanel: LeaderboardPanel?

    private var isLeaderboardOpen: Bool { leaderboardPanel?.parent != nil }
    private var isChangingPlayer = false

    /// Gets a replay from the server or a file. See `stopOpeningReplay`.
    private var openingReplay: Task<Void, Never>?

    /// What this round is played for. Nil if it only counts on this device.
    private var onlineRound: Leaderboard.Round?

    /// What became of the last round, below the results.
    private var onlineStatus: String?
    private var onlineStatusLabel: SKNode?

    private lazy var leaderboardButton = PixelButton(.rank).then {
        $0.name = LeaderboardPanel.openButtonName
        $0.setScale(Constants.playButtonScale)
        $0.position = Self.playButtonPosition()
        $0.position.x += Self.playButtonShift
    }

    /// The large buttons, below the row of small ones.
    private var mainButtons: [SKNode] {
        Self.playButtonShift > 0 ? [playButton, leaderboardButton] : [playButton]
    }

    private var recorder: ReplayRecorder?
    private var replayPlayer: ReplayPlayer?
    private var replayPanel: ReplayPanel?
    private var replayControls: ReplayControls?

    // MARK: Autopilot

    /// Stays on between rounds, until it's switched off or the app closes.
    private var isAutopilotOn = false

    /// Whether the autopilot flew any of this round.
    private var isAutopilotRound = false

    private var autopilot: Autopilot?
    private var lastAutopilotFlap: TimeInterval = 0

    /// In the top right corner. Its text is `autopilotLabelText`.
    private var autopilotLabel: SKNode?
    private var autopilotLabelText: String?

    // MARK: Developer Menu

    private var devOptions = DevOptions()
    private var devPanel: DevPanel?

    /// Whether the developer menu changed any of this round.
    private var isDevRound = false

    private lazy var devButton = PixelButton(.dev).then {
        $0.name = DevPanel.openButtonName
        $0.setScale(Constants.pauseButtonScale)
        // Above the pause overlay, below the panels, which cover the corner on
        // a watch.
        $0.zPosition = GameZPosition.resultText + 4.5
    }

    /// Rounds that weren't played fairly don't count toward the best score or
    /// the stats.
    private var countsTowardScores: Bool { !isAutopilotRound && !isDevRound }

    // MARK: Stats

    private var statsPanel: StatsPanel?
    private var updatePanel: UpdatePanel?
    private var birdPanel: BirdPanel?
    private var themePanel: ThemePanel?
    /// Where its back button goes.
    private var opensBirdsFromSettings = false
    private var flapCount = 0
    private var crashTime: TimeInterval = 0

    static var width: CGFloat {
        shared.width
    }

    static var height: CGFloat {
        shared.height
    }

    

    static var hitButton = true

    // MARK: Game State

    private var score = 0 {
        didSet {
            scoreLabelNode.value = score
        }
    }

    private var gameStartTime: TimeInterval = 0

    private var lastFlapTime: TimeInterval = 0

    /// How the bird moves. A change in the settings during a round waits for the
    /// next one.
    private lazy var flightStyle = settings.flightStyle

    /// Moves the bird in a round.
    private var flight: BirdFlight?

    /// Where the bird was before it started to float.
    private var idleY: CGFloat = 0

    private var isWaitingToStart = false
    private var isGameOver = false
    private var hasHitGround = false
    private var isShowingGameOver = false

    private var playFlapSound = false

    private var settings = GameSettings()

    private var skyRow: SKNode?
    private var birdTextures = [SKTexture(), SKTexture(), SKTexture()]
    private var birds = BirdCollection()
    private var birdColor = "yellow"
    private var customBirdColors: BirdColors?
    private var isNight = false

    // MARK: Feedback

    private let feedback = Haptics()

    // MARK: Sounds

    /// The classic ones. A downloaded theme can have its own in `soundPlayer`.
    private let sounds = Dictionary(uniqueKeysWithValues: ThemeSound.allCases.map {
        ($0, SKAction.playSoundFileNamed(Theme.classicSoundName($0), waitForCompletion: false))
    })

    private let soundPlayer = SoundPlayer()

    // MARK: Textures

    // All pipes are the same size. The upper ones are drawn upside down.
    private let pipeTexture =
        Theme.pipeTexture(.normal, isSmooth: true)

    /// In the style of the original game.
    private let legacyPipeTexture = Theme.pipeTexture(.legacy)

    /// For the last pipe of the endgame.
    private let bossPipeTexture = Theme.pipeTexture(.boss)

    private func pipeTexture(at index: Int) -> SKTexture {
        if endgame != nil, index == Endgame.bossPipe {
            return bossPipeTexture
        }

        return settings[.legacySprites] ? legacyPipeTexture : pipeTexture
    }

    private let groundTexture =
        Theme.texture("land", isSmooth: true)

    private let gameOverTexture =
        Theme.texture("gameover")

    private let flappyBirdTexture =
        Theme.texture("flappybird")

    private let getReadyTexture =
        Theme.texture("get-ready")

    private let tapTapTexture =
        Theme.texture("taptap")

    private let dayTexture =
        Theme.texture("day-sky", isSmooth: true)

    private let nightTexture =
        Theme.texture("night-sky", isSmooth: true)

    // MARK: Scene Nodes

    private let moving = SKNode()
    private let pipes = SKNode()

    private lazy var bird = makeBird()
    private lazy var ground = makeGround()

    private lazy var flappyBird = makeFlappyBird()
    private lazy var getReady = makeGetReady()
    private lazy var tapTap = makeTapTap()

    private lazy var gameOverNode = makeGameOverNode()
    private lazy var resultNode = makeResultNode()
    private lazy var settingsNode = makeSettingsNode()

    private lazy var playButton = makePlayButton()
    private lazy var pauseButton = makePauseButton()
    private lazy var pauseMenu = makePauseMenu()
    private lazy var pauseOverlay = makePauseOverlay()

    private lazy var replaysButton = makeMenuButton(
        .replays,
        named: SettingsPanel.replaysButtonName
    )
    private lazy var statsButton = makeMenuButton(
        .stats,
        named: SettingsPanel.statsButtonName
    )
    private lazy var shareButton = makeMenuButton(.share, named: "shareScore")
    private lazy var exitReplayButton = makeExitReplayButton()
    private lazy var replayLabel = makeReplayLabel()

    /// Only the world stops, not the scene, so that the pause menu can move.
    private var isPausedByUser = false

    /// Counts down to the end of a pause. The world is still frozen meanwhile.
    private lazy var countdownLabel = ScoreLabel(pixelSize: 5).then {
        $0.position = CGPoint(x: width / 2, y: height / 2 + 70)
        $0.zPosition = GameZPosition.resultText + 5
    }

    private var isCountingDown: Bool { countdownLabel.parent != nil }

    // MARK: Button Selection (remote and keyboard)

    private var selectedButtonName = "play"

    #if os(tvOS)
    private var showsSelection = true
    #else
    private var showsSelection = false
    #endif

    private lazy var selectionCursor = SKShapeNode().then {
        $0.strokeColor = .theme(.selection)
        $0.fillColor = .clear
        $0.lineWidth = 4
        $0.zPosition = 200
        $0.isHidden = true
    }

    private lazy var scoreLabelNode = ScoreLabel(pixelSize: 2.5).then {
        $0.position = CGPoint(
            x: width / 2,
            y: 3 * height / 4
        )
        $0.zPosition = GameZPosition.score
    }

    // MARK: Static Buttons

    /// Play and settings are stacked, except on a watch, where they only fit
    /// at a usable size side by side.
    private static func playButtonPosition() -> CGPoint {
        let center = CGPoint(
            x: ScreenData.shared.width / 2,
            y: ScreenData.shared.height / 2
        )

        #if os(watchOS)
        return CGPoint(x: center.x - 108, y: center.y - 129)
        #else
        return CGPoint(x: center.x, y: center.y - 115)
        #endif
    }

    /// Makes room for the leaderboard button. On a watch, it's in the settings.
    private static var playButtonShift: CGFloat {
        #if os(watchOS)
        return 0
        #else
        return Leaderboard.isOn ? 67 : 0
        #endif
    }

    /// The row of buttons above the play button, from left to right. The first
    /// one is for GitHub on the home screen, and for sharing after a round.
    private var menuRow: [SKNode] {
        #if os(watchOS)
        // There is no room for more. The settings panel has the others.
        return [Self.settingsButton]
        #else
        let first = isGameOver
            ? (Platform.canShare && countsTowardScores ? [shareButton] : [])
            : (Platform.canOpenLinks ? [Self.githubButton] : [])

        return first + [statsButton, replaysButton, Self.settingsButton]
        #endif
    }

    private var allMenuButtons: [SKNode] {
        #if os(watchOS)
        return menuRow
        #else
        return [Self.githubButton, shareButton, statsButton, replaysButton, Self.settingsButton]
        #endif
    }

    private func layOutMenuRow() {
        let center = CGPoint(x: width / 2, y: height / 2)

        #if os(watchOS)
        Self.settingsButton.position =
            CGPoint(x: center.x + 108, y: center.y - 129)
        #else
        let row = menuRow

        for (index, button) in row.enumerated() {
            let offset = CGFloat(index) - CGFloat(row.count - 1) / 2

            button.position = CGPoint(
                x: center.x + offset * Constants.menuButtonSpacing,
                y: center.y - 25
            )
        }
        #endif
    }

    private static var settingsButton = makeSettingsButton()

    private static func makeSettingsButton() -> PixelButton {
        #if os(watchOS)
        // Side by side with the play button, so match its size.
        let size: CGSize? = PixelButton.Background.large.size
        #else
        let size: CGSize? = nil
        #endif

        return PixelButton(.settings, size: size).then {
            $0.name = "settings"
            $0.setScale(Constants.settingsButtonScale)
        }
    }

    private static var githubButton = makeGitHubButton()

    private static func makeGitHubButton() -> PixelButton {
        PixelButton(.github).then {
            $0.name = "github"
            $0.setScale(Constants.settingsButtonScale)
        }
    }

    // MARK: Themes

    /// Replaces the scene with a new one. Set by whoever shows it.
    static var replaceScene: () -> Void = {}

    /// Whether the next scene goes straight back to the themes.
    private static var opensThemes = false

    /// Uses a theme. Everything in a scene was drawn with the theme that it
    /// started with.
    private static func change(to theme: Theme) {
        Theme.use(theme)
        settingsButton = makeSettingsButton()
        githubButton = makeGitHubButton()
        opensThemes = true
        hitButton = false
        replaceScene()
    }

    // MARK: Idle Animation

    private var idleAnimation: SKAction {
        flightStyle == .original ? originalIdleAnimation : legacyIdleAnimation
    }

    private lazy var legacyIdleAnimation = SKAction.repeatForever(
        .sequence(
            [1, -1].map {
                .moveBy(
                    x: 0,
                    y: $0 * Constants.legacyFloatDistance,
                    duration: Constants.legacyFloatDuration
                )
            }
        )
    )

    /// A sine wave.
    private lazy var originalIdleAnimation: SKAction = {
        func move(by distance: CGFloat, quarters: Double, timing: @escaping SKActionTimingFunction) -> SKAction {
            SKAction.moveBy(
                x: 0,
                y: distance,
                duration: BirdFlight.hoverDuration * quarters / 4
            ).then {
                $0.timingFunction = timing
            }
        }

        let distance = BirdFlight.hoverDistance

        return .repeatForever(
            .sequence([
                move(by: -distance, quarters: 1) { sin($0 * .pi / 2) },
                move(by: 2 * distance, quarters: 2) { (1 - cos($0 * .pi)) / 2 },
                move(by: -distance, quarters: 1) { 1 - cos($0 * .pi / 2) }
            ])
        )
    }()

    // MARK: Scene Setup

    #if !os(watchOS)
    override func didMove(to view: SKView) {
        setUp()
        updateFrameRate()
    }

    /// On an iPhone, more than 60 also takes `CADisableMinimumFrameDurationOnPhone`
    /// in Info.plist.
    private func updateFrameRate() {
        view?.preferredFramesPerSecond = settings.frameRate.framesPerSecond
        view?.showsFPS = settings[.showFPS] || devOptions[.performance]
    }
    #endif

    /// Builds the scene. watchOS has no `SKView`, so the watch app calls
    /// this itself instead of relying on `didMove(to:)`.
    func setUp() {
        configureScene()
        checkForUpdate()
        configurePhysics()
        configureWorld()

        startIdleAnimation()
        Leaderboard.onMain { $0.prepareRound() }
        // Starts reading the list of replays.
        _ = ReplayStore.shared

        if Self.opensThemes {
            Self.opensThemes = false
            hideMenu()
            showThemes()
        }
    }

    private func configureScene() {
        ScreenData.shared.height = height
        ScreenData.shared.width = width

        addChild(flappyBird)
        addChild(moving)

        moving.addChild(pipes)

        addChild(bird)
        addChild(ground)

        layOutMenuRow()
        (menuRow + mainButtons).forEach(addChild)
        addChild(selectionCursor)
        pauseButton.removeFromParent()
        showDevButton()

        score = 0

        moving.speed = 1
        bird.speed = 1
    }

    private func configurePhysics() {
        // `BirdFlight` moves the bird.
        physicsWorld.gravity = .zero
        physicsWorld.contactDelegate = self
    }

    private func configureWorld() {
        // Draw these now, not in the middle of a round.
        SKTexture.preload(
            [bossPipeTexture],
            withCompletionHandler: {}
        )

        createGroundMovement()
        updateSky()
        updateBirdTextures()
    }

    // MARK: Node Creation

    private static let birdName = "bird"

    private func makeBird() -> SKSpriteNode {
        SKSpriteNode(
            texture: BirdArt.textures(named: "yellow")[0]
        ).then {
            $0.name = Self.birdName
            $0.setScale(Constants.birdScale)
            $0.zPosition = GameZPosition.bird
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2 + 75
            )

            $0.physicsBody = SKPhysicsBody(
                circleOfRadius: $0.height / 2
            ).then {
                $0.isDynamic = false
                $0.categoryBitMask = PhysicsCategory.bird
                // It only looks for contacts.
                $0.affectedByGravity = false
                $0.collisionBitMask = 0
                $0.contactTestBitMask =
                    PhysicsCategory.land |
                    PhysicsCategory.pipe
            }
        }
    }

    private func makeGround() -> SKNode {
        SKNode().then {
            $0.position = CGPoint(
                x: 0,
                y: groundTexture.height
            )

            $0.zPosition = GameZPosition.land

            $0.physicsBody = SKPhysicsBody(
                rectangleOf: CGSize(
                    width: width,
                    height: groundTexture.height * 2
                )
            ).then {
                $0.isDynamic = false
                $0.categoryBitMask = PhysicsCategory.land
            }
        }
    }

    private func makeFlappyBird() -> SKSpriteNode {
        SKSpriteNode(
            texture: flappyBirdTexture
        ).then {
            $0.setScale(1.5)
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2 + 200
            )
        }
    }

    private func makeGetReady() -> SKSpriteNode {
        SKSpriteNode(
            texture: getReadyTexture
        ).then {
            $0.setScale(1.2)
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2 + 130
            )
        }
    }

    private func makeTapTap() -> SKSpriteNode {
        SKSpriteNode(
            texture: tapTapTexture
        ).then {
            $0.setScale(1.5)
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2
            )
        }
    }

    private func makeGameOverNode() -> SKSpriteNode {
        SKSpriteNode(
            texture: gameOverTexture
        ).then {
            $0.setScale(1.5)
            $0.zPosition = GameZPosition.score
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2 + 210
            )
        }
    }

    private func makeResultNode() -> ResultBoard {
        ResultBoard(score: score).then {
            $0.zPosition = GameZPosition.result
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2 + 75
            )
        }
    }

    private func makeSettingsNode() -> SettingsPanel {
        SettingsPanel(
            settings: settings,
            bird: birds.textures(of: birds.choice),
            showsLinks: !isPausedByUser
        ).then {
            $0.setScale(Constants.settingsPanelScale)
            $0.zPosition = GameZPosition.resultText + 5
            $0.position = panelPosition
            $0.position.y -= max($0.panelHeight - Constants.centeredPanelHeight, 0) *
                Constants.settingsPanelScale / 2
        }
    }

    private var panelPosition: CGPoint {
        CGPoint(
            x: width / 2,
            y: height / 2 + Constants.panelOffsetY
        )
    }

    private func makePlayButton() -> SKSpriteNode {
        PixelButton(.play).then {
            $0.name = "play"
            $0.setScale(Constants.playButtonScale)
            $0.position = Self.playButtonPosition()
            $0.position.x -= Self.playButtonShift
        }
    }
    
    /// The bird sits left of center, but never so far left that a portrait
    /// view onto a wide scene would crop it out.
    private var birdStartX: CGFloat {
        width / 2 - min(width / 10, 102.4)
    }

    /// The part of the scene that is on screen.
    private var visibleFrame: CGRect {
        guard let camera else {
            return frame
        }

        let size = CGSize(
            width: width * camera.xScale,
            height: height * camera.yScale
        )

        return CGRect(
            x: camera.position.x - size.width / 2,
            y: camera.position.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private func pauseButtonPosition() -> CGPoint {
        cornerPosition(isRight: false)
    }

    /// The center of a pause button in one of the top corners.
    private func cornerPosition(isRight: Bool) -> CGPoint {
        #if os(watchOS)
        let cornerInScene = CGPoint(
            x: isRight ? visibleFrame.maxX : visibleFrame.minX,
            y: visibleFrame.maxY
        )
        #else
        guard let view = self.view else {
            return CGPoint(
                x: isRight ? width - 32 : 32,
                y: height - 32
            )
        }

        let safeInsets = view.safeAreaInsets

        let cornerX = isRight
            ? view.bounds.maxX - safeInsets.right
            : view.bounds.minX + safeInsets.left

        // Top corner of the device's safe area, in SKView coordinates.
        #if os(macOS)
        let cornerInView = CGPoint(
            x: cornerX,
            y: view.bounds.maxY - safeInsets.top
        )
        #else
        let cornerInView = CGPoint(
            x: cornerX,
            y: view.bounds.minY + safeInsets.top
        )
        #endif

        // Convert the actual visible corner into scene coordinates.
        let cornerInScene = convertPoint(fromView: cornerInView)
        #endif

        // The button's position is its center.
        let buttonHalfWidth =
            PixelButton.Background.small.size.width *
            Constants.pauseButtonScale / 2

        let buttonHalfHeight =
            PixelButton.Background.small.size.height *
            Constants.pauseButtonScale / 2

        let margin = Constants.pauseButtonMargin

        return CGPoint(
            x: cornerInScene.x + (buttonHalfWidth + margin) * (isRight ? -1 : 1),
            y: cornerInScene.y - buttonHalfHeight - margin
        )
    }

    private func makePauseButton() -> SKSpriteNode {
        PixelButton(.pause).then {
            $0.name = "pause"
            #if os(tvOS)
            // Nothing can point at it: Play/Pause on the remote does this.
            $0.isHidden = true
            #endif
            $0.setScale(Constants.pauseButtonScale)
            $0.position = pauseButtonPosition()
            $0.zPosition = 100
        }
    }

    private func makePauseMenu() -> PauseMenu {
        let center = CGPoint(x: width / 2, y: height / 2)
        let resume = Self.playButtonPosition()

        #if os(watchOS)
        let rowY = resume.y - center.y + 122
        let spacing: CGFloat = 0
        #else
        let rowY: CGFloat = -25
        let spacing = Constants.menuButtonSpacing
        #endif

        return PauseMenu(
            resumePosition: CGPoint(x: resume.x - center.x, y: resume.y - center.y),
            resumeScale: Constants.playButtonScale,
            rowY: rowY,
            buttonScale: Constants.settingsButtonScale,
            spacing: spacing
        ).then {
            $0.position = center
            $0.zPosition = GameZPosition.resultText + 5
        }
    }

    private func makeMenuButton(_ icon: PixelButton.Icon, named name: String) -> SKSpriteNode {
        PixelButton(icon).then {
            $0.name = name
            $0.setScale(Constants.settingsButtonScale)
        }
    }

    private func makeReplayControls() -> ReplayControls {
        ReplayControls().then {
            $0.zPosition = GameZPosition.resultText + 5
            #if os(watchOS)
            $0.position = CGPoint(x: width / 2, y: visibleFrame.minY + 56)
            #else
            // On the ground, out of the bird's way.
            $0.position = CGPoint(x: width / 2, y: 120)
            #endif
        }
    }

    private func makeExitReplayButton() -> SKSpriteNode {
        PixelButton(.close).then {
            $0.name = "exitReplay"
            $0.zPosition = GameZPosition.resultText + 5
            $0.setScale(Constants.pauseButtonScale)
        }
    }

    private func makeReplayLabel() -> SKNode {
        makeStatusLabel(localized("REPLAY"), alignment: .center).then {
            $0.position = CGPoint(x: width / 2, y: 3 * height / 4 - 26)
        }
    }

    /// White text in the font of the loading screen, with a shadow to stand out
    /// from the clouds and pipes.
    private func makeStatusLabel(
        _ text: String,
        alignment: SKLabelHorizontalAlignmentMode
    ) -> SKNode {
        if PixelText.needsPixelText(text) {
            let label = PixelText.makeLabel([text], style: .banner).then {
                $0.anchorPoint.x = alignment == .right ? 1 : 0.5
                // As tall as the font below.
                $0.setScale(1.5)
            }

            return SKNode().then {
                $0.zPosition = GameZPosition.score
                $0.addChild(label)
            }
        }

        // A multiple of 8 keeps the font's pixels even. Drawn larger and scaled
        // down, it stays sharp on every screen.
        let size: CGFloat = 16
        let detail: CGFloat = 4
        let shadowOffset = size / 8

        func makeText(_ color: SKColor) -> SKLabelNode {
            SKLabelNode(fontNamed: Theme.fontName).then {
                $0.text = text
                $0.fontSize = size * detail
                $0.fontColor = color
                $0.horizontalAlignmentMode = alignment
                $0.verticalAlignmentMode = .center
                $0.setScale(1 / detail)
            }
        }

        let shadow = makeText(.theme(.statusShadow))
        shadow.position = CGPoint(x: shadowOffset, y: -shadowOffset)

        let label = makeText(.theme(.statusText))
        label.zPosition = 1

        return SKNode().then {
            $0.zPosition = GameZPosition.score
            $0.addChild(shadow)
            $0.addChild(label)
        }
    }

    private func makePauseOverlay() -> SKShapeNode {
        SKShapeNode(
            rect: CGRect(
                x: 0,
                y: 0,
                width: width,
                height: height
            )
        ).then {
            $0.name = "pauseOverlay"
            $0.fillColor = .theme(.pauseOverlay)
            $0.strokeColor = .clear
            $0.alpha = 0.55
            $0.zPosition = GameZPosition.resultText + 4
        }
    }

    // MARK: Bird

    /// Picks a bird for the next round.
    private func updateBirdTextures() {
        switch birds.choice {
        case .random:
            useRandomBird()
        case .named(let name):
            useBird(name)
        case .custom:
            useBird("custom", colors: birds.colors(of: birds.choice))
        }
    }

    private func useRandomBird() {
        if settings[.randomColors] {
            useBird("custom", colors: .random())
            return
        }

        let randomValue = Float.random(in: 0..<1)
        let color: String

        if settings[.newBirds] {
            switch randomValue {
            case ..<0.161:
                color = "yellow"
            case ..<0.322:
                color = "red"
            case ..<0.483:
                color = "blue"
            case ..<0.644:
                color = "green"
            case ..<0.805:
                color = "peach"
            case ..<0.97:
                color = "purple"
            default:
                color = "kup"
            }
        } else {
            switch randomValue {
            case ..<0.33:
                color = "yellow"
            case ..<0.66:
                color = "red"
            default:
                color = "blue"
            }
        }

        useBird(color)
    }

    /// Uses a bird by name, or one with its own colors.
    private func useBird(_ name: String, colors: BirdColors? = nil) {
        birdColor = name
        customBirdColors = colors
        paintBird(colors.map { BirdArt.textures($0) } ?? BirdArt.textures(named: name))
    }

    private func paintBird(_ textures: [SKTexture]) {
        birdTextures = textures

        if isRoundRunning, flightStyle == .original {
            bird.removeAction(forKey: "birdAnimation")
            bird.texture = birdTextures[1]
        } else {
            // The animation doesn't run while the bird is stopped.
            bird.texture = birdTextures[0]
            applyBirdAnimation()
        }
    }

    /// Flaps until the round starts, or all the time in the older styles.
    private func applyBirdAnimation() {
        runWingAnimation(
            .repeatForever(
                .animate(
                    with: BirdFlight.wingBeat.map { birdTextures[$0] },
                    timePerFrame: flightStyle == .original
                        ? BirdFlight.idleFrameDuration
                        : Constants.legacyWingFrameDuration
                )
            )
        )
    }

    /// Ends with the wings in the center, where they stay until the next flap.
    private func playFlapAnimation() {
        runWingAnimation(
            .repeat(
                .animate(
                    with: BirdFlight.wingBeat.map { birdTextures[$0] },
                    timePerFrame: BirdFlight.flapFrameDuration
                ),
                count: BirdFlight.beatsPerFlap
            )
        )
    }

    private func runWingAnimation(_ animation: SKAction) {
        bird.removeAction(forKey: "birdAnimation")
        bird.run(animation, withKey: "birdAnimation")
    }

    private func startIdleAnimation() {
        if bird.action(forKey: "idle") != nil {
            bird.position.y = idleY
        } else {
            idleY = bird.position.y
        }

        bird.removeAction(forKey: "idle")

        bird.run(
            idleAnimation,
            withKey: "idle"
        )
    }

    private func stopIdleAnimation() {
        bird.removeAction(forKey: "idle")
    }

    private func flapBird() {
        guard moving.speed > 0 else {
            return
        }

        guard bird.physicsBody?.isDynamic == true else {
            return
        }

        guard bird.position.y < visibleFrame.maxY + Constants.minimumBirdYOffset else {
            return
        }

        recorder?.addFlap(at: roundTime, flight)
        flapCount += 1

        lastFlapTime = CFAbsoluteTimeGetCurrent()

        switch flightStyle {
        case .original:
            playFlapAnimation()
        case .legacy:
            bird.zRotation = Constants.legacyFlapRotation
        case .classic:
            break
        }

        flight?.flap()

        playSound(.flap)
    }

    private func startFlight() {
        flight = BirdFlight(
            flightStyle,
            y: bird.position.y,
            floor: groundTexture.height * 2 + bird.height / 2
        )

        bird.physicsBody?.isDynamic = true

        // It depends on how the bird moves.
        autopilot = makeAutopilot()
    }

    private func advanceFlight() {
        guard isRoundRunning, var flight else {
            return
        }

        flight.advance(by: frameDuration)
        self.flight = flight

        bird.position.y = flight.drawnY

        if flightStyle == .original {
            bird.zRotation = flight.drawnRotation
        }

        bird.physicsBody?.velocity = .zero

        if !isShowingGameOver, !devOptions[.invincible], isBirdInPipe {
            handlePipeCollision()
        }

        if flight.isOnGround, !devOptions[.invincible] || isShowingGameOver {
            handleGroundCollision()
        }
    }

    /// For legacy and classic.
    private func updateBirdRotation() {
        guard let velocityY = flight?.velocity else {
            return
        }

        let targetRotation = min(
            max(
                velocityY *
                    (velocityY < 0.4 ? 0.003 : 0.001),
                -1.57
            ),
            0.6
        )

        // Classic: the nose follows the velocity straight away, instead of
        // staying up for a moment after each flap.
        if flightStyle == .classic {
            // No key: these are meant to overlap. Replacing the previous one
            // each frame would never let any of them progress.
            bird.run(
                .rotate(
                    toAngle: targetRotation,
                    duration: Constants.classicTiltDuration
                )
            )
            bird.speed = (targetRotation < -0.7 ? 2 : 1) * CGFloat(clockSpeed)
            return
        }

        let timeSinceFlap =
            (CFAbsoluteTimeGetCurrent() - lastFlapTime) * clockSpeed

        if timeSinceFlap < Constants.legacyFlapRotationHold {
            bird.zRotation = Constants.legacyFlapRotation
            return
        }

        bird.zRotation +=
            (targetRotation - bird.zRotation) * 0.15

        bird.speed = (targetRotation < -0.7 ? 2 : 1) * CGFloat(clockSpeed)
    }

    // MARK: Game Loop

    /// Leaving the app pauses every node, but coming back only unpauses the ones
    /// that are still in the scene. Wake up the others when they return to it.
    override func addChild(_ node: SKNode) {
        node.isPaused = false
        super.addChild(node)
    }

    override func update(_ currentTime: TimeInterval) {
        if isPausedByUser {
            // Keep the clock in step with the physics when the round goes on.
            lastUpdateTime = currentTime
            updateSelectionCursor()
            return
        }

        advanceRound(to: currentTime)
        advancePipeEntrance(to: currentTime)
        flyAutopilot()
        updateSelectionCursor()

        guard !hasHitGround, replayPlayer == nil else {
            return
        }

        if flightStyle != .original {
            updateBirdRotation()
        }

        advanceFlight()
    }

    override func didSimulatePhysics() {
        guard isRoundRunning, replayPlayer == nil, !isPausedByUser else {
            return
        }

        recorder?.addFrame(
            ReplayFrame(
                time: roundTime,
                y: bird.position.y,
                rotation: bird.zRotation
            )
        )

        if hasHitGround {
            isRoundRunning = false
            saveReplay()
            recordStats()
        }
    }

    private func advanceRound(to currentTime: TimeInterval) {
        guard isRoundRunning, replayControls?.isReplayPaused != true else {
            lastUpdateTime = nil
            return
        }

        let elapsed = currentTime - (lastUpdateTime ?? currentTime)
        lastUpdateTime = currentTime
        let realDuration = min(max(elapsed, 0), Constants.longestFrame)
        let replaySpeed = replayControls?.replaySpeed ?? 1
        frameDuration = realDuration * clockSpeed
        roundTime += frameDuration * replaySpeed

        if !isShowingGameOver {
            timerTime += realDuration * replaySpeed
        }

        updateTimer()

        if replayPlayer != nil {
            updateReplay()
        } else if !isShowingGameOver {
            updatePipes(at: roundTime)
        }
    }

    // MARK: Speed and Timer

    /// Keeps SpriteKit in step with the round clock.
    private func applyClockSpeed() {
        guard replayPlayer == nil else {
            applyReplaySpeed()
            return
        }

        guard !isPausedByUser, !isShowingGameOver else {
            return
        }

        physicsWorld.speed = CGFloat(clockSpeed)
        moving.speed = CGFloat(clockSpeed)
        bird.speed = CGFloat(clockSpeed)
    }

    private func updateTimer() {
        guard settings[.timer] else {
            timerLabel.removeFromParent()
            return
        }

        if timerLabel.parent == nil {
            addChild(timerLabel)
        }

        // Drawing text takes a while, so the hundredths wait for the end.
        let hundredths = Int(timerTime * 100)
        let text = String(format: "%d:%02d.", hundredths / 6000, hundredths / 100 % 60) +
            (isShowingGameOver
                ? String(format: "%02d", hundredths % 100)
                : "\(hundredths / 10 % 10)")

        guard text != timerText else {
            return
        }

        timerText = text
        timerLabel.children.forEach { ($0 as? SKLabelNode)?.text = text }
    }

    // MARK: Input

    #if os(iOS)
    override func touchesBegan(
        _ touches: Set<UITouch>?,
        with event: UIEvent?
    ) {
        guard let touch = touches?.first else {
            return
        }

        // It's only for controllers here. Hide it now, or it would be in the way
        // of the touch.
        showsSelection = false
        updateSelectionCursor()
        handleTap(at: touch.location(in: self))
    }
    #endif

    func handleTap(at location: CGPoint) {
        performAction(named: atPoint(location).name)
    }

    private func performAction(named name: String?) {
        if let setting = name.flatMap(GameSetting.init(buttonName:)) {
            toggleSetting(setting)
            return
        }

        if let setting = name.flatMap(GameSetting.init(infoButtonName:)) {
            pressFeedback()
            settingsNode.showInfo(for: setting)
            return
        }

        if let action = name.flatMap(ReplayPanel.RowAction.init(buttonName:)) {
            handleReplayRow(action)
            return
        }

        if let option = name.flatMap(DevOption.init(buttonName:)) {
            toggleDevOption(option)
            return
        }

        if let key = name.flatMap(DevKey.init(buttonName:)) {
            pressDevKey(key)
            return
        }

        if let entry = name.flatMap({ leaderboardPanel?.entry(buttonName: $0) }) {
            watchReplay(of: entry)
            return
        }

        if let option = name.flatMap({ leaderboardPanel?.filterOption(buttonName: $0) }) {
            changeLeaderboard { $0.changeFilter(option) }
            return
        }

        if let action = name.flatMap({ leaderboardPanel?.playerAction(buttonName: $0) }) {
            handlePlayerAction(action)
            return
        }

        if let key = name.flatMap({ leaderboardPanel?.key(buttonName: $0) }) {
            pressCodeKey(key)
            return
        }

        if let action = name.flatMap(UpdatePanel.action) {
            handleUpdateAction(action)
            return
        }

        if let name, ThemePanel.isButton(name) {
            handleThemeButton(name)
            return
        }

        if let name, BirdPanel.isButton(name) {
            handleBirdButton(name)
            return
        }

        switch name {
        case ThemePanel.openButtonName:
            handleThemesTap()

        case BirdPanel.openButtonName:
            handleBirdsTap()

        case Self.birdName:
            // It's only a button on the home screen.
            if isMenuShowing, !isGameOver, replayPlayer == nil {
                handleBirdsTap()
            } else {
                handleGameTap()
            }

        case UpdatePanel.backButtonName:
            handleUpdateAction(.later)

        case LeaderboardPanel.openButtonName:
            handleLeaderboardTap()

        case LeaderboardPanel.backButtonName:
            handleLeaderboardBack()

        case LeaderboardPanel.filtersButtonName:
            changeLeaderboard { $0.showFilters() }

        case LeaderboardPanel.resetButtonName:
            changeLeaderboard { $0.resetFilters() }

        case LeaderboardPanel.windowButtonName:
            changeLeaderboard { $0.showNextWindow() }

        case LeaderboardPanel.previousPageButtonName:
            changeLeaderboard { $0.turnPage(by: -1) }

        case LeaderboardPanel.nextPageButtonName:
            changeLeaderboard { $0.turnPage(by: 1) }

        case LeaderboardPanel.playerButtonName:
            handlePlayerTap()

        case "play":
            handlePlayTap()

        case DevPanel.openButtonName:
            handleDevTap()

        case DevPanel.seedButtonName:
            pressFeedback()
            showDevPanel(.seed)

        case DevPanel.backButtonName:
            handleDevBack()

        case "pause":
            handlePauseTap()

        case PauseMenu.resumeButtonName:
            handleResumeTap()

        case PauseMenu.restartButtonName:
            leaveRound { $0.startOver() }

        case PauseMenu.homeButtonName:
            leaveRound { $0.goHome() }

        case PauseMenu.settingsButtonName:
            handlePauseSettingsTap()

        case "settings":
            handleSettingsTap()

        case "github":
            handleGitHubTap()

        #if os(iOS) || os(macOS)
        case "shareScore":
            shareScore()

        case StatsPanel.shareButtonName:
            shareBestScore()

        case ReplayControls.shareButtonName:
            shareReplay()

        case ReplayPanel.importButtonName:
            chooseReplay()
        #endif

        case SettingsPanel.replaysButtonName:
            handleReplaysTap()

        case ReplayPanel.backButtonName:
            handleReplaysBack()

        case SettingsPanel.statsButtonName:
            handleStatsTap()

        case StatsPanel.backButtonName:
            handleStatsBack()

        case ReplayControls.pauseButtonName:
            toggleReplayPause()

        case ReplayControls.speedButtonName:
            changeReplaySpeed()

        case ReplayControls.restartButtonName:
            restartReplay()

        case ReplayPanel.previousButtonName:
            turnReplayPage(by: -1)

        case ReplayPanel.nextButtonName:
            turnReplayPage(by: 1)

        case "exitReplay":
            exitReplay()

        case SettingsPanel.backButtonName:
            handleSettingsBack()

        case SettingsPanel.closeInfoButtonName:
            closeSettingInfo()

        case SettingsPanel.nextPageButtonName:
            playSound(.swoosh)

            if settings[.haptics] {
                feedback.impact()
            }

            settingsNode.showNextPage()

        case SettingsPanel.previousPageButtonName:
            playSound(.swoosh)

            if settings[.haptics] {
                feedback.impact()
            }

            settingsNode.showPreviousPage()

        default:
            handleGameTap()
        }
    }

    public func keyboardFlapp() {
        handleGameTap()
    }

    private func handleGameTap() {
        guard !isPausedByUser, devPanel == nil else {
            return
        }

        if isWaitingToStart {
            startGame()
            return
        }

        guard !isAutopilotOn else {
            return
        }

        flapBird()
    }

    private func startGame() {
        guard isWaitingToStart else {
            return
        }

        isWaitingToStart = false
        gameStartTime = CFAbsoluteTimeGetCurrent()

        stopIdleAnimation()

        removeStartUI()

        pauseButton.removeAllActions()
        pauseButton.position = pauseButtonPosition()
        pauseButton.setScale(0)
        addChild(pauseButton)

        pauseButton.run(
            .scale(to: Constants.pauseButtonScale, duration: 0.1)
        )

        isAutopilotRound = isAutopilotOn
        lastAutopilotFlap = 0

        isDevRound = devOptions.changesRound

        let firstMovingPipe = devOptions[.movingPipes]
            ? 0
            : settings[.movingPipes] ? PipeMotion.stillPipes : nil

        // A new level every round. For the leaderboard, the server picks it.
        onlineRound = countsTowardScores ? Leaderboard.onMain { $0.takeRound() } : nil
        let seed = devOptions[.fixedSeed]
            ? devOptions.seed
            : onlineRound?.seed ?? .random(in: .min ... .max)
        devOptions.lastSeed = seed

        let startPipe = devOptions.startPipe
        let hasEndgame = devOptions.hasEndgame

        // Even if replays aren't saved, a best score needs its round.
        recorder = ReplayRecorder(
            seed: seed,
            birdColor: birdColor,
            customColors: customBirdColors,
            isNight: isNight,
            isAutopilot: isAutopilotRound,
            firstMovingPipe: firstMovingPipe,
            hasEndgame: hasEndgame,
            startPipe: startPipe,
            flightStyle: flightStyle,
            difficulty: settings.difficulty,
            provableFrom: isDevRound ? nil : bird.position.y
        )

        flapCount = 0
        startLevel(
            seed: seed,
            firstMovingPipe: firstMovingPipe,
            hasEndgame: hasEndgame,
            startPipe: startPipe,
            difficulty: settings.difficulty
        )

        startFlight()

        flapBird()
    }

    private func removeStartUI() {
        tapTap.run(
            SKAction.sequence([
                .scale(to: 0, duration: 0.1),
                .removeFromParent(),
                .scale(to: 1.5, duration: 0)
            ])
        )

        getReady.run(
            SKAction.sequence([
                .scale(to: 0, duration: 0.1),
                .removeFromParent(),
                .scale(to: 1.2, duration: 0)
            ])
        )
    }

    // MARK: Play Button

    private func handlePlayTap() {
        guard !Self.hitButton else {
            return
        }

        Self.hitButton = true

        playSound(.swoosh)

        playButton.setScale(
            Constants.playButtonScale * Constants.pressedScale
        )

        run(
            SKAction.sequence([
                .wait(forDuration: 0.1),
                .run { [weak self] in
                    guard let self else { return }

                    if self.settings[.haptics] {
                        self.feedback.impact()
                    }
                },
                .run { [weak self] in
                    self?.playButton.setScale(Constants.playButtonScale)
                },
                .run { [weak self] in
                    self?.flashScreen(
                        color: .black,
                        fadeInDuration: 0.25,
                        peakAlpha: 1,
                        fadeOutDuration: 0.25
                    )
                },
                .wait(forDuration: 0.25)
            ]),
            completion: { [weak self] in
                self?.prepareNewGame()
            }
        )
    }
    
    private func handlePauseTap() {
        guard !Self.hitButton,
              !isWaitingToStart,
              !isGameOver,
              !isShowingGameOver,
              !isPausedByUser || isCountingDown else {
            return
        }

        Self.hitButton = true
        isPausedByUser = true

        playSound(.swoosh)

        if settings[.haptics] {
            feedback.impact()
        }

        pauseButton.removeAllActions()
        pauseButton.removeFromParent()

        stopCountdown()
        setWorldFrozen(true)

        pauseOverlay.removeAllActions()
        pauseOverlay.removeFromParent()
        pauseOverlay.alpha = 0.55
        addChild(pauseOverlay)

        selectedButtonName = PauseMenu.resumeButtonName
        showPauseMenu()
        unlockButtons()
    }

    private func setWorldFrozen(_ isFrozen: Bool) {
        let speed = isFrozen ? 0 : CGFloat(clockSpeed)

        physicsWorld.speed = speed
        moving.speed = speed
        bird.speed = speed
        actLabel?.speed = isFrozen ? 0 : 1
    }

    private func showPauseMenu() {
        pauseMenu.removeAllActions()
        pauseMenu.removeFromParent()
        pauseMenu.setScale(0)
        addChild(pauseMenu)
        resize(pauseMenu, to: 1)
    }

    private func handlePauseSettingsTap() {
        guard isPausedByUser, !Self.hitButton else {
            return
        }

        pressFeedback()
        showSettings()
    }

    /// Ends a paused round early. It still counts toward the best score and the
    /// stats, but isn't saved as a replay.
    private func leaveRound(then show: @escaping (GameScene) -> Void) {
        guard isPausedByUser, !Self.hitButton else {
            return
        }

        pressFeedback()
        countUnfinishedRound()

        fadeThroughBlack { [weak self] in
            self.map(show)
        }
    }

    private func countUnfinishedRound() {
        guard score > 0 else {
            return
        }

        crashTime = timerTime
        recordStats()

        if var recorder {
            recorder.addCrash(at: roundTime)
            let replay = recorder.finish(score: score)
            saveBestRound(replay)
            submitScore(replay)
        }

        saveBestScore()
    }

    /// For rounds that end without the scoreboard, which does this by itself.
    private func saveBestScore() {
        if countsTowardScores, score > ResultBoard.bestScore(scoreCategory, difficulty) {
            ResultBoard.setBestScore(score, scoreCategory, difficulty)
        }
    }

    private func startOver() {
        resetScene()
        updateBirdTextures()
        Self.hitButton = false
    }

    private func goHome() {
        returnToMenu()
        updateSky()
        selectedButtonName = "play"
        showMenu()
        unlockButtons()
        checkForUpdate()
    }

    private func handleResumeTap() {
        guard isPausedByUser, !isCountingDown, !Self.hitButton else {
            return
        }

        playSound(.swoosh)

        if settings[.haptics] {
            feedback.impact()
        }

        pauseMenu.removeFromParent()
        settingsNode.removeFromParent()
        closeBirdPanel()
        closeDevPanel()

        pauseOverlay.run(
            .sequence([
                .fadeOut(withDuration: 0.1),
                .removeFromParent()
            ])
        )

        pauseButton.removeAllActions()
        pauseButton.position = pauseButtonPosition()
        pauseButton.setScale(0)
        addChild(pauseButton)

        pauseButton.run(
            .sequence([
                .scale(
                    to: Constants.pauseButtonScale * 0.875,
                    duration: 0.1
                ),
                .scale(
                    to: Constants.pauseButtonScale,
                    duration: 0.1
                )
            ])
        )

        startCountdown()
    }

    private func startCountdown() {
        let steps = (1...Constants.countdownStart).reversed().map { number in
            SKAction.sequence([
                .run { [weak self] in
                    self?.countdownLabel.value = number
                    self?.countdownLabel.setScale(1.3)
                },
                .scale(to: 1, duration: 0.15),
                .wait(forDuration: Constants.countdownStep - 0.15)
            ])
        }

        // Two numbers this close together would be confusing.
        scoreLabelNode.isHidden = true
        addChild(countdownLabel)
        countdownLabel.run(.sequence(steps)) { [weak self] in
            self?.resumeRound()
        }
    }

    private func stopCountdown() {
        countdownLabel.removeAllActions()
        countdownLabel.removeFromParent()
        scoreLabelNode.isHidden = false
    }

    private func resumeRound() {
        stopCountdown()
        isPausedByUser = false
        setWorldFrozen(false)

        // These may have changed in the settings.
        autopilot = makeAutopilot()
    }

    private func prepareNewGame() {
        if isGameOver {
            resetScene()
            updateBirdTextures()
        } else {
            prepareInitialGame()
            updateBirdTextures()
        }

        removeMenuButtons()
        Leaderboard.onMain { $0.prepareRound() }

        isWaitingToStart = true
        isGameOver = false
        Self.hitButton = false
    }

    private func prepareInitialGame() {
        bird.removeAction(forKey: "idle")

        addChild(tapTap)
        addChild(getReady)
        addChild(scoreLabelNode)

        bird.position = CGPoint(
            x: birdStartX,
            y: height / 2
        )

        flappyBird.removeFromParent()

        startIdleAnimation()
    }

    // MARK: Settings UI

    private func handleSettingsTap() {
        guard !Self.hitButton else {
            return
        }

        Self.hitButton = true

        playSound(.swoosh)

        Self.settingsButton.setScale(
            Constants.settingsButtonScale * Constants.pressedScale
        )

        run(
            SKAction.sequence([
                .wait(forDuration: 0.1),
                .run { [weak self] in
                    guard let self else { return }

                    if self.settings[.haptics] {
                        self.feedback.impact()
                    }
                },
                .run {
                    Self.settingsButton.setScale(Constants.settingsButtonScale)
                },
                .wait(forDuration: 0.1)
            ]),
            completion: { [weak self] in
                self?.showSettings()
            }
        )
    }

    private func showSettings() {
        hideMenu()
        // A watch can't go on to the replays or stats during a round.
        settingsNode = makeSettingsNode()
        openPanel(settingsNode)
        unlockButtons()
    }

    private func removeMenuButtons() {
        (allMenuButtons + mainButtons).forEach { $0.removeFromParent() }
    }

    /// Makes room for a panel.
    private func hideMenu() {
        guard !isPausedByUser else {
            pauseMenu.removeFromParent()
            return
        }

        (menuRow + mainButtons).forEach { resize($0, to: 0) }
        resize(isGameOver ? resultNode : bird, to: 0)
    }

    private func showMenu() {
        guard !isPausedByUser else {
            showPauseMenu()
            return
        }

        menuRow.forEach {
            resize($0, to: Constants.settingsButtonScale)
        }
        mainButtons.forEach { resize($0, to: Constants.playButtonScale) }

        if isGameOver {
            resize(resultNode, to: 1.2)
        } else {
            resize(bird, to: Constants.birdScale)
        }
    }

    private func resize(_ node: SKNode, to scale: CGFloat) {
        scaleTwice(
            node: node,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: scale,
            secondScaleDuration: 0.1
        )
    }

    private func openPanel(_ panel: SKNode) {
        panel.removeAllActions()
        panel.setScale(0)
        addChild(panel)
        resize(panel, to: Constants.settingsPanelScale)
    }

    private func closeSettingInfo() {
        pressFeedback()
        settingsNode.hideInfo()
    }

    private func handleSettingsBack() {
        playSound(.swoosh)

        settingsNode.backButton.setScale(0.8)

        run(
            SKAction.sequence([
                .wait(forDuration: 0.1),
                .run { [weak self] in
                    guard let self else { return }

                    if self.settings[.haptics] {
                        self.feedback.impact()
                    }
                },
                .run {
                    self.settingsNode.backButton.setScale(1)
                },
                .wait(forDuration: 0.1)
            ]),
            completion: { [weak self] in
                self?.hideSettings()
            }
        )
    }

    private func hideSettings() {
        // Resuming closes them too.
        guard settingsNode.parent != nil else {
            return
        }

        settingsNode.removeFromParent()
        showMenu()
        checkForUpdate()
    }

    /// Presses a menu button, then replaces the menu with a panel.
    private func openFromMenu(
        _ button: SKNode,
        scale: CGFloat = Constants.settingsButtonScale,
        show: @escaping () -> Void
    ) {
        guard !Self.hitButton else {
            return
        }

        Self.hitButton = true

        playSound(.swoosh)

        button.setScale(scale * Constants.pressedScale)

        run(
            .wait(forDuration: 0.2),
            completion: { [weak self] in
                guard let self else { return }

                if self.settings[.haptics] {
                    self.feedback.impact()
                }

                // On a watch, these are opened from the settings.
                if self.settingsNode.parent != nil {
                    self.settingsNode.removeFromParent()
                } else {
                    self.hideMenu()
                }

                show()
            }
        )
    }

    private func pressFeedback() {
        playSound(.swoosh)

        if settings[.haptics] {
            feedback.impact()
        }
    }

    // MARK: Stats

    private func recordStats() {
        guard countsTowardScores else {
            return
        }

        var stats = GameStats.load()
        stats.addRound(score: score, flaps: flapCount, seconds: crashTime)
        stats.save()
    }

    private func handleStatsTap() {
        openFromMenu(statsButton) { [weak self] in
            self?.showStats()
        }
    }

    private func showStats() {
        let panel = StatsPanel(
            stats: .load(),
            bestScore: ResultBoard.bestScore(.still),
            bestMovingScore: ResultBoard.bestScore(.moving)
        )

        for (row, category) in [ScoreCategory.still, .moving].enumerated() {
            ResultBoard.checkBest(category) { [weak panel] isVerified in
                if isVerified {
                    panel?.showVerified(row)
                }
            }
        }

        panel.zPosition = settingsNode.zPosition
        panel.position = panelPosition

        statsPanel = panel
        openPanel(panel)
        unlockButtons()
    }

    private func handleStatsBack() {
        guard let statsPanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        statsPanel.removeFromParent()
        self.statsPanel = nil
        showMenu()
    }

    // MARK: Theme Panel

    private func handleThemesTap() {
        guard !Self.hitButton, !isPausedByUser, themePanel == nil else {
            return
        }

        pressFeedback()
        settingsNode.removeFromParent()
        showThemes()
    }

    private func showThemes() {
        let panel = ThemePanel()
        panel.zPosition = settingsNode.zPosition
        panel.position = panelPosition
        panel.use = { Self.change(to: $0) }
        panel.showProblem = { [weak self] in self?.showThemeProblem($0) }
        themePanel = panel
        openPanel(panel)
    }

    private func handleThemeButton(_ name: String) {
        guard let themePanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        switch themePanel.press(name) {
        case .close: leaveThemes()
        case .askAddress: askThemeAddress()
        case nil: break
        }
    }

    private func handleThemesBack() {
        guard let themePanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        if !themePanel.goBack() {
            leaveThemes()
        }
    }

    /// Always to the settings, where the panel is opened from.
    private func leaveThemes() {
        closeThemePanel()
        settingsNode = makeSettingsNode()
        settingsNode.showThemesPage()
        openPanel(settingsNode)
    }

    private func closeThemePanel() {
        themePanel?.removeFromParent()
        themePanel = nil
    }

    private func askThemeAddress(_ last: String = "", problem: String? = nil) {
        #if !os(watchOS)
        guard let view else {
            return
        }

        Dialogs.askName(
            title: localized("Add Themes"),
            message: problem ?? localized(
                "Type name/repo for a repo on GitHub, or the address of any website with themes. " +
                    "Only add sources you trust."
            ),
            name: last,
            confirm: localized("Add"),
            isAddress: true,
            from: view
        ) { [weak self] text in
            if let source = ThemeSource(text) {
                self?.themePanel?.add(source)
            } else {
                // After the last dialog is gone.
                DispatchQueue.main.async {
                    self?.askThemeAddress(text, problem: localized("That isn't an address."))
                }
            }
        }
        #endif
    }

    private func showThemeProblem(_ error: Error) {
        feedback.error()

        let message: String

        switch error as? ThemeProblem {
        case .offline: message = localized("Check your connection, or try again later.")
        case .notFound: message = localized("There is no theme at this address.")
        case .tooNew: message = localized("This theme needs a newer version of the game.")
        case .broken(let details): message = localized("This theme has a mistake in it.") + "\n\n" + details
        case nil: message = error.localizedDescription
        }

        // The panel shows it on a watch.
        #if !os(watchOS)
        if let view {
            Dialogs.tell(title: localized("That didn't work"), message: message, from: view)
        }
        #endif
    }

    // MARK: Birds

    /// From the settings, also during a round, or from the home screen.
    private func handleBirdsTap() {
        guard !Self.hitButton, birdPanel == nil else {
            return
        }

        pressFeedback()

        opensBirdsFromSettings = settingsNode.parent != nil

        if opensBirdsFromSettings {
            settingsNode.removeFromParent()
        } else {
            hideMenu()
        }

        let panel = BirdPanel(birds: birds)
        panel.zPosition = settingsNode.zPosition
        panel.position = panelPosition
        birdPanel = panel
        openPanel(panel)
    }

    private func handleBirdButton(_ name: String) {
        guard let birdPanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        switch name {
        case BirdPanel.shareButtonName:
            shareBird()
        case BirdPanel.codeButtonName:
            askBirdCode()
        default:
            if birdPanel.press(name) {
                useChosenBird()
            } else {
                leaveBirds()
            }
        }
    }

    /// Takes over what changed in the panel.
    private func useChosenBird() {
        guard let birdPanel else {
            return
        }

        let old = birds
        birds = birdPanel.birds

        // During a round, it waits for the next one. Its replay already has a bird.
        if !isPausedByUser,
           birds.choice != old.choice ||
            birds.colors(of: birds.choice) != old.colors(of: old.choice) {
            updateBirdTextures()
        }
    }

    private func shareBird() {
        #if !os(watchOS)
        guard let code = birdPanel?.chosenCode, let view else {
            return
        }

        #if os(tvOS)
        // There's nothing to share with, but it can be read.
        Dialogs.tell(
            title: localized("Bird Code"),
            message: code + "\n\n" + localized("Friends can add your bird with this code."),
            from: view
        )
        #else
        if let button = birdPanel?.buttons.first(where: { $0.name == BirdPanel.shareButtonName }) {
            Sharing.share(text: code, from: view, source: viewFrame(of: button))
        }
        #endif
        #endif
    }

    private func askBirdCode(_ last: String = "", problem: String? = nil) {
        #if !os(watchOS)
        guard let view else {
            return
        }

        Dialogs.askName(
            title: localized("Add a Bird"),
            message: problem ?? localized("Type or paste the code of a friend's bird."),
            name: last,
            confirm: localized("Add"),
            from: view
        ) { [weak self] text in
            if let colors = BirdCode.colors(from: text) {
                self?.birdPanel?.add(colors)
                self?.useChosenBird()
            } else {
                // After the last dialog is gone.
                DispatchQueue.main.async {
                    self?.askBirdCode(text, problem: localized("That isn't the code of a bird."))
                }
            }
        }
        #endif
    }

    private func handleBirdsBack() {
        guard let birdPanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        if !birdPanel.goBack() {
            leaveBirds()
        }
    }

    private func leaveBirds() {
        closeBirdPanel()

        if opensBirdsFromSettings {
            settingsNode.setBird(birds.textures(of: birds.choice))
            openPanel(settingsNode)
        } else {
            showMenu()
        }
    }

    private func closeBirdPanel() {
        birdPanel?.removeFromParent()
        birdPanel = nil
    }

    // MARK: Updates

    /// Tells about a new version, but only on the home screen, where it isn't in
    /// the way. Otherwise it waits for the next time.
    private func checkForUpdate() {
        Task { @MainActor [weak self] in
            await UpdateCheck.refresh()

            // Until the menu is there and has stopped moving.
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            self?.showUpdate()
        }
    }

    private func showUpdate() {
        guard isMenuShowing, !isGameOver, !isPausedByUser, !isAutopilotOn, replayPlayer == nil,
              !Self.hitButton, let version = UpdateCheck.newVersion else {
            return
        }

        Self.hitButton = true
        hideMenu()

        let panel = UpdatePanel(version: version)
        panel.zPosition = settingsNode.zPosition
        panel.position = panelPosition
        updatePanel = panel
        openPanel(panel)

        // Longer than usual, because a tap may have been meant for the menu.
        run(.wait(forDuration: 0.6)) {
            Self.hitButton = false
        }
    }

    private func handleUpdateAction(_ action: UpdatePanel.Action) {
        guard let updatePanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        switch action {
        case .update:
            // If they don't install it, it's back in a few days.
            UpdateCheck.remindLater()
            Platform.open(UpdateCheck.page)
        case .later:
            UpdateCheck.remindLater()
        case .skip:
            UpdateCheck.skip(updatePanel.version)
        case .never:
            settings.change(.updateNotices)
            settingsNode.setToggle(.updateNotices, isOn: settings[.updateNotices])
        }

        updatePanel.removeFromParent()
        self.updatePanel = nil
        showMenu()
    }

    // MARK: Leaderboard

    private func submitScore(_ replay: Replay) {
        guard Leaderboard.isOn, countsTowardScores, score > 0,
              Leaderboard.onMain({ $0.playerName }) != nil else {
            return
        }

        guard let round = onlineRound else {
            // Only for a level from the server.
            showOnlineStatus(
                Leaderboard.onMain { $0.ban } == nil ? localized("NO CONNECTION") : localized("BANNED")
            )
            return
        }

        Leaderboard.onMain {
            $0.submit(replay, for: round) { [weak self] outcome in
                // The next round may have started.
                if Leaderboard.isOn, let self, self.onlineRound?.id == round.id {
                    self.showOnlineStatus(outcome.text)
                }
            }
        }
    }

    private func showOnlineStatus(_ text: String?) {
        onlineStatus = text
        onlineStatusLabel?.removeFromParent()
        onlineStatusLabel = nil

        // It may be known before the results are there.
        guard let text, isGameOver, resultNode.parent != nil else {
            return
        }

        let label = makeStatusLabel(text, alignment: .center)
        label.setScale(min(1, 320 / label.calculateAccumulatedFrame().width))
        label.position = CGPoint(x: width / 2, y: Self.onlineStatusY)
        addChild(label)
        onlineStatusLabel = label
    }

    #if os(watchOS)
    private static let onlineStatusY: CGFloat = 180
    #else
    private static let onlineStatusY: CGFloat = 196
    #endif

    private func updateOnlinePlay() {
        settingsNode.setLeaderboardLink(isOn: Leaderboard.isOn)

        playButton.position.x = Self.playButtonPosition().x - Self.playButtonShift
        leaderboardButton.position.x = Self.playButtonPosition().x + Self.playButtonShift
        leaderboardButton.removeFromParent()

        // Behind the settings, the menu is still there, but has no size.
        if playButton.parent != nil, mainButtons.contains(leaderboardButton) {
            leaderboardButton.setScale(0)
            addChild(leaderboardButton)
        }

        if Leaderboard.isOn {
            Leaderboard.onMain { $0.prepareRound() }
        } else {
            showOnlineStatus(nil)
            Leaderboard.onMain { $0.turnOff() }
        }
    }

    private func handleLeaderboardTap() {
        guard Leaderboard.isOn else {
            return
        }

        openFromMenu(leaderboardButton, scale: Constants.playButtonScale) { [weak self] in
            self?.showLeaderboard()
        }
    }

    private func showLeaderboard() {
        let panel = LeaderboardPanel()
        panel.zPosition = settingsNode.zPosition
        panel.position = panelPosition
        panel.position.y -= max(panel.panelHeight - Constants.centeredPanelHeight, 0) *
            Constants.settingsPanelScale / 2

        panel.isChangingPlayer = isChangingPlayer
        leaderboardPanel = panel
        openPanel(panel)
        unlockButtons()
    }

    private func handleLeaderboardBack() {
        guard isLeaderboardOpen, !Self.hitButton else {
            return
        }

        pressFeedback()
        stopOpeningReplay()

        if leaderboardPanel?.goBack() == true {
            return
        }

        leaderboardPanel?.removeFromParent()
        leaderboardPanel = nil
        showMenu()
    }

    private func changeLeaderboard(_ change: (LeaderboardPanel) -> Void) {
        guard isLeaderboardOpen, !Self.hitButton, let leaderboardPanel else {
            return
        }

        pressFeedback()
        stopOpeningReplay()
        change(leaderboardPanel)
    }

    /// Whatever was tapped last wins, and going back stops it. The buttons are never
    /// locked for it, because it can take a while.
    private func stopOpeningReplay() {
        openingReplay?.cancel()
        openingReplay = nil

        if isLeaderboardOpen {
            leaderboardPanel?.setOpeningReplay(false)
        }
    }

    private func watchReplay(of entry: Leaderboard.Entry) {
        guard isLeaderboardOpen, !Self.hitButton else {
            return
        }

        pressFeedback()
        stopOpeningReplay()
        leaderboardPanel?.setOpeningReplay(true)

        openingReplay = Task { @MainActor [weak self] in
            do {
                let player = try await Leaderboard.shared.replay(of: entry)

                guard let self, !Task.isCancelled, self.isLeaderboardOpen else {
                    return
                }

                self.stopOpeningReplay()

                // Another replay may be opening, from a file.
                if !Self.hitButton {
                    self.fadeThroughBlack { [weak self] in
                        self?.startReplay(player)
                    }
                }
            } catch {
                guard let self, !Task.isCancelled else {
                    return
                }

                self.leaderboardPanel?.showReplayProblem(error)
                self.feedback.error()
            }
        }
    }

    // MARK: Leaderboard Player

    private func handlePlayerTap() {
        guard isLeaderboardOpen, !Self.hitButton, !isChangingPlayer else {
            return
        }

        #if !os(watchOS)
        guard let view else {
            return
        }

        if let ban = Leaderboard.onMain({ $0.ban }) {
            var message = ban.reason

            if let expires = ban.expires {
                let formatter = DateFormatter()
                formatter.locale = Localization.locale
                formatter.dateStyle = .medium
                message += "\n" + localized(
                    "Until %@",
                    formatter.string(from: Date(timeIntervalSince1970: expires))
                )
            }

            pressFeedback()
            stopOpeningReplay()
            Dialogs.tell(title: localized("You are banned"), message: message, from: view)
            return
        }
        #endif

        changeLeaderboard { $0.showPlayer() }
    }

    private func handlePlayerAction(_ action: LeaderboardPanel.PlayerAction) {
        guard isLeaderboardOpen, !Self.hitButton, !isChangingPlayer, let leaderboardPanel else {
            return
        }

        pressFeedback()

        switch action {
        case .join, .rename:
            #if os(watchOS)
            // Nowhere to type, so the name is a random one.
            changePlayer { try await $0.join(as: Leaderboard.randomName()) }
            #else
            askPlayerName()
            #endif

        case .addDevice:
            leaderboardPanel.showCode()

        case .enterCode:
            leaderboardPanel.enterCode()

        case .signOut:
            if leaderboardPanel.confirm(.signOut) {
                changePlayer { try await $0.signOut() }
            }

        case .delete:
            #if os(watchOS)
            if leaderboardPanel.confirm(.delete) {
                changePlayer { try await $0.deletePlayer() }
            }
            #else
            confirmPlayerDeletion()
            #endif
        }
    }

    private func pressCodeKey(_ key: LeaderboardPanel.Key) {
        guard isLeaderboardOpen, !Self.hitButton, !isChangingPlayer, let leaderboardPanel else {
            return
        }

        pressFeedback()

        if let code = leaderboardPanel.press(key) {
            changePlayer { try await $0.useCode(code) }
        }
    }

    #if !os(watchOS)
    /// - Parameter problem: What was wrong with the last name.
    private func askPlayerName(_ last: String? = nil, problem: String? = nil) {
        guard let view else {
            return
        }

        let current = Leaderboard.onMain { $0.playerName }
        let rules = localized("Names have 3 to 14 letters from A to Z, digits, spaces, dots and dashes.")

        Dialogs.askName(
            title: localized(current == nil ? "Join the Leaderboard" : "Your Name"),
            message: problem ?? (
                current == nil
                    ? localized("Everyone can see your name, your best scores and their replays.") + " " + rules
                    : rules
            ),
            name: last ?? current ?? Leaderboard.randomName(),
            confirm: localized(current == nil ? "Join" : "Save"),
            from: view
        ) { [weak self] name in
            guard name != current else {
                return
            }

            self?.changePlayer(name: name) {
                if current == nil {
                    try await $0.join(as: name)
                } else {
                    try await $0.rename(to: name)
                }
            }
        }
    }

    private func confirmPlayerDeletion() {
        guard let view else {
            return
        }

        Dialogs.confirm(
            title: localized("Delete Player"),
            message: localized("This deletes your name and all of your scores from the leaderboard."),
            delete: localized("Delete"),
            from: view
        ) { [weak self] in
            self?.changePlayer { try await $0.deletePlayer() }
        }
    }
    #endif

    /// - Parameter name: To ask again, if there is something wrong with it.
    private func changePlayer(
        name: String? = nil,
        _ change: @escaping @MainActor (Leaderboard) async throws -> Void
    ) {
        isChangingPlayer = true
        leaderboardPanel?.isChangingPlayer = true

        Task { @MainActor [weak self] in
            let result: Result<Void, Error>

            do {
                result = .success(try await change(.shared))
            } catch {
                result = .failure(error)
            }

            self?.isChangingPlayer = false
            self?.leaderboardPanel?.isChangingPlayer = false

            switch result {
            case .success:
                self?.leaderboardPanel?.showNewPlayer()
            case .failure(let error):
                self?.showPlayerProblem(error, name: name)
            }
        }
    }

    private func showPlayerProblem(_ error: Error, name: String?) {
        feedback.error()

        #if os(watchOS)
        leaderboardPanel?.showPlayerProblem(error)
        #else
        guard isLeaderboardOpen, let view else {
            return
        }

        // The rest is about a name, which has a dialog.
        guard leaderboardPanel?.isEnteringCode != true else {
            leaderboardPanel?.showPlayerProblem(error)
            return
        }

        switch error as? Leaderboard.Failure {
        case .nameTaken:
            askPlayerName(name, problem: localized("That name is taken."))
        case .nameNotAllowed:
            askPlayerName(name, problem: localized("That name isn't allowed. Pick another one."))
        case .badName:
            askPlayerName(name, problem: localized("Names have 3 to 14 letters from A to Z, digits, spaces, dots and dashes."))
        case .banned(let ban):
            Dialogs.tell(title: localized("You are banned"), message: ban.reason, from: view)
        default:
            Dialogs.tell(
                title: localized("That didn't work"),
                message: localized("Check your connection, or try again later."),
                from: view
            )
        }
        #endif
    }

    // MARK: Replay List

    private func handleReplaysTap() {
        openFromMenu(replaysButton) { [weak self] in
            self?.showReplays()
        }
    }

    private func showReplays() {
        let panel = ReplayPanel()

        ReplayStore.shared.whenReady { [weak panel] in
            panel?.show(ReplayStore.shared.summaries ?? [])
        }

        panel.zPosition = settingsNode.zPosition
        panel.position = panelPosition
        panel.position.y -= max(panel.panelHeight - Constants.centeredPanelHeight, 0) *
            Constants.settingsPanelScale / 2

        replayPanel = panel
        openPanel(panel)
        unlockButtons()
    }

    private func hideReplays() {
        openingReplay?.cancel()
        openingReplay = nil
        replayPanel?.removeFromParent()
        replayPanel = nil
    }

    private func handleReplaysBack() {
        guard replayPanel != nil, !Self.hitButton else {
            return
        }

        pressFeedback()

        hideReplays()
        showMenu()
    }

    private func turnReplayPage(by offset: Int) {
        pressFeedback()

        replayPanel?.turnPage(by: offset)
    }

    private func handleReplayRow(_ action: ReplayPanel.RowAction) {
        guard let replayPanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        switch action {
        case .play(let id):
            if replayPanel.pendingDeletion == id {
                replayPanel.setPendingDeletion(nil)
            } else {
                openReplay(id)
            }

        case .favorite(let id):
            // While confirming a deletion, this button cancels it.
            if replayPanel.pendingDeletion == id {
                replayPanel.setPendingDeletion(nil)
            } else {
                ReplayStore.shared.setFavorite(
                    id,
                    replayPanel.toggleFavorite(id)
                )
            }

        case .delete(let id):
            guard replayPanel.pendingDeletion == id else {
                replayPanel.setPendingDeletion(id)
                return
            }

            ReplayStore.shared.delete(id)
            replayPanel.remove(id)
        }
    }

    // MARK: Sharing

    #if os(iOS) || os(macOS)
    private func shareScore() {
        guard !Self.hitButton, isGameOver, let view else {
            return
        }

        pressFeedback()
        resultNode.finishCounting()

        // The scoreboard with some of the scenery, down to the ground.
        let bottom = groundTexture.height * 2 - 40
        let area = CGRect(
            x: width / 2 - 185,
            y: bottom,
            width: 370,
            height: 3 * height / 4 + 110 - bottom
        )

        guard let image = picture(of: area, without: allMenuButtons + mainButtons + [onlineStatusLabel].compactMap { $0 }) else {
            return
        }

        var text = localized("I scored %d in Flappy Bird!", score)
        difficulty.summary.map { text += " (\($0))" }

        Sharing.share(image: image, text: text, from: view, source: viewFrame(of: shareButton))
    }

    private func shareBestScore() {
        guard !Self.hitButton, let statsPanel, let view else {
            return
        }

        pressFeedback()

        let scale = Constants.settingsPanelScale
        let size = CGSize(
            width: PixelPanel.width * scale + 60,
            height: statsPanel.panelHeight * scale + 60
        )
        let area = CGRect(
            x: statsPanel.position.x - size.width / 2,
            y: statsPanel.position.y - size.height / 2,
            width: size.width,
            // Room for the title.
            height: size.height + 70
        )

        guard let image = picture(of: area, without: statsPanel.controls) else {
            return
        }

        let best = max(ResultBoard.bestScore(.still), ResultBoard.bestScore(.moving))

        Sharing.share(
            image: image,
            text: localized("My best score in Flappy Bird is %d!", best),
            from: view,
            source: statsPanel.controls.last.map(viewFrame) ?? .zero
        )
    }

    private func shareReplay() {
        guard !Self.hitButton, let replay = replayPlayer?.replay else {
            return
        }

        pressFeedback()
        setReplayPaused(true)

        Task { @MainActor [weak self] in
            let writing = Task.detached(priority: .userInitiated) { try? replay.writeFile() }

            guard let file = await writing.value,
                  let self, let view = self.view, let controls = self.replayControls,
                  !Self.hitButton, self.replayPlayer?.replay.id == replay.id else {
                return
            }

            Sharing.share(file: file, from: view, source: self.viewFrame(of: controls.shareButton))
        }
    }

    private func picture(of area: CGRect, without nodes: [SKNode]) -> CGImage? {
        let hidden = (nodes + [selectionCursor, devButton]).filter { !$0.isHidden }

        hidden.forEach { $0.isHidden = true }
        defer { hidden.forEach { $0.isHidden = false } }

        return view?.texture(from: self, crop: area)?.cgImage()
    }

    private func viewFrame(of node: SKNode) -> CGRect {
        guard let view, let parent = node.parent else {
            return .zero
        }

        let frame = node.frame
        let corners = [
            CGPoint(x: frame.minX, y: frame.minY),
            CGPoint(x: frame.maxX, y: frame.maxY)
        ].map { view.convert(convert($0, from: parent), from: self) }

        return CGRect(
            x: min(corners[0].x, corners[1].x),
            y: min(corners[0].y, corners[1].y),
            width: abs(corners[1].x - corners[0].x),
            height: abs(corners[1].y - corners[0].y)
        )
    }

    // MARK: Importing

    private func chooseReplay() {
        guard !Self.hitButton, let view else {
            return
        }

        pressFeedback()
        Sharing.chooseReplay(from: view) { [weak self] in
            self?.importReplay(from: $0)
        }
    }

    /// Saves a replay from a file, and plays it unless that would end a round.
    func importReplay(from url: URL) {
        // It may still have to be downloaded from iCloud.
        run(
            .sequence([
                .wait(forDuration: 0.5),
                .run { [weak self] in self?.showNotice(localized("LOADING")) }
            ]),
            withKey: "importing"
        )

        Task { @MainActor [weak self] in
            let reading = Task.detached(priority: .userInitiated) { () -> ReplayPlayer? in
                let replay = Replay(importing: url)

                // iOS leaves a copy of the files that the app is opened with.
                if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
                    try? FileManager.default.removeItem(at: url)
                }

                return replay.flatMap(ReplayPlayer.init)
            }

            self?.finishImport(await reading.value)
        }
    }

    private func finishImport(_ player: ReplayPlayer?) {
        removeAction(forKey: "importing")
        childNode(withName: "notice")?.removeFromParent()

        guard let player else {
            showNotice(localized("CAN'T OPEN REPLAY"))
            return
        }

        // Opening the same file twice, or your own, doesn't make another copy.
        ReplayStore.shared.whenReady {
            let store = ReplayStore.shared

            if store.summaries?.contains(where: { $0.id == player.replay.id }) != true {
                store.save(player.replay)
            }
        }

        let isPlaying = replayPlayer == nil &&
            (isRoundRunning || isPausedByUser || (isGameOver && playButton.parent == nil))

        if isPlaying {
            showNotice(localized("REPLAY SAVED"))
        } else {
            playWhenReady(player)
        }
    }

    /// The game may still be starting, or in the middle of a transition.
    private func playWhenReady(_ player: ReplayPlayer) {
        run(.wait(forDuration: 0.4)) { [weak self] in
            guard let self else {
                return
            }

            guard !Self.hitButton else {
                self.playWhenReady(player)
                return
            }

            self.removeAction(forKey: "replayEnd")
            self.fadeThroughBlack { [weak self] in
                self?.statsPanel?.removeFromParent()
                self?.statsPanel = nil
                self?.updatePanel?.removeFromParent()
                self?.updatePanel = nil
                self?.startReplay(player)
            }
        }
    }

    private func showNotice(_ text: String) {
        childNode(withName: "notice")?.removeFromParent()

        let label = makeStatusLabel(text, alignment: .center)
        label.name = "notice"
        label.position = CGPoint(x: width / 2, y: 3 * height / 4 + 60)
        label.zPosition = GameZPosition.resultText + 20
        addChild(label)

        label.run(
            .sequence([
                .wait(forDuration: 2.5),
                .fadeOut(withDuration: 0.3),
                .removeFromParent()
            ])
        )
    }
    #endif

    // MARK: Replay Playback

    private func saveReplay() {
        guard let recorder else {
            return
        }

        self.recorder = nil
        let replay = recorder.finish(score: score)

        if settings[.saveReplays] {
            ReplayStore.shared.save(replay)
        }

        saveBestRound(replay)
        submitScore(replay)
    }

    /// Call it before the best score changes.
    private func saveBestRound(_ replay: Replay) {
        if countsTowardScores, score > ResultBoard.bestScore(scoreCategory, difficulty) {
            BestRounds.save(replay, for: ResultBoard.key(scoreCategory, difficulty))
        }
    }

    private func openReplay(_ id: UUID) {
        openingReplay?.cancel()

        openingReplay = Task { @MainActor [weak self] in
            let player = await ReplayStore.shared.player(for: id)

            guard let self, !Task.isCancelled, self.replayPanel != nil else {
                return
            }

            guard let player else {
                ReplayStore.shared.delete(id)
                self.replayPanel?.remove(id)
                return
            }

            if !Self.hitButton {
                self.fadeThroughBlack { [weak self] in
                    self?.startReplay(player)
                }
            }
        }
    }

    private func fadeThroughBlack(then change: @escaping () -> Void) {
        Self.hitButton = true

        flashScreen(
            color: .black,
            fadeInDuration: 0.25,
            peakAlpha: 1,
            fadeOutDuration: 0.25
        )

        run(.wait(forDuration: 0.25), completion: change)
    }

    private func startReplay(
        _ player: ReplayPlayer,
        speedFrom previousControls: ReplayControls? = nil
    ) {
        hideReplays()
        leaderboardPanel?.removeFromParent()
        resetWorld()

        flappyBird.removeFromParent()
        removeMenuButtons()

        addChild(scoreLabelNode)
        addChild(replayLabel)

        exitReplayButton.position = pauseButtonPosition()
        addChild(exitReplayButton)

        let controls = makeReplayControls()
        while let previousControls, controls.replaySpeed != previousControls.replaySpeed {
            controls.nextSpeed()
        }
        addChild(controls)
        replayControls = controls

        flightStyle = player.replay.flightStyle ?? .legacy
        useBird(
            player.replay.birdColor,
            colors: player.replay.customColors
        )
        showSky(isNight: player.replay.isNight)

        replayPlayer = player
        devButton.removeFromParent()
        updateAutopilotLabel()
        startLevel(
            seed: player.replay.seed,
            firstMovingPipe: player.replay.movingPipesStart,
            hasEndgame: player.replay.hasEndgame ?? false,
            startPipe: player.replay.startPipe ?? 0,
            difficulty: player.replay.difficulty ?? .standard
        )
        applyReplaySpeed()

        Self.hitButton = false
    }

    private func setReplayPaused(_ isPaused: Bool) {
        // Once the bird has landed there is nothing left to pause.
        guard let replayControls, isRoundRunning else {
            return
        }

        replayControls.setPaused(isPaused)
        applyReplaySpeed()
    }

    private func toggleReplayPause() {
        guard let replayControls else {
            return
        }

        pressFeedback()
        setReplayPaused(!replayControls.isReplayPaused)
    }

    private func changeReplaySpeed() {
        pressFeedback()
        replayControls?.nextSpeed()
        applyReplaySpeed()
    }

    private func restartReplay() {
        guard !Self.hitButton,
              let player = replayPlayer?.restarted else {
            return
        }

        pressFeedback()
        startReplay(player, speedFrom: replayControls)
    }

    /// Keeps the scenery and the bird's wings in step with the replay.
    private func applyReplaySpeed() {
        guard let replayControls else {
            return
        }

        let speed = replayControls.isReplayPaused
            ? 0
            : CGFloat(replayControls.replaySpeed * clockSpeed)

        bird.speed = speed

        if !isShowingGameOver {
            moving.speed = speed
        }
    }

    private func updateReplay() {
        guard var player = replayPlayer else {
            return
        }

        // The pipes stop where the bird crashed.
        updatePipes(at: min(roundTime, player.replay.crashTime))

        let frame = player.frame(at: roundTime)
        bird.position.y = frame.y
        bird.zRotation = frame.rotation

        let events = player.events(upTo: roundTime)
        replayPlayer = player

        if events.flaps > 0 {
            if flightStyle == .original {
                playFlapAnimation()
            }
            playSound(.flap)
        }

        for _ in 0..<events.points {
            handleScore()
        }

        if roundTime >= player.replay.crashTime, !isShowingGameOver {
            showCrash()
        }

        if roundTime >= player.duration {
            isRoundRunning = false
            bird.speed = 0

            run(
                .sequence([
                    .wait(forDuration: Constants.gameOverDelay),
                    .run { [weak self] in self?.exitReplay() }
                ]),
                withKey: "replayEnd"
            )
        }
    }

    /// Goes back to the list, with the home screen behind it.
    private func exitReplay() {
        guard replayPlayer != nil, !Self.hitButton else {
            return
        }

        removeAction(forKey: "replayEnd")

        fadeThroughBlack { [weak self] in
            self?.returnToMenu()

            // Back to where it was opened.
            if let panel = self?.leaderboardPanel {
                self?.openPanel(panel)
                self?.unlockButtons()
            } else {
                self?.showReplays()
            }
        }
    }

    /// Sets up the home screen with its buttons hidden, as they are behind a
    /// panel. Closing the panel brings them back.
    private func returnToMenu() {
        resetWorld()

        bird.position = CGPoint(
            x: width / 2,
            y: height / 2 + 75
        )
        startIdleAnimation()

        layOutMenuRow()

        let nodes = menuRow + mainButtons + [bird]

        addChild(flappyBird)

        for node in nodes {
            node.setScale(0)

            if node.parent == nil {
                addChild(node)
            }
        }
    }

    private func unlockButtons() {
        run(
            .sequence([
                .wait(forDuration: 0.2),
                .run {
                    Self.hitButton = false
                }
            ])
        )
    }

    // MARK: Settings Toggles

    #if os(iOS)
    /// When the last change of the icon started, until iOS is done with it.
    private var iconChangeStart: Date?

    /// iOS shows a message about the new icon. A second change before that would
    /// cancel one of them. Only for a moment, in case iOS never answers.
    private var isChangingIcon: Bool {
        iconChangeStart.map { Date().timeIntervalSince($0) < 3 } ?? false
    }

    private func changeIcon() {
        let wanted = settings[.classicIcon]
        iconChangeStart = Date()

        Platform.setClassicIcon(wanted) { [weak self] isClassic in
            guard let self else {
                return
            }

            iconChangeStart = nil

            guard isClassic != wanted else {
                return
            }

            settings[.classicIcon] = isClassic
            settingsNode.setToggle(.classicIcon, isOn: isClassic)

            // When its message got stuck, iOS refuses all other changes until the
            // device restarts. Restarting the app isn't enough.
            if let view {
                Dialogs.tell(
                    title: localized("That didn't work"),
                    message: localized(
                        "iOS can't change the app icon right now. Restart your device and try again."
                    ),
                    from: view
                )
            }
        }
    }
    #endif

    private func toggleSetting(_ setting: GameSetting) {
        #if os(iOS)
        guard setting != .classicIcon || !isChangingIcon else {
            return
        }
        #endif

        settings.change(setting)

        if let choice = settings.choiceLabel(for: setting) {
            settingsNode.setChoice(setting, to: choice)
        } else {
            settingsNode.setToggle(setting, isOn: settings[setting])
        }

        // After the change, so turning sound or haptics on demonstrates it.
        playSound(.swoosh)

        if settings[.haptics] {
            feedback.impact()
        }

        switch setting {
        // During a round, these wait for the next one. Its replay already has a
        // sky and a bird.
        case .adaptiveBackground where !isPausedByUser:
            updateSky()
        case .randomColors where !isPausedByUser:
            updateBirdTextures()
        case .physics where !isPausedByUser:
            flightStyle = settings.flightStyle

            // On the home screen the bird is floating.
            if bird.action(forKey: "idle") != nil {
                applyBirdAnimation()
                startIdleAnimation()
            }
        case .scrollingBackground:
            updateSkyScrolling()
        case .legacySprites:
            updatePipeTextures()
        case .onlinePlay:
            updateOnlinePlay()
        case .updateNotices:
            if settings[.updateNotices] {
                UpdateCheck.startOver()
            }
        #if os(iOS)
        case .classicIcon:
            changeIcon()
        #endif
        #if !os(watchOS)
        case .frameRate, .showFPS:
            updateFrameRate()
        case .telemetry:
            if settings[.telemetry] {
                CrashReporting.start()
            } else {
                CrashReporting.stop()
            }
        #endif
        default:
            break
        }
    }

    // MARK: Autopilot

    /// Can be switched on from the home and game over screens, or before the
    /// first flap, and off at any time.
    func toggleAutopilot() {
        guard replayPlayer == nil, !isPausedByUser, devPanel == nil else {
            return
        }

        if !isAutopilotOn {
            let isMenuShown = playButton.parent != nil &&
                settingsNode.parent == nil &&
                statsPanel == nil &&
                updatePanel == nil &&
                birdPanel == nil &&
                themePanel == nil &&
                !isLeaderboardOpen &&
                replayPanel == nil

            guard isMenuShown || isWaitingToStart else {
                return
            }
        }

        isAutopilotOn.toggle()
        devOptions[.autopilot] = isAutopilotOn
        updateAutopilotLabel()
        pressFeedback()
    }

    private func makeAutopilot() -> Autopilot {
        Autopilot(
            birdRadius: bird.height / 2,
            movement: flightStyle == .original ? .original : .smooth(
                gravity: BirdFlight.fallAcceleration,
                damping: BirdFlight.damping,
                flapVelocity: CGFloat(BirdFlight.flapSpeed(flightStyle))
            ),
            floor: groundTexture.height * 2,
            ceiling: visibleFrame.maxY
        )
    }

    private func flyAutopilot() {
        guard isAutopilotOn,
              isRoundRunning,
              replayPlayer == nil,
              !isShowingGameOver,
              let flight else {
            return
        }

        // The pipes have moved in this frame already, but the bird hasn't.
        let start = roundTime - frameDuration

        if autopilot?.shouldFlap(
            at: start,
            y: flight.y,
            velocity: flight.velocity,
            timeSinceFlap: CGFloat(roundTime - lastAutopilotFlap),
            leftover: CGFloat(flight.leftover),
            frameDuration: CGFloat(frameDuration),
            gaps: autopilotGaps(from: start),
            hazards: projectileHazards(from: start)
        ) == true {
            lastAutopilotFlap = roundTime
            flapBird()
        }
    }

    /// The next few pipes, including those that aren't on the screen yet.
    private func autopilotGaps(from start: TimeInterval) -> [Autopilot.Gap] {
        var pipes = activePipes
            .filter { pipe in
                // Leaning pipes are still in the scene long after the bird passed them.
                let reach = endgame.map {
                    $0.halfWidth(ofPipe: pipe.index) + 2 * $0.slideReach(ofPipe: pipe.index)
                } ?? Course.pipeSize.width / 2
                return pipe.node.position.x > birdStartX - reach - Course.birdRadius * 2
            }
            .map { (index: $0.index, startX: $0.startX, gapBottom: $0.gapBottom) }

        // A copy, so that the level stays the same.
        var random = pipeRandom
        var index = pipeCount

        while pipes.count < Autopilot.pipesAhead {
            let y = CGFloat(random.nextInt(in: Course.pipeYRange))
            pipes.append((
                index,
                birdStartX + distance(toPipe: index),
                Course.gapBottom(pipeY: y, difficulty)
            ))
            index += 1
        }

        return pipes.map { pipe in
            Autopilot.Gap(
                x: { [unowned self] in
                    pipe.startX - travelled(at: start + $0) - birdStartX +
                        (endgame?.slide(ofPipe: pipe.index, at: start + $0) ?? 0)
                },
                halfWidth: endgame?.halfWidth(ofPipe: pipe.index) ??
                    pipeTexture.width * Constants.pipeScale / 2,
                edges: { [unowned self] in
                    gapEdges(ofPipe: pipe.index, gapBottom: pipe.gapBottom, at: start + $0)
                }
            )
        }
    }

    private func projectileHazards(from start: TimeInterval) -> [Autopilot.Hazard] {
        guard let endgame else {
            return []
        }

        let soon = stride(from: 0, through: Autopilot.planDuration, by: 0.5)
            .flatMap { endgame.projectiles(at: start + $0) }

        return Set(soon.map(\.id)).map { id in
            Autopilot.Hazard(radius: Endgame.projectileRadius) { time in
                endgame.projectilePosition(id, at: start + time) ??
                    CGPoint(x: CGFloat.greatestFiniteMagnitude, y: 0)
            }
        }
    }

    private func updateAutopilotLabel() {
        let text: String?

        if let replayPlayer {
            text = replayPlayer.replay.isAutopilot == true ? localized("AUTOPILOT") : nil
        } else {
            text = isAutopilotOn ? localized("AUTOPILOT ON") : nil
        }

        guard text != autopilotLabelText else {
            return
        }

        autopilotLabelText = text
        autopilotLabel?.removeFromParent()
        autopilotLabel = text.map { text in
            makeStatusLabel(text, alignment: .right).then {
                $0.position = autopilotLabelPosition()
            }
        }
        autopilotLabel.map(addChild)
    }

    private func autopilotLabelPosition() -> CGPoint {
        let corner = cornerPosition(isRight: true)

        // Lines up the text, not its center, with the edge.
        return CGPoint(
            x: corner.x + PixelButton.Background.small.size.width *
                Constants.pauseButtonScale / 2,
            // The developer button has the corner.
            y: corner.y - (DevOptions.isAvailable ? devButton.height / 2 + 15 : 0)
        )
    }

    // MARK: Developer Menu

    /// Puts the button in the top right corner, in builds that have it.
    private func showDevButton() {
        guard DevOptions.isAvailable, devButton.parent == nil else {
            return
        }

        devButton.position = cornerPosition(isRight: true)
        addChild(devButton)
    }

    /// Works on the home and game over screens, before the first flap, and
    /// during a round, which it pauses.
    private func handleDevTap() {
        guard !Self.hitButton,
              devPanel == nil,
              statsPanel == nil,
              updatePanel == nil,
              !isLeaderboardOpen,
              replayPanel == nil,
              replayPlayer == nil,
              birdPanel == nil,
              themePanel == nil,
              settingsNode.parent == nil else {
            return
        }

        if isWaitingToStart || playButton.parent != nil ||
            (isPausedByUser && !isCountingDown) {
            pressFeedback()
        } else {
            handlePauseTap()

            // The bird has crashed, and the results aren't there yet.
            guard isPausedByUser else {
                return
            }
        }

        Self.hitButton = true

        if isWaitingToStart {
            setStartUIHidden(true)
        } else {
            hideMenu()
        }

        showDevPanel(.options)
        unlockButtons()
    }

    private func setStartUIHidden(_ isHidden: Bool) {
        [bird, tapTap, getReady, scoreLabelNode].forEach { $0.isHidden = isHidden }
    }

    private func showDevPanel(_ page: DevPanel.Page) {
        let isOpen = devPanel != nil
        closeDevPanel()

        let panel = DevPanel(options: devOptions, page: page)
        panel.zPosition = GameZPosition.resultText + 5
        panel.position = panelPosition
        devPanel = panel

        if isOpen {
            // Only the page changes.
            panel.setScale(Constants.settingsPanelScale)
            addChild(panel)
        } else {
            openPanel(panel)
        }
    }

    private func closeDevPanel() {
        devPanel?.removeFromParent()
        devPanel = nil
    }

    private func handleDevBack() {
        guard let devPanel, !Self.hitButton else {
            return
        }

        pressFeedback()

        if devPanel.page == .seed {
            showDevPanel(.options)
            return
        }

        closeDevPanel()

        if isWaitingToStart {
            setStartUIHidden(false)
        } else {
            showMenu()
        }
    }

    private func toggleDevOption(_ option: DevOption) {
        devOptions[option].toggle()
        let isOn = devOptions[option]

        devPanel?.setToggle(option, isOn: isOn)
        pressFeedback()

        switch option {
        case .autopilot:
            isAutopilotOn = isOn
            updateAutopilotLabel()

            // It can take over a paused round.
            if isOn, isPausedByUser {
                isAutopilotRound = true
                recorder?.isAutopilot = true
            }
        case .invincible:
            if isPausedByUser {
                isDevRound = true
            }
        case .endgame, .lateStart, .boss, .movingPipes, .fixedSeed:
            // From the next round on.
            break
        case .hitboxes, .performance:
            #if !os(watchOS)
            view?.showsPhysics = devOptions[.hitboxes]
            updateFrameRate()
            view?.showsNodeCount = devOptions[.performance]
            #endif
        }
    }

    /// Editing the seed also switches it on.
    private func pressDevKey(_ key: DevKey) {
        guard let devPanel, devPanel.page == .seed else {
            return
        }

        guard key != .done else {
            handleDevBack()
            return
        }

        pressFeedback()

        switch key {
        case .digit(let digit):
            let (tens, isTooBig) = devOptions.seed.multipliedReportingOverflow(by: 10)
            let (seed, isStillTooBig) = tens.addingReportingOverflow(digit)

            guard !isTooBig, !isStillTooBig else {
                return
            }

            devOptions.seed = seed
        case .delete:
            devOptions.seed /= 10
        case .clear:
            devOptions.seed = 0
        case .random:
            devOptions.seed = .random(in: .min ... .max)
        case .last:
            guard let lastSeed = devOptions.lastSeed else {
                return
            }

            devOptions.seed = lastSeed
        case .done:
            break
        }

        devOptions[.fixedSeed] = true
        devPanel.showSeed(devOptions.seed)
    }

    // MARK: GitHub

    private func handleGitHubTap() {
        guard !Self.hitButton else {
            return
        }

        Self.hitButton = true

        playSound(.swoosh)

        Self.githubButton.setScale(
            Constants.settingsButtonScale * Constants.pressedScale
        )

        run(
            .sequence([
                .wait(forDuration: 0.1),
                .run { [weak self] in
                    guard let self else { return }

                    if self.settings[.haptics] {
                        self.feedback.impact()
                    }
                },
                .run {
                    Self.githubButton.setScale(Constants.settingsButtonScale)
                },
                .wait(forDuration: 0.9)
            ]),
            completion: {
                guard let url = URL(
                    string: "https://www.github.com/brandonplank/flappybird"
                ) else {
                    Self.hitButton = false
                    return
                }

                Platform.open(url)

                Self.hitButton = false
            }
        )
    }

    // MARK: Ground

    private func createGroundMovement() {
        moving.addChild(
            makeScrollingRow(
                texture: groundTexture,
                scale: 2,
                y: groundTexture.height,
                secondsPerUnit: Constants.groundMoveSpeed
            )
        )
    }

    /// A row of repeating tiles that scrolls left forever. The row moves as one
    /// node, so the tiles can't drift apart and leave a gap.
    private func makeScrollingRow(
        texture: SKTexture,
        scale: CGFloat,
        y: CGFloat,
        secondsPerUnit: TimeInterval
    ) -> SKNode {
        // Tiles overlap by one unit to hide the seams.
        let spacing = texture.width * scale - 1
        let row = SKNode()

        for index in 0..<(3 + Int(width / spacing)) {
            row.addChild(
                SKSpriteNode(texture: texture).then {
                    $0.setScale(scale)
                    $0.position = CGPoint(
                        x: CGFloat(index) * spacing,
                        y: y
                    )
                }
            )
        }

        row.run(
            .repeatForever(
                .sequence([
                    .moveTo(
                        x: -spacing,
                        duration: secondsPerUnit * spacing
                    ),
                    .moveTo(x: 0, duration: 0)
                ])
            )
        )

        return row
    }

    // MARK: Sky

    private var isDarkMode: Bool {
        #if os(watchOS)
        // watchOS only has a dark appearance.
        return true
        #elseif os(macOS)
        return view?.effectiveAppearance
            .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        #else
        return view?.traitCollection.userInterfaceStyle == .dark
        #endif
    }

    private func updateSky() {
        showSky(
            isNight: settings[.adaptiveBackground] ? isDarkMode : .random()
        )
    }

    private func showSky(isNight: Bool) {
        self.isNight = isNight
        let skyTexture = isNight ? nightTexture : dayTexture

        skyRow?.removeFromParent()

        let row = makeScrollingRow(
            texture: skyTexture,
            scale: 1.5,
            y: skyTexture.height * 1.5 / 3.5 + groundTexture.height * 2,
            secondsPerUnit: Constants.skyMoveSpeed
        )
        row.zPosition = GameZPosition.sky

        moving.addChild(row)
        skyRow = row
        updateSkyScrolling()
    }

    private func updateSkyScrolling() {
        skyRow?.speed = settings[.scrollingBackground] ? 1 : 0
    }

    // MARK: Pipes

    /// Builds a level and starts the round clock.
    private func startLevel(
        seed: UInt64,
        firstMovingPipe: Int?,
        hasEndgame: Bool,
        startPipe: Int,
        difficulty: Difficulty
    ) {
        clearPipes()
        self.difficulty = difficulty
        self.startPipe = startPipe
        pipeCount = startPipe
        score = startPipe
        endgame = hasEndgame ? makeEndgame(seed: seed) : nil
        pipeRandom = SeededRandomNumberGenerator(seed: seed)
        pipeMotion = firstMovingPipe.map {
            makePipeMotion(seed: seed, firstMovingPipe: $0)
        }

        roundTime = 0
        timerTime = 0
        lastUpdateTime = nil
        isRoundRunning = true
        applyClockSpeed()

        updatePipes(at: 0)
        startPipeEntrance()
    }

    private func clearPipes() {
        pipes.removeAllChildren()
        activePipes = []
        pipeCount = 0
        enteringPipes = []
        shutPipes = []
        actLabel?.removeFromParent()
        actLabel = nil
        lastAnnouncedPipe = -1
        endgame = nil
        startPipe = 0
        // Their nodes were among the pipes.
        boss = nil
        projectiles = [:]
    }

    /// Hides the pipes that are already on the screen, which only wide ones
    /// have. The rest come in from the right.
    private func startPipeEntrance() {
        entranceTime = 0
        lastEntranceUpdate = nil

        let groundTop = groundTexture.height * 2

        enteringPipes = activePipes.flatMap { pipe -> [PipeEntrance] in
            // Those have their own way of moving.
            guard endgame?.pipe(pipe.index) == nil else {
                return []
            }

            let delay = Double(pipe.index - startPipe) * Constants.pipeEntranceDelay

            return [
                PipeEntrance(
                    node: pipe.up,
                    finalY: pipe.up.position.y,
                    offset: groundTop - pipe.gapBottom,
                    delay: delay
                ),
                PipeEntrance(
                    node: pipe.down,
                    finalY: pipe.down.position.y,
                    offset: height - pipe.gapBottom - difficulty.gap.height,
                    delay: delay
                )
            ]
        }

        placeEnteringPipes()
    }

    /// Follows the round, so that it keeps up with a sped up replay, but also
    /// finishes if the bird crashes first.
    private func advancePipeEntrance(to currentTime: TimeInterval) {
        guard !enteringPipes.isEmpty else {
            return
        }

        let elapsed = currentTime - (lastEntranceUpdate ?? currentTime)
        lastEntranceUpdate = currentTime

        if isRoundRunning {
            entranceTime = roundTime
        } else {
            entranceTime += min(max(elapsed, 0), Constants.longestFrame)
        }

        placeEnteringPipes()
    }

    private func placeEnteringPipes() {
        enteringPipes.removeAll { pipe in
            let progress = CGFloat(
                min(max((entranceTime - pipe.delay) / Constants.pipeEntranceDuration, 0), 1)
            )

            // Fast at first, then settles.
            pipe.node.position.y = pipe.finalY + pipe.offset * pow(1 - progress, 3)
            return progress == 1
        }
    }

    /// Moves the pipes to where they are at a time in the round.
    private func updatePipes(at time: TimeInterval) {
        let travelled = travelled(at: time)

        while true {
            // Relative to the bird, so it doesn't depend on the screen.
            let startX = birdStartX + distance(toPipe: pipeCount)

            guard startX - travelled < width + pipeReach(pipeCount) else {
                break
            }

            addPipe(startX: startX)
        }

        for pipe in activePipes {
            pipe.node.position.x = pipe.startX - travelled
            movePipe(pipe, at: time)
        }

        updateFight(at: time)
        announceAct()

        while let first = activePipes.first,
              first.node.position.x < -pipeReach(first.index) {
            first.node.removeFromParent()
            activePipes.removeFirst()
        }
    }

    /// The distance from the bird to a pipe when the round starts.
    private func distance(toPipe index: Int) -> CGFloat {
        endgame?.distance(toPipe: index) ?? Constants.firstPipeDistance +
            CGFloat(index - startPipe) * difficulty.spacing.distance
    }

    private func travelled(at time: TimeInterval) -> CGFloat {
        endgame?.travelled(at: time) ?? CGFloat(time) * Constants.pipeSpeed
    }

    /// How far a pipe's sprites can stick out to either side.
    private func pipeReach(_ index: Int) -> CGFloat {
        let pipeWidth = pipeTexture.width * Constants.pipeScale

        guard let endgame, let shape = endgame.pipe(index) else {
            return pipeWidth
        }

        return pipeWidth * 2 +
            pipeTexture.height * Constants.pipeScale * sin(max(shape.maxTilt, shape.lean)) +
            endgame.slideReach(ofPipe: index)
    }

    private var gapShift: CGFloat { Course.gapShift(difficulty) }

    private func makePipeMotion(seed: UInt64, firstMovingPipe: Int) -> PipeMotion {
        Course.pipeMotion(
            seed: seed,
            firstMovingPipe: firstMovingPipe,
            lastStillX: distance(toPipe: firstMovingPipe - 1),
            difficulty
        )
    }

    private func makeEndgame(seed: UInt64) -> Endgame {
        Endgame(
            seed: seed,
            heights: Course.gapHeights(difficulty),
            gapHeight: difficulty.gap.height,
            pipeHalfWidth: pipeTexture.width * Constants.pipeScale / 2,
            pipeSpeed: Constants.pipeSpeed,
            pipeSpacing: difficulty.spacing.distance,
            startDistance: Constants.firstPipeDistance,
            startPipe: startPipe
        )
    }

    private func gapEdges(
        of pipe: Pipe,
        at time: TimeInterval
    ) -> (bottom: CGFloat, top: CGFloat) {
        gapEdges(ofPipe: pipe.index, gapBottom: pipe.gapBottom, at: time)
    }

    /// - Parameter gapBottom: Where the gap starts if the pipe doesn't move.
    private func gapEdges(
        ofPipe index: Int,
        gapBottom: CGFloat,
        at time: TimeInterval
    ) -> (bottom: CGFloat, top: CGFloat) {
        endgame?.gap(ofPipe: index, at: time) ??
            pipeMotion?.gap(ofPipe: index, height: gapBottom, at: time) ??
            (gapBottom, gapBottom + difficulty.gap.height)
    }

    /// SpriteKit sometimes reports a crash a few frames late. The bird is deep
    /// in the pipe by then, and `ScoreCheck` and the server don't believe the round.
    ///
    /// The pipes of the endgame have other shapes, so those are left to SpriteKit.
    private var isBirdInPipe: Bool {
        activePipes.contains { pipe in
            guard endgame?.pipe(pipe.index) == nil else {
                return false
            }

            let gap = gapEdges(of: pipe, at: roundTime)

            // From the middle of the bird to the nearest part of the pipe.
            let x = max(
                abs(pipe.node.position.x - bird.position.x) - Course.pipeSize.width / 2,
                0
            )
            let y = min(
                max(bird.position.y - gap.bottom, 0),
                max(gap.top - bird.position.y, 0)
            )

            return hypot(x, y) < Course.birdRadius
        }
    }

    /// Moves the halves of the pipes that don't stay still.
    private func movePipe(_ pipe: Pipe, at time: TimeInterval) {
        if let endgame, let pose = endgame.pose(ofPipe: pipe.index, at: time) {
            moveEndgamePipe(pipe, to: pose, endgame, at: time)
            return
        }

        guard let pipeMotion, pipe.index >= pipeMotion.firstMovingPipe else {
            return
        }

        let gap = gapEdges(of: pipe, at: time)
        let halfHeight = pipeTexture.height * Constants.pipeScale / 2

        pipe.up.position.y = gap.bottom - halfHeight - Constants.pipeGroupY
        pipe.down.position.y = gap.top + halfHeight - Constants.pipeGroupY
    }

    private func moveEndgamePipe(
        _ pipe: Pipe,
        to pose: Endgame.Pose,
        _ endgame: Endgame,
        at time: TimeInterval
    ) {
        pipe.node.position.x += endgame.slide(ofPipe: pipe.index, at: time)

        // From the end of a half to its middle.
        let length = pipeTexture.height * Constants.pipeScale / 2

        pipe.down.position = CGPoint(
            x: pose.upper.x - length * sin(pose.upperTilt),
            y: pose.upper.y + length * cos(pose.upperTilt) - Constants.pipeGroupY
        )
        pipe.up.position = CGPoint(
            x: pose.lower.x + length * sin(pose.lowerTilt),
            y: pose.lower.y - length * cos(pose.lowerTilt) - Constants.pipeGroupY
        )
        pipe.down.zRotation = pose.upperTilt
        pipe.up.zRotation = pose.lowerTilt

        if let pipeEnemy = pipe.pipeEnemy {
            let bite = endgame.bite(ofPipe: pipe.index, at: time)
            let frames = EndgameArt.tubeEnemeyColors
            pipeEnemy.color = frames[Int(bite * Double(frames.count))]

            // Comes out from behind the pipe.
            let hidden = Endgame.pipeEnemyLength / 2 -
                endgame.pipeEnemyReach(ofPipe: pipe.index, at: time)
            pipeEnemy.position.y = (
                endgame.pipe(pipe.index)?.pipeEnemy == .upper
                    ? pose.upper.y + hidden
                    : pose.lower.y - hidden
            ) - Constants.pipeGroupY
        }

        if !endgame.isShut(pipe.index, at: time) {
            shutPipes.remove(pipe.index)
        } else if shutPipes.insert(pipe.index).inserted {
            showSlam(of: pipe, at: pose.lower.y - Constants.pipeGroupY)
        }
    }

    /// Dust where the halves of a pipe hit each other.
    private func showSlam(of pipe: Pipe, at y: CGFloat) {
        guard (0...width).contains(pipe.node.position.x) else {
            return
        }

        playSound(.swoosh)

        if settings[.haptics] {
            feedback.impact()
        }

        let edge = pipeTexture.width * Constants.pipeScale / 2

        for side in [CGFloat(-1), 1] {
            for rise in [CGFloat(-22), 0, 22] {
                let dust = SKSpriteNode(
                    color: SKColor(white: 1, alpha: 0.9),
                    size: CGSize(width: 7, height: 7)
                )
                dust.position = CGPoint(x: side * edge, y: y)
                dust.zPosition = 1
                pipe.node.addChild(dust)

                let flight = SKAction.moveBy(x: side * (34 - abs(rise) / 3), y: rise, duration: 0.3)
                flight.timingMode = .easeOut
                dust.run(
                    .sequence([
                        .group([flight, .fadeOut(withDuration: 0.3), .scale(to: 0.4, duration: 0.3)]),
                        .removeFromParent()
                    ])
                )
            }
        }
    }

    /// Places the boss and what it throws.
    private func updateFight(at time: TimeInterval) {
        guard let endgame, time > endgame.fightStart else {
            return
        }

        if let pose = endgame.boss(at: time),
           let pipePose = endgame.pose(ofPipe: Endgame.bossPipe, at: time),
           let bossPipe = activePipes.first(where: { $0.index == Endgame.bossPipe }) {
            let boss = self.boss ?? EndgameArt.makeFinalBoss().then {
                // Comes out from behind the pipe.
                $0.zPosition = -0.5
                bossPipe.node.addChild($0)
                self.boss = $0
            }

            boss.color = endgame.isThrowing(at: time)
                ? EndgameArt.finalBossThrowingColor
                : EndgameArt.finalBossColor
            boss.position.y = pipePose.lower.y - Constants.pipeGroupY +
                boss.size.height * (pose.rise - 0.5) + pose.hop
        } else {
            boss?.removeFromParent()
            boss = nil
        }

        let current = endgame.projectiles(at: time)
        let ids = Set(current.map(\.id))

        for (id, node) in projectiles where !ids.contains(id) {
            node.removeFromParent()
            projectiles[id] = nil
        }

        for projectile in current {
            let node = projectiles[projectile.id] ?? makeProjectile().then {
                pipes.addChild($0)
                projectiles[projectile.id] = $0
            }
            node.position = CGPoint(
                x: birdStartX + projectile.position.x,
                y: projectile.position.y
            )
        }
    }

    private func makeProjectile() -> SKNode {
        EndgameArt.makeProjectile().then {
            $0.zPosition = GameZPosition.pipe + 0.5
            $0.physicsBody = makeObstacleBody(
                SKPhysicsBody(circleOfRadius: Endgame.projectileRadius)
            )
        }
    }

    private func makePipeEnemy(isUpper: Bool) -> SKSpriteNode {
        EndgameArt.makeTubeEnemy().then {
            $0.zPosition = -0.5
            $0.zRotation = isUpper ? .pi : 0
            $0.physicsBody = makeObstacleBody(
                SKPhysicsBody(
                    rectangleOf: CGSize(
                        // A little smaller than it looks.
                        width: Endgame.pipeEnemyWidth - 12,
                        height: Endgame.pipeEnemyLength - 6
                    )
                )
            )
        }
    }

    private func makeObstacleBody(_ body: SKPhysicsBody) -> SKPhysicsBody {
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.pipe
        body.contactTestBitMask = PhysicsCategory.bird
        return body
    }

    /// Shows the name of an act as its first pipe gets close.
    private func announceAct() {
        let next = activePipes.first { $0.node.position.x > bird.position.x }

        guard let next, next.index > lastAnnouncedPipe else {
            return
        }

        let endgamePipe = endgame?.pipe(next.index)

        guard let title = endgamePipe == nil
            ? pipeMotion?.patternStarting(atPipe: next.index)?.title
            : endgamePipe?.section.map({ "\($0.title)!" }) else {
            return
        }

        lastAnnouncedPipe = next.index
        actLabel?.removeFromParent()

        let label = makeStatusLabel(title, alignment: .center)
        label.position = CGPoint(x: width / 2, y: 3 * height / 4 - 50)
        label.setScale(0)
        addChild(label)
        actLabel = label

        label.run(
            .sequence([
                .scale(to: 1.7, duration: 0.15),
                .scale(to: 1.5, duration: 0.1),
                .wait(forDuration: 1.4),
                .fadeOut(withDuration: 0.3),
                .removeFromParent()
            ])
        )
    }

    private func addPipe(startX: CGFloat) {
        let y = CGFloat(pipeRandom.nextInt(in: Course.pipeYRange))

        let pipeDown = makePipe(
            isUpper: true,
            position: CGPoint(
                x: 0,
                y: y + gapShift + pipeTexture.height * 2 +
                    difficulty.gap.height
            )
        )

        let pipeUp = makePipe(
            isUpper: false,
            position: CGPoint(
                x: 0,
                y: y + gapShift
            )
        )

        let pipeGroup = SKNode().then {
            $0.position = CGPoint(x: startX, y: Constants.pipeGroupY)
            $0.zPosition = GameZPosition.pipe
        }

        [pipeDown, pipeUp, makeScoreNode()].forEach(pipeGroup.addChild)

        pipes.addChild(pipeGroup)

        let shape = endgame?.pipe(pipeCount)
        var pipeEnemy: SKSpriteNode?

        // Its place comes from `moveEndgamePipe`.
        if let kind = shape?.pipeEnemy {
            pipeEnemy = makePipeEnemy(isUpper: kind == .upper)
            pipeEnemy.map(pipeGroup.addChild)
        }

        activePipes.append(
            Pipe(
                index: pipeCount,
                node: pipeGroup,
                up: pipeUp,
                down: pipeDown,
                startX: startX,
                gapBottom: shape?.bottom ?? Course.gapBottom(pipeY: y, difficulty),
                pipeEnemy: pipeEnemy
            )
        )
        pipeCount += 1
    }

    /// Restyles the pipes left on screen after a round.
    private func updatePipeTextures() {
        for pipe in activePipes {
            for case let art as SKSpriteNode in pipe.up.children + pipe.down.children {
                art.texture = pipeTexture(at: pipe.index)
            }
        }
    }

    /// A box to run into, with the drawing inside. Only the drawing is flipped,
    /// because physics bodies don't like negative scales.
    private func makePipe(
        isUpper: Bool,
        position: CGPoint
    ) -> SKSpriteNode {
        let art = SKSpriteNode(texture: pipeTexture(at: pipeCount)).then {
            $0.setScale(Constants.pipeScale)
            $0.yScale *= isUpper ? -1 : 1
        }

        return SKSpriteNode(
            color: .clear,
            size: pipeTexture.size() * Constants.pipeScale
        ).then {
            $0.position = position
            $0.addChild(art)

            $0.physicsBody = SKPhysicsBody(
                rectangleOf: $0.size
            ).then {
                $0.isDynamic = false
                $0.categoryBitMask = PhysicsCategory.pipe
                $0.contactTestBitMask = PhysicsCategory.bird
            }
        }
    }

    private func makeScoreNode() -> SKNode {
        SKNode().then {
            // Place the scoring sensor just beyond the right edge
            // of the pipe. The bird must fully clear the pipe
            // before it can trigger the score.
            $0.position = CGPoint(
                x: pipeTexture.width + bird.width / 2 + 2,
                y: height / 2 + 400
            )

            $0.physicsBody = SKPhysicsBody(
                rectangleOf: CGSize(
                    width: 4,
                    height: height
                )
            ).then {
                $0.isDynamic = false
                $0.categoryBitMask = PhysicsCategory.score
                $0.contactTestBitMask = PhysicsCategory.bird
                $0.collisionBitMask = 0
            }
        }
    }

    // MARK: Game Over

    private func gameOver() {
        guard !isShowingGameOver else {
            return
        }
        
        pauseButton.removeFromParent()
        pauseOverlay.removeFromParent()

        timeTook =
            CFAbsoluteTimeGetCurrent() - gameStartTime

        isGameOver = true
        playFlapSound = false
        recorder?.addCrash(at: roundTime)
        crashTime = timerTime

        showCrash()

        flight?.crash()
    }

    /// The effects of a crash, in a round or a replay.
    private func showCrash() {
        isShowingGameOver = true
        // The final time has more digits.
        updateTimer()

        if settings[.haptics] {
            feedback.error()
        }

        flashScreen(
            color: .white,
            fadeInDuration: 0.1,
            peakAlpha: 0.9,
            fadeOutDuration: 0.25
        )

        if flightStyle != .original {
            applyBirdAnimation()
        }

        playSound(.hit)

        run(
            .sequence([
                .wait(forDuration: 0.2),
                .run { [weak self] in
                    self?.playSound(.die)
                }
            ])
        )

        gameOverNode.setScale(0)
        addChild(gameOverNode)

        run(
            .sequence([
                .wait(forDuration: 0.1),
                .run { [weak self] in
                    self?.scoreLabelNode.removeFromParent()
                },
                .run { [weak self] in
                    guard let self else { return }

                    self.scaleTwice(
                        node: self.gameOverNode,
                        firstScale: 1,
                        firstScaleDuration: 0.1,
                        secondScale: 1.25,
                        secondScaleDuration: 0.1
                    )
                }
            ]),
            withKey: "crashLabels"
        )

        moving.speed = 0
    }

    // MARK: Results

    private var scoreCategory: ScoreCategory {
        ScoreCategory(score: score, firstMovingPipe: pipeMotion?.firstMovingPipe)
    }

    private func addResultsAndButtons() {
        guard canShowScore else {
            return
        }

        resultNode.setScale(0)
        resultNode.countsAsBest = countsTowardScores
        resultNode.category = scoreCategory
        resultNode.difficulty = difficulty
        resultNode.score = score
        addChild(resultNode)

        scaleTwice(
            node: resultNode,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: 1.25,
            secondScaleDuration: 0.1
        )

        layOutMenuRow()

        for button in menuRow {
            button.setScale(0)
            addChild(button)
            resize(button, to: Constants.settingsButtonScale)
        }

        for button in mainButtons {
            button.setScale(0)
            addChild(button)
            resize(button, to: Constants.playButtonScale)
        }

        showOnlineStatus(onlineStatus)
    }

    // MARK: Reset

    private func resetScene() {
        resetWorld()
        updateSky()
        Leaderboard.onMain { $0.prepareRound() }

        addChild(tapTap)
        addChild(getReady)
        addChild(scoreLabelNode)

        isWaitingToStart = true

        startIdleAnimation()
    }

    /// Clears away the last round or replay.
    private func resetWorld() {
        isPausedByUser = false
        stopCountdown()
        physicsWorld.speed = 1
        settingsNode.removeFromParent()
        closeBirdPanel()
        closeThemePanel()
        closeDevPanel()
        showDevButton()

        [
            pauseButton, pauseMenu, pauseOverlay,
            exitReplayButton, replayLabel,
            resultNode, gameOverNode,
            tapTap, getReady,
            scoreLabelNode, timerLabel
        ].forEach { $0.removeFromParent() }

        showOnlineStatus(nil)
        onlineRound = nil
        clearPipes()
        isRoundRunning = false
        recorder = nil
        replayPlayer = nil
        replayControls?.removeFromParent()
        replayControls = nil
        removeAction(forKey: "replayEnd")
        removeAction(forKey: "crashLabels")

        scoreLabelNode.setScale(1)

        score = 0

        moving.speed = 1
        bird.speed = 1

        bird.removeAllActions()
        flightStyle = settings.flightStyle
        applyBirdAnimation()

        bird.setScale(Constants.birdScale)
        bird.zRotation = 0
        bird.position = CGPoint(
            x: birdStartX,
            y: height / 2
        )

        bird.physicsBody?.isDynamic = false
        bird.physicsBody?.velocity = .zero

        hasHitGround = false
        isGameOver = false
        isShowingGameOver = false
        isWaitingToStart = false

        flight = nil
        lastFlapTime = 0
        updateAutopilotLabel()
    }

    // MARK: Physics

    private func isContact(
        _ contact: SKPhysicsContact,
        with category: UInt32
    ) -> Bool {
        let bodyA = contact.bodyA.categoryBitMask
        let bodyB = contact.bodyB.categoryBitMask

        return
            bodyA & category == category ||
            bodyB & category == category
    }

    private func handleScore() {
        score += 1
        recorder?.addPoint(at: roundTime, flight)

        // It can depend on the score.
        applyClockSpeed()

        if score == Constants.superScore {
            enableSuperBird()
        }

        if settings[.haptics] {
            feedback.impact()
        }

        playSound(.point)

        guard settings[.scorePop] else {
            return
        }

        scaleTwice(
            node: scoreLabelNode,
            firstScale: 1.5,
            firstScaleDuration: 0.1,
            secondScale: 1,
            secondScaleDuration: 0.1
        )
    }

    private func enableSuperBird() {
        paintBird(BirdArt.textures(named: "super"))
    }

    private func handlePipeCollision() {
        gameOver()
    }

    private func handleGroundCollision() {
        guard !hasHitGround else {
            return
        }

        hasHitGround = true

        if flightStyle != .original {
            bird.speed = 0.5
        }

        if !isShowingGameOver {
            gameOver()
        }

        bird.physicsBody?.velocity = .zero

        if let flight, flightStyle == .original {
            bird.run(.rotate(toAngle: -.pi / 2, duration: flight.timeUntilNoseDown))
        }

        if settings[.quickRestart] {
            run(
                .sequence([
                    .wait(forDuration: Constants.quickRestartDelay),
                    .run { [weak self] in
                        self?.saveBestScore()
                        self?.startOver()
                    }
                ])
            )
            return
        }

        run(
            .sequence([
                .wait(forDuration: Constants.gameOverDelay),
                .run { [weak self] in
                    self?.bird.speed = 0
                },
                .wait(forDuration: Constants.resultDelay),
                .run { [weak self] in
                    guard let self else { return }

                    self.playSound(.swoosh)
                    self.addResultsAndButtons()
                }
            ])
        )
    }
}

// MARK: - Physics Contact Delegate

extension GameScene: SKPhysicsContactDelegate {

    func didBegin(_ contact: SKPhysicsContact) {
        guard !hasHitGround else {
            return
        }

        if !isShowingGameOver, isContact(contact, with: PhysicsCategory.score) {
            handleScore()
            return
        }

        guard !devOptions[.invincible] || isShowingGameOver else {
            return
        }

        if !isShowingGameOver &&
            isContact(
                contact,
                with: PhysicsCategory.pipe
            ) {
            handlePipeCollision()
            return
        }

        if isContact(
            contact,
            with: PhysicsCategory.land
        ) {
            handleGroundCollision()
        }
    }
}

// MARK: - UI Helpers

private extension GameScene {

    func playSound(_ sound: ThemeSound) {
        guard settings[.sounds] else {
            return
        }

        if !soundPlayer.play(sound) {
            sounds[sound].map(run)
        }
    }

    func scaleTwice(
        node: SKNode,
        firstScale: CGFloat,
        firstScaleDuration: TimeInterval,
        secondScale: CGFloat,
        secondScaleDuration: TimeInterval
    ) {
        node.run(
            .sequence([
                .scale(
                    to: firstScale,
                    duration: firstScaleDuration
                ),
                .scale(
                    to: secondScale,
                    duration: secondScaleDuration
                )
            ])
        )
    }

    func flashScreen(
        color: SKColor,
        fadeInDuration: TimeInterval,
        peakAlpha: CGFloat,
        fadeOutDuration: TimeInterval
    ) {
        let flash = SKShapeNode(
            rect: CGRect(
                x: -5,
                y: -5,
                width: width + 10,
                height: height + 10
            )
        )

        // Above the panels.
        flash.zPosition = 20
        flash.fillColor = color
        flash.alpha = 0

        addChild(flash)

        flash.run(
            .sequence([
                .fadeAlpha(
                    to: peakAlpha,
                    duration: fadeInDuration
                ),
                .fadeAlpha(
                    to: 0,
                    duration: fadeOutDuration
                ),
                .removeFromParent()
            ])
        )
    }
}

// MARK: - Remote and Keyboard Control

extension GameScene {

    enum Direction {
        case up, down, left, right
    }

    /// The buttons that can be chosen right now. Empty during play.
    private var selectableButtons: [SKNode] {
        if let devPanel {
            return devPanel.buttons
        }

        if let birdPanel {
            return birdPanel.buttons
        }

        if let themePanel {
            return themePanel.buttons
        }

        if settingsNode.parent != nil {
            return settingsNode.buttons
        }

        if isPausedByUser {
            return pauseMenu.parent == nil
                ? []
                : pauseMenu.buttons + [devButton].filter { $0.parent != nil }
        }

        if let replayPanel {
            return replayPanel.buttons
        }

        if let statsPanel {
            return statsPanel.buttons
        }

        if let updatePanel {
            return updatePanel.buttons
        }

        if isLeaderboardOpen, let leaderboardPanel {
            return leaderboardPanel.buttons
        }

        if let replayControls {
            return replayControls.buttons + [exitReplayButton]
        }

        // The others are only there along with the play button.
        guard playButton.parent != nil else {
            return []
        }

        return (mainButtons + allMenuButtons + [devButton])
            .filter { $0.parent === self }
    }

    private var selectedButton: SKNode? {
        let buttons = selectableButtons

        return buttons.first { $0.name == selectedButtonName }
            ?? buttons.first
    }

    /// Select on the remote, or Space / Return on a keyboard.
    func primaryAction() {
        if let selectedButton {
            performAction(named: selectedButton.name)
        } else {
            handleGameTap()
        }
    }

    /// For buttons that only flap. They do nothing in menus.
    func flapAction() {
        if selectableButtons.isEmpty {
            handleGameTap()
        }
    }

    /// Starts the round over straight away, also from the pause menu or the
    /// results.
    func restartAction() {
        guard replayPlayer == nil, !Self.hitButton else {
            return
        }

        if isPausedByUser || pauseButton.parent != nil {
            pressFeedback()
            countUnfinishedRound()
            startOver()
        } else if isGameOver, isMenuShowing {
            handlePlayTap()
        }
    }

    /// Whether the play button is there and nothing covers it.
    private var isMenuShowing: Bool {
        playButton.parent != nil &&
            devPanel == nil &&
            settingsNode.parent == nil &&
            replayPanel == nil &&
            !isLeaderboardOpen &&
            statsPanel == nil &&
            updatePanel == nil &&
            birdPanel == nil &&
            themePanel == nil
    }

    #if !os(watchOS)
    /// For the platforms where controllers don't have to share with a remote.
    func makeControllerInput() -> ControllerInput {
        ControllerInput(
            perform: { [weak self] in self?.perform($0) },
            controllerLost: { [weak self] in self?.pauseGame() }
        )
    }

    func perform(_ action: ControllerInput.Action) {
        switch action {
        case .primary: primaryAction()
        case .flap: flapAction()
        case .move(let direction): moveSelection(direction)
        case .back: backAction()
        case .pause: togglePause()
        case .restart: restartAction()
        }
    }
    #endif

    /// Moves the selection. Returns false when there is nothing to select.
    @discardableResult
    func moveSelection(_ direction: Direction) -> Bool {
        guard let current = selectedButton else {
            return false
        }

        showsSelection = true

        let origin = scenePosition(of: current)

        // Nearest button in that direction, preferring ones straight ahead.
        let next = selectableButtons
            .filter { $0 !== current }
            .compactMap { button -> (button: SKNode, cost: CGFloat)? in
                let position = scenePosition(of: button)
                let dx = position.x - origin.x
                let dy = position.y - origin.y

                let ahead: CGFloat
                let aside: CGFloat

                switch direction {
                case .up: (ahead, aside) = (dy, abs(dx))
                case .down: (ahead, aside) = (-dy, abs(dx))
                case .left: (ahead, aside) = (-dx, abs(dy))
                case .right: (ahead, aside) = (dx, abs(dy))
                }

                return ahead > 1 ? (button, ahead + aside * 2) : nil
            }
            .min { $0.cost < $1.cost }

        selectedButtonName = (next?.button ?? current).name ?? "play"
        return true
    }

    /// Menu on the remote, or Escape. Returns false when there is nothing to
    /// go back from, so that the system can handle the press.
    @discardableResult
    func backAction() -> Bool {
        if devPanel != nil {
            handleDevBack()
            return true
        }

        if birdPanel != nil {
            handleBirdsBack()
            return true
        }

        if themePanel != nil {
            handleThemesBack()
            return true
        }

        if settingsNode.parent != nil {
            if settingsNode.isShowingInfo {
                closeSettingInfo()
            } else {
                handleSettingsBack()
            }
            return true
        }

        if replayPanel != nil {
            handleReplaysBack()
            return true
        }

        if statsPanel != nil {
            handleStatsBack()
            return true
        }

        if updatePanel != nil {
            handleUpdateAction(.later)
            return true
        }

        if isLeaderboardOpen {
            handleLeaderboardBack()
            return true
        }

        if replayPlayer != nil {
            exitReplay()
            return true
        }

        guard isPausedByUser || pauseButton.parent != nil else {
            return false
        }

        togglePause()
        return true
    }

    func togglePause() {
        if replayPlayer != nil {
            toggleReplayPause()
        } else if isPausedByUser, !isCountingDown {
            handleResumeTap()
        } else {
            pauseGame()
        }
    }

    /// Pauses a round or replay in progress. Safe to call at any time.
    func pauseGame() {
        setReplayPaused(true)

        guard pauseButton.parent != nil else {
            return
        }

        handlePauseTap()
    }

    /// Keeps the pause button in the corner when the view changes size.
    func viewDidResize() {
        pauseButton.position = pauseButtonPosition()
        exitReplayButton.position = pauseButtonPosition()
        autopilotLabel?.position = autopilotLabelPosition()
        devButton.position = cornerPosition(isRight: true)
    }

    private func scenePosition(of node: SKNode) -> CGPoint {
        guard let parent = node.parent else {
            return node.position
        }

        return convert(node.position, from: parent)
    }

    private func updateSelectionCursor() {
        guard showsSelection,
              let button = selectedButton,
              let parent = button.parent else {
            selectionCursor.isHidden = true
            return
        }

        let bottomLeft = convert(
            CGPoint(x: button.frame.minX, y: button.frame.minY),
            from: parent
        )
        let topRight = convert(
            CGPoint(x: button.frame.maxX, y: button.frame.maxY),
            from: parent
        )

        let rect = CGRect(
            x: bottomLeft.x,
            y: bottomLeft.y,
            width: topRight.x - bottomLeft.x,
            height: topRight.y - bottomLeft.y
        ).insetBy(dx: -5, dy: -5)

        // Buttons scale up from nothing when they appear.
        selectionCursor.isHidden = rect.width < 25
        selectionCursor.path = CGPath(
            roundedRect: rect,
            cornerWidth: 6,
            cornerHeight: 6,
            transform: nil
        )
    }
}

// MARK: - Mac Input

#if os(macOS)
extension GameScene {

    private enum Key {
        static let returnKey: UInt16 = 36
        static let p: UInt16 = 35
        static let r: UInt16 = 15
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let escape: UInt16 = 53
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    override func mouseDown(with event: NSEvent) {
        // Hide it now, or it would be in the way of the click.
        showsSelection = false
        updateSelectionCursor()
        handleTap(at: event.location(in: self))
    }

    override func keyDown(with event: NSEvent) {
        let isRepeat = event.isARepeat

        switch event.keyCode {
        case Key.space, Key.returnKey:
            if !isRepeat { primaryAction() }

        case Key.up:
            if !moveSelection(.up), !isRepeat { handleGameTap() }

        case Key.down:
            moveSelection(.down)

        case Key.left:
            moveSelection(.left)

        case Key.right:
            moveSelection(.right)

        case Key.escape:
            if !isRepeat, !backAction() { super.keyDown(with: event) }

        case Key.p:
            if !isRepeat { togglePause() }

        case Key.r where devPanel == nil:
            if !isRepeat { restartAction() }

        case Key.delete where devPanel != nil:
            pressDevKey(.delete)

        case Key.delete where leaderboardPanel?.isEnteringCode == true:
            pressCodeKey(.delete)

        default:
            if leaderboardPanel?.isEnteringCode == true,
               let digit = event.characters.flatMap({ Int($0) }),
               (0...9).contains(digit) {
                if !isRepeat { pressCodeKey(.digit(digit)) }
            } else if devPanel != nil,
               let digit = event.characters.flatMap({ UInt64($0) }),
               digit < 10 {
                pressDevKey(.digit(digit))
            } else {
                super.keyDown(with: event)
            }
        }
    }
}
#endif

// MARK: - Watch Input

#if os(watchOS)
extension GameScene {

    /// Shows a cropped part of the scene, so the game stays legible on a
    /// small screen. Mostly hides the ground.
    func zoomIn() {
        let visibleHeight: CGFloat = 540
        let visibleBottom: CGFloat = 150

        let camera = SKCameraNode()
        camera.setScale(visibleHeight / height)
        camera.position = CGPoint(
            x: width / 2,
            y: visibleBottom + visibleHeight / 2
        )

        addChild(camera)
        self.camera = camera
        viewDidResize()
    }

    /// Handles a tap given as a fraction of the screen, from the top left.
    /// Buttons are small on a watch, so nearby taps count.
    func handleTap(atFraction point: CGPoint) {
        let location = CGPoint(
            x: visibleFrame.minX + point.x * visibleFrame.width,
            y: visibleFrame.maxY - point.y * visibleFrame.height
        )

        if let themePanel {
            if let name = themePanel.controlName(
                near: convert(location, to: themePanel)
            ) {
                performAction(named: name)
            }

            return
        }

        if let birdPanel {
            if let name = birdPanel.controlName(
                near: convert(location, to: birdPanel)
            ) {
                performAction(named: name)
            }

            return
        }

        if settingsNode.parent != nil {
            let point = convert(location, to: settingsNode)

            if let name = settingsNode.controlName(near: point) {
                performAction(named: name)
            }

            return
        }

        if let replayPanel {
            let point = convert(location, to: replayPanel)

            if let name = replayPanel.controlName(near: point) {
                performAction(named: name)
            }

            return
        }

        if let statsPanel {
            if let name = statsPanel.controlName(
                near: convert(location, to: statsPanel)
            ) {
                performAction(named: name)
            }

            return
        }

        if isLeaderboardOpen, let leaderboardPanel {
            if let name = leaderboardPanel.controlName(
                near: convert(location, to: leaderboardPanel)
            ) {
                performAction(named: name)
            }

            return
        }

        if let devPanel {
            if let name = devPanel.controlName(
                near: convert(location, to: devPanel)
            ) {
                performAction(named: name)
            }

            return
        }

        let buttons = (pauseButton.parent == nil
            ? selectableButtons
            : [pauseButton]) + [devButton]

        let hit = buttons.first { button in
            guard let parent = button.parent else {
                return false
            }

            return button.frame
                .insetBy(dx: -8, dy: -12)
                .contains(convert(location, to: parent))
        }

        performAction(named: hit?.name)
    }
}
#endif
