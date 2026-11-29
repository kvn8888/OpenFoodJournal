// OpenFoodJournal — momentum landing for shared-element photo flights
// AGPL-3.0 License
//
// Pure, deterministic motion for the Lightbox scan review's "Ask Assistant"
// handoff. A photo leaves its review frame on the measured send path
// (`AssistantSendPath`: X leads, Y lags) and, a quarter of the way through
// that reference, hands its *current position and velocity* to two physical
// springs: a fast critically damped horizontal spring and a slower
// underdamped vertical spring. Any rebound is therefore the photo's own
// momentum carrying it through the destination — there is no appended bounce,
// pulse, or stop-then-wobble. Nothing here touches UIKit state.

import CoreGraphics
import Foundation

// MARK: - Spring

/// Analytic unit-mass damped harmonic oscillator pulling toward `1`.
///
/// `response` is the undamped period in seconds (SwiftUI's definition) and
/// `dampingRatio` is ζ: `1` is critical, `< 1` overshoots, `> 1` is overdamped.
/// The state carries the incoming velocity, so nothing special happens when
/// the value crosses its destination.
nonisolated struct DampedSpring: Equatable, Sendable {
    struct State: Equatable, Sendable {
        var position: Double
        var velocity: Double
    }

    let response: Double
    let dampingRatio: Double

    var angularFrequency: Double { 2 * .pi / response }

    func state(from start: State, after time: Double) -> State {
        let t = max(0, time)
        let w = angularFrequency
        let a = start.position - 1
        let v = start.velocity

        if abs(dampingRatio - 1) < 1e-9 {
            let b = v + w * a
            let e = exp(-w * t)
            let u = a + b * t
            return State(position: 1 + e * u, velocity: e * (b - w * u))
        }

        if dampingRatio < 1 {
            let decay = dampingRatio * w
            let damped = w * (1 - dampingRatio * dampingRatio).squareRoot()
            let b = (v + decay * a) / damped
            let e = exp(-decay * t)
            let c = cos(damped * t)
            let s = sin(damped * t)
            let u = a * c + b * s
            return State(
                position: 1 + e * u,
                velocity: e * (-a * damped * s + b * damped * c - decay * u)
            )
        }

        let root = (dampingRatio * dampingRatio - 1).squareRoot()
        let r1 = -w * (dampingRatio - root)
        let r2 = -w * (dampingRatio + root)
        let c1 = (v - r2 * a) / (r1 - r2)
        let c2 = a - c1
        let e1 = exp(r1 * t)
        let e2 = exp(r2 * t)
        return State(position: 1 + c1 * e1 + c2 * e2, velocity: c1 * r1 * e1 + c2 * r2 * e2)
    }
}

// MARK: - Momentum landing

