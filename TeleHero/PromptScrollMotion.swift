import Foundation

/// Keeps subpixel progress even when UIKit rounds the displayed scroll position.
nonisolated struct PromptScrollMotion {
    private(set) var offset = 0.0
    private var lastTimestamp: Double?

    mutating func reset(to offset: Double = 0) {
        self.offset = max(0, offset.isFinite ? offset : 0)
        lastTimestamp = nil
    }

    mutating func advance(timestamp: Double, wordsPerMinute: Double, words: Int, distance: Double) -> Double {
        guard timestamp.isFinite, distance.isFinite, distance > 0 else { return offset }
        defer { lastTimestamp = timestamp }
        guard let previous = lastTimestamp else { return offset }
        // Don't jump through unread text after a stalled frame or an interruption.
        let seconds = min(0.1, max(0, timestamp - previous))
        let pace = wordsPerMinute.isFinite ? max(1, wordsPerMinute) : 1
        let pointsPerSecond = distance / Double(max(1, words)) * pace / 60
        offset = min(distance, offset + pointsPerSecond * seconds)
        return offset
    }
}
