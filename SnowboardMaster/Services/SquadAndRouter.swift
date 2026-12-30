import Foundation

// MARK: - Squad Models

struct SquadProfile: Codable, Equatable {
    var deviceId: String = UUID().uuidString
    var displayName: String = ""
    var colorHex: String = "#F97316"
    var squadCode: String? = nil
    var squadName: String? = nil
    var sharingEnabled: Bool = true

    var isJoined: Bool {
        guard let code = squadCode else { return false }
        return !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct SquadMeetingSpot: Codable, Equatable {
    var name: String
    var note: String = ""
    var timeLabel: String = ""
    var lat: Double
    var lon: Double
    var setBy: String = ""
    var updatedAtMs: Int64 = 0
}

struct SquadMemberState: Codable, Identifiable, Equatable {
    var id: String { deviceId }
    var deviceId: String
    var displayName: String
    var colorHex: String = "#F97316"
    var sharingEnabled: Bool = true
    var lat: Double? = nil
    var lon: Double? = nil
    var altitudeM: Double? = nil
    var speedKmh: Float? = nil
    var segmentType: String? = nil
    var featureName: String? = nil
    var locationUpdatedAtMs: Int64? = nil
    var lastSeenAtMs: Int64 = 0
}

struct SquadDailyStat: Codable, Equatable {
    var deviceId: String
    var dayIso: String
    var verticalDropM: Double = 0
    var maxSpeedKmh: Float = 0
    var runCount: Int = 0
    var ridingDistanceM: Double = 0
    var biggestJumpAirtimeSec: Float = 0
}

struct SquadSnapshot: Equatable {
    var code: String
    var name: String
    var locationRequestedAtMs: Int64? = nil
    var meeting: SquadMeetingSpot? = nil
    var members: [SquadMemberState] = []
    var dailyStats: [SquadDailyStat] = []
}

enum SkiDifficultyPreference: String, Codable, CaseIterable, Identifiable {
    case EASY
    case INTERMEDIATE
    case ALL

    var id: String { rawValue }
    var shortLabel: String {
        switch self {
        case .EASY: return "Easy"
        case .INTERMEDIATE: return "Red"
        case .ALL: return "All"
        }
    }
    var label: String {
        switch self {
        case .EASY: return "Easy (Green/Blue)"
        case .INTERMEDIATE: return "Red (Up to Int.)"
        case .ALL: return "All Trails"
        }
    }
}

enum SkiRouteStepKind: String, Codable {
    case LIFT
    case PISTE
    case WALK
}

struct SkiRouteStep: Identifiable, Equatable {
    let id = UUID()
    let kind: SkiRouteStepKind
    let name: String
    let difficulty: PisteDifficulty
    let distanceM: Double
    let durationSec: Int
    let coords: [GeoPoint3D]
}

struct SkiNavigationRoute: Equatable {
    let destinationName: String
    let destinationLat: Double
    let destinationLon: Double
    let totalDistanceM: Double
    let totalDurationSec: Int
    let maxDifficultyUsed: SkiDifficultyPreference
    let steps: [SkiRouteStep]
    let relaxedWarning: String?
}

struct MeetingPreset: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let sector: String
    let lat: Double
    let lon: Double
}

enum GudauriMeetingPresets {
    static let all: [MeetingPreset] = [
        MeetingPreset(name: "New Gudauri Gondola Base", sector: "New Gudauri", lat: 42.4782, lon: 44.4961),
        MeetingPreset(name: "Vitamin Cafe", sector: "New Gudauri", lat: 42.4788, lon: 44.4955),
        MeetingPreset(name: "Pirveli Base", sector: "Pirveli", lat: 42.4696, lon: 44.4860),
        MeetingPreset(name: "Soliko Top", sector: "Soliko", lat: 42.4844, lon: 44.4875),
        MeetingPreset(name: "Gudaura Top", sector: "Gudaura", lat: 42.4855, lon: 44.4968),
        MeetingPreset(name: "Kudebi Peak", sector: "Kudebi", lat: 42.4938, lon: 44.5024),
        MeetingPreset(name: "Sadzele Peak", sector: "Sadzele", lat: 42.5028, lon: 44.4922),
        MeetingPreset(name: "Kobi Gondola", sector: "Kobi", lat: 42.5190, lon: 44.4770)
    ]
}

enum SquadColorPalette {
    static let swatches: [String] = [
        "#F97316", "#10B981", "#3B82F6", "#A855F7",
        "#EC4899", "#F59E0B", "#06B6D4", "#EF4444"
    ]
}

// MARK: - Offline Directed Ski Graph Router (Dijkstra)

final class GudauriSkiRouter {
    private struct GraphNode {
        let id: Int
        let lat: Double
        let lon: Double
        let ele: Double
        let isTerminal: Bool
        let featureId: String
    }

