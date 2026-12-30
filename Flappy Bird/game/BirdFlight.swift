//
//  BirdFlight.swift
//  Flappy Bird
//
//  How the bird moves, with the numbers and rounding of version 1.3 of the
//  original game.
//

import CoreGraphics
import Foundation

/// The original moved the bird 60 times per second, by whole pixels. SpriteKit's
/// physics can't do that, so it only looks for contacts.
struct BirdFlight {

    /// The original's gap is 96 pixels high and ours 130 units, so that a flap
    /// goes up as much of the gap as it did there.
    static let unitsPerPixel: CGFloat = 130 / 96

    static let tick: TimeInterval = 1 / 60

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

    // MARK: State

    /// The lowest that the center of the bird can be.
    let floor: CGFloat

    private(set) var y: CGFloat

    /// How many steps it has moved, and how far up. Exact, for `ScoreCheck`.
    private(set) var ticks = 0
    private(set) var pixels = 0

    private(set) var velocity: Float = 0
    private(set) var isOnGround = false

    private var angle: Float = 0
    private var spin: Float = 0

    private var previous: (y: CGFloat, angle: Float)
    private var leftover: TimeInterval = 0

    init(y: CGFloat, floor: CGFloat) {
        self.y = y
        self.floor = floor
        previous = (y, 0)
    }

    // MARK: Moving

    mutating func flap() {
        velocity = Self.flapVelocity
        spin = Self.flapSpin
        isOnGround = false
    }

    mutating func advance(by duration: TimeInterval) {
        leftover += duration

        while leftover >= Self.tick {
            leftover -= Self.tick
            previous = (y, angle)
            move()
        }
    }

    /// One step.
    mutating func move() {
        ticks += 1

        if !isOnGround {
            let step = Self.step(velocity: velocity)
            velocity = step.velocity
            y += step.rise
            pixels += step.pixels

            if y <= floor {
                y = floor
                velocity = 0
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

    /// How far it is from the last tick to the next one, for screens that are
    /// faster than the original's.
    private var progress: CGFloat { CGFloat(leftover / Self.tick) }

    var drawnY: CGFloat {
        isOnGround ? y : previous.y + (y - previous.y) * progress
    }

    /// In radians, counterclockwise.
    var drawnRotation: CGFloat {
        let from = CGFloat(previous.angle)
        return -(from + (CGFloat(angle) - from) * progress) * .pi / 180
    }

    /// How long the bird keeps turning, once it is on the ground.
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
