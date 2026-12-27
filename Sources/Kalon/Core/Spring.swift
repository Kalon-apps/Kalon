import Foundation

/// One number on its way to a goal as a damped spring, worked out ahead of time: where it is and how fast at any moment.
/// Because it can say how fast, a movement that is caught halfway goes on without a jolt.
struct Spring {
    let goal: Double, away: Double, speed: Double, rate: Double, damping: Double

    /// `response` is the time of one swing in seconds, as Apple counts it. `damping` 1 never passes the goal, less than 1 swings past it.
    init(from: Double, speed: Double = 0, to: Double, response: Double, damping: Double = 1) {
        goal = to
        away = from - to
        self.speed = speed
        self.damping = damping
        var rate = 2 * Double.pi / max(response, 0.001)
        // Caught while it rushes at a goal close by, a soft spring would sail past it. A stiffer one stops it there, at the same speed now.
        if damping >= 1, away * speed < 0, abs(speed) > rate * abs(away) { rate = min(abs(speed / away), 4 * rate) }
        self.rate = rate
    }
    func at(_ time: Double) -> (value: Double, speed: Double) {
        let t = max(0, time)
        guard damping < 1 else {
            let pull = speed + rate * away
            let fade = exp(-rate * t)
            return (goal + (away + pull * t) * fade, (speed - rate * pull * t) * fade)
        }
        let swing = rate * (1 - damping * damping).squareRoot()
        let other = (speed + damping * rate * away) / swing
        let fade = exp(-damping * rate * t)
        let c = cos(swing * t), s = sin(swing * t)
        return (goal + (away * c + other * s) * fade, (speed * c - (damping * rate * other + swing * away) * s) * fade)
    }
    /// Whether from here on it stays within `near` of the goal, as far as the eye can tell.
    func rests(_ time: Double, within near: Double) -> Bool {
        let now = at(time)
        return abs(now.value - goal) < near && abs(now.speed) / rate < near
    }
}