    private struct GraphEdge {
        let to: Int
        let kind: SkiRouteStepKind
        let name: String
        let difficulty: PisteDifficulty
        let distanceM: Double
        let weightSec: Double
        let coords: [GeoPoint3D]
    }

    private var nodes: [GraphNode] = []
    private var adjacency: [[GraphEdge]] = []

    init(resortRepository: GudauriResortRepository) {
        buildGraph(repo: resortRepository)
    }

    private func addNode(lat: Double, lon: Double, ele: Double, isTerminal: Bool, featureId: String) -> Int {
        let id = nodes.count
        nodes.append(GraphNode(id: id, lat: lat, lon: lon, ele: ele, isTerminal: isTerminal, featureId: featureId))
        adjacency.append([])
        return id
    }

    private func buildGraph(repo: GudauriResortRepository) {
        for piste in repo.pistes where piste.coordinates.count >= 2 {
            let raw = piste.coordinates
            let coords = raw.first!.elevationM >= raw.last!.elevationM ? raw : Array(raw.reversed())
            let spd = speedForDifficulty(piste.difficulty)

            var stepIds: [Int] = []
            stepIds.reserveCapacity(coords.count)
            for (idx, pt) in coords.enumerated() {
                let isTerm = (idx == 0 || idx == coords.count - 1)
                stepIds.append(addNode(lat: pt.lat, lon: pt.lon, ele: pt.elevationM, isTerminal: isTerm, featureId: "piste:\(piste.id)"))
            }

            for i in 0..<(coords.count - 1) {
                let a = coords[i]
                let b = coords[i + 1]
                let dist = max(1.0, GeoMath.haversineMeters(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon))
                let climbPenalty = (b.elevationM > a.elevationM + 8.0) ? (b.elevationM - a.elevationM) * 1.5 : 0.0
                let weight = (dist / spd) + climbPenalty
                adjacency[stepIds[i]].append(
                    GraphEdge(
                        to: stepIds[i + 1],
                        kind: .PISTE,
                        name: piste.name.isEmpty ? "Gudauri Piste" : piste.name,
                        difficulty: piste.difficulty,
                        distanceM: dist,
                        weightSec: weight,
                        coords: [a, b]
                    )
                )
            }
        }

        for lift in repo.lifts where lift.coordinates.count >= 2 {
            let raw = lift.coordinates
            let coords = raw.first!.elevationM <= raw.last!.elevationM ? raw : Array(raw.reversed())
            let first = coords.first!
            let last = coords.last!
            let bottomId = addNode(lat: first.lat, lon: first.lon, ele: first.elevationM, isTerminal: true, featureId: "lift:\(lift.id)")
            let topId = addNode(lat: last.lat, lon: last.lon, ele: last.elevationM, isTerminal: true, featureId: "lift:\(lift.id)")

            var totalDist = 0.0
            for i in 0..<(coords.count - 1) {
                totalDist += GeoMath.haversineMeters(lat1: coords[i].lat, lon1: coords[i].lon, lat2: coords[i + 1].lat, lon2: coords[i + 1].lon)
            }
            totalDist = max(10.0, totalDist)
            let liftSpeed: Double
            switch lift.aerialwayType.lowercased() {
            case "gondola", "cable_car": liftSpeed = 5.5
            case "chair_lift": liftSpeed = 3.8
            case "magic_carpet": liftSpeed = 1.1
            default: liftSpeed = 2.6
            }
            adjacency[bottomId].append(
                GraphEdge(
                    to: topId,
                    kind: .LIFT,
                    name: lift.name.isEmpty ? "Gudauri Lift" : lift.name,
                    difficulty: .UNKNOWN,
                    distanceM: totalDist,
                    weightSec: (totalDist / liftSpeed) + 90.0,
                    coords: coords
                )
            )
        }

        let n = nodes.count
        for i in 0..<n {
            let a = nodes[i]
            for j in (i + 1)..<n {
                let b = nodes[j]
                if a.featureId == b.featureId { continue }
                if abs(a.lat - b.lat) > 0.0018 || abs(a.lon - b.lon) > 0.0024 { continue }
                if abs(a.ele - b.ele) > 45.0 { continue }
                let maxDist = (a.isTerminal || b.isTerminal) ? 150.0 : 70.0
                let d = GeoMath.haversineMeters(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
                if d <= maxDist {
                    let w = (d / 1.1) + 15.0
                    let ga = GeoPoint3D(lat: a.lat, lon: a.lon, elevationM: a.ele)
                    let gb = GeoPoint3D(lat: b.lat, lon: b.lon, elevationM: b.ele)
                    adjacency[a.id].append(GraphEdge(to: b.id, kind: .WALK, name: "Transfer", difficulty: .UNKNOWN, distanceM: d, weightSec: w, coords: [ga, gb]))
                    adjacency[b.id].append(GraphEdge(to: a.id, kind: .WALK, name: "Transfer", difficulty: .UNKNOWN, distanceM: d, weightSec: w, coords: [gb, ga]))
                }
            }
        }
    }

    func findRoute(
        startLat: Double,
        startLon: Double,
        destLat: Double,
        destLon: Double,
        destinationName: String,
        maxDifficulty: SkiDifficultyPreference = .ALL,
        avoidLiftNames: Set<String> = []
    ) -> SkiNavigationRoute? {
        guard !nodes.isEmpty else { return nil }

        let directDist = GeoMath.haversineMeters(lat1: startLat, lon1: startLon, lat2: destLat, lon2: destLon)
        if directDist <= 90.0 {
            let walkStep = SkiRouteStep(
                kind: .WALK,
                name: "Walk to \(destinationName)",
                difficulty: .UNKNOWN,
                distanceM: directDist,
                durationSec: max(15, Int((directDist / 1.2).rounded())),
                coords: [GeoPoint3D(lat: startLat, lon: startLon, elevationM: 2200), GeoPoint3D(lat: destLat, lon: destLon, elevationM: 2200)]
            )
            return SkiNavigationRoute(
                destinationName: destinationName,
                destinationLat: destLat,
                destinationLon: destLon,
                totalDistanceM: directDist,
                totalDurationSec: walkStep.durationSec,
                maxDifficultyUsed: maxDifficulty,
                steps: [walkStep],
                relaxedWarning: nil
            )
        }

        let avoidList = avoidLiftNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }

        if let r = runDijkstra(startLat: startLat, startLon: startLon, destLat: destLat, destLon: destLon, destinationName: destinationName, maxDifficulty: maxDifficulty, avoidLiftSubstrings: avoidList) {
            return r
        }
        if !avoidList.isEmpty,
           let r = runDijkstra(startLat: startLat, startLon: startLon, destLat: destLat, destLon: destLon, destinationName: destinationName, maxDifficulty: maxDifficulty, avoidLiftSubstrings: []) {
            return SkiNavigationRoute(destinationName: r.destinationName, destinationLat: r.destinationLat, destinationLon: r.destinationLon, totalDistanceM: r.totalDistanceM, totalDurationSec: r.totalDurationSec, maxDifficultyUsed: r.maxDifficultyUsed, steps: r.steps, relaxedWarning: "Includes a closed/wind-hold lift — check status")
        }
        if maxDifficulty != .ALL,
           let r = runDijkstra(startLat: startLat, startLon: startLon, destLat: destLat, destLon: destLon, destinationName: destinationName, maxDifficulty: .ALL, avoidLiftSubstrings: []) {
            return SkiNavigationRoute(destinationName: r.destinationName, destinationLat: r.destinationLat, destinationLon: r.destinationLon, totalDistanceM: r.totalDistanceM, totalDurationSec: r.totalDurationSec, maxDifficultyUsed: r.maxDifficultyUsed, steps: r.steps, relaxedWarning: "No \(maxDifficulty.label) route found — showing all trails")
        }

        let fallback = SkiRouteStep(
            kind: .WALK,
            name: "Head toward \(destinationName)",
            difficulty: .UNKNOWN,
            distanceM: directDist,
            durationSec: max(60, Int((directDist / 2.2).rounded())),
            coords: [GeoPoint3D(lat: startLat, lon: startLon, elevationM: 2200), GeoPoint3D(lat: destLat, lon: destLon, elevationM: 2200)]
        )
        return SkiNavigationRoute(
            destinationName: destinationName,
            destinationLat: destLat,
            destinationLon: destLon,
            totalDistanceM: directDist,
            totalDurationSec: fallback.durationSec,
            maxDifficultyUsed: maxDifficulty,
            steps: [fallback],
            relaxedWarning: "Direct line shown — outside piste graph"
        )
    }

