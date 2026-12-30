//
//  ReplayFile.swift
//  Flappy Bird
//
//  Replays as files, to send to someone else. They are the same as the saved
//  ones, but anyone can make a file, so nothing in one can be trusted.
//

import Foundation

extension Replay {
    static let fileExtension = "flappyreplay"

    /// Hours of play. A saved round takes less than 1 KB per second.
    private static let largestFile = 20_000_000

    /// Points are always further apart than this, in seconds.
    private static let shortestPointGap = 0.05

    // MARK: Sharing

    /// Without what only matters on this device.
    func sharedData() throws -> Data {
        var copy = self
        copy.isFavorite = nil
        copy.isImported = nil

        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(copy)
    }

    /// Writes a copy to a temporary folder.
    func writeFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Flappy Bird \(score)")
            .appendingPathExtension(Self.fileExtension)
        try sharedData().write(to: url, options: .atomic)
        return url
    }

    // MARK: Importing

    /// Nil if it isn't a replay, is damaged, or comes from a newer version.
    init?(importing url: URL) {
        let isProtected = url.startAccessingSecurityScopedResource()

        defer {
            if isProtected {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= Self.largestFile,
              let data = try? Data(contentsOf: url) else {
            return nil
        }

        self.init(importing: data)
    }

    init?(importing data: Data) {
        guard data.count <= Self.largestFile,
              var replay = try? PropertyListDecoder().decode(Replay.self, from: data),
              replay.isPlausible,
              // Edited, if it has a proof that is wrong.
              replay.verdict != .impossible else {
            return nil
        }

        replay.isFavorite = false
        replay.isImported = true
        // Puts it at the top of the list, and not first in line to be replaced.
        replay.date = Date()
        self = replay
    }

    /// Whether playing it is safe, and the score is the one that it shows.
    var isPlausible: Bool {
        let start = startPipe ?? 0

        guard (0...995).contains(start),
              score == start + points.count,
              (0...1_000_000).contains(movingPipesStart ?? 0),
              frames.count % ReplayFrame.packedSize == 0,
              let duration = ReplayPlayer(self)?.duration,
              crashTime >= 0, crashTime <= duration + 1 else {
            return false
        }

        func isOrdered(_ times: [TimeInterval], gap: TimeInterval) -> Bool {
            // Comparisons with "not a number" are always false.
            times.allSatisfy { $0 >= 0 && $0 <= duration + 1 } &&
                zip(times, times.dropFirst()).allSatisfy { $1 - $0 >= gap }
        }

        return isOrdered(points, gap: Self.shortestPointGap) && isOrdered(flaps, gap: 0)
    }
}
