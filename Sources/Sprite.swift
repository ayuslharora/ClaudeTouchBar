import AppKit

enum Mood { case idle, thinking, reading, working, alert, done, sleepy }

/// Picks the mascot picture for a mood. All art comes from `Custom`.
enum Sprite {
    /// How high a single still picture hops (0...2) on a given beat.
    private static func lift(_ mood: Mood, _ t: Int) -> Int {
        switch mood {
        case .idle, .done: return [0, 1, 2, 2, 1, 0, 0, 0][t % 8]
        case .alert: return [0, 2][t % 2]
        case .thinking: return [0, 0, 1, 1][(t / 2) % 4]
        case .sleepy: return (t / 6) % 2
        case .working, .reading: return 0
        }
    }

    /// nil when there is no art in the mascot folder: the bar then shows text only.
    static func image(mood: Mood, tick t: Int) -> NSImage? {
        Custom.image(mood: mood, tick: t, lift: lift(mood, t))
    }
}