    private func runDijkstra(
        startLat: Double,
        startLon: Double,
        destLat: Double,
        destLon: Double,
        destinationName: String,
        maxDifficulty: SkiDifficultyPreference,
        avoidLiftSubstrings: [String]
    ) -> SkiNavigationRoute? {
        let baseCount = nodes.count
        let startId = baseCount
        let destId = baseCount + 1
        let total = baseCount + 2

        let startLinks = findAnchorNodes(lat: startLat, lon: startLon, maxRadiusM: 350.0, fallbackCount: 4)
        let destLinks = findAnchorNodes(lat: destLat, lon: destLon, maxRadiusM: 350.0, fallbackCount: 4)

        var distArr = [Double](repeating: .infinity, count: total)
        var prevNode = [Int](repeating: -1, count: total)
        var prevEdge = [GraphEdge?](repeating: nil, count: total)
        var visited = [Bool](repeating: false, count: total)

        var destSink: [Int: GraphEdge] = [:]
        for (nid, dM) in destLinks {
            let nd = nodes[nid]
            destSink[nid] = GraphEdge(to: destId, kind: .WALK, name: "Arrive at \(destinationName)", difficulty: .UNKNOWN, distanceM: dM, weightSec: dM / 1.2, coords: [GeoPoint3D(lat: nd.lat, lon: nd.lon, elevationM: nd.ele), GeoPoint3D(lat: destLat, lon: destLon, elevationM: nd.ele)])
        }

        distArr[startId] = 0
        for (nid, dM) in startLinks {
            let nd = nodes[nid]
            let w = dM / 1.2
            if w < distArr[nid] {
                distArr[nid] = w
                prevNode[nid] = startId
                prevEdge[nid] = GraphEdge(to: nid, kind: .WALK, name: "Start", difficulty: .UNKNOWN, distanceM: dM, weightSec: w, coords: [GeoPoint3D(lat: startLat, lon: startLon, elevationM: nd.ele), GeoPoint3D(lat: nd.lat, lon: nd.lon, elevationM: nd.ele)])
            }
        }

        // With ~1000 nodes in Gudauri, simple scan Dijkstra runs in < 2ms on iPhone with zero heap boilerplate
        for _ in 0..<total {
            var u = -1
            var best = Double.infinity
            for idx in 0..<total {
                if !visited[idx] && distArr[idx] < best {
                    best = distArr[idx]
                    u = idx
                }
            }
            if u == -1 || u == destId { break }
            visited[u] = true

            if let sink = destSink[u] {
                let nc = best + sink.weightSec
                if nc < distArr[destId] {
                    distArr[destId] = nc
                    prevNode[destId] = u
                    prevEdge[destId] = sink
                }
            }

            if u < baseCount {
                for edge in adjacency[u] where isAllowed(edge, maxDifficulty: maxDifficulty, avoidLifts: avoidLiftSubstrings) {
                    let nc = best + edge.weightSec
                    if nc < distArr[edge.to] {
                        distArr[edge.to] = nc
                        prevNode[edge.to] = u
                        prevEdge[edge.to] = edge
                    }
                }
            }
        }

        guard distArr[destId].isFinite else { return nil }

        var raw: [GraphEdge] = []
        var cur = destId
        while cur != startId && cur != -1 {
            guard let edge = prevEdge[cur] else { break }
            raw.append(edge)
            cur = prevNode[cur]
        }
        raw.reverse()
        guard !raw.isEmpty else { return nil }

        let steps = coalesce(raw)
        let totalDist = steps.map(\.distanceM).reduce(0, +)
        let totalSec = max(30, steps.map(\.durationSec).reduce(0, +))

        return SkiNavigationRoute(
            destinationName: destinationName,
            destinationLat: destLat,
            destinationLon: destLon,
            totalDistanceM: totalDist,
            totalDurationSec: totalSec,
            maxDifficultyUsed: maxDifficulty,
            steps: steps,
            relaxedWarning: nil
        )
    }

