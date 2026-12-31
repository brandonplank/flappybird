//
//  Endgame.swift
//  Flappy Bird
//

import CoreGraphics
import Foundation

/// Work in progress, and will be for a while: only the developer menu switches it
/// on. See `DevOptions.hasEndgame`.
///
/// The last stretch before 1000, after the legend of level 999: a maze whose pipes
/// come alive, slam shut and slide around, then pipe enemies, and the boss on the
/// brown pipe. The sections are where the legend has them: the teeth at 934 and 977,
/// pipes that move on their own at 945, and the enemies at 991.
///
/// Everything scrolls at a fixed speed, so it's known when the bird gets to each
/// pipe. The pipes move around that moment: a slam looks deadly, but a pipe is
/// always open when it has to be.
///
/// Like `PipeMotion`, it depends only on the seed and the time, so that replays
/// match. Changing it makes earlier replays go through the pipes.
struct Endgame {

    enum Section {
        case stairs, teeth, alive, crushers, sliders, scissors, jaws, mayhem, pipeEnemies, boss

        var title: String {
            switch self {
            case .stairs: return "THE MAZE"
            case .teeth: return "THE TEETH"
            case .alive: return "IT'S ALIVE"
            case .crushers: return "CRUSHERS"
            case .sliders: return "SLIDERS"
            case .scissors: return "SCISSORS"
            case .jaws: return "THE JAWS"
            case .mayhem: return "MAYHEM"
            case .pipeEnemies: return "PIPE ENEMIES"
            case .boss: return "FINAL BOSS"
            }
        }
    }

    /// Back and forth. Its times are from when the bird gets to the pipe.
    struct Swing {
        var reach: CGFloat
        /// In radians per second.
        var speed: Double
        /// Where it is when the bird gets there, in radians.
        var phase: Double

        func value(at time: TimeInterval) -> CGFloat {
            reach * CGFloat(sin(speed * time + phase))
        }
    }

    /// Slams shut again and again.
    struct Slam {
        /// How long before the bird it's open, and for how long it stays shut.
        var lead: TimeInterval
        var hold: TimeInterval

        /// - Parameter time: From when the bird gets to the pipe.
        /// - Returns: 0 for open and 1 for shut. Below 0 it's a bit wider.
        func closing(at time: TimeInterval) -> CGFloat {
            let open = lead + Endgame.passDuration
            let period = open + hold + Endgame.slamDuration + Endgame.reopenDuration
            let cycle = time + lead
            let part = cycle - (cycle / period).rounded(.down) * period
            return Endgame.closing(sinceSlam: part - open, hold: hold)
        }
    }

    /// Everything that a pipe does at the same time.
    struct Motion {
        /// Up and down.
        var rise: Swing?
        /// Left and right.
        var slide: Swing?
        /// The upper half to one side, and the lower half to the other.
        var shear: Swing?
        /// Turns, in radians.
        var turn: Swing?
        var slam: Slam?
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
        var motion = Motion()
        /// The halves lean this much to opposite sides, in radians, so that both
        /// ends point at the bird.
        var lean: CGFloat = 0
        var pipeEnemy: PipeEnemy?
        /// Set on the first pipe of a section.
        var section: Section?

        /// The most that it turns to either side.
        var maxTilt: CGFloat { motion.turn?.reach ?? 0 }
    }

    /// Where the halves of a pipe are.
    struct Pose {
        /// The middle of the ends of the halves. X is from the center of the pipe.
        var upper: CGPoint
        var lower: CGPoint
        /// In radians, counterclockwise.
        var upperTilt: CGFloat
        var lowerTilt: CGFloat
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

    static let pipeEnemyLength: CGFloat = 70
    static let pipeEnemyWidth: CGFloat = 36

    /// How far ahead of the bird a pipe enemy starts to come out, and how long it
    /// takes. It's all the way out well before the bird gets there.
    private static let emergeDistance: CGFloat = 250
    private static let emergeDuration: TimeInterval = 0.6
    static let projectileRadius: CGFloat = 11

