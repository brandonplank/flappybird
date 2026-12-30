//
//  ScoreCheck.swift
//  Flappy Bird
//
//  Finds out whether a score is real by flying the round again.
//
//  `BirdFlight` moves in exact steps, so the seed and the steps of the flaps are
//  enough to work out where the bird was all along. A score counts as verified if
//  that bird fits through every pipe, matches the recording, and has the right
//  seal: a checksum that takes in the state of the game at each pipe and the
//  checksum before it, so that no part can be changed on its own.
//
//  The seal uses the `SCORE_KEY` of the build. A key inside an app can be dug out,
//  and a program can still play a perfect round. This makes cheating hard, not
//  impossible. A leaderboard has to run this check on its server.
//

import CryptoKit
import Foundation

/// What a replay needs for its score to be checked.
struct ScoreProof: Codable {
    /// Raise it when the flight, the pipes or the seal change.
    static let currentVersion = 1

    var version = Self.currentVersion
    let startY: Double

    /// How many steps the bird had moved at each flap and point.
    let flapTicks: [Int]
    let pointTicks: [Int]

    let seal: Data
}

// MARK: - Seal

/// The checksums of a round, each made from the one before.
struct ScoreSeal {
    private static let key = SymmetricKey(
        data: Data(((Bundle.main.object(forInfoDictionaryKey: "ScoreKey") as? String) ?? "").utf8)
    )

    private var last = Data()

    init(
        seed: UInt64,
        firstMovingPipe: Int?,
        difficulty: Difficulty,
        style: FlightStyle,
        startY: Double
    ) {
        // The original was the first one that had a seal.
        add("start \(seed) \(firstMovingPipe ?? -1) " +
            "\(difficulty.scoreSuffix) \(startY.bitPattern)" +
            (style == .original ? "" : " \(style.rawValue)"))
    }

    mutating func addPoint(_ number: Int, tick: Int, rise: Int64) {
        add("point \(number) \(tick) \(rise)")
    }

    /// Takes in the rest of the round.
    func finished(with replay: Replay, flapTicks: [Int]) -> Data {
        var seal = self
        let flaps = flapTicks.map(String.init).joined(separator: ",")
        let frames = Data(SHA256.hash(data: replay.frames)).base64EncodedString()

        seal.add("end \(replay.id.uuidString) \(replay.score) \(replay.isAutopilot ?? false) " +
            "\(replay.crashTime.bitPattern) \(flaps) \(frames)")
        return seal.last
    }

    private mutating func add(_ text: String) {
        last = Data(
            HMAC<SHA256>.authenticationCode(for: last + Data(text.utf8), using: Self.key)
        )
    }
}

// MARK: - Checking

enum ScoreVerdict {
    case verified
    /// Nothing is wrong with it, but it can't be proven: it is from an older
    /// version, another build, or the autopilot.
    case unproven
    /// It claims a round that can't have happened.
    case impossible
}

extension Replay {
    /// A little is lost by rounding, and SpriteKit only looks for contacts once
    /// per frame.
    private static let touchTolerance: CGFloat = 2
    private static let heightTolerance: CGFloat = 0.1
    private static let timeTolerance = 0.001

    private static let birdRadius: CGFloat = 15

    /// The bird floats this far from the middle before the round, or less.
    private static func startRange(_ style: FlightStyle) -> CGFloat {
        style == .original ? 8 : 37
    }

    /// Longer rounds aren't checked, to not keep the game waiting.
    private static let longestRound: TimeInterval = 6 * 60 * 60

    var verdict: ScoreVerdict {
        guard let proof,
              proof.version == ScoreProof.currentVersion,
              let flightStyle,
              isAutopilot != true,
              hasEndgame != true,
              startPipe ?? 0 == 0,
              crashTime <= Self.longestRound else {
            return .unproven
        }

        guard isPlausible, let seal = seal(flyingAgain: proof, flightStyle) else {
            return .impossible
        }

        return seal == proof.seal ? .verified : .unproven
    }

    /// The seal that the round should have. Nil if it can't have happened.
    private func seal(flyingAgain proof: ScoreProof, _ style: FlightStyle) -> Data? {
        let difficulty = difficulty ?? .standard
        let startY = CGFloat(proof.startY)

        guard abs(startY - Course.sceneHeight / 2) <= Self.startRange(style),
              Self.match(proof.flapTicks, flaps, style),
              Self.match(proof.pointTicks, points, style) else {
            return nil
        }

        // Fly.
        var flight = BirdFlight(style, y: startY, floor: -.infinity)
        var heights = [flight.y]
        var flap = 0
        var point = 0
        var seal = ScoreSeal(
            seed: seed,
            firstMovingPipe: movingPipesStart,
            difficulty: difficulty,
            style: style,
            startY: proof.startY
        )

        for tick in 0...(Int(crashTime / BirdFlight.tick(style)) + 2) {
            // Points come after the step, and flaps before the next one.
            while point < points.count, proof.pointTicks[point] == tick {
                point += 1
                seal.addPoint(point, tick: tick, rise: flight.rise)
            }

            while flap < proof.flapTicks.count, proof.flapTicks[flap] == tick {
                flap += 1
                flight.flap()
            }

            flight.move()
            heights.append(flight.y)
        }

        guard point == points.count,
              matchesRecording(heights, style),
              passesPipes(difficulty) else {
            return nil
        }

        return seal.finished(with: self, flapTicks: proof.flapTicks)
    }

