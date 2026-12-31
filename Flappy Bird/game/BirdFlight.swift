//
//  BirdFlight.swift
//  Flappy Bird
//
//  How the bird moves, in exact steps, so that `ScoreCheck` can fly a round
//  again. SpriteKit only looks for contacts.
//
//  The original style has the numbers and rounding of version 1.3 of the
//  original game. Legacy and classic used to leave the bird to SpriteKit, and
//  have its numbers: 120 steps per second, whatever the frame rate.
//

import CoreGraphics
import Foundation

struct BirdFlight {

    /// The original's gap is 96 pixels high and ours 130 units, so that a flap
    /// goes up as much of the gap as it did there.
    static let unitsPerPixel: CGFloat = 130 / 96

    /// The original moved the bird 60 times per second, by whole pixels.
    static let tick: TimeInterval = 1 / 60
    static let physicsTick: TimeInterval = 1 / 120

    static func tick(_ style: FlightStyle) -> TimeInterval {
        style == .original ? tick : physicsTick
    }

    /// How much of a legacy or classic step may be missing. Frames are never
    /// exactly as long as a step, and would otherwise move the bird by none or
    /// two at times.
    static let earlyStep = 0.25

    // MARK: Original Numbers

    // In pixels and degrees per tick. Down is positive.
    static let flapVelocity: Float = -5
    private static let gravity: Float = 0.3
    private static let fastestFall: Float = 8

    private static let flapSpin: Float = -10
    private static let spinGravity: Float = 0.4
    private static let angles: ClosedRange<Float> = -20...90

    /// Wing positions are 0 (up), 1 (center) and 2 (down).
    static let wingBeat = [0, 1, 2, 1]

    /// Each flap beats the wings three times. Then they stay in the center.
    static let beatsPerFlap = 3
    static let flapFrameDuration = 3 * tick

    /// Before the round, they keep going, slowly.
    static let idleFrameDuration = 7 * tick

    /// Up and down in the menu, by this many units to either side.
    static let hoverDistance = 4 * unitsPerPixel
    static let hoverDuration = 45 * tick

    // MARK: Legacy and Classic Numbers

    // In units and seconds. Up is positive.
    static let fallAcceleration: CGFloat = -1800
    static let damping: CGFloat = 0.1

    static func flapSpeed(_ style: FlightStyle) -> Double {
        style == .classic ? 486.3067 : 477.4648
    }

    /// The bird jumps when it crashes.
    private static func crashSpeed(_ style: FlightStyle) -> Double {
        style == .classic ? 442.097 : 413.8029
    }

    /// Whole numbers come out the same on every device. These are millionths,
    /// more or less.
    private static let scale: Double = 1_048_576
    private static let gravityStep = Int64(Double(fallAcceleration) * scale) / 120
    private static let dampingSteps: Int64 = 1200

    // MARK: State

    let style: FlightStyle

    private let startY: CGFloat

    /// The lowest that the center of the bird can be.
    let floor: CGFloat

    private(set) var y: CGFloat

    /// How many steps it has moved, and how far up, in pixels or millionths.
    /// Exact, for `ScoreCheck`.
    private(set) var ticks = 0
    private(set) var rise: Int64 = 0

    /// For the original style.
    private var pixelVelocity: Float = 0
    /// For the others, in millionths.
    private var exactVelocity: Int64 = 0
    private(set) var isOnGround = false

    private var angle: Float = 0
    private var spin: Float = 0

    private var previous: (y: CGFloat, angle: Float)
    /// The time that hasn't moved it yet.
    private(set) var leftover: TimeInterval = 0

    init(_ style: FlightStyle, y: CGFloat, floor: CGFloat) {
        self.style = style
        self.startY = y
        self.y = y
        self.floor = floor
        previous = (y, 0)
    }

    // MARK: Moving

    mutating func flap() {
        pixelVelocity = Self.flapVelocity
        exactVelocity = Int64((Self.flapSpeed(style) * Self.scale).rounded())
        spin = Self.flapSpin
        isOnGround = false
    }

    /// The original doesn't jump. The bird just can't flap anymore.
    mutating func crash() {
        exactVelocity = Int64((Self.crashSpeed(style) * Self.scale).rounded())
    }

    /// Pixels per step for the original, and units per second for the others.
    var velocity: CGFloat {
        style == .original
            ? CGFloat(pixelVelocity)
            : CGFloat(Double(exactVelocity) / Self.scale)
    }

    mutating func advance(by duration: TimeInterval) {
        leftover += duration

        let tick = Self.tick(style)
        let needed = style == .original ? tick : tick * (1 - Self.earlyStep)

        while leftover >= needed {
            leftover -= tick
            previous = (y, angle)
            move()
        }
    }

    /// One step.
    mutating func move() {
        ticks += 1

        if !isOnGround {
            if style == .original {
                let step = Self.step(velocity: pixelVelocity)
                pixelVelocity = step.velocity
                y += step.rise
                rise += Int64(step.pixels)
            } else {
                exactVelocity += Self.gravityStep
                exactVelocity -= exactVelocity / Self.dampingSteps
                rise += exactVelocity / 120
                y = startY + CGFloat(Double(rise) / Self.scale)
            }

            if y <= floor {
                y = floor
                pixelVelocity = 0
                exactVelocity = 0
                isOnGround = true
            }
        }

        // Goes on after landing.
        angle = min(max(angle + spin, Self.angles.lowerBound), Self.angles.upperBound)
        spin += Self.spinGravity
    }

    /// One tick of falling. Also for the autopilot, to look ahead.
    static func step(velocity: Float) -> (velocity: Float, rise: CGFloat, pixels: Int) {
        let velocity = min(velocity + gravity, fastestFall)

        // The original cut off the fraction of the new height, which makes the
        // bird rise a bit more and fall a bit less. Adding a typical height
        // rounds like it did there.
        let height: Float = 256
        let pixels = (height + velocity).rounded(.down) - height

        return (velocity, -CGFloat(pixels) * unitsPerPixel, -Int(pixels))
    }

    // MARK: Drawing

    // The original's steps are long enough to see, so its bird is drawn between
    // them. The others are where the last step took them.

    /// How far it is from the last tick to the next one, for screens that are
    /// faster than the original's.
    private var progress: CGFloat { CGFloat(leftover / Self.tick) }

    var drawnY: CGFloat {
        isOnGround || style != .original ? y : previous.y + (y - previous.y) * progress
    }

    /// In radians, counterclockwise. Only for the original style.
    var drawnRotation: CGFloat {
        let from = CGFloat(previous.angle)
        return -(from + (CGFloat(angle) - from) * progress) * .pi / 180
    }

    /// How long the bird keeps turning, once it is on the ground. Only for the
    /// original style.
    var timeUntilNoseDown: TimeInterval {
        var flight = self
        var ticks = 0

        while flight.angle < Self.angles.upperBound, ticks < 120 {
            flight.move()
            ticks += 1
        }

        return Double(ticks) * Self.tick
    }
}