    /// How long a pipe stays open after the bird got to its center.
    fileprivate static let passDuration: TimeInterval = 0.42
    /// Pulls back a bit before it slams, as a warning.
    private static let windUpDuration: TimeInterval = 0.22
    private static let windUp: CGFloat = 0.12
    fileprivate static let slamDuration: TimeInterval = 0.09
    fileprivate static let reopenDuration: TimeInterval = 0.35

    private static let biteDuration: TimeInterval = 0.8

    /// How long the brown pipe stays ahead of the bird, and how far.
    static let fightDuration: TimeInterval = 15
    private static let fightDistance: CGFloat = 200
    private static let bossHop: CGFloat = 60
    private static let bossHopDuration: TimeInterval = 0.8
    private static let bossPipeBob: CGFloat = 60
    private static let bossPipeSway: CGFloat = 30

    /// Then the boss hides, and its pipe goes wild: it lunges and slams at these
    /// times, before it lets the bird through.
    private static let bossDuration: TimeInterval = 12.2
    private static let rageSlams: [TimeInterval] = [12.6, 13.4, 14.2]
    private static let rageHold: TimeInterval = 0.25
    private static let rageLunge: CGFloat = 85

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

        func anyHeight() -> CGFloat {
            heights.lowerBound + random() * (heights.upperBound - heights.lowerBound)
        }

        func anyPhase() -> Double {
            Double(random()) * 2 * .pi
        }

        var pipes = [Pipe]()
        var x: CGFloat = 0
        var bottom = anyHeight()

        /// - Parameters:
        ///   - room: How much higher the gaps are than usual.
        ///   - height: Where a gap is when the bird gets there, more or less.
        func add(
            _ count: Int,
            _ section: Section?,
            lead: CGFloat,
            spacing: CGFloat,
            room: CGFloat = 0,
            lean: CGFloat = 0,
            enemy: (Int) -> PipeEnemy? = { _ in nil },
            motion: (Int) -> Motion = { _ in Motion() },
            height: (Int) -> CGFloat
        ) {
            for index in 0..<count {
                x += index == 0 ? lead : spacing
                let motion = motion(index)
                // Room to move up and down.
                let reach = motion.rise?.reach ?? 0
                bottom = min(
                    max(height(index), heights.lowerBound + reach),
                    heights.upperBound - reach
                )
                pipes.append(
                    Pipe(
                        x: x,
                        bottom: bottom,
                        height: gapHeight + room,
                        motion: motion,
                        lean: lean,
                        pipeEnemy: enemy(index),
                        section: index == 0 ? section : nil
                    )
                )
            }
        }

        /// Not further from the last gap than this.
        func near(_ reach: CGFloat) -> CGFloat {
            bottom + (random() * 2 - 1) * reach
        }

        // Steps that turn around at the limits. Nothing moves yet.
        var direction: CGFloat = random() < 0.5 ? -1 : 1
        func step(_ size: CGFloat, margin: CGFloat = 0) -> CGFloat {
            let next = bottom + direction * size
            if next < heights.lowerBound + margin || next > heights.upperBound - margin {
                direction = -direction
            }
            return bottom + direction * size
        }

        add(10, .stairs, lead: 0, spacing: 68, room: 14) { index in
            index == 0 ? bottom : step(9 + 6 * random())
        }

        // Rows that lean toward the bird from above and below. Neighbors nearly
        // touch, so the steps can't be any bigger at this spacing.
        let toothSpacing: CGFloat = 125
        let lean = CGFloat.pi / 4

        direction = 1
        add(12, .teeth, lead: 420, spacing: toothSpacing, room: 20, lean: lean) { index in
            index == 0 ? heights.lowerBound + 20 * random() : step(26 + 9 * random())
        }

