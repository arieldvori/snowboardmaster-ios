import Foundation

enum Discipline: String, Codable, CaseIterable, Identifiable {
    case SNOWBOARD
    case SKI

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .SNOWBOARD: return "Snowboard"
        case .SKI: return "Ski"
        }
    }
}

enum UnitSystem: String, Codable, CaseIterable, Identifiable {
    case METRIC
    case IMPERIAL

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .METRIC: return "Metric (km/h, m)"
        case .IMPERIAL: return "Imperial (mph, ft)"
        }
    }
}

enum SegmentType: String, Codable, CaseIterable {
    case RUN
    case LIFT
    case HIKE
    case IDLE
}

enum PisteDifficulty: String, Codable, CaseIterable {
    case NOVICE
    case EASY
    case INTERMEDIATE
    case ADVANCED
    case FREERIDE
    case UNKNOWN

    var label: String {
        switch self {
        case .NOVICE: return "Green"
        case .EASY: return "Blue"
        case .INTERMEDIATE: return "Red"
        case .ADVANCED: return "Black"
        case .FREERIDE: return "Freeride"
        case .UNKNOWN: return "Trail"
        }
    }

    static func fromTag(_ raw: String?) -> PisteDifficulty {
        switch raw?.lowercased() {
        case "novice", "green": return .NOVICE
        case "easy", "blue": return .EASY
        case "intermediate", "red": return .INTERMEDIATE
        case "advanced", "expert", "black": return .ADVANCED
        case "freeride", "extreme", "offpiste": return .FREERIDE
        default: return .UNKNOWN
        }
    }
}

enum TerrainLayerMode: String, Codable, CaseIterable, Identifiable {
    case ALPINE_TOPO
    case SLOPE_ANGLE
    case ASPECT
    case SUN_SHADE
    case SATELLITE

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ALPINE_TOPO: return "Alpine Topo"
        case .SLOPE_ANGLE: return "Slope Angle"
        case .ASPECT: return "Aspect"
        case .SUN_SHADE: return "Sun & Shade"
        case .SATELLITE: return "Satellite"
        }
    }
}

struct TrackPoint: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var sessionId: Int64 = 0
    var timestampMs: Int64
    var lat: Double
    var lon: Double
    var rawGpsAltM: Double
    var fusedAltM: Double
    var speedMps: Float
    var bearingDeg: Float
    var accuracyM: Float
    var slopeDeg: Float = 0
    var gForce: Float = 1.0
    var segmentType: SegmentType = .IDLE
}

struct JumpEvent: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var sessionId: Int64 = 0
    var segmentId: Int64 = 0
    var timestampMs: Int64
    var lat: Double
    var lon: Double
    var airtimeSec: Float
    var estimatedHeightM: Float
    var estimatedDistanceM: Float
    var takeoffSpeedKmh: Float
}

struct ImpactEvent: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var sessionId: Int64 = 0
    var timestampMs: Int64
    var lat: Double
    var lon: Double
    var peakG: Float
}

struct Segment: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var sessionId: Int64 = 0
    var indexInSession: Int
    var type: SegmentType
    var startTimeMs: Int64
    var endTimeMs: Int64
    var durationSec: Int64
    var distanceM: Double
    var verticalDropM: Double
    var verticalClimbM: Double
    var maxSpeedKmh: Float
    var avgSpeedKmh: Float
    var maxSlopeDeg: Float
    var avgSlopeDeg: Float
    var maxGForce: Float
    var jumpCount: Int
    var matchedFeatureName: String
    var matchedDifficulty: PisteDifficulty = .UNKNOWN
    var matchedSector: String = "Gudauri"
    var offPistePercent: Float = 0
}

struct Session: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var title: String
    var startTimeMs: Int64
    var endTimeMs: Int64
    var durationSec: Int64
    var ridingTimeSec: Int64
    var liftTimeSec: Int64
    var hikeTimeSec: Int64
    var idleTimeSec: Int64
    var runCount: Int
    var liftCount: Int
    var totalDistanceM: Double
    var ridingDistanceM: Double
    var verticalDropM: Double
    var verticalClimbM: Double
    var maxSpeedKmh: Float
    var avgRidingSpeedKmh: Float
    var maxAltitudeM: Double
    var minAltitudeM: Double
    var maxSlopeDeg: Float
    var maxGForce: Float
    var jumpCount: Int
    var impactCount: Int
    var offPistePercent: Float
    var discipline: Discipline = .SNOWBOARD
    var gearId: Int64? = nil
    var gearName: String? = nil
    var notes: String = ""
    var isSimulated: Bool = false
    var isFavorite: Bool = false
}

