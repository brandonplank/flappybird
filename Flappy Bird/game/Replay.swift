//
//  Replay.swift
//  Flappy Bird
//
//  Records rounds and plays them back.
//
//  A replay stores the bird's position in every frame, so that it still plays
//  after a change to how the bird moves. The level isn't stored: it is built
//  again from the seed.
//

import CoreGraphics
import Foundation

/// Scores that are kept apart, because the rounds aren't equally hard.
enum ScoreCategory {
    case still
    /// The round got as far as the moving pipes. Until then it's the same as one
    /// without them.
    case moving

    init(score: Int, firstMovingPipe: Int?) {
        self = firstMovingPipe.map { score >= $0 } ?? false ? .moving : .still
    }
}

struct Replay: Codable, Identifiable {

    struct Summary: Identifiable {
        let id: UUID
        let date: Date
        let score: Int
        var isFavorite: Bool
        let isAutopilot: Bool
        let category: ScoreCategory
        let isImported: Bool
    }

    let id: UUID
    /// For imported ones, when they were imported.
    var date: Date
    let score: Int

    /// The bits of the level's `UInt64` seed. Property lists are only reliable
    /// for signed integers.
    let seedBits: Int64
    let birdColor: String
    let isNight: Bool

    /// Round times, in seconds, of each flap, point and the crash.
    let flaps: [TimeInterval]
    let points: [TimeInterval]
    let crashTime: TimeInterval

    /// Packed `ReplayFrame`s.
    let frames: Data

    /// Nil in replays saved before favorites were added.
    var isFavorite: Bool?

    /// The bird's colors, if it isn't one of the birds with a name.
    var customColors: BirdColors?

    /// Whether the autopilot flew any of it. Nil in replays saved before there
    /// was one.
    var isAutopilot: Bool?

    /// The first pipe that moves. Nil if they all stay still, as in replays saved
    /// before pipes could move.
    var firstMovingPipe: Int?

    /// Whether the level has the endgame. Nil in replays saved before there was
    /// one.
    var hasEndgame: Bool?

    /// The pipe it started with, if the developer menu skipped some.
    var startPipe: Int?

    /// How the bird moved, for its wings. Nil in replays saved before there was
    /// a choice.
    var flightStyle: FlightStyle?

    /// Nil in replays saved before there was a choice.
    var difficulty: Difficulty?

    /// Whether it came from a file. Nil in replays saved before that was possible.
    var isImported: Bool?

    /// For checking the score. Nil if that isn't possible. See `ScoreCheck`.
    var proof: ScoreProof?

    /// From before `firstMovingPipe` was stored. Nil in newer replays.
    private(set) var hasMovingPipes: Bool?

    var movingPipesStart: Int? {
        firstMovingPipe ?? (hasMovingPipes == true ? PipeMotion.stillPipes : nil)
    }

    var seed: UInt64 { UInt64(bitPattern: seedBits) }

    var summary: Summary {
        Summary(
            id: id,
            date: date,
            score: score,
            isFavorite: isFavorite ?? false,
            isAutopilot: isAutopilot ?? false,
            category: ScoreCategory(score: score, firstMovingPipe: movingPipesStart),
            isImported: isImported ?? false
        )
    }
}

/// Where the bird was at one moment of the round.
struct ReplayFrame {
    var time: TimeInterval
    var y: CGFloat
    var rotation: CGFloat

    /// Six bytes each, which is under 1 KB per second at 120 fps.
    static let packedSize = 6

    fileprivate static let ticksPerSecond = 100_000.0
    fileprivate static let yScale: CGFloat = 64
    fileprivate static let rotationScale: CGFloat = 20_000

    static func unpack(_ data: Data) -> [ReplayFrame] {
        let bytes = [UInt8](data)
        var frames = [ReplayFrame]()
        frames.reserveCapacity(bytes.count / ReplayFrame.packedSize)

        var tick = 0
        var offset = 0

        func value(at offset: Int) -> UInt16 {
            UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        }

        while offset + ReplayFrame.packedSize <= bytes.count {
            tick += Int(value(at: offset))

            frames.append(
                ReplayFrame(
                    time: Double(tick) / ReplayFrame.ticksPerSecond,
                    y: CGFloat(value(at: offset + 2)) / ReplayFrame.yScale,
                    rotation: CGFloat(Int16(bitPattern: value(at: offset + 4))) /
                        ReplayFrame.rotationScale
                )
            )

            offset += ReplayFrame.packedSize
        }

        return frames
    }
}

// MARK: - Recording

struct ReplayRecorder {
    private let seed: UInt64
    private let birdColor: String
    private let customColors: BirdColors?
    private let isNight: Bool
    var isAutopilot: Bool
    private let firstMovingPipe: Int?
    private let hasEndgame: Bool
    private let startPipe: Int
    private let flightStyle: FlightStyle
    private let difficulty: Difficulty

