//
//  Leaderboard.swift
//  Flappy Bird
//
//  Talks to the server in the "server" folder. Its README describes the requests.
//
//  Nothing is sent before the player joins or opens the leaderboard.
//

import CryptoKit
import Foundation

@MainActor
final class Leaderboard {
    static let shared = Leaderboard()

    /// For the game, which SpriteKit always runs on the main thread, but doesn't
    /// say so on every platform.
    nonisolated static func onMain<T: Sendable>(_ work: @MainActor (Leaderboard) -> T) -> T {
        MainActor.assumeIsolated { work(shared) }
    }

    // MARK: Setup

    /// Neither is in the repository, so only official builds have them.
    private nonisolated static func setting(_ name: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: name) as? String ?? ""
    }

    private nonisolated static let server: String? = {
        var address = setting("LeaderboardURL")

        while address.hasSuffix("/") {
            address.removeLast()
        }

        let isUsable = URL(string: address)?.host != nil && !setting("ScoreKey").isEmpty
        return isUsable ? address : nil
    }()

    nonisolated static var isConfigured: Bool { server != nil }

    /// Whether the player lets the game go online. Without it, `sendOnce` sends
    /// nothing at all.
    nonisolated static var isOn: Bool {
        let setting = GameSetting.onlinePlay
        let saved = UserDefaults.standard.object(forKey: setting.rawValue) as? Bool
        return isConfigured && (saved ?? setting.defaultValue)
    }

    /// Stops what is still being sent. Scores that didn't get through are kept,
    /// for when it's turned on again.
    func turnOff() {
        for session in [Self.session, Self.largeSession] {
            session.getAllTasks { $0.forEach { $0.cancel() } }
        }
    }

    /// See `build_id` and `request_key` on the server.
    private static let buildID = hex(
        SHA256.hash(data: Data("flappy build id\n\(setting("ScoreKey"))".utf8)).prefix(8)
    )
    private static let requestKey = SymmetricKey(
        data: Data(
            HMAC<SHA256>.authenticationCode(
                for: Data("flappy leaderboard request v1".utf8),
                using: SymmetricKey(data: Data(setting("ScoreKey").utf8))
            )
        )
    )

    // MARK: Failures

    enum Failure: Error {
        case offline
        /// The build is too old, or not an official one.
        case notOfficial
        case nameTaken
        case badName
        case banned(Ban)
        case refused
        case notJoined
        /// The server is busy or broken. It may work later.
        case unavailable
        case other
    }

    struct Ban: Decodable, Equatable, Sendable {
        let reason: String
        /// Nil for forever.
        let expires: Double?
    }

    private struct Problem: Decodable {
        let error: String
        let message: String?
        let time: Double?
        let expires: Double?
    }

    // MARK: Player

    private struct Player: Codable {
        var id: String
        var name: String
        let key: Data
    }

    private let store = SecretStore(name: "leaderboardPlayer")

    private lazy var player: Player? = store.load().flatMap {
        try? JSONDecoder().decode(Player.self, from: $0)
    } {
        didSet {
            if let player, let data = try? JSONEncoder().encode(player) {
                store.save(data)
            } else {
                store.delete()
            }
        }
    }

    var playerName: String? { player?.name }

    private(set) var ban: Ban?

    /// Kept for another try, in case only the answer got lost.
    private var newKey = Curve25519.Signing.PrivateKey()

    nonisolated static func randomName() -> String {
        "BIRD \(Int.random(in: 10_000...99_999))"
    }

    private struct NameBody: Codable {
        let name: String
        var public_key: String?
    }

    func join(as name: String) async throws {
        struct Answer: Decodable {
            let player_id: String
            let name: String
        }

        let publicKey = newKey.publicKey.rawRepresentation.base64EncodedString()
        let data = try await send(
            "POST",
            "/v1/players",
            body: JSONEncoder().encode(NameBody(name: name, public_key: publicKey)),
            as: Player(id: "", name: "", key: newKey.rawRepresentation)
        )
        let answer: Answer = try decode(data)

        player = Player(id: answer.player_id, name: answer.name, key: newKey.rawRepresentation)
        newKey = Curve25519.Signing.PrivateKey()
        ban = nil
        prepareRound()
    }

    func rename(to name: String) async throws {
        let data = try await send(
            "POST",
            "/v1/me/name",
            body: JSONEncoder().encode(NameBody(name: name))
        )
        let answer: NameBody = try decode(data)
        player?.name = answer.name
    }

    /// Deletes the player and their scores from the server.
    func deletePlayer() async throws {
        _ = try await send("DELETE", "/v1/me")
        forgetPlayer()
    }

    private func forgetPlayer() {
        player = nil
        nextRound = nil
        ban = nil
        try? FileManager.default.removeItem(at: Self.waitingFolder)
    }

    /// The staff may have changed the name, or banned the player.
    func updatePlayer() async {
        struct Answer: Decodable {
            let name: String
            let ban: Ban?
        }

        guard player != nil,
              let data = try? await send("GET", "/v1/me"),
              let answer: Answer = try? decode(data) else {
            return
        }

        ban = answer.ban

        if let name = player?.name, name != answer.name {
            player?.name = answer.name
        }
    }

    // MARK: Boards

    struct Board: Equatable {
        let id: String
        /// One or two lines.
        let title: [String]

        /// See `src/board.rs` on the server.
        static func id(_ style: FlightStyle, _ category: ScoreCategory, _ difficulty: Difficulty) -> String {
            [
                style.rawValue,
                category == .moving ? "moving" : "still",
                difficulty.speed.rawValue + (difficulty.speedsUp ? "up" : ""),
                difficulty.gap.rawValue,
                difficulty.spacing.rawValue
            ].joined(separator: "-")
        }

        /// - Parameter name: What the settings are called. Nil if they are only
        ///   known from the player.
        init(id: String, name: String?, group: String?) {
            let style = id.split(separator: "-").first.flatMap {
                FlightStyle(rawValue: String($0))
            }
            let detail: String

            switch group {
            case "standard": detail = localized("STANDARD")
            case "moving": detail = localizedLines("MOVING\nPIPES").joined(separator: " ")
            default: detail = localized(name?.uppercased() ?? "YOUR SETTINGS")
            }

            self.id = id
            title = [style?.label, detail].compactMap { $0 }
        }
    }

    enum Window: String, CaseIterable {
        case all, month, week, day

        var label: String {
            switch self {
            case .all: return localized("ALL TIME")
            case .month: return localized("30 DAYS")
            case .week: return localized("7 DAYS")
            case .day: return localized("24 HOURS")
            }
        }

        var next: Window {
            let all = Self.allCases
            return all[(all.firstIndex(of: self)! + 1) % all.count]
        }
    }

    struct Entry: Decodable, Equatable {
        let rank: Int
        let score_id: Int
        let name: String
        let score: Int
    }

    struct Ranking: Decodable {
        let entries: [Entry]
        let you: Entry?
    }

    private var featured: [Board]?

    func featuredBoards() async throws -> [Board] {
        struct Answer: Decodable {
            struct Featured: Decodable {
                let id: String
                let name: String
                let group: String
            }

            let boards: [Featured]
        }

        if let featured {
            return featured
        }

        let answer: Answer = try decode(await send("GET", "/v1/boards"))
        let boards = answer.boards.map { Board(id: $0.id, name: $0.name, group: $0.group) }
        featured = boards
        return boards
    }

    func ranking(of board: Board, _ window: Window) async throws -> Ranking {
        try decode(
            await send("GET", "/v1/boards/\(board.id)?window=\(window.rawValue)&limit=50")
        )
    }

    /// The round behind a score.
    func replay(of entry: Entry) async throws -> ReplayPlayer {
        let data = try await send("GET", "/v1/scores/\(entry.score_id)/replay")

        // Reading and checking a long one takes a while.
        let player = await Task.detached(priority: .userInitiated) {
            Replay(importing: data).flatMap(ReplayPlayer.init)
        }.value

        guard let player else {
            throw Failure.other
        }

        return player
    }

    // MARK: Rounds

    /// The server picks the level, so that nobody can work out a round before.
    struct Round {
        let id: String
        let seed: UInt64
        fileprivate let expires: Date
    }

    enum Outcome {
        case ranked(Int)
        case inReview
        case refused
        case banned
        /// It will be sent when there's a connection.
        case waiting

        var text: String {
            switch self {
            case .ranked(let rank): return localized("WORLD RANK %d", rank)
            case .inReview: return localized("WAITING FOR REVIEW")
            case .refused: return localized("SCORE NOT ACCEPTED")
            case .banned: return localized("BANNED")
            case .waiting: return localized("SENDING LATER")
            }
        }
    }

    private var nextRound: Round?
    private var isPreparing = false

    /// Requests that depend on each other wait in line.
    private var lastJob: Task<Void, Never>?

    /// Gets a level for the next round, so that it's there when it starts.
    func prepareRound() {
        guard Self.isOn, player != nil, ban == nil, !isPreparing else {
            return
        }

        // Enough time to play it.
        guard (nextRound?.expires.timeIntervalSinceNow ?? 0) < 5 * 60 * 60 else {
            return
        }

        isPreparing = true

        enqueue {
            defer { self.isPreparing = false }

            // First, because the server only keeps a few rounds open.
            await self.sendWaiting()
            self.nextRound = try? await self.requestRound()
        }
    }

    private func enqueue(_ job: @escaping @MainActor () async -> Void) {
        let previous = lastJob

        lastJob = Task { @MainActor in
            await previous?.value
            await job()
        }
    }

    private func requestRound() async throws -> Round {
        struct Answer: Decodable {
            let round_id: String
            let seed: String
            let expires: Double
        }

        do {
            let answer: Answer = try decode(await send("POST", "/v1/rounds"))

            guard let seed = UInt64(answer.seed) else {
                throw Failure.other
            }

            // By the clock of this device.
            let expires = Date(timeIntervalSince1970: answer.expires - clockOffset)
            return Round(id: answer.round_id, seed: seed, expires: expires)
        } catch Failure.banned(let ban) {
            self.ban = ban
            throw Failure.banned(ban)
        }
    }

    /// The level for a round that starts now. Nil if there's no connection.
    func takeRound() -> Round? {
        guard Self.isOn else {
            return nil
        }

        defer {
            nextRound = nil
            prepareRound()
        }

        return nextRound.flatMap { $0.expires.timeIntervalSinceNow > 0 ? $0 : nil }
    }

    func submit(
        _ replay: Replay,
        for round: Round,
        then show: @escaping @MainActor (Outcome) -> Void
    ) {
        guard Self.isOn, player != nil else {
            return
        }

        // Saved first, in case the app closes before it's sent.
        let folder = Self.waitingFolder
        let file = folder.appendingPathComponent(round.id)

        let saving = Task.detached(priority: .userInitiated) { () -> Data? in
            guard let data = try? replay.sharedData() else {
                return nil
            }

            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return data
        }

        enqueue {
            guard let data = await saving.value else {
                return
            }

            show(await self.sendScore(data, round: round.id, file: file))
        }
    }

    // MARK: Waiting Scores

    /// One file per score, with the name of its round.
    private static var waitingFolder: URL {
        ReplayStore.baseDirectory.appendingPathComponent("Unsent Scores")
    }

    private func sendWaiting() async {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.waitingFolder,
            includingPropertiesForKeys: nil
        )) ?? []

        for file in files {
            let reading = Task.detached { try? Data(contentsOf: file) }

            guard let data = await reading.value else {
                continue
            }

            if case .waiting = await sendScore(data, round: file.lastPathComponent, file: file) {
                return
            }
        }
    }

    private func sendScore(_ data: Data, round: String, file: URL) async -> Outcome {
        struct Answer: Decodable {
            let status: String
            let rank: Int?
        }

        let outcome: Outcome

        do {
            let answer: Answer = try decode(
                await send("POST", "/v1/rounds/\(round)/score", body: data)
            )

            if answer.status != "pending", let rank = answer.rank {
                outcome = .ranked(rank)
            } else {
                outcome = .inReview
            }
        } catch Failure.offline, Failure.unavailable {
            return .waiting
        } catch Failure.banned(let ban) {
            self.ban = ban
            outcome = .banned
        } catch {
            outcome = .refused
        }

        try? FileManager.default.removeItem(at: file)
        return outcome
    }

    // MARK: Requests

    private static let session = makeSession(longest: 30)
    /// For the replays of long rounds.
    private static let largeSession = makeSession(longest: 5 * 60)

    /// - Parameter longest: The time for all of it. The other limit starts again
    ///   with every byte, so a slow server could keep a request going for days.
    private static func makeSession(longest: TimeInterval) -> URLSession {
        URLSession(
            configuration: .ephemeral.then {
                $0.timeoutIntervalForRequest = 15
                $0.timeoutIntervalForResource = longest
                $0.requestCachePolicy = .reloadIgnoringLocalCacheData
            }
        )
    }

    /// How far the clock of the server is ahead.
    private var clockOffset: TimeInterval = 0

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw Failure.other
        }
    }

    /// - Parameter newPlayer: Signs the request of someone who is just joining.
    private func send(
        _ method: String,
        _ path: String,
        body: Data = Data(),
        as newPlayer: Player? = nil
    ) async throws -> Data {
        do {
            return try await sendOnce(method, path, body: body, as: newPlayer)
        } catch is WrongClock {
            // `clockOffset` is right now.
            do {
                return try await sendOnce(method, path, body: body, as: newPlayer)
            } catch is WrongClock {
                throw Failure.other
            }
        }
    }

    private struct WrongClock: Error {}

    private func sendOnce(
        _ method: String,
        _ path: String,
        body: Data,
        as newPlayer: Player?
    ) async throws -> Data {
        guard let server = Self.server, let url = URL(string: server + path) else {
            throw Failure.notOfficial
        }

        guard Self.isOn else {
            throw Failure.offline
        }

        let player = newPlayer ?? self.player
        let time = String(Int(Date().timeIntervalSince1970 + clockOffset))
        let nonce = Self.hex((0..<16).map { _ in UInt8.random(in: .min ... .max) })

        let text = [
            "flappy1", method, path, time, nonce, player?.id ?? "",
            Self.hex(SHA256.hash(data: body))
        ].joined(separator: "\n")

        var signature = ""

        if let player,
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: player.key) {
            signature = try key.signature(for: Data(text.utf8)).base64EncodedString()
        }

        let code = HMAC<SHA256>.authenticationCode(
            for: Data("\(text)\n\(signature)".utf8),
            using: Self.requestKey
        )

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body.isEmpty ? nil : body

        for (name, value) in [
            "Build": Self.buildID,
            "Time": time,
            "Nonce": nonce,
            "Player": player?.id ?? "",
            "Signature": signature,
            "Mac": Data(code).base64EncodedString()
        ] {
            request.setValue(value, forHTTPHeaderField: "X-Flappy-\(name)")
        }

        let isLarge = body.count > 100_000 || path.hasSuffix("/replay")
        let session = isLarge ? Self.largeSession : Self.session

        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else {
            throw Failure.offline
        }

        guard status != 200 else {
            return data
        }

        // Not from the server, but from something in front of it.
        guard let problem = try? JSONDecoder().decode(Problem.self, from: data) else {
            throw Failure.unavailable
        }

        switch problem.error {
        case "wrong_clock":
            if let time = problem.time {
                clockOffset = time - Date().timeIntervalSince1970
            }
            throw WrongClock()
        case "unknown_player":
            // Deleted on the server.
            if newPlayer == nil, player?.id == self.player?.id {
                forgetPlayer()
            }
            throw Failure.notJoined
        case "banned":
            throw Failure.banned(Ban(reason: problem.message ?? "", expires: problem.expires))
        case "not_official": throw Failure.notOfficial
        case "taken": throw Failure.nameTaken
        case "bad_name": throw Failure.badName
        case "refused", "round_gone": throw Failure.refused
        default: throw status == 429 || status >= 500 ? Failure.unavailable : Failure.other
        }
    }
}
