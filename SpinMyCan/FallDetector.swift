// FallDetector.swift
// Notices that the motorcycle has gone down: it was moving, then it lies on its side and no
// longer moves. What happens next (countdown, alarm) is FallAlarm.swift.
// EXPERIMENTAL, off by default: tried on made-up data only.

import Foundation

struct FallDetector {
    static let lyingDeg = 62.0              // further than any corner on this bike (records are about 45–50°)
    static let lyingFor: TimeInterval = 1.5
    static let movedWithin: TimeInterval = 10
    static let rollingKmh = 12.0

    private var lyingSince: TimeInterval?
    private var movingAt: TimeInterval = -.infinity
    private var armed = true

    /// `lean` = degrees from vertical, whatever the side. Returns true once per fall.
    mutating func feed(lean: Double, speedKmh: Double, at t: TimeInterval) -> Bool {
        let down = abs(lean) >= Self.lyingDeg
        if speedKmh >= Self.rollingKmh, !down { movingAt = t; armed = true }
        guard down else { lyingSince = nil; return false }
        let since = lyingSince ?? t
        lyingSince = since
        guard armed, t - since >= Self.lyingFor, since - movingAt <= Self.movedWithin, speedKmh < 25 else { return false }
        armed = false                       // one alarm per fall; riding again arms it
        return true
    }
}

/// Countdown and alarm, without the sound and the screen.
struct FallCountdown: Equatable {
    static let seconds = 30.0
    enum Phase: Equatable { case counting(Int), alarm, cancelled }
    var startedAt: TimeInterval
    private(set) var cancelled = false
    private var ridingSince: TimeInterval?

    init(startedAt: TimeInterval) { self.startedAt = startedAt }

    mutating func cancel() { cancelled = true }

    /// Riding on for 4 s means nothing happened.
    mutating func feed(speedKmh: Double, lean: Double, at t: TimeInterval) {
        guard speedKmh > 20, abs(lean) < 50 else { ridingSince = nil; return }
        let s = ridingSince ?? t
        ridingSince = s
        if t - s >= 4 { cancelled = true }
    }

    func phase(at t: TimeInterval) -> Phase {
        if cancelled { return .cancelled }
        let left = Self.seconds - (t - startedAt)
        return left > 0 ? .counting(Int(left.rounded(.up))) : .alarm
    }
}
