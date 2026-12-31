//
//  Autopilot.swift
//  Flappy Bird
//

import CoreGraphics
import Foundation

/// Decides when to flap. It plans the flight through the next few pipes, because a
/// flap too many inside one pipe can make a much lower gap after it impossible to
/// reach. Then it follows the plan, and makes a longer one before it runs out.
struct Autopilot {

    /// The opening of a pipe ahead.
    struct Gap {
        /// The center of the pipe, relative to the bird, a number of seconds
        /// from now.
        let x: (TimeInterval) -> CGFloat
        let halfWidth: CGFloat
        /// Where it will be, a number of seconds from now.
        let edges: (TimeInterval) -> (bottom: CGFloat, top: CGFloat)
    }

    /// Something round to stay away from.
    struct Hazard {
        let radius: CGFloat
        /// Relative to the bird horizontally, a number of seconds from now.
        let position: (TimeInterval) -> CGPoint
    }

    // MARK: How the Game Moves

    enum Movement {
        /// See `BirdFlight`. Its velocities are the ones that it uses.
        case original

        /// - Parameters:
        ///   - gravity: Negative, in scene units per second squared.
        ///   - damping: How much speed is lost per second, as a fraction.
        ///   - flapVelocity: The vertical speed right after a flap.
        case smooth(gravity: CGFloat, damping: CGFloat, flapVelocity: CGFloat)

        fileprivate var flapVelocity: CGFloat {
            switch self {
            case .original: return CGFloat(BirdFlight.flapVelocity)
            case .smooth(_, _, let flapVelocity): return flapVelocity
            }
        }

        /// The height and velocity one step later.
        fileprivate func step(y: CGFloat, velocity: CGFloat) -> (y: CGFloat, velocity: CGFloat) {
            switch self {
            case .original:
                let next = BirdFlight.step(velocity: Float(velocity))
                return (y + next.rise, CGFloat(next.velocity))
            case .smooth(let gravity, let damping, _):
                var (y, velocity) = (y, velocity)

                for _ in 0..<Autopilot.physicsStepsPerStep {
                    velocity += gravity * Autopilot.physicsStep
                    velocity *= 1 - damping * Autopilot.physicsStep
                    y += velocity * Autopilot.physicsStep
                }

                return (y, velocity)
            }
        }
    }

    let birdRadius: CGFloat
    let movement: Movement

    let floor: CGFloat
    let ceiling: CGFloat

    private struct Plan {
        /// When to flap, in the time of the round.
        var flaps: [TimeInterval]
        let end: TimeInterval
        let care: Care
    }

    private var plan: Plan?
    private var decisionsUntilSearch = 0

    init(birdRadius: CGFloat, movement: Movement, floor: CGFloat, ceiling: CGFloat) {
        self.birdRadius = birdRadius
        self.movement = movement
        self.floor = floor
        self.ceiling = ceiling
    }

    // MARK: How It Flies

    private static let step: CGFloat = 1 / 60

    /// Legacy and classic move the bird this many times per step.
    private static let physicsStepsPerStep = 2

    private static let physicsStep = step / CGFloat(physicsStepsPerStep)

    /// Three seconds, or 600 units: about three pipes.
    private static let stepCount = 180

    /// How many pipes it needs to know, from the one that the bird is at.
    static let pipesAhead = 5

    /// How long the plan is.
    static let planDuration = TimeInterval(stepCount) * TimeInterval(step)

    /// How careful a plan is.
    private struct Care {
        /// How far to stay from the pipes, above and below.
        let margin: CGFloat
        /// How far to stay from their sides.
        let sideMargin: CGFloat
        /// Steps between flaps, so that it doesn't buzz.
        let flapDelay: Int
    }

    /// From comfortable to barely.
    private static let cares = [
        Care(margin: 10, sideMargin: 5, flapDelay: 6),
        Care(margin: 5, sideMargin: 5, flapDelay: 6),
        Care(margin: 1, sideMargin: 1, flapDelay: 4)
    ]

    /// Flaps when lower than this above the bottom of a gap, if it can choose.
    private static let aim: CGFloat = 16

    /// Looks for a longer plan when there are fewer steps than this left.
    private static let shortPlan = 120

    /// How many decisions pass before it looks again, if there was none.
    private static let searchInterval = 8

    /// Gives up on a plan after looking at this many moments. It usually takes
    /// about `stepCount`.
    private static let searchLimit = 2_000