struct GearItem: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var name: String
    var discipline: Discipline
    var lengthCm: Int
    var stanceOrFlex: String = ""
    var isDefault: Bool = false
}

struct RouteWaypoint: Codable, Equatable {
    var lat: Double
    var lon: Double
    var ele: Int
}

struct RouteDraftUpdate: Codable, Equatable {
    var waypoints: [RouteWaypoint] = []
    var distanceM: Double = 0.0
    var verticalChangeM: Double = 0.0
    var maxSlopeDeg: Float = 0.0
}

struct PlannedRoute: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var name: String
    var createdAtMs: Int64
    var waypointsJson: String
    var distanceM: Double
    var verticalChangeM: Double
    var maxSlopeDeg: Float
    var sector: String = "Gudauri"
}

struct SessionDetails: Codable, Equatable {
    var session: Session
    var segments: [Segment]
    var points: [TrackPoint]
    var jumps: [JumpEvent]
    var impacts: [ImpactEvent]
}

struct PersonalRecords: Equatable {
    var topSpeedKmh: Float = 0
    var topSpeedSessionTitle: String = ""
    var biggestVerticalDayM: Double = 0
    var longestRunM: Double = 0
    var biggestJumpAirtimeSec: Float = 0
    var peakGForce: Float = 1.0
    var mostRunsDay: Int = 0
    var totalLifetimeVerticalM: Double = 0
    var totalLifetimeDistanceM: Double = 0
    var totalSessions: Int = 0
    var totalRuns: Int = 0
}

enum ChecklistCategory: String, Codable, CaseIterable, Identifiable {
    case RIDING_GEAR
    case CLOTHING
    case SAFETY_TECH
    case TRAVEL

    var id: String { rawValue }
    var hebrewTitle: String {
        switch self {
        case .RIDING_GEAR: return "ציוד גלישה"
        case .CLOTHING: return "ביגוד ושכבות"
        case .SAFETY_TECH: return "מיגון וטכנולוגיה"
        case .TRAVEL: return "נסיעה ואתר"
        }
    }
}

struct ChecklistItem: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var title: String
    var category: ChecklistCategory
    var isChecked: Bool = false
    var isCustom: Bool = false
}

struct SavedPlace: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var name: String
    var note: String = ""
    var lat: Double
    var lon: Double
    var iconType: String = "PIN"
    var createdAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
}

struct GeoPoint3D: Codable, Equatable {
    var lat: Double
    var lon: Double
    var elevationM: Double
}

struct ResortPiste: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var difficulty: PisteDifficulty
    var pisteType: String
    var sector: String
    var minElevM: Int
    var maxElevM: Int
    var coordinates: [GeoPoint3D]
}

struct ResortLift: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var aerialwayType: String
    var sector: String
    var minElevM: Int
    var maxElevM: Int
    var coordinates: [GeoPoint3D]
}

struct ResortPeak: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var elevationM: Int
    var sector: String
    var lat: Double
    var lon: Double
}

struct GudauriSectorCenter: Identifiable, Equatable {
    var id: String
    var name: String
    var lat: Double
    var lon: Double
    var zoom: Double
    var pitch: Double
    var bearing: Double
}

enum GudauriSectors {
    static let all: [GudauriSectorCenter] = [
        GudauriSectorCenter(id: "all", name: "All Resort", lat: 42.490, lon: 44.488, zoom: 12.6, pitch: 58.0, bearing: -15.0),
        GudauriSectorCenter(id: "new_gudauri", name: "New Gudauri", lat: 42.478, lon: 44.496, zoom: 14.2, pitch: 60.0, bearing: 15.0),
        GudauriSectorCenter(id: "soliko", name: "Soliko", lat: 42.477, lon: 44.482, zoom: 14.0, pitch: 62.0, bearing: 25.0),
        GudauriSectorCenter(id: "kudebi", name: "Kudebi", lat: 42.494, lon: 44.502, zoom: 14.0, pitch: 64.0, bearing: -25.0),
        GudauriSectorCenter(id: "sadzele", name: "Sadzele", lat: 42.503, lon: 44.492, zoom: 14.0, pitch: 65.0, bearing: -40.0),
        GudauriSectorCenter(id: "kobi", name: "Kobi", lat: 42.519, lon: 44.477, zoom: 13.6, pitch: 62.0, bearing: 160.0)
    ]
}

struct DailySnowDay: Codable, Equatable, Identifiable {
    var id: String { dateIso }
    var dateIso: String
    var tempMinC: Double
    var tempMaxC: Double
    var snowfallCm: Double
    var maxWindGustKmh: Double
    var weatherCode: Int
}