        // Upright again, but each one goes up and down on its own.
        let middle = (heights.lowerBound + heights.upperBound) / 2
        var phase = anyPhase()
        add(10, .alive, lead: 480, spacing: 130, room: 16, motion: { _ in
            phase += (random() < 0.5 ? -1 : 1) * (0.7 + 0.6 * Double(random()))
            return Motion(rise: Swing(reach: 80, speed: 2, phase: phase))
        }, height: { _ in middle })

        // Open just in time, and shut right behind the bird.
        add(7, .crushers, lead: 460, spacing: 220, motion: { _ in
            Motion(slam: Slam(lead: 0.4 + 0.25 * Double(random()), hold: 0.25 + 0.3 * Double(random())))
        }, height: { _ in near(90) })

        add(6, .sliders, lead: 420, spacing: 250, motion: { _ in
            Motion(slide: Swing(reach: 60, speed: 1.8, phase: anyPhase()))
        }, height: { _ in near(80) })

        add(6, .scissors, lead: 420, spacing: 220, room: 14, motion: { index in
            Motion(shear: Swing(reach: 38, speed: 3, phase: index % 2 == 0 ? 0 : .pi))
        }, height: { _ in near(70) })

        // The leaning rows again. This time the whole row moves up and down as one.
        let jawSpeed = 1.6
        let jawPhase = anyPhase()
        direction = -1
        add(12, .jaws, lead: 440, spacing: toothSpacing, room: 24, lean: lean, motion: { index in
            let delay = Double(CGFloat(index) * toothSpacing / pipeSpeed)
            return Motion(rise: Swing(reach: 22, speed: jawSpeed, phase: jawPhase + jawSpeed * delay))
        }, height: { index in
            index == 0 ? heights.upperBound : step(26 + 9 * random(), margin: 22)
        })

        // Two things at once, and never the same ones twice in a row.
        var last = -1
        add(8, .mayhem, lead: 480, spacing: 250, room: 10, motion: { _ in
            var kind = Int(random() * 4)
            if kind == last {
                kind = (kind + 1) % 4
            }
            last = kind

            var motion = Motion(rise: Swing(reach: 28, speed: 2, phase: anyPhase()))

            switch kind {
            case 0: motion.slam = Slam(lead: 0.45, hold: 0.3)
            case 1: motion.slide = Swing(reach: 55, speed: 1.8, phase: anyPhase())
            case 2: motion.shear = Swing(reach: 38, speed: 3, phase: anyPhase())
            default: motion.turn = Swing(reach: 0.3, speed: 1.8, phase: anyPhase())
            }

            return motion
        }, height: { _ in near(80) })

        // The later ones move up and down as well.
        add(10, .pipeEnemies, lead: 420, spacing: 200, room: Self.pipeEnemyLength, enemy: { _ in
            random() < 0.75 ? .lower : .upper
        }, motion: { index in
            index < 4 ? Motion() : Motion(rise: Swing(reach: 25, speed: 2, phase: anyPhase()))
        }, height: { _ in near(90) })

        // Far enough for the last pipe enemy to be gone when the fight starts.
        x += 700
        pipes.append(Pipe(x: x, bottom: middle, height: gapHeight, section: .boss))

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

    /// The time since the bird got to a pipe, or below 0 until then.
    private func timeSinceArrival(ofPipe index: Int, at time: TimeInterval) -> TimeInterval {
        time - TimeInterval(distance(toPipe: index) / pipeSpeed)
    }

    /// The free part of a pipe, or nil if it's not one of the endgame.
    func gap(
        ofPipe index: Int,
        at time: TimeInterval
    ) -> (bottom: CGFloat, top: CGFloat)? {
        guard let pipe = pipe(index) else {
            return nil
        }

        let rise = rise(of: pipe, index, at: time)
        let closing = closing(of: pipe, index, at: time) * pipe.height / 2
        var bottom = pipe.bottom + rise + closing
        var top = pipe.bottom + pipe.height + rise - closing

        switch pipe.pipeEnemy {
        case .lower: bottom += pipeEnemyReach(ofPipe: index, at: time)
        case .upper: top -= pipeEnemyReach(ofPipe: index, at: time)
        case nil: break
        }

        return (bottom, top)
    }

