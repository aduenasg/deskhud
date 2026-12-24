import Foundation
import SwiftUI

struct StravaActivity: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let sport_type: String?
    let type: String?
    let distance: Double            // m
    let moving_time: Int            // s
    let total_elevation_gain: Double
    let start_date: String          // ISO 8601 UTC
    let average_speed: Double?      // m/s

    var sport: String { sport_type ?? type ?? "Workout" }
    var date: Date { Self.iso.date(from: start_date) ?? .distantPast }
    private static let iso = ISO8601DateFormatter()
    var kind: SportKind { SportKind(sport) }
}

/// Year totals computed from the activities (not from /athletes/{id}/stats,
/// which only counts activities visible to "Everyone" and drifts from what Strava shows).
struct YearTotals: Equatable {
    var runKm = 0.0
    var rideKm = 0.0
    var swimKm = 0.0

    init(runKm: Double = 0, rideKm: Double = 0, swimKm: Double = 0) {
        self.runKm = runKm; self.rideKm = rideKm; self.swimKm = swimKm
    }

    init(_ acts: [StravaActivity]) {
        for a in acts {
            switch a.kind {
            case .run: runKm += a.distance / 1000
            case .ride: rideKm += a.distance / 1000
            case .swim: swimKm += a.distance / 1000
            default: break
            }
        }
    }
}

struct StravaTokenResponse: Codable {
    let access_token: String
    let refresh_token: String
    let expires_at: Int
    let athlete: Athlete?
    struct Athlete: Codable { let id: Int; let firstname: String? }
}

/// Sport family → icon and color.
enum SportKind: Equatable {
    case run, ride, swim, walk, strength, other

    init(_ s: String) {
        switch s {
        case "Run", "TrailRun", "VirtualRun": self = .run
        case "Ride", "VirtualRide", "MountainBikeRide", "GravelRide", "EBikeRide", "EMountainBikeRide": self = .ride
        case "Swim": self = .swim
        case "Walk", "Hike": self = .walk
        case "WeightTraining", "Workout", "Crossfit", "HighIntensityIntervalTraining", "Yoga", "Pilates": self = .strength
        default: self = .other
        }
    }

    /// Charts use only 3 sport colors (the ones that stay distinct, including with color blindness);
    /// everything else is grouped as "Other".
    var name: String {
        switch self {
        case .run: L("Run", "Carrera")
        case .strength: L("Strength", "Fuerza")
        case .swim: L("Swim", "Natación")
        default: L("Other", "Otros")
        }
    }

    var icon: String {
        switch self {
        case .run: "figure.run"
        case .ride: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .walk: "figure.hiking"
        case .strength: "dumbbell.fill"
        case .other: "figure.mixed.cardio"
        }
    }

    var color: Color {
        switch self {
        case .run: Neon.orange
        case .strength: Neon.blue
        case .swim: Neon.cyan
        default: ChartInk.secondary
        }
    }
}