    private func isAllowed(_ edge: GraphEdge, maxDifficulty: SkiDifficultyPreference, avoidLifts: [String]) -> Bool {
        switch edge.kind {
        case .WALK:
            return true
        case .LIFT:
            guard !avoidLifts.isEmpty else { return true }
            let lower = edge.name.lowercased()
            let first = String(lower.split(separator: " ").first ?? "")
            return !avoidLifts.contains { bad in
                lower.contains(bad) || (bad.count >= 4 && first.count >= 4 && bad.contains(first))
            }
        case .PISTE:
            switch maxDifficulty {
            case .ALL: return true
            case .INTERMEDIATE: return edge.difficulty != .ADVANCED && edge.difficulty != .FREERIDE
            case .EASY: return edge.difficulty == .NOVICE || edge.difficulty == .EASY || edge.difficulty == .UNKNOWN
            }
        }
    }

    private func findAnchorNodes(lat: Double, lon: Double, maxRadiusM: Double, fallbackCount: Int) -> [(Int, Double)] {
        var within: [(Int, Double)] = []
        var all: [(Int, Double)] = []
        all.reserveCapacity(nodes.count)
        for nd in nodes {
            let d = GeoMath.haversineMeters(lat1: lat, lon1: lon, lat2: nd.lat, lon2: nd.lon)
            all.append((nd.id, d))
            if d <= maxRadiusM { within.append((nd.id, d)) }
        }
        if !within.isEmpty {
            return Array(within.sorted { $0.1 < $1.1 }.prefix(12))
        }
        return Array(all.sorted { $0.1 < $1.1 }.prefix(fallbackCount))
    }

