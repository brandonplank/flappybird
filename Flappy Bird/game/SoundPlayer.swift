//
//  SoundPlayer.swift
//  Flappy Bird
//

import AVFoundation

/// Plays the sounds of themes that were downloaded. SpriteKit only plays files
/// that come with the app.
final class SoundPlayer {

    private static let longest: TimeInterval = 10
    /// How often a sound can overlap itself.
    private static let copies = 3

    /// Starting a sound can take longer than a frame.
    private let queue = DispatchQueue(label: "sounds", qos: .userInteractive)
    private var players = [ThemeSound: [AVAudioPlayer]]()

    init() {
        for sound in ThemeSound.allCases {
            guard let file = Theme.soundFile(sound) else {
                continue
            }

            players[sound] = (0..<Self.copies).compactMap { _ in
                let player = try? AVAudioPlayer(contentsOf: file)
                player?.prepareToPlay()
                return player
            }
        }

        #if os(watchOS)
        // The other apps do this when they start.
        if !players.isEmpty {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
        }
        #endif
    }

    /// Returns false if the theme doesn't have the sound.
    func play(_ sound: ThemeSound) -> Bool {
        guard let players = players[sound], !players.isEmpty else {
            return false
        }

        queue.async {
            (players.first { !$0.isPlaying } ?? players[0]).play()
        }

        return true
    }

    static func canPlay(_ file: URL) -> Bool {
        guard let player = try? AVAudioPlayer(contentsOf: file) else {
            return false
        }

        return player.duration > 0 && player.duration <= longest
    }
}