    /// How far a pipe is from where the scrolling alone would take it.
    func slide(ofPipe index: Int, at time: TimeInterval) -> CGFloat {
        if index == Self.bossPipe {
            return bossPipeSlide(at: time)
        }

        return pipe(index)?.motion.slide?.value(at: timeSinceArrival(ofPipe: index, at: time)) ?? 0
    }

    /// The most that it slides to either side.
    func slideReach(ofPipe index: Int) -> CGFloat {
        index == Self.bossPipe ? Self.rageLunge : pipe(index)?.motion.slide?.reach ?? 0
    }

    /// How far to either side of its center a pipe can narrow the gap.
    func halfWidth(ofPipe index: Int) -> CGFloat {
        guard let pipe = pipe(index) else {
            return pipeHalfWidth
        }

        if pipe.lean > 0 {
            // Further away, it's out of reach behind its own end.
            return 2 * pipeHalfWidth * cos(pipe.lean) + pipeHalfWidth / 2
        }

        return pipeHalfWidth * cos(pipe.maxTilt) +
            openingHalfHeight(of: pipe) * sin(pipe.maxTilt) +
            (pipe.motion.shear?.reach ?? 0)
    }

    /// Half the opening along a pipe. Those that turn open wider, so that their
    /// corners stay out of the free part at any angle.
    private func openingHalfHeight(of pipe: Pipe) -> CGFloat {
        (pipe.height / 2 + pipeHalfWidth * sin(pipe.maxTilt)) / cos(pipe.maxTilt)
    }

    /// Where to draw a pipe, or nil if it's not one of the endgame.
    func pose(ofPipe index: Int, at time: TimeInterval) -> Pose? {
        guard let pipe = pipe(index) else {
            return nil
        }

        let sinceArrival = timeSinceArrival(ofPipe: index, at: time)
        let tilt = pipe.motion.turn?.value(at: sinceArrival) ?? 0
        let shear = pipe.motion.shear?.value(at: sinceArrival) ?? 0
        let half = openingHalfHeight(of: pipe) * (1 - closing(of: pipe, index, at: time))
        let center = pipe.bottom + pipe.height / 2 + rise(of: pipe, index, at: time)

        if pipe.lean > 0 {
            // The corners that point at the gap are right at its edges.
            let distance = pipe.height / 2 + pipeHalfWidth * sin(pipe.lean)
            return Pose(
                upper: CGPoint(x: 0, y: center + distance),
                lower: CGPoint(x: 0, y: center - distance),
                upperTilt: -pipe.lean,
                lowerTilt: pipe.lean
            )
        }

        return Pose(
            upper: CGPoint(x: shear - half * sin(tilt), y: center + half * cos(tilt)),
            lower: CGPoint(x: -shear + half * sin(tilt), y: center - half * cos(tilt)),
            upperTilt: tilt,
            lowerTilt: tilt
        )
    }

    /// Whether the halves of a pipe are touching.
    func isShut(_ index: Int, at time: TimeInterval) -> Bool {
        pipe(index).map { closing(of: $0, index, at: time) >= 1 } ?? false
    }

    private func rise(of pipe: Pipe, _ index: Int, at time: TimeInterval) -> CGFloat {
        index == Self.bossPipe
            ? bossPipeShift(at: time)
            : pipe.motion.rise?.value(at: timeSinceArrival(ofPipe: index, at: time)) ?? 0
    }

    private func closing(of pipe: Pipe, _ index: Int, at time: TimeInterval) -> CGFloat {
        index == Self.bossPipe
            ? bossPipeClosing(at: time)
            : pipe.motion.slam?.closing(at: timeSinceArrival(ofPipe: index, at: time)) ?? 0
    }