/// The default ("curve") Lightbox landing. Progress is normalized per axis:
/// `0` is the source frame and `1` the destination; the photo's dimensions,
/// crop and corner radius follow the leading horizontal channel and never
/// exceed the destination, so the only rebound is positional.
nonisolated enum AssistantMomentumLanding {
    struct Sample: Equatable, Sendable {
        var x: DampedSpring.State
        var y: DampedSpring.State
        /// Dimension/crop/radius progress, clamped to 0…1.
        var size: Double
    }

    /// The measured reference trajectory is replayed over this duration.
    static let referenceDuration: Double = AssistantSendPath.duration
    /// The springs take over at this fraction of the reference (125 ms).
    static let handoffFraction: Double = 0.25
    static var handoffTime: Double { referenceDuration * handoffFraction }

    /// Critical damping on the fast horizontal channel avoids a second
    /// sideways wobble; the slower vertical channel keeps its momentum.
    static let horizontalSpring = DampedSpring(response: 0.175, dampingRatio: 1)
    static let verticalSpring = DampedSpring(response: 0.40, dampingRatio: 0.77)

    /// Settled once both axes are within a fifth of a point of the target
    /// and slower than 3 pt/s; only that last fraction of a point snaps.
    static let positionTolerance: Double = 0.2
    static let velocityTolerance: Double = 3
    static let minimumSettleSearch: Double = 0.35
    static let settleSearchStep: Double = 0.004
    static let maximumDuration: Double = 1.4
    /// Keyframe density for the Core Animation flight.
    static let framesPerSecond: Double = 120

    /// Position and tangent of the reference path at the hand-off sample.
    /// The tangent is the slope of the segment that ends there, i.e. the
    /// velocity the photo is actually travelling with when the springs start.
    static let handoffState: (x: DampedSpring.State, y: DampedSpring.State) = {
        let samples = AssistantSendPath.samples
        let index = samples.firstIndex { abs($0.t - handoffFraction) < 1e-9 } ?? 8
        let a = samples[index - 1]
        let b = samples[index]
        let dt = (b.t - a.t) * referenceDuration
        return (
            DampedSpring.State(position: b.x, velocity: (b.x - a.x) / dt),
            DampedSpring.State(position: b.y, velocity: (b.y - a.y) / dt)
        )
    }()

    /// Normalized per-axis state at `time` seconds after launch.
    static func sample(at time: Double) -> Sample {
        guard time.isFinite else {
            return Sample(x: .init(position: 1, velocity: 0), y: .init(position: 1, velocity: 0), size: 1)
        }
        let t = max(0, time)
        if t < handoffTime {
            let u = t / referenceDuration
            let p = AssistantSendPath.progress(at: u)
            let slope = AssistantSendPath.slope(at: u)
            return Sample(
                x: .init(position: p.x, velocity: slope.x / referenceDuration),
                y: .init(position: p.y, velocity: slope.y / referenceDuration),
                size: max(p.x, p.y)
            )
        }
        let local = t - handoffTime
        let x = horizontalSpring.state(from: handoffState.x, after: local)
        let y = verticalSpring.state(from: handoffState.y, after: local)
        return Sample(x: x, y: y, size: min(max(x.position, 0), 1))
    }

    /// Lets the springs dictate their own settling time for this geometry.
    static func duration(from source: CGRect, to target: CGRect) -> Double {
        let spanX = max(
            abs(Double(target.midX - source.midX)),
            abs(Double(target.width - source.width)),
            abs(Double(target.height - source.height)),
            1
        )
        let spanY = max(abs(Double(target.midY - source.midY)), 1)
        let start = handoffTime + minimumSettleSearch
        let steps = Int(((maximumDuration - start) / settleSearchStep).rounded(.up))
        for step in 0...steps {
            let time = min(maximumDuration, start + Double(step) * settleSearchStep)
            let s = sample(at: time)
            if abs(1 - s.x.position) * spanX < positionTolerance,
               abs(1 - s.y.position) * spanY < positionTolerance,
               abs(s.x.velocity) * spanX < velocityTolerance,
               abs(s.y.velocity) * spanY < velocityTolerance {
                return time
            }
        }
        return maximumDuration
    }

    /// The travelling clip. Center X follows the horizontal channel, center
    /// Y the vertical channel; width, height (and therefore the aspect-fill
    /// crop) follow the clamped horizontal progress. The final frame is the
    /// destination exactly.
    static func frame(from source: CGRect, to target: CGRect, at time: Double, duration: Double) -> CGRect {
        guard time < duration else { return target }
        let s = sample(at: time)
        let width = lerp(source.width, target.width, s.size)
        let height = lerp(source.height, target.height, s.size)
        let centerX = lerp(source.midX, target.midX, s.x.position)
        let centerY = lerp(source.midY, target.midY, s.y.position)
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    static func cornerRadius(from source: CGFloat, to target: CGFloat, at time: Double, duration: Double) -> CGFloat {
        guard time < duration else { return target }
        return lerp(source, target, sample(at: time).size)
    }

    /// Evenly spaced key times covering `0…duration`, inclusive.
    static func keyTimes(duration: Double) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [0] }
        let count = max(2, Int((duration * framesPerSecond).rounded(.up)))
        return (0...count).map { duration * Double($0) / Double(count) }
    }

    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }
}
