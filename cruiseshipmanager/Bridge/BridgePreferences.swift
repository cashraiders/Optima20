import AVFAudio
import Foundation

/// A short two-partial ship bell. The audio session keeps the system's default silent-mode behavior.
actor WakeChime {
    static let shared = WakeChime()
    private var player: AVAudioPlayer?

    func play() {
        // Session activation can take a lock. Initialize and start playback on this actor.
        if player == nil { player = try? AVAudioPlayer(data: Self.bell()) }
        guard let player else { return }
        player.currentTime = 0
        player.play()
    }

    /// Mono 16-bit PCM in a RIFF container, prepared once on the first opted-in event.
    static func bell() -> Data {
        let rate = 22050
        let count = rate / 3
        var bytes = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { bytes.append(contentsOf: $0) }
        }
        append(UInt32(36 + count * 2))
        bytes.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        bytes.append(contentsOf: "data".utf8)
        append(UInt32(count * 2))
        for sample in 0..<count {
            let time = Double(sample) / Double(rate)
            let phase = Double.pi * 2 * time
            let tone = sin(784 * phase) + 0.28 * sin(1_617 * phase)
            let envelope = min(1, time * 220) * exp(-16 * time) * min(1, Double(count - sample) / 64)
            append(Int16(8_000 * tone * envelope))
        }
        return bytes
    }
}

enum WakePublication {
    static let privacy = URL(string: "https://www.privacypolicies.com/live/cdcdd164-baa3-4567-99c5-08342a10a9ee")!
    static let support = privacy
}
