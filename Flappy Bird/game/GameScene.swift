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

        static let gravity = CGVector(dx: 0, dy: -12)

        static let verticalPipeGap: CGFloat = 130
        static let pipeScale: CGFloat = 2
        static let birdScale: CGFloat = 1.25

        static let idleFloatDistance: CGFloat = 35
        static let idleFloatDuration: TimeInterval = 1

        static let flapImpulse: CGFloat = 15
        static let deathImpulse: CGFloat = 13
        static let flapRotation: CGFloat = 0.45
        static let flapRotationHold: TimeInterval = 0.65

        // The bird used to be drawn at 1.5 scale, with impulses of 22 and 20.
        // A smaller bird weighs less, so these are scaled by its area to give
        // the same jump.
        static let classicMassRatio: CGFloat =
            (birdScale * birdScale) / (1.5 * 1.5)
        static let classicFlapImpulse = 22 * classicMassRatio
        static let classicDeathImpulse = 20 * classicMassRatio
        static let classicTiltDuration: TimeInterval = 0.08

        static let minimumBirdYOffset: CGFloat = 20

        static let groundMoveSpeed: TimeInterval = 0.005
        static let skyMoveSpeed: TimeInterval = 0.1
        static let pipeMoveSpeed: TimeInterval = 0.005

        // Clear space ahead of the bird when a round starts.
        static let startingClearance: CGFloat = 400

        static let animationFrameDuration: TimeInterval = 0.1

        static let uiAnimationDuration: TimeInterval = 0.1

        #if os(watchOS)
        // A watch shows the scene at under half size, so its buttons are
        // drawn much bigger to stay around 44 points tall.
        static let playButtonScale: CGFloat = 1.95
        static let settingsButtonScale = playButtonScale
        static let pauseButtonScale: CGFloat = 6
        static let settingsPanelScale: CGFloat = 1.9

        // Keeps the pause button out of the screen's rounded corner.
        static let pauseButtonMargin: CGFloat = 30
        #else
        static let playButtonScale: CGFloat = 1.2
        static let settingsButtonScale: CGFloat = 1.2
        static let pauseButtonScale: CGFloat = 2.4
        static let settingsPanelScale: CGFloat = 1.2
        static let pauseButtonMargin: CGFloat = 12
        #endif

        /// How far a button shrinks while pressed.
        static let pressedScale: CGFloat = 0.96
        static let pauseButtonInset: CGFloat = 45

        static let gameOverDelay: TimeInterval = 0.8
        static let resultDelay: TimeInterval = 0.2
    }
    
    private struct SeededRandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            // SplitMix64
            state &+= 0x9E3779B97F4A7C15

            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    // MARK: Shared State

    static let shared = GameScene()
    
    // MARK: Pipe seed
    private var pipeSeed: UInt64 = 123456789
    private var pipeRandom = SeededRandomNumberGenerator(seed: UInt64(arc4random()))

    static var width: CGFloat {
        shared.width
    }

    static var height: CGFloat {
        shared.height
    }

    // These remain static because other project files may reference them.
    static let settingsButtonTexture =
        Assets.shared.sprites.textureNamed("settings")

    static let githubButtonTexture =
        Assets.shared.sprites.textureNamed("github")
    
    static let smallPlayButtonTexture =
        Assets.shared.sprites.textureNamed("smallresume")
    
    static let smallPauseButtonTexture =
        Assets.shared.sprites.textureNamed("smallpause")
    

    static var hitButton = true

    // MARK: Game State

    private var score = 0 {
        didSet {
            scoreLabelNode.text = String(score)
            scoreLabelNodeInside.text = String(score)
        }
    }

    private var gameStartTime: TimeInterval = 0
    private var lastFlapTime: TimeInterval = 0

    private var isWaitingToStart = false
    private var isGameOver = false
    private var hasHitGround = false
    private var isShowingGameOver = false

    private var playFlapSound = false

    private var settings = GameSettings()

    private var skyRow: SKNode?
    private var birdTextures = [SKTexture(), SKTexture(), SKTexture()]

    // MARK: Feedback

    private let feedback = Haptics()

    // MARK: Sounds

    private let flapSound = SKAction.playSoundFileNamed(
        "sounds/sfx_wing.caf",
        waitForCompletion: false
    )

    private let dieSound = SKAction.playSoundFileNamed(
        "sounds/sfx_die.caf",
        waitForCompletion: false
    )

    private let pointSound = SKAction.playSoundFileNamed(
        "sounds/sfx_point.wav",
        waitForCompletion: false
    )

    private let hitSound = SKAction.playSoundFileNamed(
        "sounds/sfx_hit.caf",
        waitForCompletion: false
    )

    private let swooshSound = SKAction.playSoundFileNamed(
        "sounds/sfx_swooshing.caf",
        waitForCompletion: false
    )

    // MARK: Textures

    private let pipeTextureUp =
        Assets.shared.sprites.textureNamed("PipeUp")

    private let pipeTextureDown =
        Assets.shared.sprites.textureNamed("PipeDown")

    private let groundTexture =
        Assets.shared.sprites.textureNamed("land")

    private let gameOverTexture =
        Assets.shared.sprites.textureNamed("gameover")

    private let flappyBirdTexture =
        Assets.shared.sprites.textureNamed("flappybird")

    private let getReadyTexture =
        Assets.shared.sprites.textureNamed("get-ready")

    private let tapTapTexture =
        Assets.shared.sprites.textureNamed("taptap")

    private let defaultBirdTexture =
        Assets.shared.sprites.textureNamed("yellow-bird-1")

    private let playButtonTexture =
        Assets.shared.sprites.textureNamed("flappyplay")

    private let dayTexture =
        Assets.shared.sprites.textureNamed("day-sky")

    private let nightTexture =
        Assets.shared.sprites.textureNamed("night-sky")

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
    private lazy var resumeButton = makeResumeButton()
    private lazy var pauseOverlay = makePauseOverlay()

    private var isPausedByUser = false

    // MARK: Button Selection (remote and keyboard)

    private var selectedButtonName = "play"

    #if os(tvOS)
    private var showsSelection = true
    #else
    private var showsSelection = false
    #endif

    private lazy var selectionCursor = SKShapeNode().then {
        $0.strokeColor = .white
        $0.fillColor = .clear
        $0.lineWidth = 4
        $0.zPosition = 200
        $0.isHidden = true
    }

    private lazy var scoreLabelNode = SKLabelNode(
        fontNamed: "04b_19"
    ).then {
        $0.fontColor = .black
        $0.fontSize = 50
        $0.position = CGPoint(
            x: width / 2,
            y: 3 * height / 4
        )
        $0.zPosition = GameZPosition.score + 1
    }

    private lazy var scoreLabelNodeInside = SKLabelNode(
        fontNamed: "inside"
    ).then {
        $0.fontColor = .white
        $0.fontSize = 50
        $0.position = CGPoint(
            x: width / 2 - 1.5,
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

    private static func settingsButtonPosition(besideGitHub: Bool) -> CGPoint {
        let center = CGPoint(
            x: ScreenData.shared.width / 2,
            y: ScreenData.shared.height / 2
        )

        #if os(watchOS)
        return CGPoint(x: center.x + 108, y: center.y - 129)
        #else
        return CGPoint(x: center.x + (besideGitHub ? 45 : 0), y: center.y - 25)
        #endif
    }

    private static var settingsButton =
        SKSpriteNode(
            texture: settingsButtonTexture.then {
                $0.filteringMode = .nearest
            }
        ).then {
            $0.name = "settings"
            #if os(watchOS)
            // Side by side with the play button, so match its size.
            $0.size = Assets.shared.sprites.textureNamed("flappyplay").size()
            #endif
            $0.setScale(Constants.settingsButtonScale)
            $0.position = settingsButtonPosition(
                besideGitHub: Platform.canOpenLinks
            )
        }

    private static var githubButton =
        SKSpriteNode(
            texture: githubButtonTexture.then {
                $0.filteringMode = .nearest
            }
        ).then {
            $0.name = "github"
            $0.setScale(1.2)
            $0.position = CGPoint(
                x: ScreenData.shared.width / 2 - 45,
                y: ScreenData.shared.height / 2 - 25
            )
        }

    // MARK: Idle Animation

    private lazy var idleAnimation: SKAction = {
        let floatUp = SKAction.moveBy(
            x: 0,
            y: Constants.idleFloatDistance,
            duration: Constants.idleFloatDuration
        )

        let floatDown = SKAction.moveBy(
            x: 0,
            y: -Constants.idleFloatDistance,
            duration: Constants.idleFloatDuration
        )

        return SKAction.repeatForever(
            SKAction.sequence([
                floatUp,
                floatDown
            ])
        )
    }()

    // MARK: Scene Setup

    #if !os(watchOS)
    override func didMove(to view: SKView) {
        setUp()
    }
    #endif

    /// Builds the scene. watchOS has no `SKView`, so the watch app calls
    /// this itself instead of relying on `didMove(to:)`.
    func setUp() {
        configureScene()
        configurePhysics()
        configureWorld()

        startIdleAnimation()
    }

    private func configureScene() {
        ScreenData.shared.height = height
        ScreenData.shared.width = width

        addChild(flappyBird)
        addChild(moving)

        moving.addChild(pipes)

        addChild(bird)
        addChild(ground)

        if Platform.canOpenLinks {
            addChild(Self.githubButton)
        }
        addChild(Self.settingsButton)
        addChild(playButton)
        addChild(selectionCursor)
        pauseButton.removeFromParent()
        resumeButton.removeFromParent()

        score = 0

        moving.speed = 1
        bird.speed = 1

        pipes.setScale(0)
    }

    private func configurePhysics() {
        physicsWorld.gravity = Constants.gravity
        physicsWorld.contactDelegate = self
    }

    private func configureWorld() {
        createGroundMovement()
        updateSky()
        updateBirdTextures()
        startPipeSpawner()
    }

    // MARK: Node Creation

    private func makeBird() -> SKSpriteNode {
        SKSpriteNode(
            texture: defaultBirdTexture.then {
                $0.filteringMode = .nearest
            }
        ).then {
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
                $0.collisionBitMask =
                    PhysicsCategory.land |
                    PhysicsCategory.pipe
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
            texture: flappyBirdTexture.then {
                $0.filteringMode = .nearest
            }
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
            texture: getReadyTexture.then {
                $0.filteringMode = .nearest
            }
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
            texture: tapTapTexture.then {
                $0.filteringMode = .nearest
            }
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
            texture: gameOverTexture.then {
                $0.filteringMode = .nearest
            }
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
        SettingsPanel(settings: settings).then {
            $0.setScale(Constants.settingsPanelScale)
            $0.zPosition = GameZPosition.resultText + 4
            $0.position = CGPoint(
                x: width / 2,
                y: height / 2 + 15
            )
        }
    }

    private func makePlayButton() -> SKSpriteNode {
        SKSpriteNode(
            texture: playButtonTexture.then {
                $0.filteringMode = .nearest
            }
        ).then {
            $0.name = "play"
            $0.setScale(Constants.playButtonScale)
            $0.position = Self.playButtonPosition()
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
        #if os(watchOS)
        let topLeftInScene = CGPoint(
            x: visibleFrame.minX,
            y: visibleFrame.maxY
        )
        #else
        guard let view = self.view else {
            return CGPoint(
                x: 32,
                y: height - 32
            )
        }

        let safeInsets = view.safeAreaInsets

        // Top-left corner of the device's safe area, in SKView coordinates.
        #if os(macOS)
        let topLeftInView = CGPoint(
            x: view.bounds.minX + safeInsets.left,
            y: view.bounds.maxY - safeInsets.top
        )
        #else
        let topLeftInView = CGPoint(
            x: view.bounds.minX + safeInsets.left,
            y: view.bounds.minY + safeInsets.top
        )
        #endif

        // Convert the actual visible top-left into scene coordinates.
        let topLeftInScene = convertPoint(fromView: topLeftInView)
        #endif

        // The button's position is its center.
        let buttonHalfWidth =
            Self.smallPauseButtonTexture.size().width *
            Constants.pauseButtonScale / 2

        let buttonHalfHeight =
            Self.smallPauseButtonTexture.size().height *
            Constants.pauseButtonScale / 2

        let margin = Constants.pauseButtonMargin

        return CGPoint(
            x: topLeftInScene.x + buttonHalfWidth + margin,
            y: topLeftInScene.y - buttonHalfHeight - margin
        )
    }

    private func makePauseButton() -> SKSpriteNode {
        SKSpriteNode(
            texture: Self.smallPauseButtonTexture.then {
                $0.filteringMode = .nearest
            }
        ).then {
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

    private func makeResumeButton() -> SKSpriteNode {
        SKSpriteNode(
            texture: Self.smallPlayButtonTexture.then {
                $0.filteringMode = .nearest
            }
        ).then {
            $0.name = "resume"
            $0.setScale(Constants.pauseButtonScale)
            $0.position = pauseButtonPosition()
            $0.zPosition = 100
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
            $0.fillColor = .black
            $0.strokeColor = .clear
            $0.alpha = 0.55
            $0.zPosition = GameZPosition.resultText + 4
        }
    }

    // MARK: Bird

    private func updateBirdTextures() {
        let randomValue = Float.random(in: 0..<1)

        for index in 0...2 {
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

            birdTextures[index] =
                Assets.shared.sprites.textureNamed(
                    "\(color)-bird-\(index + 1)"
                ).then {
                    $0.filteringMode = .nearest
                }
        }

        applyBirdAnimation()
    }

    private func applyBirdAnimation() {
        let animation = SKAction.animate(
            with: [
                birdTextures[0],
                birdTextures[1],
                birdTextures[2],
                birdTextures[1]
            ],
            timePerFrame: Constants.animationFrameDuration
        )

        bird.removeAction(forKey: "birdAnimation")

        bird.run(
            SKAction.repeatForever(animation),
            withKey: "birdAnimation"
        )
    }

    private func startIdleAnimation() {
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

        lastFlapTime = CFAbsoluteTimeGetCurrent()

        if !settings[.classicPhysics] {
            bird.zRotation = Constants.flapRotation
        }

        bird.physicsBody?.velocity = CGVector(
            dx: 0,
            dy: 0
        )

        bird.physicsBody?.applyImpulse(
            CGVector(
                dx: 0,
                dy: settings[.classicPhysics]
                    ? Constants.classicFlapImpulse
                    : Constants.flapImpulse
            )
        )

        if settings[.sounds] {
            run(flapSound)
        }
    }

    private func updateBirdRotation() {
        guard let physicsBody = bird.physicsBody,
              physicsBody.isDynamic else {
            return
        }

        let velocityY = physicsBody.velocity.dy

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
        if settings[.classicPhysics] {
            // No key: these are meant to overlap. Replacing the previous one
            // each frame would never let any of them progress.
            bird.run(
                .rotate(
                    toAngle: targetRotation,
                    duration: Constants.classicTiltDuration
                )
            )
            bird.speed = targetRotation < -0.7 ? 2 : 1
            return
        }

        let timeSinceFlap =
            CFAbsoluteTimeGetCurrent() - lastFlapTime

        if timeSinceFlap < Constants.flapRotationHold {
            bird.zRotation = Constants.flapRotation
            return
        }

        bird.zRotation +=
            (targetRotation - bird.zRotation) * 0.15

        bird.speed = targetRotation < -0.7 ? 2 : 1
    }

    // MARK: Game Loop

    override func update(_ currentTime: TimeInterval) {
        // SpriteKit unpauses the scene when the app becomes active again.
        if isPausedByUser {
            isPaused = true
            return
        }

        updateSelectionCursor()

        guard !hasHitGround else {
            return
        }

        updateBirdRotation()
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

        switch name {
        case "play":
            handlePlayTap()

        case "pause":
            handlePauseTap()

        case "resume":
            handleResumeTap()

        case "settings":
            handleSettingsTap()

        case "github":
            handleGitHubTap()

        case SettingsPanel.backButtonName:
            handleSettingsBack()

        case SettingsPanel.nextPageButtonName:
            playSound(swooshSound)

            if settings[.haptics] {
                feedback.impact()
            }

            settingsNode.showNextPage()

        default:
            handleGameTap()
        }
    }

    public func keyboardFlapp() {
        handleGameTap()
    }

    private func handleGameTap() {
        guard !isPausedByUser else {
            return
        }

        if isWaitingToStart {
            startGame()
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

        // Pipes keep moving while hidden on the "Get Ready" screen. Drop the
        // ones that would otherwise appear on top of the bird.
        pipes.children
            .filter {
                $0.position.x < bird.position.x + Constants.startingClearance
            }
            .forEach { $0.removeFromParent() }

        pipes.setScale(1)

        bird.physicsBody?.isDynamic = true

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

        playSound(swooshSound)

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
              !isPausedByUser else {
            return
        }

        Self.hitButton = true
        isPausedByUser = true

        playSound(swooshSound)

        if settings[.haptics] {
            feedback.impact()
        }

        pauseButton.removeAllActions()
        pauseButton.removeFromParent()

        pauseOverlay.setScale(1)
        pauseOverlay.alpha = 0.55
        addChild(pauseOverlay)

        resumeButton.removeAllActions()
        resumeButton.position = pauseButtonPosition()
        resumeButton.setScale(Constants.pauseButtonScale)
        addChild(resumeButton)

        isPaused = true
    }

    private func handleResumeTap() {
        guard isPausedByUser else {
            return
        }

        isPaused = false
        isPausedByUser = false

        playSound(swooshSound)

        if settings[.haptics] {
            feedback.impact()
        }

        resumeButton.removeAllActions()
        resumeButton.removeFromParent()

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
            ]),
            completion: {
                Self.hitButton = false
            }
        )
    }

    private func prepareNewGame() {
        if isGameOver {
            resetScene()
            updateBirdTextures()
        } else {
            prepareInitialGame()
            updateBirdTextures()
        }

        Self.settingsButton.removeFromParent()
        Self.githubButton.removeFromParent()
        playButton.removeFromParent()

        isWaitingToStart = true
        isGameOver = false
        Self.hitButton = false
    }

    private func prepareInitialGame() {
        bird.removeAction(forKey: "idle")

        addChild(tapTap)
        addChild(getReady)
        addChild(scoreLabelNode)
        addChild(scoreLabelNodeInside)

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

        playSound(swooshSound)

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
        scaleTwice(
            node: Self.settingsButton,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: 0,
            secondScaleDuration: 0.1
        )

        scaleTwice(
            node: playButton,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: 0,
            secondScaleDuration: 0.1
        )

        if isGameOver {
            scaleTwice(
                node: resultNode,
                firstScale: 1,
                firstScaleDuration: 0.1,
                secondScale: 0,
                secondScaleDuration: 0.1
            )
        } else {
            scaleTwice(
                node: bird,
                firstScale: 1,
                firstScaleDuration: 0.1,
                secondScale: 0,
                secondScaleDuration: 0.1
            )

            scaleTwice(
                node: Self.githubButton,
                firstScale: 1,
                firstScaleDuration: 0.1,
                secondScale: 0,
                secondScaleDuration: 0.1
            )
        }

        settingsNode.setScale(0)
        settingsNode.showFirstPage()
        addChild(settingsNode)

        scaleTwice(
            node: settingsNode,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: Constants.settingsPanelScale,
            secondScaleDuration: 0.1
        )

        unlockButtons()
    }

    private func handleSettingsBack() {
        playSound(swooshSound)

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
        scaleTwice(
            node: settingsNode,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: 0,
            secondScaleDuration: 0.1
        )

        settingsNode.removeFromParent()

        scaleTwice(
            node: Self.settingsButton,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: Constants.settingsButtonScale,
            secondScaleDuration: 0.1
        )

        scaleTwice(
            node: playButton,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: Constants.playButtonScale,
            secondScaleDuration: 0.1
        )

        if isGameOver {
            scaleTwice(
                node: resultNode,
                firstScale: 1,
                firstScaleDuration: 0.1,
                secondScale: 1.2,
                secondScaleDuration: 0.1
            )
        } else {
            scaleTwice(
                node: bird,
                firstScale: 1,
                firstScaleDuration: 0.1,
                secondScale: Constants.birdScale,
                secondScaleDuration: 0.1
            )

            scaleTwice(
                node: Self.githubButton,
                firstScale: 1,
                firstScaleDuration: 0.1,
                secondScale: 1.2,
                secondScaleDuration: 0.1
            )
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

    private func toggleSetting(_ setting: GameSetting) {
        settings[setting].toggle()
        settingsNode.setToggle(setting, isOn: settings[setting])

        // After the change, so turning sound or haptics on demonstrates it.
        playSound(swooshSound)

        if settings[.haptics] {
            feedback.impact()
        }

        if setting == .adaptiveBackground {
            updateSky()
        }
    }

    // MARK: GitHub

    private func handleGitHubTap() {
        guard !Self.hitButton else {
            return
        }

        Self.hitButton = true

        playSound(swooshSound)

        Self.githubButton.setScale(1.15)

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
                    Self.githubButton.setScale(1.2)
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
        let randomTexture =
            Float.random(in: 0..<1) < 0.5
            ? nightTexture
            : dayTexture

        var skyTexture = randomTexture

        if settings[.adaptiveBackground] {
            skyTexture = isDarkMode ? nightTexture : dayTexture
        }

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
    }

    // MARK: Pipes

    private func startPipeSpawner() {
        let spawn = SKAction.run { [weak self] in
            self?.spawnPipe()
        }

        let delay = SKAction.wait(forDuration: 1)

        run(
            .repeatForever(
                .sequence([
                    spawn,
                    delay
                ])
            ),
            withKey: "pipeSpawner"
        )
    }

    private func spawnPipe() {
        let quarterHeight = Int(height / 4)

        let y = CGFloat(
            pipeRandom.nextInt(
                in: quarterHeight...(quarterHeight * 2)
            )
        )

        let pipeDown = makePipe(
            texture: pipeTextureDown,
            position: CGPoint(
                x: 0,
                y: y + pipeTextureDown.height * 2 +
                    Constants.verticalPipeGap
            )
        )

        let pipeUp = makePipe(
            texture: pipeTextureUp,
            position: CGPoint(
                x: 0,
                y: y
            )
        )

        let scoreNode = makeScoreNode()

        let distance =
            width +
            2 * pipeTextureUp.width +
            25

        let movement = SKAction.moveBy(
            x: -distance,
            y: 0,
            duration: Constants.pipeMoveSpeed * distance
        )

        let pipeGroup = SKNode().then {
            $0.position = CGPoint(
                x: width + pipeTextureUp.width * 2,
                y: -352
            )

            $0.zPosition = GameZPosition.pipe

            $0.addChild(pipeDown)
            $0.addChild(pipeUp)
            $0.addChild(scoreNode)

            $0.run(
                .sequence([
                    movement,
                    .removeFromParent()
                ])
            )
        }

        pipes.addChild(pipeGroup)
    }

    private func makePipe(
        texture: SKTexture,
        position: CGPoint
    ) -> SKSpriteNode {
        SKSpriteNode(texture: texture).then {
            $0.setScale(Constants.pipeScale)
            $0.position = position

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
                x: pipeTextureDown.width + bird.width / 2 + 2,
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
        resumeButton.removeFromParent()
        pauseOverlay.removeFromParent()

        isPausedByUser = false
        isPaused = false

        timeTook =
            CFAbsoluteTimeGetCurrent() - gameStartTime

        isShowingGameOver = true
        isGameOver = true
        playFlapSound = false

        if settings[.haptics] {
            feedback.error()
        }

        flashScreen(
            color: .white,
            fadeInDuration: 0.1,
            peakAlpha: 0.9,
            fadeOutDuration: 0.25
        )

        bird.physicsBody?.isDynamic = false
        bird.physicsBody?.collisionBitMask =
            PhysicsCategory.land
        bird.physicsBody?.isDynamic = true

        applyBirdAnimation()

        playSound(hitSound)

        run(
            .sequence([
                .wait(forDuration: 0.2),
                .run { [weak self] in
                    self?.playSound(self?.dieSound)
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
                    self?.scoreLabelNodeInside.removeFromParent()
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
            ])
        )

        moving.speed = 0

        bird.physicsBody?.velocity = .zero
        bird.physicsBody?.applyImpulse(
            CGVector(
                dx: 0,
                dy: settings[.classicPhysics]
                    ? Constants.classicDeathImpulse
                    : Constants.deathImpulse
            )
        )
    }

    // MARK: Results

    private func addResultsAndButtons() {
        guard canShowScore else {
            return
        }

        resultNode.setScale(0)
        resultNode.score = score
        addChild(resultNode)

        scaleTwice(
            node: resultNode,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: 1.25,
            secondScaleDuration: 0.1
        )

        Self.settingsButton.position =
            Self.settingsButtonPosition(besideGitHub: false)

        Self.settingsButton.setScale(0)
        addChild(Self.settingsButton)

        scaleTwice(
            node: Self.settingsButton,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: Constants.settingsButtonScale,
            secondScaleDuration: 0.1
        )

        playButton.setScale(0)
        addChild(playButton)

        scaleTwice(
            node: playButton,
            firstScale: 1,
            firstScaleDuration: 0.1,
            secondScale: Constants.playButtonScale,
            secondScaleDuration: 0.1
        )
    }

    // MARK: Reset

    private func resetScene() {
        isPaused = false
        isPausedByUser = false

        pauseButton.removeFromParent()
        resumeButton.removeFromParent()
        pauseOverlay.removeFromParent()
        
        pipes.removeAllChildren()

        resultNode.removeFromParent()
        gameOverNode.removeFromParent()

        updateSky()

        addChild(tapTap)
        addChild(getReady)
        addChild(scoreLabelNode)
        addChild(scoreLabelNodeInside)

        scoreLabelNode.setScale(1)
        scoreLabelNodeInside.setScale(1)

        score = 0

        moving.speed = 1
        bird.speed = 1
        pipes.setScale(0)

        bird.zRotation = 0
        bird.position = CGPoint(
            x: birdStartX,
            y: height / 2
        )

        bird.removeAllActions()
        applyBirdAnimation()

        bird.physicsBody?.isDynamic = false
        bird.physicsBody?.velocity = .zero
        bird.physicsBody?.collisionBitMask =
            PhysicsCategory.land |
            PhysicsCategory.pipe

        hasHitGround = false
        isGameOver = false
        isShowingGameOver = false
        isWaitingToStart = true

        lastFlapTime = 0

        startIdleAnimation()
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

        if score == Constants.superScore {
            enableSuperBird()
        }

        if settings[.haptics] {
            feedback.impact()
        }

        playSound(pointSound)

        scaleTwice(
            node: scoreLabelNode,
            firstScale: 1.5,
            firstScaleDuration: 0.1,
            secondScale: 1,
            secondScaleDuration: 0.1
        )

        scaleTwice(
            node: scoreLabelNodeInside,
            firstScale: 1.5,
            firstScaleDuration: 0.1,
            secondScale: 1,
            secondScaleDuration: 0.1
        )
    }

    private func enableSuperBird() {
        for index in 0...2 {
            birdTextures[index] =
                Assets.shared.sprites.textureNamed(
                    "super-bird-\(index + 1)"
                ).then {
                    $0.filteringMode = .nearest
                }
        }

        applyBirdAnimation()
    }

    private func handlePipeCollision() {
        gameOver()
    }

    private func handleGroundCollision() {
        guard !hasHitGround else {
            return
        }

        hasHitGround = true
        bird.speed = 0.5

        if !isShowingGameOver {
            gameOver()
        }

        bird.physicsBody?.velocity = .zero

        run(
            .sequence([
                .wait(forDuration: Constants.gameOverDelay),
                .run { [weak self] in
                    self?.bird.speed = 0
                },
                .wait(forDuration: Constants.resultDelay),
                .run { [weak self] in
                    guard let self else { return }

                    self.playSound(self.swooshSound)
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

        if !isShowingGameOver &&
            bird.speed == 1 || bird.speed == 2 {

            if isContact(
                contact,
                with: PhysicsCategory.score
            ) {
                handleScore()
                return
            }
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

    func playSound(_ sound: SKAction?) {
        guard settings[.sounds], let sound else {
            return
        }

        run(sound)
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

        flash.zPosition = 7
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
        if settingsNode.parent != nil {
            return settingsNode.buttons
        }

        return [playButton, Self.settingsButton, Self.githubButton]
            .filter { $0.parent === self }
    }

    private var selectedButton: SKNode? {
        let buttons = selectableButtons

        return buttons.first { $0.name == selectedButtonName }
            ?? buttons.first
    }

    /// Select on the remote, or Space / Return on a keyboard.
    func primaryAction() {
        if isPausedByUser {
            handleResumeTap()
        } else if let selectedButton {
            performAction(named: selectedButton.name)
        } else {
            handleGameTap()
        }
    }

    /// Moves the selection. Returns false when there is nothing to select.
    @discardableResult
    func moveSelection(_ direction: Direction) -> Bool {
        guard !isPausedByUser, let current = selectedButton else {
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
        if settingsNode.parent != nil {
            handleSettingsBack()
            return true
        }

        guard isPausedByUser || pauseButton.parent != nil else {
            return false
        }

        togglePause()
        return true
    }

    func togglePause() {
        if isPausedByUser {
            handleResumeTap()
        } else {
            pauseGame()
        }
    }

    /// Pauses if a round is in progress. Safe to call at any time.
    func pauseGame() {
        guard pauseButton.parent != nil else {
            return
        }

        handlePauseTap()
    }

    /// Keeps the pause button in the corner when the view changes size.
    func viewDidResize() {
        pauseButton.position = pauseButtonPosition()
        resumeButton.position = pauseButtonPosition()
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
        static let space: UInt16 = 49
        static let escape: UInt16 = 53
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    override func mouseDown(with event: NSEvent) {
        showsSelection = false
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

        default:
            super.keyDown(with: event)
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
    }

    /// Handles a tap given as a fraction of the screen, from the top left.
    /// Buttons are small on a watch, so nearby taps count.
    func handleTap(atFraction point: CGPoint) {
        let location = CGPoint(
            x: visibleFrame.minX + point.x * visibleFrame.width,
            y: visibleFrame.maxY - point.y * visibleFrame.height
        )

        if isPausedByUser {
            handleResumeTap()
            return
        }

        if settingsNode.parent != nil {
            let point = convert(location, to: settingsNode)

            if let name = settingsNode.controlName(near: point) {
                performAction(named: name)
            }

            return
        }

        let buttons = pauseButton.parent == nil
            ? selectableButtons
            : [pauseButton]

        let hit = buttons.first {
            $0.frame.insetBy(dx: -8, dy: -12).contains(location)
        }

        performAction(named: hit?.name)
    }
}
#endif