struct AltitudeWeather: Codable, Equatable, Identifiable {
    var id: String { bandName }
    var bandName: String
    var elevationM: Int
    var tempC: Double
    var apparentTempC: Double
    var windSpeedKmh: Double
    var windGustKmh: Double
    var windDirDeg: Int
    var snowDepthCm: Double
    var freshSnow24hCm: Double
    var freshSnow72hCm: Double
    var freezingLevelM: Int
    var weatherCode: Int
    var conditionLabel: String
    var dailyForecast: [DailySnowDay]
}

enum WindHoldRisk: String, Codable {
    case LOW
    case MODERATE
    case HIGH

    var label: String {
        switch self {
        case .LOW: return "Low Wind Risk"
        case .MODERATE: return "Moderate Wind — Upper Lifts Watch"
        case .HIGH: return "High Wind — Kudebi/Sadzele Hold Likely"
        }
    }
}

struct GudauriWeatherReport: Codable, Equatable {
    var fetchedAtMs: Int64
    var bands: [AltitudeWeather]
    var windHoldRisk: WindHoldRisk
    var isFromCache: Bool = false
}

enum LiftOperationalState: String, Codable {
    case OPEN
    case WIND_HOLD
    case CLOSED
    case UNKNOWN

    var label: String {
        switch self {
        case .OPEN: return "Open"
        case .WIND_HOLD: return "Wind Hold"
        case .CLOSED: return "Closed"
        case .UNKNOWN: return "Check Live"
        }
    }
}

struct LiftStatusItem: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String
    var sector: String
    var elevationRange: String
    var status: LiftOperationalState
    var note: String = ""
}

struct GudauriLiveStatus: Codable, Equatable {
    var fetchedAtMs: Int64
    var sourceLabel: String
    var lifts: [LiftStatusItem]
    var liveUrl: String = "https://gudauri.com/winter/lifts-today.html"
    var isFallback: Bool = false
}

struct WebcamItem: Identifiable, Equatable {
    var id: String
    var title: String
    var sector: String
    var elevationM: Int
    var streamOrPageUrl: String
    var description: String
}

enum GudauriWebcamsCatalog {
    static let items: [WebcamItem] = [
        WebcamItem(id: "soliko", title: "Soliko (MTA Official Cam)", sector: "Soliko", elevationM: 2700, streamOrPageUrl: "https://mta.ski/webcams/camera1.jpg", description: "Live MTA mountain camera at Soliko sector."),
        WebcamItem(id: "gudaura", title: "Gudaura G2 (MTA Official Cam)", sector: "Gudaura", elevationM: 2760, streamOrPageUrl: "https://mta.ski/webcams/camera2.jpg", description: "Live MTA upper gondola station & Snow Park view."),
        WebcamItem(id: "vitamin_mta", title: "Gudauri Vitamin (MTA Cam)", sector: "New Gudauri", elevationM: 2200, streamOrPageUrl: "https://mta.ski/webcams/camera6.jpg", description: "Live MTA camera near Vitamin / New Gudauri base."),
        WebcamItem(id: "kudebi_mta", title: "Kudebi Peak (MTA Official Cam)", sector: "Kudebi", elevationM: 3006, streamOrPageUrl: "https://mta.ski/webcams/camera9.jpg", description: "High alpine summit visibility and wind check at Kudebi."),
        WebcamItem(id: "gudauri_cams_portal", title: "All Webcams Portal (Gudauri.com)", sector: "All Resort", elevationM: 2200, streamOrPageUrl: "https://gudauri.com/winter/webcams-gudauri.html", description: "Complete Gudauri webcam directory & streams."),
        WebcamItem(id: "mta_cams_portal", title: "MTA Official Webcams Page", sector: "All Resort", elevationM: 2190, streamOrPageUrl: "https://mta.ski/en/webcams#gudauri-kobi", description: "Official Mountain Trails Agency Gudauri–Kobi cameras.")
    ]
}

struct UserPreferences: Codable, Equatable {
    var discipline: Discipline = .SNOWBOARD
    var unitSystem: UnitSystem = .METRIC
    var sunGlareLightMode: Bool = false
    var voiceCalloutsEnabled: Bool = true
    var onlineSatelliteEnabled: Bool = true
}