    /// Nil if the score can't be checked.
    private let startY: CGFloat?
    private var seal: ScoreSeal
    private var flapTicks = [Int]()
    private var pointTicks = [Int]()

    private var flaps = [TimeInterval]()
    private var points = [TimeInterval]()
    private var crashTime: TimeInterval?
    private var frames = Data()
    private var lastTick = 0

    init(
        seed: UInt64,
        birdColor: String,
        customColors: BirdColors? = nil,
        isNight: Bool,
        isAutopilot: Bool = false,
        firstMovingPipe: Int? = nil,
        hasEndgame: Bool = false,
        startPipe: Int = 0,
        flightStyle: FlightStyle,
        difficulty: Difficulty,
        provableFrom startY: CGFloat?
    ) {
        self.seed = seed
        self.birdColor = birdColor
        self.customColors = customColors
        self.isNight = isNight
        self.isAutopilot = isAutopilot
        self.firstMovingPipe = firstMovingPipe
        self.hasEndgame = hasEndgame
        self.startPipe = startPipe
        self.flightStyle = flightStyle
        self.difficulty = difficulty
        self.startY = startY
        seal = ScoreSeal(
            seed: seed,
            firstMovingPipe: firstMovingPipe,
            difficulty: difficulty,
            style: flightStyle,
            startY: Double(startY ?? 0)
        )
    }

    mutating func addFlap(at time: TimeInterval, _ flight: BirdFlight?) {
        flaps.append(time)
        flapTicks.append(flight?.ticks ?? 0)
    }

    mutating func addPoint(at time: TimeInterval, _ flight: BirdFlight?) {
        points.append(time)

        if let flight {
            pointTicks.append(flight.ticks)
            seal.addPoint(points.count, tick: flight.ticks, rise: flight.rise)
        }
    }

    mutating func addCrash(at time: TimeInterval) {
        crashTime = time
    }

    mutating func addFrame(_ frame: ReplayFrame) {
        // Rounding the total, not each step, keeps errors from adding up.
        let tick = Int((frame.time * ReplayFrame.ticksPerSecond).rounded())

        append(UInt16(clamping: tick - lastTick))
        append(UInt16(clamping: Int((frame.y * ReplayFrame.yScale).rounded())))
        append(
            UInt16(
                bitPattern: Int16(
                    clamping: Int((frame.rotation * ReplayFrame.rotationScale).rounded())
                )
            )
        )

        lastTick = tick
    }

    private mutating func append(_ value: UInt16) {
        frames.append(UInt8(value & 0xFF))
        frames.append(UInt8(value >> 8))
    }

    func finish(score: Int, date: Date = Date()) -> Replay {
        var replay = Replay(
            id: UUID(),
            date: date,
            score: score,
            seedBits: Int64(bitPattern: seed),
            birdColor: birdColor,
            isNight: isNight,
            flaps: flaps,
            points: points,
            crashTime: crashTime ?? .infinity,
            frames: frames,
            customColors: customColors,
            isAutopilot: isAutopilot,
            firstMovingPipe: firstMovingPipe,
            hasEndgame: hasEndgame,
            startPipe: startPipe,
            flightStyle: flightStyle,
            difficulty: difficulty
        )

        if let startY {
            replay.proof = ScoreProof(
                startY: Double(startY),
                flapTicks: flapTicks,
                pointTicks: pointTicks,
                seal: seal.finished(with: replay, flapTicks: flapTicks)
            )
        }

        return replay
    }
}

// MARK: - Playback

struct ReplayPlayer {
    let replay: Replay

    private let frames: [ReplayFrame]
    private var frameIndex = 0
    private var flapIndex = 0
    private var pointIndex = 0

    /// Nil if the recording has no usable frames.
    init?(_ replay: Replay) {
        let frames = ReplayFrame.unpack(replay.frames)

        guard !frames.isEmpty else { return nil }

        self.replay = replay
        self.frames = frames
    }

    var duration: TimeInterval { frames[frames.count - 1].time }

    /// Back at the beginning, without reading the recording again.
    var restarted: ReplayPlayer {
        var player = self
        player.frameIndex = 0
        player.flapIndex = 0
        player.pointIndex = 0
        return player
    }

    /// The bird at `time`, between the two nearest recorded frames. Time must
    /// not go backwards.
    mutating func frame(at time: TimeInterval) -> ReplayFrame {
        while frameIndex + 1 < frames.count, frames[frameIndex + 1].time <= time {
            frameIndex += 1
        }

        let current = frames[frameIndex]

        guard frameIndex + 1 < frames.count, time > current.time else {
            return current
        }

        let next = frames[frameIndex + 1]
        let progress = CGFloat((time - current.time) / (next.time - current.time))

        return ReplayFrame(
            time: time,
            y: current.y + (next.y - current.y) * progress,
            rotation: current.rotation + (next.rotation - current.rotation) * progress
        )
    }

