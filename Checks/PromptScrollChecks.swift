import Foundation

@main struct PromptScrollChecks {
    static func main() {
        func check(_ value: Bool, _ message: String) { precondition(value, message) }
        for fps in [30, 60, 120] {
            var motion = PromptScrollMotion()
            for frame in 0...(fps * 60) {
                _ = motion.advance(timestamp: Double(frame) / Double(fps), wordsPerMinute: 10, words: 100, distance: 300)
            }
            check(abs(motion.offset - 30) < 0.0001, "10 WPM must move 30 points in a minute at \(fps) Hz")
        }
        var motion = PromptScrollMotion()
        for i in 0...120 { _ = motion.advance(timestamp: Double(i) / 120, wordsPerMinute: 10, words: 100, distance: 300) }
        check(motion.offset > 0.49 && motion.offset < 0.51, "Subpixel progress must accumulate")
        let paused = motion.offset
        motion.reset(to: paused)
        _ = motion.advance(timestamp: 200, wordsPerMinute: 10, words: 100, distance: 300)
        check(motion.offset == paused, "Resume must not catch up paused time")
        _ = motion.advance(timestamp: 200.1, wordsPerMinute: 20, words: 100, distance: 300)
        check(abs(motion.offset - paused - 0.1) < 0.0001, "Live pace change")
        motion.reset(to: 100)
        _ = motion.advance(timestamp: 201, wordsPerMinute: 10, words: 100, distance: 300)
        check(motion.offset == 100, "Manual reposition resets timing")
        motion.reset(to: 299.99)
        _ = motion.advance(timestamp: 0, wordsPerMinute: 260, words: 1, distance: 300)
        _ = motion.advance(timestamp: 0.1, wordsPerMinute: 260, words: 1, distance: 300)
        check(motion.offset == 300, "Finish clamps to script end")
        motion.reset()
        check(motion.offset == 0, "Restart clears progress")
        _ = motion.advance(timestamp: 0, wordsPerMinute: 10, words: 0, distance: 0)
        check(motion.offset.isFinite, "Empty layout stays finite")
        print("PASS: slow subpixel motion at 30/60/120 Hz, pause/resume, pace changes, manual reposition, end and restart")
    }
}