    /// One slam. See `Slam.closing`.
    fileprivate static func closing(sinceSlam time: TimeInterval, hold: TimeInterval) -> CGFloat {
        switch time {
        case ..<(-windUpDuration):
            return 0
        case ..<0:
            return -windUp * CGFloat(1 + time / windUpDuration)
        case ..<slamDuration:
            // Falls faster and faster.
            let progress = CGFloat(time / slamDuration)
            return -windUp + (1 + windUp) * progress * progress
        case ..<(slamDuration + hold):
            return 1
        default:
            let progress = CGFloat(min((time - slamDuration - hold) / reopenDuration, 1))
            return 1 - progress * progress * (3 - 2 * progress)
        }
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
    private func bossPipeShift(at time: TimeInterval) -> CGFloat {
        let progress = min(max((time - fightStart) / Self.fightDuration, 0), 1)
        return Self.bossPipeBob * CGFloat(sin(progress * 6 * .pi))
    }

    /// Sways during the fight, and then lunges at the bird with every slam.
    private func bossPipeSlide(at time: TimeInterval) -> CGFloat {
        let elapsed = time - fightStart

        guard elapsed > 0, elapsed < Self.fightDuration else {
            return 0
        }

        guard elapsed > Self.bossDuration else {
            return Self.bossPipeSway * CGFloat(sin(elapsed / Self.bossDuration * 4 * .pi))
        }

        let lunge = Self.rageSlams.map { slam -> Double in
            // There when it slams.
            let distance = abs(elapsed - slam - Self.slamDuration) / 0.4
            return distance < 1 ? (1 + cos(distance * .pi)) / 2 : 0
        }.max() ?? 0

        return -Self.rageLunge * CGFloat(lunge)
    }

    private func bossPipeClosing(at time: TimeInterval) -> CGFloat {
        let elapsed = time - fightStart
        // It stops just ahead of the bird, which then flies the rest of the way.
        let arrival = Self.fightDuration + TimeInterval(Self.fightDistance / pipeSpeed)

        if elapsed > arrival {
            // For the last time, right behind the bird.
            return Self.closing(sinceSlam: elapsed - arrival - Self.passDuration, hold: .infinity)
        }

        let last = Self.rageSlams.last { elapsed > $0 - Self.windUpDuration }
        return last.map { Self.closing(sinceSlam: elapsed - $0, hold: Self.rageHold) } ?? 0
    }

    /// How far the boss is out of the brown pipe, from 0 to 1, and how high it
    /// is hopping. Nil outside of the fight.
    func boss(at time: TimeInterval) -> (rise: CGFloat, hop: CGFloat)? {
        let elapsed = time - fightStart

        guard elapsed > 0, elapsed < Self.bossDuration else {
            return nil
        }

        let rise = min(elapsed / 0.6, (Self.bossDuration - elapsed) / 0.6, 1)
        return (CGFloat(rise), bossHop(at: time))
    }

    /// It stands on its pipe, and jumps to throw.
    private func bossHop(at time: TimeInterval) -> CGFloat {
        let index = Int(((time - throwTime(0)) / Self.projectileInterval).rounded())

        guard (0..<Self.projectileCount).contains(index) else {
            return 0
        }

        let progress = 2 * (time - throwTime(index)) / Self.bossHopDuration
        return Self.bossHop * CGFloat(max(1 - progress * progress, 0))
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

        let start = pipes[pipes.count - 1].bottom + bossPipeShift(at: thrown) + 26 + Self.bossHop
        let end = lanes[index] + (isSecond ? Self.pairGap : 0)
        let progress = min(CGFloat(age) / 0.6, 1)

        return CGPoint(
            x: Self.fightDistance - 20 + bossPipeSlide(at: thrown) - CGFloat(age) * Self.projectileSpeed,
            y: start + (end - start) * progress + 24 * sin(progress * .pi)
        )
    }
}
