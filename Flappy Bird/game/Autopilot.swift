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
        /// The center of the pipe, relative to the bird.
        let x: CGFloat
        /// Where it will be, a number of seconds from now.
        let edges: (TimeInterval) -> (bottom: CGFloat, top: CGFloat)
    }

    // MARK: How the Game Moves

    let birdRadius: CGFloat
    let pipeHalfWidth: CGFloat
    let pipeSpeed: CGFloat

    /// Negative, in scene units per second squared.
    let gravity: CGFloat

    /// How much speed is lost per second, as a fraction.
    let damping: CGFloat

    /// The vertical speed right after a flap.
    let flapVelocity: CGFloat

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
        gaps: [Gap]
    ) -> Bool {
        var best = (steps: -1, flaps: false)

        for margin in Self.margins {
            var search = Search(
                pilot: self,
                gaps: gaps,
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

        private let stepsPerFrame: Int

        /// Moments that led nowhere, by step, height and time since the flap.
        private var visited: [Bool]
        private var visitedCount = 0
        private static let heightSize: CGFloat = 4
        private static let heights = 256
        private static let flapTimes = 64

        private var longest = (steps: -1, flaps: false)

        init(pilot: Autopilot, gaps: [Gap], margin: CGFloat, stepsPerFrame: Int) {
            self.pilot = pilot
            self.stepsPerFrame = stepsPerFrame
            visited = Array(
                repeating: false,
                count: Autopilot.stepCount * Self.heights * Self.flapTimes
            )

            let radius = pilot.birdRadius
            let reach = pilot.pipeHalfWidth + radius + 5

            for index in 0...Autopilot.stepCount {
                let time = CGFloat(index) * Autopilot.step
                let travelled = time * pilot.pipeSpeed
                var low = pilot.floor + radius + margin
                var high = pilot.ceiling
                var target = (pilot.floor + pilot.ceiling) / 2

                for gap in gaps where abs(gap.x - travelled) < reach {
                    let edges = gap.edges(TimeInterval(time))
                    low = max(low, edges.bottom + radius + margin)
                    high = min(high, edges.top - radius - margin)
                }

                if let next = gaps.first(where: { $0.x - travelled > -reach }) {
                    target = next.edges(TimeInterval(time)).bottom + radius + Autopilot.aim
                }

                lowest.append(low)
                highest.append(high)
                targets.append(target)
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

                var speed = flaps ? pilot.flapVelocity : velocity
                var nextY = y

                for _ in 0..<Autopilot.physicsStepsPerStep {
                    speed += pilot.gravity * Autopilot.physicsStep
                    speed *= 1 - pilot.damping * Autopilot.physicsStep
                    nextY += speed * Autopilot.physicsStep
                }

                guard nextY >= lowest[index + 1], nextY <= highest[index + 1] else {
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