enum DefaultChecklistCatalog {
    static let seeds: [(String, ChecklistCategory)] = [
        ("סנובורד / סקי + ווקס וסכינים", .RIDING_GEAR),
        ("נעלי גלישה וביינדינגס (ברגים מחוזקים)", .RIDING_GEAR),
        ("קסדה", .RIDING_GEAR),
        ("גוגלס (+ עדשה לערפל / ראות נמוכה)", .RIDING_GEAR),
        ("מקלות סקי / סטומפ פאד / ליש", .RIDING_GEAR),
        ("תיק הטסה לבורד / סקי + מנעול", .RIDING_GEAR),
        ("מעיל ומכנסי גלישה אטומים למים", .CLOTHING),
        ("ביגוד תרמי (חולצה ומכנסיים)", .CLOTHING),
        ("שכבת ביניים (פליז / מעיל פוך דק)", .CLOTHING),
        ("כפפות גלישה מבודדות (+ כפפות ליינר דקות)", .CLOTHING),
        ("חם־צוואר / בלקלאווה", .CLOTHING),
        ("גרבי גלישה מרינו (2–3 זוגות)", .CLOTHING),
        ("מגני שורש כף יד / מכנס מיגון / מגן גב", .SAFETY_TECH),
        ("מטען נייד (גיבוי לסוללה בקור)", .SAFETY_TECH),
        ("כבל טעינה לטלפון + מתאם לחשמל", .SAFETY_TECH),
        ("קרם הגנה לפנים ושפתון עם מקדם הגנה", .SAFETY_TECH),
        ("מצלמת אקסטרים + סוללות ספייר", .SAFETY_TECH),
        ("שקיות חימום לידיים ולרגליים", .SAFETY_TECH),
        ("דרכון + ביטוח נסיעות וסקי אקסטרים", .TRAVEL),
        ("סקי־פס / כרטיס מעליות גודאורי", .TRAVEL),
        ("בקבוק מים / שלוקר + חטיפי אנרגיה", .TRAVEL),
        ("מברג כיס / מולטי־טול לביינדינגס", .TRAVEL)
    ]
}

enum TelemetryFormat {
    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, MMM d · HH:mm"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    private static let timeOnlyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func speedValue(_ kmh: Float, _ units: UnitSystem) -> String {
        let v = units == .METRIC ? kmh : kmh * 0.621371
        return String(format: "%.1f", v)
    }

    static func speedInt(_ kmh: Float, _ units: UnitSystem) -> String {
        let v = units == .METRIC ? kmh : kmh * 0.621371
        return "\(Int(v.rounded()))"
    }

    static func speedUnit(_ units: UnitSystem) -> String {
        units == .METRIC ? "km/h" : "mph"
    }

    static func altitude(_ meters: Double, _ units: UnitSystem) -> String {
        if units == .METRIC {
            return "\(Int(meters.rounded())) m"
        } else {
            return "\(Int((meters * 3.28084).rounded())) ft"
        }
    }

    static func distance(_ meters: Double, _ units: UnitSystem) -> String {
        if units == .METRIC {
            if meters >= 1000.0 {
                return String(format: "%.1f km", meters / 1000.0)
            } else {
                return "\(Int(meters.rounded())) m"
            }
        } else {
            let miles = meters / 1609.344
            if miles >= 0.2 {
                return String(format: "%.1f mi", miles)
            } else {
                return "\(Int((meters * 3.28084).rounded())) ft"
            }
        }
    }

    static func temp(_ celsius: Double, _ units: UnitSystem) -> String {
        if units == .METRIC {
            return "\(Int(celsius.rounded()))°C"
        } else {
            return "\(Int(((celsius * 9.0 / 5.0) + 32.0).rounded()))°F"
        }
    }

    static func snowDepth(_ cm: Double, _ units: UnitSystem) -> String {
        if units == .METRIC {
            return "\(Int(cm.rounded())) cm"
        } else {
            return String(format: "%.1f in", cm / 2.54)
        }
    }

    static func gForce(_ g: Float) -> String {
        let safe = g.isFinite ? g : 1.0
        return String(format: "%.2fg", safe)
    }

    static func duration(_ seconds: Int64) -> String {
        let safe = Int(max(0, seconds))
        let hrs = safe / 3600
        let mins = (safe % 3600) / 60
        let secs = safe % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        } else {
            return String(format: "%02d:%02d", mins, secs)
        }
    }

    static func dateTime(_ epochMs: Int64) -> String {
        dateTimeFormatter.string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000.0))
    }

    static func dayLabel(_ epochMs: Int64) -> String {
        dayFormatter.string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000.0))
    }

    static func timeOnly(_ epochMs: Int64) -> String {
        timeOnlyFormatter.string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000.0))
    }
}
