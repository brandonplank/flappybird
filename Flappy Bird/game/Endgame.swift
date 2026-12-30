//
//  Endgame.swift
//  Flappy Bird
//

import CoreGraphics
import Foundation

/// Work in progress, and will be for a while: only the developer menu switches it
/// on. See `DevOptions.hasEndgame`.
///
/// The last stretch before 1000: tight rows, slanted pipes, pipe enemies, and
/// the boss on the brown pipe.
///
/// Like `PipeMotion`, it depends only on the seed and the time, so that replays
/// match. Changing it makes earlier replays go through the pipes.
struct Endgame {

    enum Section {
        case stairs, slant, breather, zigzag, crossfire, pipeEnemies, boss

        var title: String {
            switch self {
            case .stairs: return "STAIRS"
            case .slant: return "SLANT"
            case .breather: return "BREATHE"
            case .zigzag: return "ZIGZAG"
            case .crossfire: return "CROSSED"
            case .pipeEnemies: return "PIPE ENEMIES"
            case .boss: return "FINAL BOSS"
            }
        }
    }

    enum PipeEnemy {
        /// Sticks up from the lower pipe, or down from the upper one.
        case lower, upper
    }

    struct Pipe {
        /// Distance from the first pipe of the endgame.
        let x: CGFloat
        /// The part that is free at any angle. Pipe enemies stick out into it.
        let bottom: CGFloat
        let height: CGFloat
        /// In radians, counterclockwise.
        var tilt: CGFloat = 0
        var pipeEnemy: PipeEnemy?
        /// Set on the first pipe of a section.
        var section: Section?

        var center: CGFloat { bottom + height / 2 }
    }

    /// Something thrown by the boss. The position is relative to the bird's
    /// horizontally, and to the scene vertically.
    struct Projectile {
        let id: Int
        let position: CGPoint
    }

    // MARK: Constants

    static let firstPipe = 918
    static let bossPipe = 999

    static let pipeEnemyLength: CGFloat = 44
    static let pipeEnemyWidth: CGFloat = 36

    /// How far ahead of the bird a pipe enemy starts to come out, and how long it
    /// takes. It's all the way out well before the bird gets there.
    private static let emergeDistance: CGFloat = 250
    private static let emergeDuration: TimeInterval = 0.6
    static let projectileRadius: CGFloat = 11

    private static let tilt: CGFloat = 0.42
    private static let biteDuration: TimeInterval = 0.8

    /// How long the brown pipe stays ahead of the bird, and how far.
    static let fightDuration: TimeInterval = 15
    private static let fightDistance: CGFloat = 200
    private static let bossPipeBob: CGFloat = 60

    private static let projectileSpeed: CGFloat = 230
    private static let firstProjectile: TimeInterval = 1.6
    private static let projectileInterval: TimeInterval = 1.25
    /// From this one on they come in pairs.
    private static let firstPair = 5
    private static let projectileCount = 9
    private static let pairGap: CGFloat = 190
    private static let projectileLifetime: TimeInterval = 6

    // MARK: Level

    private let pipes: [Pipe]
    private let lanes: [CGFloat]

    let pipeHalfWidth: CGFloat
    private let pipeSpeed: CGFloat
    private let pipeSpacing: CGFloat

    /// The distance from the bird to the first pipe when the round starts.
    private let startDistance: CGFloat
    private let startPipe: Int

