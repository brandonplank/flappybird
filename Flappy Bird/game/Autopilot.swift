//
//  Autopilot.swift
//  Flappy Bird
//

import CoreGraphics
import Foundation

/// Decides when to flap. Before each decision it plans the next moments of the
/// flight, because a flap too many inside one pipe can make a much lower gap
/// after it impossible to reach.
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
        case spriteKit(gravity: CGFloat, damping: CGFloat, flapVelocity: CGFloat)

        fileprivate var flapVelocity: CGFloat {
            switch self {
            case .original: return CGFloat(BirdFlight.flapVelocity)
            case .spriteKit(_, _, let flapVelocity): return flapVelocity
            }
        }

        /// The height and velocity one step later.
        fileprivate func step(y: CGFloat, velocity: CGFloat) -> (y: CGFloat, velocity: CGFloat) {
            switch self {
            case .original:
                let next = BirdFlight.step(velocity: Float(velocity))
                return (y + next.rise, CGFloat(next.velocity))
            case .spriteKit(let gravity, let damping, _):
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

    // MARK: How It Flies

    private static let step: CGFloat = 1 / 60

    /// SpriteKit moves bodies this many times per step, whatever the frame rate.
    private static let physicsStepsPerStep = 2

    private static let physicsStep = step / CGFloat(physicsStepsPerStep)

    /// Long enough to clear the next pipe and enter the one after it.
    private static let stepCount = 90

    /// Between flaps, so that it doesn't buzz.
    private static let flapDelay = 6

    /// How far to stay from the pipes, from comfortable to barely.
    private static let margins: [CGFloat] = [10, 5, 1]

    /// Flaps when lower than this above the bottom of a gap, if it can choose.
    private static let aim: CGFloat = 16

    /// Gives up on a margin after looking at this many moments. It usually
    /// takes about `stepCount`.
    private static let searchLimit = 60_000

    /// - Parameter frameDuration: How long until it can decide again.
    func shouldFlap(
        y: CGFloat,
        velocity: CGFloat,
        timeSinceFlap: CGFloat,
        frameDuration: CGFloat,
        gaps: [Gap],
        hazards: [Hazard] = []
    ) -> Bool {
        var best = (steps: -1, flaps: false)

        for margin in Self.margins {
            var search = Search(
                pilot: self,
                gaps: gaps,
                hazards: hazards,
                margin: margin,
                stepsPerFrame: max(Int((frameDuration / Self.step).rounded()), 1)
            )
            let plan = search.run(
                y: y,
                velocity: velocity,
                stepsSinceFlap: Int(timeSinceFlap / Self.step)
            )

            if plan.steps == Self.stepCount {
                return plan.flaps
            }

            if plan.steps > best.steps {
                best = plan
            }
        }

        // No way through, as far as it can tell. Take the longest flight.
        return best.flaps
    }

    /// Tries flapping or not at every step, going back when it hits something.
    private struct Search {
        private let pilot: Autopilot

        /// Where the center of the bird has to be at each step.
        private var lowest = [CGFloat]()
        private var highest = [CGFloat]()
        private var targets = [CGFloat]()
        /// Heights in between that are taken.
        private var blocked = [[ClosedRange<CGFloat>]]()

        private let stepsPerFrame: Int

        /// Moments that led nowhere, by step, height and time since the flap.
        private var visited: [Bool]
        private var visitedCount = 0
        private static let heightSize: CGFloat = 4
        private static let heights = 256
        private static let flapTimes = 64

        private var longest = (steps: -1, flaps: false)

        init(
            pilot: Autopilot,
            gaps: [Gap],
            hazards: [Hazard],
            margin: CGFloat,
            stepsPerFrame: Int
        ) {
            self.pilot = pilot
            self.stepsPerFrame = stepsPerFrame
            visited = Array(
                repeating: false,
                count: Autopilot.stepCount * Self.heights * Self.flapTimes
            )

            let radius = pilot.birdRadius

            for index in 0...Autopilot.stepCount {
                let time = CGFloat(index) * Autopilot.step
                var low = pilot.floor + radius + margin
                var high = pilot.ceiling
                var target = (pilot.floor + pilot.ceiling) / 2

                for gap in gaps
                where abs(gap.x(TimeInterval(time))) < gap.halfWidth + radius + 5 {
                    let edges = gap.edges(TimeInterval(time))
                    low = max(low, edges.bottom + radius + margin)
                    high = min(high, edges.top - radius - margin)
                }

                if let next = gaps.first(where: {
                    $0.x(TimeInterval(time)) > -($0.halfWidth + radius + 5)
                }) {
                    target = next.edges(TimeInterval(time)).bottom + radius + Autopilot.aim
                }

                lowest.append(low)
                highest.append(high)
                targets.append(target)
                blocked.append(
                    hazards.compactMap { hazard in
                        let position = hazard.position(TimeInterval(time))
                        let reach = hazard.radius + radius + margin

                        return abs(position.x) < reach
                            ? (position.y - reach)...(position.y + reach)
                            : nil
                    }
                )
            }
        }

        mutating func run(
            y: CGFloat,
            velocity: CGFloat,
            stepsSinceFlap: Int
        ) -> (steps: Int, flaps: Bool) {
            _ = fly(
                from: 0,
                y: y,
                velocity: velocity,
                stepsSinceFlap: stepsSinceFlap,
                firstFlap: nil
            )
            return longest
        }

        private mutating func fly(
            from index: Int,
            y: CGFloat,
            velocity: CGFloat,
            stepsSinceFlap: Int,
            firstFlap: Bool?
        ) -> Bool {
            if index > longest.steps {
                longest = (index, firstFlap ?? false)
            }

            guard index < Autopilot.stepCount else {
                return true
            }

            // Falling speed follows from the time since the last flap.
            let height = min(max(Int(y / Self.heightSize), 0), Self.heights - 1)
            let flapTime = min(stepsSinceFlap, Self.flapTimes - 1)
            let key = (index * Self.heights + height) * Self.flapTimes + flapTime

            guard visitedCount < Autopilot.searchLimit, !visited[key] else {
                return false
            }

            visited[key] = true
            visitedCount += 1

            let canFlap = stepsSinceFlap >= Autopilot.flapDelay &&
                index % stepsPerFrame == 0
            let prefersFlap = canFlap && y < targets[index]

            for flaps in prefersFlap ? [true, false] : [false, true] {
                if flaps && !canFlap {
                    continue
                }

                let (nextY, speed) = pilot.movement.step(
                    y: y,
                    velocity: flaps ? pilot.movement.flapVelocity : velocity
                )

                guard nextY >= lowest[index + 1], nextY <= highest[index + 1],
                      !blocked[index + 1].contains(where: { $0.contains(nextY) }) else {
                    continue
                }

                if fly(
                    from: index + 1,
                    y: nextY,
                    velocity: speed,
                    stepsSinceFlap: flaps ? 1 : stepsSinceFlap + 1,
                    firstFlap: firstFlap ?? flaps
                ) {
                    return true
                }
            }

            return false
        }
    }
}
