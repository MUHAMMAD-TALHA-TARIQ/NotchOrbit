import AppKit

/// A countdown: set a length, start, pause, resume, reset. Pure state; the caller
/// passes the time in, so nothing here ticks.
struct CountdownTimer: Equatable {
    enum Phase: Equatable {
        case idle
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    static let durationRange: ClosedRange<TimeInterval> = 60 ... 180 * 60
    /// One-click lengths, in minutes.
    static let presets = [1, 5, 10, 15, 25, 45, 60]

    private(set) var duration: TimeInterval = 25 * 60
    private(set) var phase: Phase = .idle

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .idle:                  return duration
        case .running(let endsAt):   return max(0, endsAt.timeIntervalSince(now))
        case .paused(let remaining): return remaining
        case .finished:              return 0
        }
    }

    /// Share of the countdown still to go, 1 (untouched) down to 0 (finished).
    func fractionLeft(at now: Date) -> Double {
        duration > 0 ? min(1, max(0, remaining(at: now) / duration)) : 0
    }

    /// A new length stops whatever was counting.
    mutating func setDuration(_ seconds: TimeInterval) {
        duration = min(Self.durationRange.upperBound, max(Self.durationRange.lowerBound, seconds))
        phase = .idle
    }

    /// Starts from the full length, or carries on from where it was paused.
    mutating func start(at now: Date) {
        switch phase {
        case .running:               return
        case .paused(let remaining): phase = .running(endsAt: now.addingTimeInterval(remaining))
        case .idle, .finished:       phase = .running(endsAt: now.addingTimeInterval(duration))
        }
    }

    mutating func pause(at now: Date) {
        guard isRunning else { return }
        phase = .paused(remaining: remaining(at: now))
    }

    mutating func reset() { phase = .idle }

    /// Moves a running countdown that has reached zero to `finished`. True when it just did.
    mutating func finishIfDue(at now: Date) -> Bool {
        guard isRunning, remaining(at: now) <= 0 else { return false }
        phase = .finished
        return true
    }

    /// "24:59", or "1:05:00" from an hour up. Rounds up, so the last second shows as 0:01.
    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.up))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The one countdown behind the panel's Timer tab. It keeps running while the panel is
/// closed and chimes when it ends. Main thread only.
final class TimerCenter {
    static let shared = TimerCenter()
    /// The countdown was started, paused, reset, given a new length, or finished.
    static let didChange = Notification.Name("NotchOrbit.timerDidChange")
    /// The countdown reached zero.
    static let didFinish = Notification.Name("NotchOrbit.timerDidFinish")

    private(set) var timer = CountdownTimer()
    private var finishTimer: Timer?
    private var chimes: [Timer] = []

    private init() {
        // A sleeping Mac holds `Timer`s back; the end time is a wall-clock date.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                          queue: .main) { [weak self] _ in self?.schedule() }
    }

    func start() { timer.start(at: Date()); changed() }
    func pause() { timer.pause(at: Date()); changed() }
    func reset() { timer.reset(); changed() }
    func setDuration(_ seconds: TimeInterval) { timer.setDuration(seconds); changed() }

    private func changed() {
        chimes.forEach { $0.invalidate() }
        chimes = []
        schedule()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func schedule() {
        finishTimer?.invalidate()
        finishTimer = nil
        guard timer.isRunning else { return }
        let now = Date()
        if timer.finishIfDue(at: now) {
            finished()
            return
        }
        finishTimer = Timer.scheduledTimer(withTimeInterval: timer.remaining(at: now), repeats: false) { [weak self] _ in
            self?.schedule()
        }
    }

    private func finished() {
        // Three chimes, so it is heard with the panel closed.
        chimes = (0 ..< 3).map { i in
            Timer.scheduledTimer(withTimeInterval: Double(i) * 0.9, repeats: false) { _ in NSSound(named: "Glass")?.play() }
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
        NotificationCenter.default.post(name: Self.didFinish, object: self)
    }
}