    /// - Parameters:
    ///   - heights: What the bottom of an ordinary gap can be.
    ///   - startPipe: The pipe the round starts with, usually 0.
    init(
        seed: UInt64,
        heights: ClosedRange<CGFloat>,
        gapHeight: CGFloat,
        pipeHalfWidth: CGFloat,
        pipeSpeed: CGFloat,
        pipeSpacing: CGFloat,
        startDistance: CGFloat,
        startPipe: Int
    ) {
        self.pipeHalfWidth = pipeHalfWidth
        self.pipeSpeed = pipeSpeed
        self.pipeSpacing = pipeSpacing
        self.startDistance = startDistance
        self.startPipe = startPipe

        var state = seed ^ 0xE4D6_A3E0_0000_0999

        func random() -> CGFloat {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return CGFloat((z ^ (z >> 31)) >> 11) / CGFloat(1 << 53)
        }

        func limit(_ value: CGFloat) -> CGFloat {
            min(max(value, heights.lowerBound), heights.upperBound)
        }

        func anyHeight() -> CGFloat {
            heights.lowerBound + random() * (heights.upperBound - heights.lowerBound)
        }

        var pipes = [Pipe]()
        var x: CGFloat = 0
        var bottom = anyHeight()

        func add(
            _ count: Int,
            _ section: Section?,
            lead: CGFloat,
            spacing: CGFloat,
            tilt: CGFloat = 0,
            extraRoom: CGFloat = 0,
            height: (Int) -> CGFloat
        ) {
            for index in 0..<count {
                x += index == 0 ? lead : spacing
                bottom = limit(height(index))
                pipes.append(
                    Pipe(
                        x: x,
                        bottom: bottom,
                        height: gapHeight + extraRoom,
                        tilt: tilt,
                        section: index == 0 ? section : nil
                    )
                )
            }
        }

        // Long flights of steps, turning around at the limits.
        var direction: CGFloat = random() < 0.5 ? -1 : 1
        func step(_ size: CGFloat) -> CGFloat {
            let next = bottom + direction * size
            if next != limit(next) {
                direction = -direction
            }
            return bottom + direction * size
        }

        add(16, .stairs, lead: 0, spacing: 68, extraRoom: 14) { index in
            index == 0 ? bottom : step(9 + 6 * random())
        }

        let firstTilt = random() < 0.5 ? Self.tilt : -Self.tilt
        add(8, .slant, lead: 380, spacing: 100, tilt: firstTilt) { index in
            index == 0 ? anyHeight() : bottom + (random() - 0.5) * 50
        }
        add(8, nil, lead: 420, spacing: 100, tilt: -firstTilt) { index in
            index == 0 ? anyHeight() : bottom + (random() - 0.5) * 50
        }

        add(8, .breather, lead: 380, spacing: 200) { _ in anyHeight() }

        add(16, .zigzag, lead: 260, spacing: 72, extraRoom: 14) { index in
            if index % 4 == 0 {
                direction = -direction
            }
            return index == 0 ? bottom : step(13)
        }

        for group in 0..<4 {
            add(
                group == 3 ? 2 : 4,
                group == 0 ? .crossfire : nil,
                lead: 400,
                spacing: 105,
                tilt: group % 2 == 0 ? -firstTilt : firstTilt
            ) { index in
                index == 0 ? anyHeight() : bottom + (random() - 0.5) * 60
            }
        }

        for index in 0..<11 {
            x += index == 0 ? 400 : 240
            pipes.append(
                Pipe(
                    x: x,
                    bottom: anyHeight(),
                    height: gapHeight + Self.pipeEnemyLength,
                    pipeEnemy: random() < 0.6 ? .lower : .upper,
                    section: index == 0 ? .pipeEnemies : nil
                )
            )
        }

        // Far enough for the last pipe enemy to be gone when the fight starts.
        x += 700
        pipes.append(
            Pipe(
                x: x,
                bottom: (heights.lowerBound + heights.upperBound) / 2,
                height: gapHeight,
                section: .boss
            )
        )

        assert(pipes.count == Self.bossPipe - Self.firstPipe + 1)
        self.pipes = pipes
        lanes = (0..<Self.projectileCount).map { index in
            let lowest = heights.lowerBound - 60
            let reach: CGFloat = index < Self.firstPair ? 340 : 150
            return lowest + random() * reach
        }
    }

    func pipe(_ index: Int) -> Pipe? {
        index >= Self.firstPipe && index <= Self.bossPipe
            ? pipes[index - Self.firstPipe]
            : nil
    }

    // MARK: Positions

    /// The distance from the bird to a pipe when the round starts.
    func distance(toPipe index: Int) -> CGFloat {
        startDistance + position(ofPipe: index) - position(ofPipe: startPipe)
    }

    private func position(ofPipe index: Int) -> CGFloat {
        if let pipe = pipe(index) {
            return pipe.x
        }

        return index < Self.firstPipe
            ? CGFloat(index - Self.firstPipe) * pipeSpacing
            : pipes[pipes.count - 1].x + CGFloat(index - Self.bossPipe) * pipeSpacing + 200
    }

    /// When the brown pipe stops getting closer.
    var fightStart: TimeInterval {
        TimeInterval(
            (distance(toPipe: Self.bossPipe) - Self.fightDistance) / pipeSpeed
        )
    }

    /// How far the bird has come. It stands still during the fight.
    func travelled(at time: TimeInterval) -> CGFloat {
        let waited = min(max(time - fightStart, 0), Self.fightDuration)
        return CGFloat(time - waited) * pipeSpeed
    }