    private func coalesce(_ edges: [GraphEdge]) -> [SkiRouteStep] {
        var out: [SkiRouteStep] = []
        for e in edges {
            if e.kind == .WALK && e.distanceM < 35.0 && !out.isEmpty { continue }
            if let last = out.last, last.kind == e.kind && last.name == e.name {
                var merged = last.coords
                merged.append(contentsOf: e.coords.dropFirst())
                out[out.count - 1] = SkiRouteStep(
                    kind: last.kind,
                    name: last.name,
                    difficulty: last.difficulty,
                    distanceM: last.distanceM + e.distanceM,
                    durationSec: last.durationSec + max(1, Int(e.weightSec.rounded())),
                    coords: merged
                )
            } else {
                out.append(
                    SkiRouteStep(
                        kind: e.kind,
                        name: e.name,
                        difficulty: e.difficulty,
                        distanceM: e.distanceM,
                        durationSec: max(1, Int(e.weightSec.rounded())),
                        coords: e.coords
                    )
                )
            }
        }
        return out
    }

    private func speedForDifficulty(_ d: PisteDifficulty) -> Double {
        switch d {
        case .NOVICE: return 4.5
        case .EASY: return 6.5
        case .INTERMEDIATE: return 8.5
        case .ADVANCED: return 10.0
        case .FREERIDE: return 7.0
        case .UNKNOWN: return 6.5
        }
    }
}

// MARK: - Supabase PostgREST Client (Zero External Dependencies)

final class SupabaseSquadClient {
    static let defaultURL = "https://rxaqmzskmzspsscrqajc.supabase.co"
    static let defaultPublishableKey = "sb_publishable_t3PYjM83c_pgMH6hl1B-Rg_TjifVlsy"

