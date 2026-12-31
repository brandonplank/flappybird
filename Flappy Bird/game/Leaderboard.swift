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
        /// Too short or long, or has letters that names can't have.
        case badName
        /// Such as profanity, or what the staff don't want.
        case nameNotAllowed
        /// Also if it was already used, or is too old.
        case badCode
        case tooManyDevices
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

    /// How many devices the player is on, when the server was last asked.
    private(set) var deviceCount = 1

    /// Kept for another try, in case only the answer got lost.
    private var newKey = Curve25519.Signing.PrivateKey()

    nonisolated static func randomName() -> String {
        "BIRD \(Int.random(in: 10_000...99_999))"
    }

    /// The same rules as `clean_name` in `server/src/names.rs`. Only the server knows which names
    /// aren't allowed.
    private static func cleanName(_ name: String) throws -> String {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let isFine = (3...14).contains(name.utf8.count)
            && name.utf8.allSatisfy { isLetterOrDigit($0) || " -.".utf8.contains($0) }
            && name.utf8.contains(where: isLetterOrDigit)

        guard isFine else {
            throw Failure.badName
        }

        return name.uppercased()
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"):
            return true
        default:
            return false
        }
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

        let name = try Self.cleanName(name)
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
        let name = try Self.cleanName(name)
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
        deviceCount = 1
        try? FileManager.default.removeItem(at: Self.waitingFolder)
    }

    /// The staff may have changed the name, or banned the player.
    func updatePlayer() async {
        struct Answer: Decodable {
            let name: String
            let ban: Ban?
            let devices: Int?
        }

        guard player != nil,
              let data = try? await send("GET", "/v1/me"),
              let answer: Answer = try? decode(data) else {
            return
        }

        ban = answer.ban
        deviceCount = answer.devices ?? 1

        if let name = player?.name, name != answer.name {
            player?.name = answer.name
        }
    }

    // MARK: Devices

    nonisolated static let codeLength = 8

    struct Code {
        /// Digits, so that a watch and a TV can enter it too.
        let text: String
        let expires: Date
    }

    private struct CodeBody: Encodable {
        let code: String
        let public_key: String
    }

    /// Makes a code that adds one other device to the player.
    func makeCode() async throws -> Code {
        struct Answer: Decodable {
            let code: String
            let expires: Double
        }

        let answer: Answer = try decode(await send("POST", "/v1/me/code"))
        return Code(
            text: answer.code,
            expires: Date(timeIntervalSince1970: answer.expires - clockOffset)
        )
    }

    /// Makes this device one of the player that the code is from. The scores of the
    /// player that it had move there, unless other devices still have that player.
    func useCode(_ code: String) async throws {
        struct Answer: Decodable {
            let player_id: String
            let name: String
        }

        // Scores on their way are from the player that this device has now.
        await lastJob?.value

        let key = try player.map { try Curve25519.Signing.PrivateKey(rawRepresentation: $0.key) }
            ?? newKey
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        // The server knows the player that this device has by its key.
        let data = try await send(
            "POST",
            "/v1/devices",
            body: JSONEncoder().encode(CodeBody(code: code, public_key: publicKey)),
            as: Player(id: "", name: "", key: key.rawRepresentation)
        )
        let answer: Answer = try decode(data)

        player = Player(id: answer.player_id, name: answer.name, key: key.rawRepresentation)
        newKey = Curve25519.Signing.PrivateKey()
        ban = nil
        prepareRound()
        await updatePlayer()
    }

    /// Leaves the player to their other devices.
    func signOut() async throws {
        await lastJob?.value
        _ = try await send("DELETE", "/v1/me/device")
        forgetPlayer()
    }

    // MARK: Ranking

    /// What a score was played with. See `src/mode.rs` on the server.
    struct Mode: Equatable {
        let style: FlightStyle
        /// Whether the round got to the moving pipes.
        let hasMovingPipes: Bool
        let difficulty: Difficulty

        /// - Parameter id: Such as `legacy-moving-1.25up-narrow-close`.
        init?(id: String) {
            let parts = id.split(separator: "-").map(String.init)

            guard parts.count == 5,
                  let style = FlightStyle(rawValue: parts[0]),
                  let speed = GameSpeed(rawValue: parts[2].replacingOccurrences(of: "up", with: "")),
                  let gap = PipeGap(rawValue: parts[3]),
                  let spacing = PipeSpacing(rawValue: parts[4]) else {
                return nil
            }

            self.style = style
            hasMovingPipes = parts[1] == "moving"
            difficulty = Difficulty(
                speed: speed,
                speedsUp: parts[2].hasSuffix("up"),
                gap: gap,
                spacing: spacing
            )
        }

        /// The physics, and everything that isn't normal.
        var tags: [String] {
            let speed: String?

            // With a plus if it gets faster.
            switch (difficulty.speed, difficulty.speedsUp) {
            case (.normal, false): speed = nil
            case (.normal, true): speed = GameSetting.speedUp.label.joined(separator: " ")
            case (let start, let speedsUp): speed = start.label + (speedsUp ? "+" : "")
            }

            return [
                style.label,
                hasMovingPipes ? localized("MOVING") : nil,
                speed,
                difficulty.gap == .normal ? nil : difficulty.gap.label,
                difficulty.spacing == .normal ? nil : difficulty.spacing.label
            ].compactMap { $0 }
        }
    }

    /// Which scores to show. Nil stands for any.
    struct Filter: Equatable {
        var style: FlightStyle?
        var hasMovingPipes: Bool?
        var speed: GameSpeed?
        var speedsUp: Bool?
        var gap: PipeGap?
        var spacing: PipeSpacing?

        enum Option: String, CaseIterable {
            case style, movingPipes, speed, speedUp, gap, spacing

            var label: String {
                let setting: GameSetting

                switch self {
                case .style: setting = .physics
                case .movingPipes: setting = .movingPipes
                case .speed: setting = .gameSpeed
                case .speedUp: setting = .speedUp
                case .gap: setting = .pipeGap
                case .spacing: setting = .pipeSpacing
                }

                return setting.label.joined(separator: " ")
            }
        }

        /// Nil if it's any.
        func value(of option: Option) -> String? {
            func text(_ isOn: Bool?) -> String? {
                isOn.map { localized($0 ? "YES" : "NO") }
            }

            switch option {
            case .style: return style?.label
            case .movingPipes: return text(hasMovingPipes)
            case .speed: return speed?.label
            case .speedUp: return text(speedsUp)
            case .gap: return gap?.label
            case .spacing: return spacing?.label
            }
        }

        var count: Int {
            Option.allCases.filter { value(of: $0) != nil }.count
        }

        /// Goes to the next value, and from the last one back to any.
        mutating func change(_ option: Option) {
            func next<Choice: SettingChoice>(_ choice: inout Choice?) {
                let all = Array(Choice.allCases)
                let index = choice.flatMap(all.firstIndex).map { $0 + 1 } ?? 0
                choice = index < all.count ? all[index] : nil
            }

            func next(_ isOn: inout Bool?) {
                isOn = isOn == nil ? true : isOn == true ? false : nil
            }

            switch option {
            case .style: next(&style)
            case .movingPipes: next(&hasMovingPipes)
            case .speed: next(&speed)
            case .speedUp: next(&speedsUp)
            case .gap: next(&gap)
            case .spacing: next(&spacing)
            }
        }

        fileprivate var query: String {
            [
                ("physics", style?.rawValue),
                ("pipes", hasMovingPipes.map { $0 ? "moving" : "still" }),
                ("speed", speed?.rawValue),
                ("speed_up", speedsUp.map { $0 ? "on" : "off" }),
                ("gap", gap?.rawValue),
                ("spacing", spacing?.rawValue)
            ].compactMap { name, value in value.map { "&\(name)=\($0)" } }.joined()
        }
    }

    /// Stays the same until the app closes.
    var filter = Filter()
    var window = Window.all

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
        /// The id of a `Mode`.
        let mode: String
    }

    struct Ranking: Decodable {
        let entries: [Entry]
        let you: Entry?
    }

    /// Everyone once, with the best score that fits the filter.
    func ranking() async throws -> Ranking {
        try decode(
            await send("GET", "/v1/scores?window=\(window.rawValue)&limit=100\(filter.query)")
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
        // `cleanName` found nothing wrong with how it's written.
        case "bad_name": throw Failure.nameNotAllowed
        case "bad_code": throw Failure.badCode
        case "too_many_devices": throw Failure.tooManyDevices
        case "refused", "round_gone": throw Failure.refused
        default: throw status == 429 || status >= 500 ? Failure.unavailable : Failure.other
        }
    }
}