    /// The free part of a pipe, or nil if it's not one of the endgame.
    func gap(
        ofPipe index: Int,
        at time: TimeInterval
    ) -> (bottom: CGFloat, top: CGFloat)? {
        guard let pipe = pipe(index) else {
            return nil
        }

        var bottom = pipe.bottom
        var top = pipe.bottom + pipe.height

        if index == Self.bossPipe {
            let shift = bossPipeShift(at: time)
            bottom += shift
            top += shift
        }

        switch pipe.pipeEnemy {
        case .lower: bottom += pipeEnemyReach(ofPipe: index, at: time)
        case .upper: top -= pipeEnemyReach(ofPipe: index, at: time)
        case nil: break
        }

        return (bottom, top)
    }

    /// How far to either side of its center a pipe can narrow the gap.
    func halfWidth(ofPipe index: Int) -> CGFloat {
        guard let pipe = pipe(index), pipe.tilt != 0 else {
            return pipeHalfWidth
        }

        return pipeHalfWidth * cos(pipe.tilt) +
            openingHalfHeight(of: pipe) * abs(sin(pipe.tilt))
    }

    /// Half the opening along a pipe. Slanted ones open wider, so that their
    /// corners stay out of the free part.
    func openingHalfHeight(of pipe: Pipe) -> CGFloat {
        (pipe.height / 2 + pipeHalfWidth * abs(sin(pipe.tilt))) / cos(pipe.tilt)
    }

    /// How much of a pipe enemy is out of its pipe. It never goes back in.
    func pipeEnemyReach(ofPipe index: Int, at time: TimeInterval) -> CGFloat {
        let ahead = distance(toPipe: index) - travelled(at: time)
        let elapsed = TimeInterval((Self.emergeDistance - ahead) / pipeSpeed)
        let progress = CGFloat(min(max(elapsed / Self.emergeDuration, 0), 1))
        return Self.pipeEnemyLength * progress * progress * (3 - 2 * progress)
    }

    /// How far a pipe enemy is through a bite, from 0 up to 1. Only for show: it's
    /// as dangerous with its mouth shut.
    func bite(ofPipe index: Int, at time: TimeInterval) -> Double {
        (time / Self.biteDuration + Double(index) * 0.37)
            .truncatingRemainder(dividingBy: 1)
    }

    // MARK: The Fight

    /// Up and down three times, ending where it started.
    func bossPipeShift(at time: TimeInterval) -> CGFloat {
        let progress = min(max((time - fightStart) / Self.fightDuration, 0), 1)
        return Self.bossPipeBob * CGFloat(sin(progress * 6 * .pi))
    }

    /// How far the boss is out of the brown pipe, from 0 to 1, and how high it
    /// is hopping. Nil outside of the fight.
    func boss(at time: TimeInterval) -> (rise: CGFloat, hop: CGFloat)? {
        let elapsed = time - fightStart

        guard elapsed > 0, elapsed < Self.fightDuration else {
            return nil
        }

        let rise = min(elapsed / 0.6, (Self.fightDuration - elapsed) / 0.6, 1)
        let hop = rise == 1 ? abs(sin((elapsed - Self.firstProjectile) * .pi / Self.projectileInterval)) : 0
        return (CGFloat(rise), 34 * CGFloat(hop))
    }

    /// Whether the boss has just thrown something.
    func isThrowing(at time: TimeInterval) -> Bool {
        (0..<Self.projectileCount).contains {
            let age = time - throwTime($0)
            return age > -0.1 && age < 0.25
        }
    }

    private func throwTime(_ index: Int) -> TimeInterval {
        fightStart + Self.firstProjectile + Double(index) * Self.projectileInterval
    }

    func projectiles(at time: TimeInterval) -> [Projectile] {
        guard time > fightStart,
              time < fightStart + Self.fightDuration + Self.projectileLifetime else {
            return []
        }

        return (0..<Self.projectileCount * 2).compactMap { id in
            projectilePosition(id, at: time).map { Projectile(id: id, position: $0) }
        }
    }

    /// Nil if it isn't in the air. Even numbers are the first of a throw, odd
    /// ones the second of a pair.
    func projectilePosition(_ id: Int, at time: TimeInterval) -> CGPoint? {
        let index = id / 2
        let isSecond = id % 2 == 1
        let thrown = throwTime(index)
        let age = time - thrown

        guard age >= 0, age < Self.projectileLifetime,
              !isSecond || index >= Self.firstPair else {
            return nil
        }

        let start = pipes[pipes.count - 1].bottom + bossPipeShift(at: thrown) + 30
        let end = lanes[index] + (isSecond ? Self.pairGap : 0)
        let progress = min(CGFloat(age) / 0.6, 1)

        return CGPoint(
            x: Self.fightDistance - 20 - CGFloat(age) * Self.projectileSpeed,
            y: start + (end - start) * progress + 24 * sin(progress * .pi)
        )
    }
}
