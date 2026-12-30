//
//  Course.swift
//  Flappy Bird
//
//  Where the pipes are. Both the game and `ScoreCheck` use it, so that a round
//  is checked against the same pipes that it was played with.
//

import CoreGraphics
import Foundation

struct SeededRandomNumberGenerator {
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

enum Course {
    // In scene units, and units per second.
    static let pipeSpeed: CGFloat = 200
    static let firstPipeDistance: CGFloat = 500
    static let pipeSize = CGSize(width: 60, height: 1024)
    /// Of the circle that touches things.
    static let birdRadius: CGFloat = 15

    /// The same on every device. Only the width differs.
    static let sceneHeight: CGFloat = 768
    static let groundTop: CGFloat = 224

    /// The pipe groups are this far below the bottom of the scene.
    static let pipeGroupY: CGFloat = -352

    /// After a hitch, the game slows down rather than jump ahead.
    static let longestFrame: TimeInterval = 0.1

    /// How far up the lower half of a pipe can be placed.
    static let pipeYRange = Int(sceneHeight / 4)...(Int(sceneHeight / 4) * 2)

    /// The middle of the gap is at the same height, whatever its size.
    static func gapShift(_ difficulty: Difficulty) -> CGFloat {
        (PipeGap.normal.height - difficulty.gap.height) / 2
    }

    static func gapBottom(pipeY: CGFloat, _ difficulty: Difficulty) -> CGFloat {
        pipeGroupY + pipeY + gapShift(difficulty) + pipeSize.height / 2
    }

    /// What the bottom of a still gap can be.
    static func gapHeights(_ difficulty: Difficulty) -> ClosedRange<CGFloat> {
        gapBottom(pipeY: CGFloat(pipeYRange.lowerBound), difficulty)...gapBottom(
            pipeY: CGFloat(pipeYRange.upperBound),
            difficulty
        )
    }

    /// From the bird to a pipe when the round starts.
    static func distance(toPipe index: Int, _ difficulty: Difficulty) -> CGFloat {
        firstPipeDistance + CGFloat(index) * difficulty.spacing.distance
    }

    /// - Parameter lastStillX: The distance to the last pipe that doesn't move.
    static func pipeMotion(
        seed: UInt64,
        firstMovingPipe: Int,
        lastStillX: CGFloat,
        _ difficulty: Difficulty
    ) -> PipeMotion {
        PipeMotion(
            seed: seed,
            firstMovingPipe: firstMovingPipe,
            startTime: TimeInterval((lastStillX + pipeSize.width) / pipeSpeed),
            heights: gapHeights(difficulty),
            gapHeight: difficulty.gap.height
        )
    }
}