    /// How many flaps and points happened since the last call.
    mutating func events(upTo time: TimeInterval) -> (flaps: Int, points: Int) {
        let previous = (flapIndex, pointIndex)

        while flapIndex < replay.flaps.count, replay.flaps[flapIndex] <= time {
            flapIndex += 1
        }

        while pointIndex < replay.points.count, replay.points[pointIndex] <= time {
            pointIndex += 1
        }

        return (flapIndex - previous.0, pointIndex - previous.1)
    }
}

// MARK: - Storage

/// Saved replays, one file each. Past `limit`, the oldest one that isn't a
/// favorite makes room.
final class ReplayStore {
    static let shared = ReplayStore(
        directory: baseDirectory.appendingPathComponent("Replays")
    )
    static let limit = 100

    private static let fileExtension = "replay"

    /// Files are only touched here, one after another, so that the game never waits
    /// for them. Everything else in the store belongs to the main thread.
    static let disk = DispatchQueue(label: "replays.disk", qos: .userInitiated)
    /// Apart, because checking a long round takes a while.
    static let checks = DispatchQueue(label: "replays.checks", qos: .utility)

    private let directory: URL

    /// Newest first. Nil until they are read.
    private(set) var summaries: [Replay.Summary]?
    private var waiting = [() -> Void]()

    init(directory: URL) {
        self.directory = directory

        Self.disk.async {
            let summaries = Self.loadSummaries(from: directory)

            DispatchQueue.main.async {
                self.summaries = summaries
                let waiting = self.waiting
                self.waiting = []
                waiting.forEach { $0() }
            }
        }
    }

    static var baseDirectory: URL {
        // tvOS only lets apps write to Caches, which it may empty when the
        // device runs low on space.
        #if os(tvOS)
        let base = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let base = FileManager.SearchPathDirectory.applicationSupportDirectory
        #endif

        return FileManager.default
            .urls(for: base, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "FlappyBird")
    }

    /// Runs `action` once there are `summaries`, which is right away if there are.
    func whenReady(_ action: @escaping () -> Void) {
        if summaries == nil {
            waiting.append(action)
        } else {
            action()
        }
    }

    func save(_ replay: Replay) {
        whenReady { [self] in
            summaries?.insert(replay.summary, at: 0)

            let url = url(for: replay.id)

            Self.disk.async {
                if !Self.write(replay, to: url) {
                    DispatchQueue.main.async {
                        self.summaries?.removeAll { $0.id == replay.id }
                    }
                }
            }

            // If everything else is a favorite, that is the new replay itself.
            while let summaries, summaries.count > Self.limit,
                  let oldest = summaries.last(where: { !$0.isFavorite }) {
                delete(oldest.id)
            }
        }
    }

    func setFavorite(_ id: UUID, _ isFavorite: Bool) {
        guard let index = summaries?.firstIndex(where: { $0.id == id }) else {
            return
        }

        summaries?[index].isFavorite = isFavorite
        let url = url(for: id)

        Self.disk.async {
            if var replay = Self.load(url) {
                replay.isFavorite = isFavorite
                _ = Self.write(replay, to: url)
            }
        }
    }

    static func write(_ replay: Replay, to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(replay).write(to: url, options: .atomic)
            return true
        } catch {
            print("Could not save replay: \(error)")
            return false
        }
    }

    private var verified = [UUID: Bool]()

    /// Whether the score was checked and is real. Nil if that isn't known yet.
    func isVerified(_ id: UUID) -> Bool? {
        verified[id]
    }

    /// Finds out, and then calls `show`.
    func check(_ id: UUID, then show: @escaping (Bool) -> Void) {
        let url = url(for: id)

        Self.disk.async {
            let replay = Self.load(url)

            Self.checks.async {
                let isVerified = replay?.verdict == .verified

                DispatchQueue.main.async {
                    self.verified[id] = isVerified
                    show(isVerified)
                }
            }
        }
    }

    /// Ready to play. Nil if it's damaged, or was cleared by the system.
    func player(for id: UUID) async -> ReplayPlayer? {
        let url = url(for: id)

        return await withCheckedContinuation { continuation in
            Self.disk.async {
                continuation.resume(returning: Self.load(url).flatMap(ReplayPlayer.init))
            }
        }
    }

    func delete(_ id: UUID) {
        summaries?.removeAll { $0.id == id }
        let url = url(for: id)

        Self.disk.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func url(for id: UUID) -> URL {
        directory
            .appendingPathComponent(id.uuidString)
            .appendingPathExtension(Self.fileExtension)
    }

    static func load(_ url: URL) -> Replay? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(Replay.self, from: data)
    }

    private static func loadSummaries(from directory: URL) -> [Replay.Summary] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []

        return files
            .filter { $0.pathExtension == fileExtension }
            .compactMap { load($0)?.summary }
            .sorted { $0.date > $1.date }
    }
}