    /// - Parameters:
    ///   - time: Of the round.
    ///   - leftover: The time since the bird got to `y`. It moves in whole steps,
    ///     which don't line up with the frames.
    ///   - frameDuration: How long until it can decide again.
    ///   - gaps: From the pipe that the bird is at, in order. Their times, and
    ///     those of the hazards, are from the start of this frame.
    mutating func shouldFlap(
        at time: TimeInterval,
        y: CGFloat,
        velocity: CGFloat,
        timeSinceFlap: CGFloat,
        leftover: CGFloat,
        frameDuration: CGFloat,
        gaps: [Gap],
        hazards: [Hazard] = []
    ) -> Bool {
        var courses = [CGFloat: [Room]]()

        func course(for care: Care) -> [Room] {
            if let course = courses[care.sideMargin] {
                return course
            }

            let course = makeCourse(
                gaps: gaps,
                hazards: hazards,
                leftover: leftover,
                sideMargin: care.sideMargin
            )
            courses[care.sideMargin] = course
            return course
        }

        let frames = Self.frames(leftover: leftover, duration: frameDuration)
        let start = Moment(
            y: y,
            velocity: velocity,
            stepsSinceFlap: Int((timeSinceFlap / Self.step).rounded())
        )
        /// When the bird was at `y`.
        let startTime = time - TimeInterval(leftover)

        // Frames are never exactly as long as expected, so make sure that it
        // still works.
        var steps = plan.map {
            check($0, from: start, at: startTime, course: course(for: $0.care), frames: frames)
        } ?? 0
        decisionsUntilSearch -= 1

        let isBroken = plan.map {
            startTime + TimeInterval(CGFloat(steps + 1) * Self.step) < $0.end
        } ?? true

        if isBroken || (steps < Self.shortPlan && decisionsUntilSearch <= 0) {
            decisionsUntilSearch = Self.searchInterval

            for care in Self.cares {
                var search = Search(
                    movement: movement,
                    course: course(for: care),
                    care: care,
                    frames: frames
                )
                search.run(from: start)

                // No way through, as far as it can tell? Take the longest flight.
                if search.longest > steps {
                    steps = search.longest
                    plan = Plan(
                        flaps: search.flaps.map {
                            startTime + TimeInterval(CGFloat($0) * Self.step)
                        },
                        end: startTime + TimeInterval(CGFloat(steps) * Self.step),
                        care: care
                    )
                }

                if steps == Self.stepCount {
                    break
                }
            }
        }

        guard let flap = plan?.flaps.first, Self.isTime(for: flap, at: startTime) else {
            return false
        }

        plan?.flaps.removeFirst()
        return true
    }

    private struct Moment {
        var y: CGFloat
        var velocity: CGFloat
        var stepsSinceFlap: Int
    }

    private static func isTime(for flap: TimeInterval, at time: TimeInterval) -> Bool {
        flap < time + TimeInterval(step) / 2
    }

    /// How many steps a plan works for.
    private func check(
        _ plan: Plan,
        from start: Moment,
        at startTime: TimeInterval,
        course: [Room],
        frames: [Bool]
    ) -> Int {
        var (y, velocity) = (start.y, start.velocity)
        var flaps = plan.flaps[...]

        for index in 0..<Self.stepCount {
            let time = startTime + TimeInterval(CGFloat(index) * Self.step)

            guard time + TimeInterval(Self.step) / 2 < plan.end else {
                return index
            }

            if frames[index], let flap = flaps.first, Self.isTime(for: flap, at: time) {
                flaps.removeFirst()
                velocity = movement.flapVelocity
            }

            (y, velocity) = movement.step(y: y, velocity: velocity)

            guard course[index + 1].contains(y, margin: plan.care.margin / 2) else {
                return index
            }
        }

        return Self.stepCount
    }

    /// Where the center of the bird can be at a step.
    private struct Room {
        var lowest: CGFloat
        var highest: CGFloat
        /// Whether a pipe is above it. Otherwise it's the top of the screen,
        /// which needs no margin.
        var isUnderPipe = false
        var target: CGFloat
        /// Heights in between that are taken.
        var blocked: [ClosedRange<CGFloat>]

        func limits(margin: CGFloat) -> (lowest: CGFloat, highest: CGFloat) {
            (lowest + margin, highest - (isUnderPipe ? margin : 0))
        }

        func contains(_ y: CGFloat, margin: CGFloat) -> Bool {
            let limits = limits(margin: margin)

            return y >= limits.lowest && y <= limits.highest &&
                !blocked.contains {
                    y >= $0.lowerBound - margin && y <= $0.upperBound + margin
                }
        }
    }

    /// Whether a frame starts at each step. In between, it can't flap.
    private static func frames(leftover: CGFloat, duration: CGFloat) -> [Bool] {
        var frames = [Bool](repeating: false, count: stepCount)
        var time = max(leftover, 0) / step
        let stepsPerFrame = max(duration / step, 0.1)

        while time < CGFloat(stepCount) {
            frames[Int(time)] = true
            time += stepsPerFrame
        }

        return frames
    }