    private let baseUrl: String
    private let publishableKey: String
    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    init(baseUrl: String = defaultURL, publishableKey: String = defaultPublishableKey) {
        self.baseUrl = baseUrl
        self.publishableKey = publishableKey
    }

    static func todayIsoTbilisi(epochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "Asia/Tbilisi")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000.0))
    }

    static func normalizeCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "[^A-Z0-9-]", with: "", options: .regularExpression)
    }

    static func generateCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let suffix = String((0..<4).map { _ in chars.randomElement()! })
        return "GUD-\(suffix)"
    }

    func createSquad(name: String, profile: SquadProfile) async throws -> SquadSnapshot {
        let code = Self.generateCode()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "code": code,
            "name": cleanName.isEmpty ? "Gudauri Crew" : cleanName,
            "location_requested_at": isoFractional.string(from: Date())
        ]
        _ = try await request(method: "POST", path: "/rest/v1/squads", jsonBody: body, prefer: "return=representation")
        try await upsertMemberProfile(code: code, profile: profile)
        return try await fetchSquadSnapshot(code: code)
    }

    func joinSquad(rawCode: String, profile: SquadProfile) async throws -> SquadSnapshot {
        let code = Self.normalizeCode(rawCode)
        guard code.count >= 4 else { throw NSError(domain: "Squad", code: 400, userInfo: [NSLocalizedDescriptionKey: "Enter a valid squad code"]) }
        let rows = try await getJsonArray(path: "/rest/v1/squads?code=eq.\(enc(code))&select=code,name&limit=1")
        guard !rows.isEmpty else { throw NSError(domain: "Squad", code: 404, userInfo: [NSLocalizedDescriptionKey: "Squad '\(code)' not found"]) }
        try await upsertMemberProfile(code: code, profile: profile)
        try await requestLocationPing(code: code)
        return try await fetchSquadSnapshot(code: code)
    }

    func fetchSquadSnapshot(code rawCode: String) async throws -> SquadSnapshot {
        let code = Self.normalizeCode(rawCode)
        let squadArr = try await getJsonArray(path: "/rest/v1/squads?code=eq.\(enc(code))&select=*&limit=1")
        guard let squadObj = squadArr.first else {
            throw NSError(domain: "Squad", code: 404, userInfo: [NSLocalizedDescriptionKey: "Squad '\(code)' not found"])
        }

        let mName = squadObj["meeting_name"] as? String
        let mLat = (squadObj["meeting_lat"] as? NSNumber)?.doubleValue
        let mLon = (squadObj["meeting_lon"] as? NSNumber)?.doubleValue
        let meeting: SquadMeetingSpot? = (mName != nil && !mName!.isEmpty && mLat != nil && mLon != nil) ? SquadMeetingSpot(
            name: mName!,
            note: squadObj["meeting_note"] as? String ?? "",
            timeLabel: squadObj["meeting_time_label"] as? String ?? "",
            lat: mLat!,
            lon: mLon!,
            setBy: squadObj["meeting_set_by"] as? String ?? "",
            updatedAtMs: parseIso(squadObj["meeting_updated_at"] as? String) ?? 0
        ) : nil

        let membersArr = try await getJsonArray(path: "/rest/v1/squad_members?squad_code=eq.\(enc(code))&select=*&order=last_seen_at.desc")
        let members: [SquadMemberState] = membersArr.compactMap { o in
            guard let devId = o["device_id"] as? String else { return nil }
            return SquadMemberState(
                deviceId: devId,
                displayName: (o["display_name"] as? String) ?? "Rider",
                colorHex: (o["color_hex"] as? String) ?? "#F97316",
                sharingEnabled: (o["sharing_enabled"] as? Bool) ?? true,
                lat: (o["lat"] as? NSNumber)?.doubleValue,
                lon: (o["lon"] as? NSNumber)?.doubleValue,
                altitudeM: (o["altitude_m"] as? NSNumber)?.doubleValue,
                speedKmh: (o["speed_kmh"] as? NSNumber)?.floatValue,
                segmentType: o["segment_type"] as? String,
                featureName: o["feature_name"] as? String,
                locationUpdatedAtMs: parseIso(o["location_updated_at"] as? String),
                lastSeenAtMs: parseIso(o["last_seen_at"] as? String) ?? 0
            )
        }

        let statsArr = try await getJsonArray(path: "/rest/v1/squad_daily_stats?squad_code=eq.\(enc(code))&select=*")
        let stats: [SquadDailyStat] = statsArr.compactMap { o in
            guard let devId = o["device_id"] as? String,
                  let dayIso = o["day_iso"] as? String else { return nil }
            return SquadDailyStat(
                deviceId: devId,
                dayIso: dayIso,
                verticalDropM: (o["vertical_drop_m"] as? NSNumber)?.doubleValue ?? 0,
                maxSpeedKmh: (o["max_speed_kmh"] as? NSNumber)?.floatValue ?? 0,
                runCount: (o["run_count"] as? NSNumber)?.intValue ?? 0,
                ridingDistanceM: (o["riding_distance_m"] as? NSNumber)?.doubleValue ?? 0,
                biggestJumpAirtimeSec: (o["biggest_jump_airtime_sec"] as? NSNumber)?.floatValue ?? 0
            )
        }

        return SquadSnapshot(
            code: (squadObj["code"] as? String) ?? code,
            name: (squadObj["name"] as? String) ?? "Gudauri Squad",
            locationRequestedAtMs: parseIso(squadObj["location_requested_at"] as? String),
            meeting: meeting,
            members: members,
            dailyStats: stats
        )
    }

    func requestLocationPing(code rawCode: String) async throws {
        let code = Self.normalizeCode(rawCode)
        _ = try await request(
            method: "PATCH",
            path: "/rest/v1/squads?code=eq.\(enc(code))",
            jsonBody: ["location_requested_at": isoFractional.string(from: Date())],
            prefer: "return=minimal"
        )
    }

    func fetchLocationRequestedAtMs(code rawCode: String) async -> Int64? {
        let code = Self.normalizeCode(rawCode)
        guard let rows = try? await getJsonArray(path: "/rest/v1/squads?code=eq.\(enc(code))&select=location_requested_at&limit=1") else {
            return nil
        }
        return parseIso(rows.first?["location_requested_at"] as? String)
    }

    func upsertMemberLocation(
        squadCode rawCode: String,
        profile: SquadProfile,
        lat: Double?,
        lon: Double?,
        altitudeM: Double?,
        speedKmh: Float?,
        segmentType: String?,
        featureName: String?
    ) async throws {
        let code = Self.normalizeCode(rawCode)
        let nowIso = isoFractional.string(from: Date())
        var body: [String: Any] = [
            "squad_code": code,
            "device_id": profile.deviceId,
            "display_name": profile.displayName.isEmpty ? "Rider" : profile.displayName,
            "color_hex": profile.colorHex,
            "sharing_enabled": profile.sharingEnabled,
            "last_seen_at": nowIso
        ]
        if let lat, let lon, profile.sharingEnabled {
            body["lat"] = lat
            body["lon"] = lon
            if let altitudeM { body["altitude_m"] = altitudeM }
            if let speedKmh { body["speed_kmh"] = speedKmh }
            if let segmentType { body["segment_type"] = segmentType }
            if let featureName { body["feature_name"] = featureName }
            body["location_updated_at"] = nowIso
        }
        _ = try await request(
            method: "POST",
            path: "/rest/v1/squad_members?on_conflict=squad_code,device_id",
            jsonBody: body,
            prefer: "resolution=merge-duplicates,return=minimal"
        )
    }

    func setMeetingSpot(squadCode rawCode: String, spot: SquadMeetingSpot) async throws {
        let code = Self.normalizeCode(rawCode)
        let body: [String: Any] = [
            "meeting_name": spot.name,
            "meeting_note": spot.note,
            "meeting_time_label": spot.timeLabel,
            "meeting_lat": spot.lat,
            "meeting_lon": spot.lon,
            "meeting_set_by": spot.setBy,
            "meeting_updated_at": isoFractional.string(from: Date())
        ]
        _ = try await request(method: "PATCH", path: "/rest/v1/squads?code=eq.\(enc(code))", jsonBody: body, prefer: "return=minimal")
    }

    func clearMeetingSpot(squadCode rawCode: String) async throws {
        let code = Self.normalizeCode(rawCode)
        let body: [String: Any] = [
            "meeting_name": NSNull(),
            "meeting_note": NSNull(),
            "meeting_time_label": NSNull(),
            "meeting_lat": NSNull(),
            "meeting_lon": NSNull(),
            "meeting_set_by": NSNull(),
            "meeting_updated_at": NSNull()
        ]
        _ = try await request(method: "PATCH", path: "/rest/v1/squads?code=eq.\(enc(code))", jsonBody: body, prefer: "return=minimal")
    }

    func upsertDailyStats(squadCode rawCode: String, stat: SquadDailyStat) async throws {
        let code = Self.normalizeCode(rawCode)
        let body: [String: Any] = [
            "squad_code": code,
            "device_id": stat.deviceId,
            "day_iso": stat.dayIso,
            "vertical_drop_m": stat.verticalDropM,
            "max_speed_kmh": stat.maxSpeedKmh,
            "run_count": stat.runCount,
            "riding_distance_m": stat.ridingDistanceM,
            "biggest_jump_airtime_sec": stat.biggestJumpAirtimeSec,
            "updated_at": isoFractional.string(from: Date())
        ]
        _ = try await request(
            method: "POST",
            path: "/rest/v1/squad_daily_stats?on_conflict=squad_code,device_id,day_iso",
            jsonBody: body,
            prefer: "resolution=merge-duplicates,return=minimal"
        )
    }

    func leaveSquad(squadCode rawCode: String, deviceId: String) async throws {
        let code = Self.normalizeCode(rawCode)
        _ = try await request(method: "DELETE", path: "/rest/v1/squad_members?squad_code=eq.\(enc(code))&device_id=eq.\(enc(deviceId))")
    }

    private func upsertMemberProfile(code: String, profile: SquadProfile) async throws {
        let body: [String: Any] = [
            "squad_code": code,
            "device_id": profile.deviceId,
            "display_name": profile.displayName.isEmpty ? "Rider" : profile.displayName,
            "color_hex": profile.colorHex,
            "sharing_enabled": profile.sharingEnabled,
            "last_seen_at": isoFractional.string(from: Date())
        ]
        _ = try await request(
            method: "POST",
            path: "/rest/v1/squad_members?on_conflict=squad_code,device_id",
            jsonBody: body,
            prefer: "resolution=merge-duplicates,return=minimal"
        )
    }

    private func getJsonArray(path: String) async throws -> [[String: Any]] {
        let data = try await request(method: "GET", path: path)
        if data.isEmpty { return [] }
        return (try JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }

    private func request(method: String, path: String, jsonBody: [String: Any]? = nil, prefer: String? = nil) async throws -> Data {
        guard let url = URL(string: baseUrl + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = method
        req.setValue(publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if let jsonBody {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "Supabase", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode): \(msg.prefix(160))"])
        }
        return data
    }

    private func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    private func parseIso(_ raw: String?) -> Int64? {
        guard let raw, !raw.isEmpty else { return nil }
        if let d = isoFractional.date(from: raw) ?? isoPlain.date(from: raw) {
            return Int64(d.timeIntervalSince1970 * 1000)
        }
        return nil
    }
}
