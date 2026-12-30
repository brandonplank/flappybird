//
//  PipeMotion.swift
//  Flappy Bird
//

import CoreGraphics
import Foundation

/// Moves the pipes up and down once the score reaches 200.
///
/// It depends only on the seed, the pipe and the time, so that replays match.
/// Changing how the pipes move makes earlier replays go through them.
///
/// To keep it possible to beat, a gap never gets smaller than usual, and stays
/// within the heights that still pipes can have. Two gaps in a row are then
/// never further apart than in the first 200.
struct PipeMotion {

    /// The pipes come in acts, each with its own way of moving.
    enum Pattern: CaseIterable {
        /// Rolls through the pipes, one after the other.
        case wave
        /// All together, stopping at the top and bottom.
        case elevator
        /// Every other pipe goes the opposite way.
        case seesaw
        /// Opens slowly and snaps shut.
        case jaws
        /// Uneven, and different for each pipe.
        case storm

        var title: String {
            switch self {
            case .wave: return localized("WAVE!")
            case .elevator: return localized("ELEVATOR!")
            case .seesaw: return localized("SEESAW!")
            case .jaws: return localized("JAWS!")
            case .storm: return localized("STORM!")
            }
        }
    }

    /// The number of pipes that stay still in new rounds. Replays keep their own,
    /// so this can be changed.
    static let stillPipes = 200

    private static let pipesPerAct = 20

    /// The first pipes of an act move less, to show what's coming.
    private static let warmUpPipes = 3

    /// How long the pipes take to get going at first.
    private static let startDuration: TimeInterval = 1.5

    let seed: UInt64

    /// How many pipes stay still in this round.
    let firstMovingPipe: Int

    /// When the bird clears the last still pipe.
    let startTime: TimeInterval

    /// The heights that the bottom of a still gap can have.
    let heights: ClosedRange<CGFloat>

    let gapHeight: CGFloat

    // MARK: Acts

    /// The act that starts with a pipe.
    func patternStarting(atPipe index: Int) -> Pattern? {
        let moving = index - firstMovingPipe

        return moving >= 0 && moving % Self.pipesPerAct == 0
            ? pattern(ofAct: moving / Self.pipesPerAct)
            : nil
    }

    private func pattern(ofAct act: Int) -> Pattern {
        let patterns = Pattern.allCases

        // Every pattern once, then shuffled for as long as the bird survives.
        guard act >= patterns.count else {
            return patterns[act]
        }

        // Always a different one than before: skip ahead by 1 to 4.
        let index = (patterns.count...act).reduce(patterns.count - 1) { last, act in
            (last + 1 + Int(random(act) % UInt64(patterns.count - 1))) % patterns.count
        }

        return patterns[index]
    }

    private func random(_ act: Int) -> UInt64 {
        var z = seed ^ (UInt64(act) &* 0x9E3779B97F4A7C15)
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    // MARK: Movement

    /// Where the gap of a pipe is.
    /// - Parameter height: The bottom of the gap if the pipe were still.
    func gap(
        ofPipe index: Int,
        height: CGFloat,
        at time: TimeInterval
    ) -> (bottom: CGFloat, top: CGFloat) {
        let moving = index - firstMovingPipe
        let elapsed = time - startTime

        guard moving >= 0, elapsed > 0 else {
            return (height, height + gapHeight)
        }

        let act = moving / Self.pipesPerAct
        let warmUp = min(Double(moving % Self.pipesPerAct + 1) / Double(Self.warmUpPipes), 1)
        let start = min(elapsed / Self.startDuration, 1)
        let strength = CGFloat(warmUp * start * start * (3 - 2 * start))

        // Wider and faster with every act, up to a point.
        let growth = min(Double(act) / 8, 1)
        let reach = CGFloat(22 + 14 * growth)
        let phase = elapsed * 2 * .pi / (3.6 - 0.6 * growth)

        var shift: Double = 0
        var opening: Double = 0

        switch pattern(ofAct: act) {
        case .wave:
            shift = sin(phase - Double(index) * 0.9)
        case .elevator:
            shift = min(max(sin(phase) * 1.5, -1), 1)
        case .seesaw:
            shift = index % 2 == 0 ? sin(phase) : -sin(phase)
        case .jaws:
            let cycle = (phase / (2 * .pi) + Double(index) * 0.37)
                .truncatingRemainder(dividingBy: 1)
            let isOpening = cycle < 0.75
            let part = isOpening ? cycle / 0.75 : (1 - cycle) / 0.25
            opening = part * part * (3 - 2 * part)
        case .storm:
            shift = 0.6 * sin(phase - Double(index)) +
                0.4 * sin(phase * 1.7 + Double(index) * 2.3)
        }

        // Room to move in both directions.
        let center = min(
            max(height, heights.lowerBound + reach),
            heights.upperBound - reach
        )
        let base = height + (center - height) * strength
        let bottom = base + CGFloat(shift) * reach * strength
        let extra = CGFloat(opening) * reach * 0.8 * strength

        return (bottom - extra, bottom + gapHeight + extra)
    }
}
