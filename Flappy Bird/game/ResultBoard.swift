
//
//  ResultBoard.swift
//  FlappyBird
//
//  Created by Brandon Plank on 12/2/19.
//  Modified by ThathcerDev on 3/22/20.
//  Copyright (c) 2016 Brandon Plank. All rights reserved.
//
import SpriteKit
import Network

public class ResultBoard: SKSpriteNode {
    
    override init(texture: SKTexture?, color: SKColor, size: CGSize) {
        super.init(texture: texture, color: color, size: size)
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    convenience init(score: Int) {
        let image = PanelArt.scoreboard
        self.init(texture: image.texture, color: SKColor.clear, size: image.size)
        
        bestScore.value = ResultBoard.bestScore(category)
        
        addChild(new)
        new.setScale(0)
        addChild(sparkle)
        addChild(currentScore)
        addChild(bestScore)
        addChild(medal)
        addChild(movingLabel)
        PanelArt.makeScoreboardLabels().forEach {
            $0.zPosition = GamezPosition.resultText
            addChild($0)
        }
        self.score = score
    }
    
    private func makeScoreLabel() -> ScoreLabel {
        #if os(watchOS)
        ScoreLabel(pixelSize: 0.8, isSmooth: true)
        #else
        ScoreLabel(pixelSize: 0.8)
        #endif
    }
    
    private lazy var currentScore = makeScoreLabel().then {
        $0.zPosition = GamezPosition.resultText
        $0.position = CGPoint(x: frame.midX + 75, y: frame.midY + 7)
    }
    
    private lazy var bestScore = makeScoreLabel().then {
        $0.zPosition = GamezPosition.resultText
        $0.position = CGPoint(x: frame.midX + 75, y: frame.midY - 35)
    }
    
    private lazy var medal = SKSpriteNode().then {
        $0.zPosition = GamezPosition.resultText
        $0.position = CGPoint(x: frame.midX - 64, y: frame.midY - 6)
    }
    
    private lazy var new = SKSpriteNode(texture: Assets.shared.sprites.textureNamed("new")).then {
        $0.zPosition = GamezPosition.resultText
        $0.position = CGPoint(x: frame.midX + 35, y: frame.midY - 6)
        $0.setScale(0)
    }
    
    /// Shows that the best score is the one for moving pipes.
    private lazy var movingLabel = PixelText.makeLabel([localized("MOVING")]).then {
        $0.zPosition = GamezPosition.resultText
        $0.position = CGPoint(x: frame.midX - 64 - $0.size.width / 2, y: frame.midY - 41)
        $0.isHidden = true
    }
    
    private lazy var sparkle = SKSpriteNode(texture: Assets.shared.sprites.textureNamed("sparkle")).then {
        $0.setScale(0)
        $0.zPosition = GamezPosition.resultText+1
    }
    
    private let sparkleAction = SKAction.repeatForever(SKAction.sequence([
        SKAction.customAction(withDuration: 0.0) { (node, _) in
            let newX = CGFloat(Float.random(in: -88...(-40)))
            let newY = CGFloat(Float.random(in: -26...15))
            node.run(SKAction.move(to: CGPoint(x: newX, y: newY), duration: 0.0))
        },
        SKAction.scale(to: 0.7, duration: 0.3),
        SKAction.wait(forDuration: 0.5),
        SKAction.scale(to: 0.0, duration: 0.3)
    ]))
    
    /// Whether the score can become the best score. Set it before the score.
    var countsAsBest = true
    
    /// Which best score it's up against. Set it before the score.
    var category = ScoreCategory.still {
        didSet { movingLabel.isHidden = category != .moving }
    }
    
    /// What the round was played with. Set it before the score.
    var difficulty = Difficulty.standard
    
    var score: Int = 0 {
        didSet {
            #if DEBUG
            print(timeTook)
            #endif
            if canShowScore {
                let previousBest = ResultBoard.bestScore(category, difficulty)
                if countsAsBest && score > previousBest {
                    ResultBoard.setBestScore(score, category, difficulty)
                }
                
                countUp(previousBest: previousBest)
                
                let medalTexture = score == 0 ? SKTexture() : (score < (previousBest / 2) ? (Assets.shared.sprites.textureNamed("copper-medal")) : (score < previousBest ?(SKTexture(imageNamed: "silver-medal")) : (score < (previousBest * 2) ? (Assets.shared.sprites.textureNamed("gold-medal")) : (Assets.shared.sprites.textureNamed("platinum-medal")))))
                medal.run(SKAction.setTexture(medalTexture, resize: true))
                
                sparkle.setScale(0)
                sparkle.removeAllActions()
                if(score > 0){
                    sparkle.run(sparkleAction)
                }
            }
        }
    }
    
    /// Skips to the end of the counting, for a picture of the board.
    private(set) var finishCounting: () -> Void = {}
    
    /// Counts from zero to the score, taking the best score along if it's beaten.
    private func countUp(previousBest: Int) {
        let score = self.score
        let isNewBest = countsAsBest && score > previousBest
        let duration: TimeInterval = 1.5
        
        currentScore.value = 0
        bestScore.value = previousBest
        new.removeAllActions()
        new.setScale(0)
        removeAction(forKey: "countUp")
        
        guard score > 0 else { return }
        
        let show: (Int) -> Void = { [weak self] value in
            self?.currentScore.value = value
            self?.bestScore.value = isNewBest ? max(previousBest, value) : previousBest
        }
        
        let showResult: () -> Void = { [weak self] in
            show(score)
            
            if isNewBest {
                self?.new.run(.sequence([
                    .scale(to: 0.7, duration: 0.05),
                    .scale(to: 1.0, duration: 0.05)
                ]))
            }
        }
        finishCounting = { [weak self] in
            guard let self, self.action(forKey: "countUp") != nil else { return }
            self.removeAction(forKey: "countUp")
            show(score)
            self.new.setScale(isNewBest ? 1 : 0)
        }
        
        run(.sequence([
            .customAction(withDuration: duration) { _, elapsed in
                show(Int(Double(score) * min(Double(elapsed) / duration, 1)))
            },
            .run(showResult)
        ]), withKey: "countUp")
    }
}

extension ResultBoard {
    class func key(_ category: ScoreCategory, _ difficulty: Difficulty) -> String {
        switch category {
        case .still: return "bestScore" + difficulty.scoreSuffix
        case .moving: return "bestScoreMovingPipes" + difficulty.scoreSuffix
        }
    }
    
    class func bestScore(_ category: ScoreCategory, _ difficulty: Difficulty = .standard) -> Int {
        return UserDefaults.standard.integer(forKey: key(category, difficulty))
    }
    
    /// Finds out whether the round behind the best score is real, and then calls `show`.
    class func checkBest(
        _ category: ScoreCategory,
        _ difficulty: Difficulty = .standard,
        then show: @escaping (Bool) -> Void
    ) {
        BestRounds.check(
            bestScore(category, difficulty),
            for: key(category, difficulty),
            category,
            difficulty,
            then: show
        )
    }
    
    class func setBestScore(_ score: Int, _ category: ScoreCategory, _ difficulty: Difficulty) {
        UserDefaults.standard.set(score, forKey: key(category, difficulty))
        UserDefaults.standard.synchronize()
    }
}