    /// Whether steps are in order and at the times that they should be.
    private static func match(
        _ ticks: [Int],
        _ times: [TimeInterval],
        _ style: FlightStyle
    ) -> Bool {
        let duration = BirdFlight.tick(style)
        let early = style == .original ? 0 : BirdFlight.earlyStep

        return ticks.count == times.count &&
            zip(ticks, ticks.dropFirst()).allSatisfy { $0 <= $1 } &&
            zip(ticks, times).allSatisfy { tick, time in
                // One more step, for a flap between moving the clock and the bird.
                let expected = time / duration
                let longestStep = longestFrame / duration
                return Double(tick) <= expected + early + 0.01 &&
                    Double(tick) >= expected - longestStep - 1.01
            }
    }

    /// The most that the round clock can move at once.
    private static let longestFrame = Course.longestFrame * Difficulty.topSpeed

    /// Whether the recorded bird is where the flaps take it.
    private func matchesRecording(_ heights: [CGFloat], _ style: FlightStyle) -> Bool {
        var last: TimeInterval = 0

        for frame in ReplayFrame.unpack(frames) {
            guard frame.time - last <= Self.longestFrame + Self.timeTolerance else {
                return false
            }

            last = frame.time

            guard frame.time < crashTime - Self.timeTolerance else {
                return true
            }

            // See `BirdFlight.drawnY`.
            let ticks = frame.time / BirdFlight.tick(style)
            let isRight: Bool

            if style == .original {
                // Between the last two steps.
                let tick = Int(ticks)
                let from = heights[max(tick - 1, 0)]
                let y = from + (heights[tick] - from) * CGFloat(ticks - Double(tick))
                isRight = abs(y - frame.y) <= Self.heightTolerance
            } else {
                // Rounding can put a step on either side.
                isRight = [-0.01, 0.01].contains {
                    let tick = max(Int(ticks + BirdFlight.earlyStep + $0), 0)
                    return abs(heights[tick] - frame.y) <= Self.heightTolerance
                }
            }

            guard isRight else {
                return false
            }
        }

        // The recording has to last until the crash.
        return crashTime - last <= Self.longestFrame + Self.timeTolerance
    }

    /// Whether the bird fits through the pipes, and gets its points there.
    private func passesPipes(_ difficulty: Difficulty) -> Bool {
        var random = SeededRandomNumberGenerator(seed: seed)
        let bottoms = (0...points.count + 1).map { _ in
            Course.gapBottom(pipeY: CGFloat(random.nextInt(in: Course.pipeYRange)), difficulty)
        }
        let motion = movingPipesStart.map {
            Course.pipeMotion(
                seed: seed,
                firstMovingPipe: $0,
                lastStillX: Course.distance(toPipe: $0 - 1, difficulty),
                difficulty
            )
        }

        let halfWidth = Course.pipeSize.width / 2

        for (index, time) in points.enumerated() {
            // Just behind the pipe. The turning bird moves the exact place.
            let distance = CGFloat(time) * Course.pipeSpeed -
                Course.distance(toPipe: index, difficulty)
            let latest = 45 + CGFloat(Self.longestFrame) * Course.pipeSpeed

            guard distance >= halfWidth - 3, distance <= latest else {
                return false
            }
        }

        var next = 0

        for frame in ReplayFrame.unpack(frames) {
            guard frame.time < crashTime - Self.timeTolerance else {
                break
            }

            let travelled = CGFloat(frame.time) * Course.pipeSpeed

            while next < bottoms.count - 1,
                  travelled - Course.distance(toPipe: next, difficulty) >
                    halfWidth + Self.birdRadius {
                next += 1
            }

            let bottom = bottoms[next]
            let gap = motion?.gap(ofPipe: next, height: bottom, at: frame.time) ??
                (bottom: bottom, top: bottom + difficulty.gap.height)

            // From the middle of the bird to the nearest part of the pipe.
            let x = max(
                abs(Course.distance(toPipe: next, difficulty) - travelled) - halfWidth,
                0
            )
            let y = min(max(frame.y - gap.bottom, 0), max(gap.top - frame.y, 0))

            let distance = min(hypot(x, y), frame.y - Course.groundTop)

            guard distance >= Self.birdRadius - Self.touchTolerance else {
                return false
            }
        }

        return true
    }
}

// MARK: - Best Scores

/// Keeps the round behind each best score, so that it can be checked later.
enum BestRounds {
    private static func url(_ key: String) -> URL {
        ReplayStore.baseDirectory
            .appendingPathComponent("Best")
            .appendingPathComponent(key)
            .appendingPathExtension("replay")
    }

    static func save(_ replay: Replay, for key: String) {
        let url = url(key)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary

        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try encoder.encode(replay).write(to: url, options: .atomic)
        } catch {
            print("Could not save the best round: \(error)")
        }
    }

    /// Whether the saved round proves the score.
    static func isVerified(
        _ score: Int,
        for key: String,
        _ category: ScoreCategory,
        _ difficulty: Difficulty
    ) -> Bool {
        guard score > 0,
              let data = try? Data(contentsOf: url(key)),
              let replay = try? PropertyListDecoder().decode(Replay.self, from: data) else {
            return false
        }

        return replay.score == score &&
            replay.summary.category == category &&
            replay.difficulty ?? .standard == difficulty &&
            replay.isImported != true &&
            replay.verdict == .verified
    }
}
