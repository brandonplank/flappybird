//
//  EndgameArt.swift
//  Flappy Bird
//
//  Plain boxes that stand in for the boss, the projectiles it throws, and the
//  pipe enemies until they have textures.
//

import SpriteKit

enum EndgameArt {

    static let finalBossColor = SKColor.yellow
    static let finalBossThrowingColor = SKColor.orange
    static let projectileColor = SKColor.red

    /// One bite: open, then shut.
    static let tubeEnemeyColors = [SKColor.magenta, SKColor.purple]

    static func makeFinalBoss() -> SKSpriteNode {
        SKSpriteNode(color: finalBossColor, size: CGSize(width: 40, height: 52))
    }

    static func makeProjectile() -> SKSpriteNode {
        SKSpriteNode(
            color: projectileColor,
            size: CGSize(width: Endgame.projectileRadius * 2, height: Endgame.projectileRadius * 2)
        )
    }

    static func makeTubeEnemy() -> SKSpriteNode {
        SKSpriteNode(
            color: tubeEnemeyColors[0],
            size: CGSize(width: Endgame.pipeEnemyWidth, height: Endgame.pipeEnemyLength)
        )
    }
}
