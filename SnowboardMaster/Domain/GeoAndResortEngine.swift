import Foundation

enum GeoMath {
    private static let earthRadiusM = 6_371_000.0

    static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2) +
            cos(rLat1) * cos(rLat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0.0, 1.0 - a)))
        return earthRadiusM * c
    }

    static func bearingDegrees(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Float {
        let phi1 = lat1 * .pi / 180.0
        let phi2 = lat2 * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let y = sin(dLon) * cos(phi2)
        let x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(dLon)
        let deg = atan2(y, x) * 180.0 / .pi
        let normalized = (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
        return Float(normalized)
    }

    static func angleDiffDegrees(_ a: Float, _ b: Float) -> Float {
        let diff = ((a - b + 540.0).truncatingRemainder(dividingBy: 360.0)) - 180.0
        return abs(diff)
    }

    static func distanceToSegmentMeters(
        pLat: Double,
        pLon: Double,
        aLat: Double,
        aLon: Double,
        bLat: Double,
        bLon: Double
    ) -> Double {
        let cosLat = cos(((aLat + bLat) * 0.5) * .pi / 180.0)
        let mPerDegLat = 111_320.0
        let mPerDegLon = 111_320.0 * cosLat

        let bx = (bLon - aLon) * mPerDegLon
        let by = (bLat - aLat) * mPerDegLat
        let px = (pLon - aLon) * mPerDegLon
        let py = (pLat - aLat) * mPerDegLat

        let lenSq = bx * bx + by * by
        if lenSq < 1e-6 {
            return sqrt(px * px + py * py)
        }
        let t = min(1.0, max(0.0, (px * bx + py * by) / lenSq))
        let projX = t * bx
        let projY = t * by
        let rx = px - projX
        let ry = py - projY
        return sqrt(rx * rx + ry * ry)
    }

    static func slopeDegrees(horizontalMeters: Double, verticalMeters: Double) -> Float {
        if horizontalMeters < 0.5 { return 0 }
        let rad = atan2(abs(verticalMeters), horizontalMeters)
        let deg = Float(rad * 180.0 / .pi)
        return min(80.0, max(0.0, deg))
    }
}

struct LiftMatch {
    let lift: ResortLift
    let distanceM: Double
    let bearingAligned: Bool
}

struct PisteMatch {
    let piste: ResortPiste
    let distanceM: Double
}

struct RunResortSummary {
    let primaryName: String
    let difficulty: PisteDifficulty
    let sector: String
    let offPistePercent: Float
}

final class GudauriResortRepository {
    let pistes: [ResortPiste]
    let lifts: [ResortLift]
    let peaks: [ResortPeak]
    let rawGeoJson: String

    init(pistes: [ResortPiste], lifts: [ResortLift], peaks: [ResortPeak], rawGeoJson: String) {
        self.pistes = pistes
        self.lifts = lifts
        self.peaks = peaks
        self.rawGeoJson = rawGeoJson
    }

    func matchNearestLift(lat: Double, lon: Double, bearingDeg: Float? = nil, maxDistanceM: Double = 42.0) -> LiftMatch? {
        var bestLift: ResortLift?
        var bestDist = Double.greatestFiniteMagnitude
        var bestAligned = false

        for lift in lifts where lift.coordinates.count >= 2 {
            for i in 0..<(lift.coordinates.count - 1) {
                let a = lift.coordinates[i]
                let b = lift.coordinates[i + 1]
                let d = GeoMath.distanceToSegmentMeters(pLat: lat, pLon: lon, aLat: a.lat, aLon: a.lon, bLat: b.lat, bLon: b.lon)
                if d < bestDist {
                    bestDist = d
                    bestLift = lift
                    let segBearing = GeoMath.bearingDegrees(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
                    if let bearingDeg {
                        bestAligned = GeoMath.angleDiffDegrees(bearingDeg, segBearing) <= 55.0
                    } else {
                        bestAligned = true
                    }
                }
            }
        }

        guard let lift = bestLift, bestDist <= maxDistanceM else { return nil }
        return LiftMatch(lift: lift, distanceM: bestDist, bearingAligned: bestAligned)
    }

    func matchNearestPiste(lat: Double, lon: Double, maxDistanceM: Double = 45.0) -> PisteMatch? {
        var bestPiste: ResortPiste?
        var bestDist = Double.greatestFiniteMagnitude

        for piste in pistes where piste.coordinates.count >= 2 {
            for i in 0..<(piste.coordinates.count - 1) {
                let a = piste.coordinates[i]
                let b = piste.coordinates[i + 1]
                let d = GeoMath.distanceToSegmentMeters(pLat: lat, pLon: lon, aLat: a.lat, aLon: a.lon, bLat: b.lat, bLon: b.lon)
                if d < bestDist {
                    bestDist = d
                    bestPiste = piste
                }
            }
        }

        guard let piste = bestPiste, bestDist <= maxDistanceM else { return nil }
        return PisteMatch(piste: piste, distanceM: bestDist)
    }

    func isInsideGudauri(lat: Double, lon: Double) -> Bool {
        (42.42...42.57).contains(lat) && (44.40...44.57).contains(lon)
    }

    func distanceToGudauriKm(lat: Double, lon: Double) -> Double {
        GeoMath.haversineMeters(lat1: lat, lon1: lon, lat2: 42.4782, lon2: 44.4961) / 1000.0
    }

    func inferSector(lat: Double, lon: Double) -> String {
        guard isInsideGudauri(lat: lat, lon: lon) else { return "Outside Gudauri" }
        let centers: [(String, Double, Double)] = [
            ("Kobi", 42.519, 44.477),
            ("Sadzele", 42.502, 44.492),
            ("Kudebi", 42.494, 44.502),
            ("Gudaura", 42.482, 44.495),
            ("Soliko", 42.476, 44.482),
            ("New Gudauri", 42.478, 44.496),
            ("Pirveli", 42.470, 44.486)
        ]
        return centers.min { lhs, rhs in
            let dl1 = lat - lhs.1
            let dn1 = (lon - lhs.2) * 0.74
            let dl2 = lat - rhs.1
            let dn2 = (lon - rhs.2) * 0.74
            return (dl1 * dl1 + dn1 * dn1) < (dl2 * dl2 + dn2 * dn2)
        }?.0 ?? "Gudauri"
    }

    func summarizeRun(points: [TrackPoint]) -> RunResortSummary {
        guard !points.isEmpty else {
            return RunResortSummary(primaryName: "Freeride Line", difficulty: .FREERIDE, sector: "Gudauri", offPistePercent: 100)
        }
        var pisteCounts: [String: Int] = [:]
        let pisteById = Dictionary(uniqueKeysWithValues: pistes.map { ($0.id, $0) })
        var offPistePoints = 0

        for pt in points {
            if let match = matchNearestPiste(lat: pt.lat, lon: pt.lon, maxDistanceM: 45.0) {
                pisteCounts[match.piste.id, default: 0] += 1
            } else {
                offPistePoints += 1
            }
        }

        let offPistePct = min(100.0, max(0.0, (Float(offPistePoints) / Float(points.count)) * 100.0))
        let midPt = points[points.count / 2]
        let sector = inferSector(lat: midPt.lat, lon: midPt.lon)

        if let topId = pisteCounts.max(by: { $0.value < $1.value })?.key,
           let topPiste = pisteById[topId],
           offPistePct < 65.0 {
            return RunResortSummary(
                primaryName: topPiste.name,
                difficulty: topPiste.difficulty,
                sector: topPiste.sector.isEmpty ? sector : topPiste.sector,
                offPistePercent: offPistePct
            )
        } else {
            return RunResortSummary(
                primaryName: "Freeride · \(sector)",
                difficulty: .FREERIDE,
                sector: sector,
                offPistePercent: offPistePct
            )
        }
    }

    static func loadFromBundle() -> GudauriResortRepository {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "resort", withExtension: "geojson", subdirectory: "WebAssets/assets/gudauri"),
            Bundle.main.bundleURL.appendingPathComponent("WebAssets/assets/gudauri/resort.geojson")
        ]
        for urlOpt in candidates {
            if let url = urlOpt, let raw = try? String(contentsOf: url, encoding: .utf8) {
                return fromGeoJson(raw)
            }
        }
        return GudauriResortRepository(pistes: [], lifts: [], peaks: [], rawGeoJson: #"{"type":"FeatureCollection","features":[]}"#)
    }

    static func fromGeoJson(_ rawGeoJson: String) -> GudauriResortRepository {
        guard let data = rawGeoJson.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else {
            return GudauriResortRepository(pistes: [], lifts: [], peaks: [], rawGeoJson: rawGeoJson)
        }

        var pistes: [ResortPiste] = []
        var lifts: [ResortLift] = []
        var peaks: [ResortPeak] = []

        for obj in features {
            guard let props = obj["properties"] as? [String: Any],
                  let geom = obj["geometry"] as? [String: Any] else { continue }
            let kind = props["featureKind"] as? String ?? ""
            let id = String(describing: props["id"] ?? UUID().uuidString)
            let name = (props["name"] as? String) ?? ""
            let sectorRaw = (props["sector"] as? String) ?? ""
            let sector = sectorRaw.isEmpty ? "Gudauri" : sectorRaw

            switch kind {
            case "piste":
                let coords = parseCoords3D(geom["coordinates"])
                guard coords.count >= 2 else { continue }
                let minE = (props["minElev"] as? NSNumber)?.intValue ?? Int(coords.map(\.elevationM).min() ?? 2000)
                let maxE = (props["maxElev"] as? NSNumber)?.intValue ?? Int(coords.map(\.elevationM).max() ?? 3000)
                let pisteType = ((props["pisteType"] as? String)?.isEmpty == false) ? (props["pisteType"] as! String) : "downhill"
                pistes.append(
                    ResortPiste(
                        id: id,
                        name: name.isEmpty ? "Gudauri Trail" : name,
                        difficulty: PisteDifficulty.fromTag(props["difficulty"] as? String),
                        pisteType: pisteType,
                        sector: sector,
                        minElevM: minE,
                        maxElevM: maxE,
                        coordinates: coords
                    )
                )

            case "lift":
                let coords = parseCoords3D(geom["coordinates"])
                guard coords.count >= 2 else { continue }
                let minE = (props["minElev"] as? NSNumber)?.intValue ?? Int(coords.map(\.elevationM).min() ?? 2000)
                let maxE = (props["maxElev"] as? NSNumber)?.intValue ?? Int(coords.map(\.elevationM).max() ?? 3000)
                let aType = ((props["aerialwayType"] as? String)?.isEmpty == false) ? (props["aerialwayType"] as! String) : "chair_lift"
                lifts.append(
                    ResortLift(
                        id: id,
                        name: name.isEmpty ? "Lift · \(sector)" : name,
                        aerialwayType: aType,
                        sector: sector,
                        minElevM: minE,
                        maxElevM: maxE,
                        coordinates: coords
                    )
                )

            case "peak":
                guard let arr = geom["coordinates"] as? [Any], arr.count >= 2,
                      let lon = (arr[0] as? NSNumber)?.doubleValue,
                      let lat = (arr[1] as? NSNumber)?.doubleValue else { continue }
                let elev = (props["elevation"] as? NSNumber)?.intValue
                    ?? (arr.count >= 3 ? (arr[2] as? NSNumber)?.intValue : nil)
                    ?? 3000
                peaks.append(ResortPeak(id: id, name: name, elevationM: elev, sector: sector, lat: lat, lon: lon))

            default:
                break
            }
        }

        return GudauriResortRepository(pistes: pistes, lifts: lifts, peaks: peaks, rawGeoJson: rawGeoJson)
    }

    private static func parseCoords3D(_ raw: Any?) -> [GeoPoint3D] {
        guard let arr = raw as? [[Any]] else { return [] }
        return arr.compactMap { pair in
            guard pair.count >= 2,
                  let lon = (pair[0] as? NSNumber)?.doubleValue,
                  let lat = (pair[1] as? NSNumber)?.doubleValue else { return nil }
            let elev = pair.count >= 3 ? ((pair[2] as? NSNumber)?.doubleValue ?? 2400.0) : 2400.0
            return GeoPoint3D(lat: lat, lon: lon, elevationM: elev)
        }
    }
}