    private func makeCourse(
        gaps: [Gap],
        hazards: [Hazard],
        leftover: CGFloat,
        sideMargin: CGFloat
    ) -> [Room] {
        (0...Self.stepCount).map { index in
            let time = TimeInterval(CGFloat(index) * Self.step - leftover)
            var room = Room(
                lowest: floor + birdRadius,
                highest: ceiling,
                target: (floor + ceiling) / 2,
                blocked: hazards.compactMap { hazard in
                    let position = hazard.position(time)
                    let reach = hazard.radius + birdRadius

                    return abs(position.x) < reach + sideMargin
                        ? (position.y - reach)...(position.y + reach)
                        : nil
                }
            )
            var hasTarget = false

            for gap in gaps {
                let x = gap.x(time)
                let reach = gap.halfWidth + birdRadius + sideMargin

                guard x > -reach else {
                    continue
                }

                // The first one that isn't behind the bird.
                if !hasTarget {
                    room.target = gap.edges(time).bottom + birdRadius + Self.aim
                    hasTarget = true
                }

                guard x < reach else {
                    break
                }

                let edges = gap.edges(time)
                room.lowest = max(room.lowest, edges.bottom + birdRadius)
                room.highest = min(room.highest, edges.top - birdRadius)
                room.isUnderPipe = true
            }

            return room
        }
    }

    /// Tries flapping or not at every step, going back when it hits something.
    private struct Search {
        private let movement: Movement
        private let course: [Room]
        private let care: Care

        private let frames: [Bool]

        /// The lowest and highest that the bird can be to get through what's ahead,
        /// if it flaps as much as it can, or flaps once more and then never.
        private var lowest = [CGFloat]()
        private var highestFlap = [CGFloat]()

        /// Moments that led nowhere, by step and height. Each has a bit for
        /// every time since the last flap, which the speed follows from.
        private var visited: [UInt64]
        private var visitedCount = 0
        private static let heightSize: CGFloat = 2
        private static let heights = 512

        /// How many steps the longest flight has, and at which ones it flaps.
        private(set) var longest = 0
        private(set) var flaps = [Int]()
        private var currentFlaps = [Int]()

        init(movement: Movement, course: [Room], care: Care, frames: [Bool]) {
            self.movement = movement
            self.course = course
            self.care = care
            self.frames = frames
            visited = Array(repeating: 0, count: Autopilot.stepCount * Self.heights)
            findLimits()
        }

        /// Finds out early that there's no way, instead of trying everything up to
        /// the pipe that it hits.
        private mutating func findLimits() {
            let count = Autopilot.stepCount
            var rises: [CGFloat] = [0]
            var falls: [CGFloat] = [0]
            var (rise, riseVelocity) = (CGFloat(0), movement.flapVelocity)
            var (fall, fallVelocity) = (CGFloat(0), movement.flapVelocity)

            for index in 0..<count {
                if index % care.flapDelay == 0 {
                    riseVelocity = movement.flapVelocity
                }

                (rise, riseVelocity) = movement.step(y: rise, velocity: riseVelocity)
                (fall, fallVelocity) = movement.step(y: fall, velocity: fallVelocity)
                rises.append(rise)
                falls.append(fall)
            }

            let rooms = course.map { $0.limits(margin: care.margin) }

            for index in 0...count {
                var low = rooms[index].lowest
                var high = rooms[index].highest

                for ahead in 0...(count - index) {
                    low = max(low, rooms[index + ahead].lowest - rises[ahead])
                    high = min(high, rooms[index + ahead].highest - falls[ahead])
                }

                lowest.append(low)
                highestFlap.append(high)
            }
        }

        mutating func run(from start: Moment) {
            _ = fly(
                from: 0,
                y: start.y,
                velocity: start.velocity,
                stepsSinceFlap: start.stepsSinceFlap
            )
        }

        private mutating func fly(
            from index: Int,
            y: CGFloat,
            velocity: CGFloat,
            stepsSinceFlap: Int
        ) -> Bool {
            if index > longest {
                longest = index
                flaps = currentFlaps
            }

            guard index < Autopilot.stepCount else {
                return true
            }

            let height = min(max(Int(y / Self.heightSize), 0), Self.heights - 1)
            let key = index * Self.heights + height
            let flapTime = UInt64(1) << UInt64(min(stepsSinceFlap, 63))

            guard visitedCount < Autopilot.searchLimit, visited[key] & flapTime == 0 else {
                return false
            }

            visited[key] |= flapTime
            visitedCount += 1

            let canFlap = stepsSinceFlap >= care.flapDelay && frames[index]
            let prefersFlap = canFlap && y < course[index].target

            for flaps in prefersFlap ? [true, false] : [false, true] {
                if flaps && (!canFlap || y > highestFlap[index]) {
                    continue
                }

                let (nextY, speed) = movement.step(
                    y: y,
                    velocity: flaps ? movement.flapVelocity : velocity
                )

                guard nextY >= lowest[index + 1],
                      course[index + 1].contains(nextY, margin: care.margin) else {
                    continue
                }

                if flaps {
                    currentFlaps.append(index)
                }

                if fly(
                    from: index + 1,
                    y: nextY,
                    velocity: speed,
                    stepsSinceFlap: flaps ? 1 : stepsSinceFlap + 1
                ) {
                    return true
                }

                if flaps {
                    currentFlaps.removeLast()
                }
            }

            return false
        }
    }
}
