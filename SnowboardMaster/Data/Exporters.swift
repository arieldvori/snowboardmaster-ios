import Foundation
import UIKit

// MARK: - GPX 1.1 Exporter

enum GpxExporter {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func exportSession(details: SessionDetails, segmentFilter: Segment? = nil) -> String {
        let points: [TrackPoint]
        let trackName: String
        if let seg = segmentFilter {
            points = details.points.filter { (seg.startTimeMs...seg.endTimeMs).contains($0.timestampMs) }
            trackName = "\(details.session.title) - \(seg.matchedFeatureName)"
        } else {
            points = details.points
            trackName = details.session.title
        }
        return buildGpx(name: trackName, type: details.session.discipline.rawValue.lowercased(), points: points)
    }

    static func writeTempGpxFile(details: SessionDetails, segmentFilter: Segment? = nil) throws -> URL {
        let gpxText = exportSession(details: details, segmentFilter: segmentFilter)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stem = HighlightsReportBuilder.sanitizeFileStem(
            segmentFilter != nil ? "\(details.session.title)_\(segmentFilter!.matchedFeatureName)" : details.session.title,
            fallback: "gudauri_session"
        )
        let url = dir.appendingPathComponent("\(stem).gpx")
        try gpxText.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func buildGpx(name: String, type: String, points: [TrackPoint]) -> String {
        var sb = ""
        sb.reserveCapacity(points.count * 120 + 512)
        sb += "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        sb += "<gpx version=\"1.1\" creator=\"SnowboardMaster Gudauri iOS\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        sb += "  <metadata>\n"
        sb += "    <name>\(escapeXml(name))</name>\n"
        if let first = points.first {
            let iso = isoFormatter.string(from: Date(timeIntervalSince1970: Double(first.timestampMs) / 1000.0))
            sb += "    <time>\(iso)</time>\n"
        }
        sb += "  </metadata>\n"
        sb += "  <trk>\n"
        sb += "    <name>\(escapeXml(name))</name>\n"
        sb += "    <type>\(escapeXml(type))</type>\n"
        sb += "    <trkseg>\n"
        for pt in points {
            let iso = isoFormatter.string(from: Date(timeIntervalSince1970: Double(pt.timestampMs) / 1000.0))
            let coordsXml = String(format: "      <trkpt lat=\"%.6f\" lon=\"%.6f\"><ele>%.1f</ele>", pt.lat, pt.lon, pt.fusedAltM)
            sb += "\(coordsXml)<time>\(iso)</time></trkpt>\n"
        }
        sb += "    </trkseg>\n"
        sb += "  </trk>\n"
        sb += "</gpx>\n"
        return sb
    }

    private static func escapeXml(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

// MARK: - Highlights PDF Report Model & Web Mercator Math

enum PdfAccentRole {
    case primaryOrange
    case accentEmerald
    case pisteRed
    case pisteBlue
    case freeridePurple
    case liftAmber
    case neutral
}

struct HeroMetricTileModel: Equatable {
    let label: String
    let value: String
    let subtitle: String
    let accentRole: PdfAccentRole
    let badgeText: String?
}

struct HighlightAwardModel: Equatable {
    let category: String
    let value: String
    let subtitle: String
    let accentRole: PdfAccentRole
    let difficulty: PisteDifficulty?
}

struct ActivityBreakdownModel: Equatable {
    let segmentBlocks: [(SegmentType, CGFloat)]
    let ridingDurationText: String
    let liftDurationText: String
    let restDurationText: String

    static func == (lhs: ActivityBreakdownModel, rhs: ActivityBreakdownModel) -> Bool {
        lhs.ridingDurationText == rhs.ridingDurationText &&
            lhs.liftDurationText == rhs.liftDurationText &&
            lhs.restDurationText == rhs.restDurationText &&
            lhs.segmentBlocks.count == rhs.segmentBlocks.count
    }
}

struct MapViewportProjection: Equatable {
    let zoom: Int
    let centerWorldX: Double
    let centerWorldY: Double
    let worldSpanX: Double
    let worldSpanY: Double
    let tileMinX: Int
    let tileMaxX: Int
    let tileMinY: Int
    let tileMaxY: Int

    func projectToNormalized(lat: Double, lon: Double) -> (CGFloat, CGFloat) {
        let wx = WebMercatorMath.lonToWorldPx(lon, zoom: zoom)
        let wy = WebMercatorMath.latToWorldPx(lat, zoom: zoom)
        let nx = CGFloat((wx - (centerWorldX - worldSpanX / 2.0)) / worldSpanX)
        let ny = CGFloat((wy - (centerWorldY - worldSpanY / 2.0)) / worldSpanY)
        return (nx, ny)
    }
}

enum WebMercatorMath {
    static let tileSize = 256.0

    static func lonToWorldPx(_ lon: Double, zoom: Int) -> Double {
        let worldSize = tileSize * Double(1 << zoom)
        return ((lon + 180.0) / 360.0) * worldSize
    }

    static func latToWorldPx(_ lat: Double, zoom: Int) -> Double {
        let worldSize = tileSize * Double(1 << zoom)
        let clamped = min(85.05112878, max(-85.05112878, lat))
        let sinLat = min(0.9999, max(-0.9999, sin(clamped * .pi / 180.0)))
        return (0.5 - log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * .pi)) * worldSize
    }

    static func buildViewport(
        points: [TrackPoint],
        targetAspectRatio: Double,
        availableZooms: ClosedRange<Int> = 11...15
    ) -> MapViewportProjection? {
        guard !points.isEmpty else { return nil }

        var minLat = points.map(\.lat).min()!
        var maxLat = points.map(\.lat).max()!
        var minLon = points.map(\.lon).min()!
        var maxLon = points.map(\.lon).max()!

        let midLat = (minLat + maxLat) / 2.0
        let cosLat = max(0.2, cos(midLat * .pi / 180.0))
        let minLatSpan = 0.0045
        let minLonSpan = minLatSpan / cosLat

        if maxLat - minLat < minLatSpan {
            minLat = midLat - minLatSpan / 2.0
            maxLat = midLat + minLatSpan / 2.0
        }
        if maxLon - minLon < minLonSpan {
            let midLon = (minLon + maxLon) / 2.0
            minLon = midLon - minLonSpan / 2.0
            maxLon = midLon + minLonSpan / 2.0
        }

        let latPad = (maxLat - minLat) * 0.18
        let lonPad = (maxLon - minLon) * 0.18
        let pMinLat = minLat - latPad
        let pMaxLat = maxLat + latPad
        let pMinLon = minLon - lonPad
        let pMaxLon = maxLon + lonPad

        let aspect = max(0.3, targetAspectRatio)
        var chosenZoom = availableZooms.lowerBound
        for z in availableZooms.reversed() {
            let rawW = abs(lonToWorldPx(pMaxLon, zoom: z) - lonToWorldPx(pMinLon, zoom: z))
            let rawH = abs(latToWorldPx(pMinLat, zoom: z) - latToWorldPx(pMaxLat, zoom: z))
            let fittedW = max(rawW, rawH * aspect)
            let fittedH = max(rawH, rawW / aspect)
            if fittedW <= 1280.0 && fittedH <= 1024.0 {
                chosenZoom = z
                break
            }
        }

        let wx0 = lonToWorldPx(pMinLon, zoom: chosenZoom)
        let wx1 = lonToWorldPx(pMaxLon, zoom: chosenZoom)
        let wy0 = latToWorldPx(pMaxLat, zoom: chosenZoom)
        let wy1 = latToWorldPx(pMinLat, zoom: chosenZoom)

        let rawW = max(64.0, wx1 - wx0)
        let rawH = max(64.0, wy1 - wy0)

        let worldSpanX: Double
        let worldSpanY: Double
        if rawW / rawH >= aspect {
            worldSpanX = rawW
            worldSpanY = rawW / aspect
        } else {
            worldSpanY = rawH
            worldSpanX = rawH * aspect
        }

        let centerWorldX = (wx0 + wx1) / 2.0
        let centerWorldY = (wy0 + wy1) / 2.0
        let maxTileIdx = (1 << chosenZoom) - 1
        let tileMinX = min(maxTileIdx, max(0, Int(floor((centerWorldX - worldSpanX / 2.0) / tileSize))))
        let tileMaxX = min(maxTileIdx, max(0, Int(floor((centerWorldX + worldSpanX / 2.0) / tileSize))))
        let tileMinY = min(maxTileIdx, max(0, Int(floor((centerWorldY - worldSpanY / 2.0) / tileSize))))
        let tileMaxY = min(maxTileIdx, max(0, Int(floor((centerWorldY + worldSpanY / 2.0) / tileSize))))

        return MapViewportProjection(
            zoom: chosenZoom,
            centerWorldX: centerWorldX,
            centerWorldY: centerWorldY,
            worldSpanX: worldSpanX,
            worldSpanY: worldSpanY,
            tileMinX: tileMinX,
            tileMaxX: tileMaxX,
            tileMinY: tileMinY,
            tileMaxY: tileMaxY
        )
    }
}

struct HighlightsReportModel {
    let isSingleRun: Bool
    let eyebrow: String
    let title: String
    let subtitle: String
    let badgePrimary: String
    let badgeSecondary: String?
    let badgeDifficulty: PisteDifficulty?
    let isSimulated: Bool
    let discipline: Discipline
    let heroMetrics: [HeroMetricTileModel]
    let primaryPoints: [TrackPoint]
    let contextPoints: [TrackPoint]
    let primaryJumps: [JumpEvent]
    let chartPoints: [TrackPoint]
    let chartMinAltLabel: String
    let chartMaxAltLabel: String
    let chartMaxSpeedLabel: String
    let activityBreakdown: ActivityBreakdownModel?
    let highlights: [HighlightAwardModel]
    let notesText: String?
    let suggestedFileName: String
}

enum HighlightsReportBuilder {
    static func build(
        details: SessionDetails,
        unitSystem: UnitSystem,
        personalRecords: PersonalRecords = PersonalRecords(),
        segmentFilter: Segment? = nil,
        runNumber: Int? = nil,
        includeNotes: Bool = true
    ) -> HighlightsReportModel {
        let s = details.session
        let runs = details.segments.filter { $0.type == .RUN }
        let lifts = details.segments.filter { $0.type == .LIFT }
        let disciplineLabel = s.discipline.displayName
        let trimmedNotes = s.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let notesClean = (includeNotes && !trimmedNotes.isEmpty) ? trimmedNotes : nil

        if let seg = segmentFilter, seg.type == .RUN {
            let resolvedNum = runNumber
                ?? (runs.firstIndex(where: { $0.id == seg.id && $0.startTimeMs == seg.startTimeMs }).map { $0 + 1 })
                ?? 1
            return buildSingleRunReport(
                details: details,
                run: seg,
                runNumber: resolvedNum,
                allRuns: runs,
                unitSystem: unitSystem,
                personalRecords: personalRecords,
                disciplineLabel: disciplineLabel,
                notesClean: notesClean
            )
        }

        return buildSessionReport(
            details: details,
            runs: runs,
            lifts: lifts,
            unitSystem: unitSystem,
            personalRecords: personalRecords,
            disciplineLabel: disciplineLabel,
            notesClean: notesClean
        )
    }

    private static func buildSessionReport(
        details: SessionDetails,
        runs: [Segment],
        lifts: [Segment],
        unitSystem: UnitSystem,
        personalRecords: PersonalRecords,
        disciplineLabel: String,
        notesClean: String?
    ) -> HighlightsReportModel {
        let s = details.session
        let dateStr = TelemetryFormat.dayLabel(s.startTimeMs)
        let startTimeStr = TelemetryFormat.timeOnly(s.startTimeMs)
        let endTimeStr = TelemetryFormat.timeOnly(s.endTimeMs)
        let gearSuffix = (s.gearName?.isEmpty == false) ? " · \(s.gearName!)" : ""

        let isTopSpeedPr = s.maxSpeedKmh >= 5 && personalRecords.topSpeedKmh > 0 && s.maxSpeedKmh >= personalRecords.topSpeedKmh - 0.05
        let isBestVertPr = s.verticalDropM >= 50 && personalRecords.biggestVerticalDayM > 0 && s.verticalDropM >= personalRecords.biggestVerticalDayM - 0.5
        let isPeakGPr = s.maxGForce >= 1.3 && personalRecords.peakGForce > 1.0 && s.maxGForce >= personalRecords.peakGForce - 0.02
        let bestJump = details.jumps.max { $0.airtimeSec < $1.airtimeSec }
        let isJumpPr = bestJump != nil && bestJump!.airtimeSec >= 0.25 && personalRecords.biggestJumpAirtimeSec > 0 && bestJump!.airtimeSec >= personalRecords.biggestJumpAirtimeSec - 0.01

        let heroMetrics: [HeroMetricTileModel] = [
            HeroMetricTileModel(
                label: "TOP SPEED",
                value: "\(TelemetryFormat.speedValue(s.maxSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
                subtitle: "Avg \(TelemetryFormat.speedValue(s.avgRidingSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
                accentRole: .primaryOrange,
                badgeText: isTopSpeedPr ? "PR" : nil
            ),
            HeroMetricTileModel(
                label: "TOTAL VERTICAL",
                value: TelemetryFormat.altitude(s.verticalDropM, unitSystem),
                subtitle: "\(runs.count) runs · +\(TelemetryFormat.altitude(s.verticalClimbM, unitSystem)) lift",
                accentRole: .accentEmerald,
                badgeText: isBestVertPr ? "PR" : nil
            ),
            HeroMetricTileModel(
                label: "RIDING DISTANCE",
                value: TelemetryFormat.distance(s.ridingDistanceM, unitSystem),
                subtitle: "Total \(TelemetryFormat.distance(s.totalDistanceM, unitSystem))",
                accentRole: .accentEmerald,
                badgeText: nil
            ),
            HeroMetricTileModel(
                label: "RIDING TIME",
                value: TelemetryFormat.duration(s.ridingTimeSec),
                subtitle: "Session \(TelemetryFormat.duration(s.durationSec))",
                accentRole: .primaryOrange,
                badgeText: nil
            ),
            HeroMetricTileModel(
                label: "PEAK ALTITUDE",
                value: TelemetryFormat.altitude(s.maxAltitudeM, unitSystem),
                subtitle: "Base \(TelemetryFormat.altitude(s.minAltitudeM, unitSystem)) · \(Int(s.maxSlopeDeg.rounded()))° max",
                accentRole: .pisteBlue,
                badgeText: nil
            ),
            HeroMetricTileModel(
                label: "JUMPS & PEAK G",
                value: "\(s.jumpCount) · \(TelemetryFormat.gForce(s.maxGForce))",
                subtitle: "\(Int(s.offPistePercent.rounded()))% Off-Piste",
                accentRole: .freeridePurple,
                badgeText: (isJumpPr || isPeakGPr) ? "PR" : nil
            )
        ]

        let fastest = runs.enumerated().max { $0.element.maxSpeedKmh < $1.element.maxSpeedKmh }
        let tallest = runs.enumerated().max { $0.element.verticalDropM < $1.element.verticalDropM }
        let longest = runs.enumerated().max { $0.element.distanceM < $1.element.distanceM }

        let highlights: [HighlightAwardModel] = [
            fastest.map {
                HighlightAwardModel(
                    category: "FASTEST RUN",
                    value: "\(TelemetryFormat.speedValue($0.element.maxSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
                    subtitle: "Run #\($0.offset + 1) · \($0.element.matchedFeatureName)",
                    accentRole: .pisteRed,
                    difficulty: $0.element.matchedDifficulty
                )
            } ?? HighlightAwardModel(category: "FASTEST RUN", value: "—", subtitle: "No downhill runs recorded", accentRole: .pisteRed, difficulty: nil),

            tallest.map {
                HighlightAwardModel(
                    category: "TALLEST RUN",
                    value: TelemetryFormat.altitude($0.element.verticalDropM, unitSystem),
                    subtitle: "Run #\($0.offset + 1) · \($0.element.matchedFeatureName)",
                    accentRole: .primaryOrange,
                    difficulty: $0.element.matchedDifficulty
                )
            } ?? HighlightAwardModel(category: "TALLEST RUN", value: "—", subtitle: "No vertical drop recorded", accentRole: .primaryOrange, difficulty: nil),

            longest.map {
                HighlightAwardModel(
                    category: "LONGEST RUN",
                    value: TelemetryFormat.distance($0.element.distanceM, unitSystem),
                    subtitle: "Run #\($0.offset + 1) · \($0.element.matchedFeatureName)",
                    accentRole: .accentEmerald,
                    difficulty: $0.element.matchedDifficulty
                )
            } ?? HighlightAwardModel(category: "LONGEST RUN", value: "—", subtitle: "No run distance recorded", accentRole: .accentEmerald, difficulty: nil),

            bestJump.map { jmp in
                HighlightAwardModel(
                    category: "BIGGEST JUMP",
                    value: String(format: "%.2fs air", jmp.airtimeSec),
                    subtitle: "\(TelemetryFormat.distance(Double(jmp.estimatedDistanceM), unitSystem)) dist · \(TelemetryFormat.speedInt(jmp.takeoffSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem)) takeoff",
                    accentRole: .freeridePurple,
                    difficulty: nil
                )
            } ?? HighlightAwardModel(
                category: "TERRAIN & STEEPNESS",
                value: "\(Int(s.offPistePercent.rounded()))% Off-Piste",
                subtitle: "Steepest pitch \(Int(s.maxSlopeDeg.rounded()))° · \(lifts.count) lifts ridden",
                accentRole: .freeridePurple,
                difficulty: nil
            )
        ]

        let totalSegDur = max(1, details.segments.map { max(1, $0.durationSec) }.reduce(0, +))
        let blocks: [(SegmentType, CGFloat)] = details.segments.map { seg in
            (seg.type, max(0.015, CGFloat(seg.durationSec) / CGFloat(totalSegDur)))
        }
        let activity = ActivityBreakdownModel(
            segmentBlocks: blocks,
            ridingDurationText: TelemetryFormat.duration(s.ridingTimeSec),
            liftDurationText: TelemetryFormat.duration(s.liftTimeSec),
            restDurationText: TelemetryFormat.duration(s.idleTimeSec + s.hikeTimeSec)
        )

        let chartPts = downsamplePoints(details.points, maxCount: 220)
        let minAlt = chartPts.map(\.fusedAltM).min() ?? s.minAltitudeM
        let maxAlt = chartPts.map(\.fusedAltM).max() ?? s.maxAltitudeM
        let maxSpd = max(s.maxSpeedKmh, chartPts.map { $0.speedMps * 3.6 }.max() ?? 0)
        let safeBase = sanitizeFileStem(s.title, fallback: "gudauri_session")

        return HighlightsReportModel(
            isSingleRun: false,
            eyebrow: "SNOWBOARDMASTER · GUDAURI HIGHLIGHTS",
            title: s.title.isEmpty ? "Gudauri Session" : s.title,
            subtitle: "\(dateStr) · \(startTimeStr)–\(endTimeStr) · \(disciplineLabel)\(gearSuffix)",
            badgePrimary: "\(runs.count) RUNS",
            badgeSecondary: "\(lifts.count) LIFTS",
            badgeDifficulty: nil,
            isSimulated: s.isSimulated,
            discipline: s.discipline,
            heroMetrics: heroMetrics,
            primaryPoints: details.points,
            contextPoints: [],
            primaryJumps: details.jumps,
            chartPoints: chartPts,
            chartMinAltLabel: TelemetryFormat.altitude(minAlt, unitSystem),
            chartMaxAltLabel: TelemetryFormat.altitude(maxAlt, unitSystem),
            chartMaxSpeedLabel: "\(TelemetryFormat.speedInt(maxSpd, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
            activityBreakdown: activity,
            highlights: highlights,
            notesText: notesClean,
            suggestedFileName: "\(safeBase)_highlights.pdf"
        )
    }

    private static func buildSingleRunReport(
        details: SessionDetails,
        run: Segment,
        runNumber: Int,
        allRuns: [Segment],
        unitSystem: UnitSystem,
        personalRecords: PersonalRecords,
        disciplineLabel: String,
        notesClean: String?
    ) -> HighlightsReportModel {
        let s = details.session
        let dateStr = TelemetryFormat.dayLabel(run.startTimeMs)
        let startTimeStr = TelemetryFormat.timeOnly(run.startTimeMs)
        let endTimeStr = TelemetryFormat.timeOnly(run.endTimeMs)
        let gearSuffix = (s.gearName?.isEmpty == false) ? " · \(s.gearName!)" : ""

        let runPoints = details.points.filter { (run.startTimeMs...run.endTimeMs).contains($0.timestampMs) }
        let runJumps = details.jumps.filter { (run.startTimeMs...run.endTimeMs).contains($0.timestampMs) }

        let isFastestOfDay = allRuns.count > 1 && (allRuns.map(\.maxSpeedKmh).max() ?? 0) <= run.maxSpeedKmh + 0.05 && run.maxSpeedKmh > 0
        let isTallestOfDay = allRuns.count > 1 && (allRuns.map(\.verticalDropM).max() ?? 0) <= run.verticalDropM + 0.5 && run.verticalDropM > 0
        let isLongestOfDay = allRuns.count > 1 && (allRuns.map(\.distanceM).max() ?? 0) <= run.distanceM + 1.0 && run.distanceM > 0

        let isTopSpeedPr = run.maxSpeedKmh >= 5 && personalRecords.topSpeedKmh > 0 && run.maxSpeedKmh >= personalRecords.topSpeedKmh - 0.05
        let isLongestPr = run.distanceM >= 100 && personalRecords.longestRunM > 0 && run.distanceM >= personalRecords.longestRunM - 1.0

        let speedBadge = isTopSpeedPr ? "PR" : (isFastestOfDay ? "DAY #1" : nil)
        let vertBadge = isTallestOfDay ? "DAY #1" : nil
        let distBadge = isLongestPr ? "PR" : (isLongestOfDay ? "DAY #1" : nil)

        let startAlt = runPoints.first?.fusedAltM ?? s.maxAltitudeM
        let endAlt = runPoints.last?.fusedAltM ?? s.minAltitudeM

        let heroMetrics: [HeroMetricTileModel] = [
            HeroMetricTileModel(
                label: "MAX SPEED",
                value: "\(TelemetryFormat.speedValue(run.maxSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
                subtitle: "Avg \(TelemetryFormat.speedValue(run.avgSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
                accentRole: .primaryOrange,
                badgeText: speedBadge
            ),
            HeroMetricTileModel(
                label: "VERTICAL DROP",
                value: TelemetryFormat.altitude(run.verticalDropM, unitSystem),
                subtitle: "\(TelemetryFormat.altitude(startAlt, unitSystem)) → \(TelemetryFormat.altitude(endAlt, unitSystem))",
                accentRole: .accentEmerald,
                badgeText: vertBadge
            ),
            HeroMetricTileModel(
                label: "RUN DISTANCE",
                value: TelemetryFormat.distance(run.distanceM, unitSystem),
                subtitle: "Sector: \(run.matchedSector)",
                accentRole: .accentEmerald,
                badgeText: distBadge
            ),
            HeroMetricTileModel(
                label: "RUN DURATION",
                value: TelemetryFormat.duration(run.durationSec),
                subtitle: "\(startTimeStr) – \(endTimeStr)",
                accentRole: .primaryOrange,
                badgeText: nil
            ),
            HeroMetricTileModel(
                label: "MAX SLOPE",
                value: "\(Int(run.maxSlopeDeg.rounded()))°",
                subtitle: "Avg \(Int(run.avgSlopeDeg.rounded()))° · \(Int(run.offPistePercent.rounded()))% Off-Piste",
                accentRole: .pisteBlue,
                badgeText: nil
            ),
            HeroMetricTileModel(
                label: "JUMPS & PEAK G",
                value: "\(run.jumpCount) · \(TelemetryFormat.gForce(run.maxGForce))",
                subtitle: run.matchedDifficulty.label,
                accentRole: .freeridePurple,
                badgeText: nil
            )
        ]

        var dayAwards: [String] = []
        if isFastestOfDay { dayAwards.append("Fastest") }
        if isTallestOfDay { dayAwards.append("Tallest") }
        if isLongestOfDay { dayAwards.append("Longest") }

        let vertSharePct = s.verticalDropM > 1.0 ? min(100, max(1, Int(((run.verticalDropM / s.verticalDropM) * 100.0).rounded()))) : 100
        let speedDelta = run.maxSpeedKmh - s.avgRidingSpeedKmh
        let speedDeltaStr = speedDelta >= 0
            ? "+\(TelemetryFormat.speedValue(speedDelta, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem)) vs day avg"
            : "\(TelemetryFormat.speedValue(speedDelta, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem)) vs day avg"

        let bestRunJump = runJumps.max { $0.airtimeSec < $1.airtimeSec }
        let groomedPct = min(100, max(0, 100 - Int(run.offPistePercent.rounded())))

        let highlights: [HighlightAwardModel] = [
            HighlightAwardModel(
                category: "TRAIL & SECTOR",
                value: run.matchedFeatureName,
                subtitle: "\(run.matchedSector) · \(Int(run.offPistePercent.rounded()))% Off-Piste / \(groomedPct)% Piste",
                accentRole: .primaryOrange,
                difficulty: run.matchedDifficulty
            ),
            HighlightAwardModel(
                category: "DAY STANDING",
                value: !dayAwards.isEmpty ? "\(dayAwards.joined(separator: " & ")) Run" : "Run #\(runNumber) of \(max(1, allRuns.count))",
                subtitle: "\(vertSharePct)% of day's vertical · \(speedDeltaStr)",
                accentRole: .accentEmerald,
                difficulty: nil
            ),
            HighlightAwardModel(
                category: "ELEVATION PROFILE",
                value: "\(TelemetryFormat.altitude(startAlt, unitSystem)) → \(TelemetryFormat.altitude(endAlt, unitSystem))",
                subtitle: "Drop \(TelemetryFormat.altitude(run.verticalDropM, unitSystem)) in \(TelemetryFormat.duration(run.durationSec))",
                accentRole: .pisteBlue,
                difficulty: nil
            ),
            bestRunJump.map { jmp in
                HighlightAwardModel(
                    category: "BEST JUMP ON RUN",
                    value: String(format: "%.2fs air", jmp.airtimeSec),
                    subtitle: "\(TelemetryFormat.distance(Double(jmp.estimatedDistanceM), unitSystem)) dist · \(TelemetryFormat.speedInt(jmp.takeoffSpeedKmh, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem)) takeoff",
                    accentRole: .freeridePurple,
                    difficulty: nil
                )
            } ?? HighlightAwardModel(
                category: "CARVING & PITCH",
                value: "\(TelemetryFormat.gForce(run.maxGForce)) peak load",
                subtitle: "Steepest pitch \(Int(run.maxSlopeDeg.rounded()))° · Avg \(Int(run.avgSlopeDeg.rounded()))°",
                accentRole: .freeridePurple,
                difficulty: nil
            )
        ]

        let effectivePts = runPoints.isEmpty ? details.points : runPoints
        let chartPts = downsamplePoints(effectivePts, maxCount: 180)
        let minAlt = chartPts.map(\.fusedAltM).min() ?? min(startAlt, endAlt)
        let maxAlt = chartPts.map(\.fusedAltM).max() ?? max(startAlt, endAlt)
        let maxSpd = max(run.maxSpeedKmh, chartPts.map { $0.speedMps * 3.6 }.max() ?? 0)

        let safeSession = sanitizeFileStem(s.title, fallback: "gudauri")
        let safeRun = sanitizeFileStem(run.matchedFeatureName, fallback: "run_\(runNumber)")

        return HighlightsReportModel(
            isSingleRun: true,
            eyebrow: "SNOWBOARDMASTER · RUN #\(runNumber) HIGHLIGHTS",
            title: "Run #\(runNumber) · \(run.matchedFeatureName)",
            subtitle: "\(dateStr) · \(startTimeStr) · \(s.title) · \(disciplineLabel)\(gearSuffix)",
            badgePrimary: run.matchedDifficulty.label.uppercased(),
            badgeSecondary: run.matchedSector.uppercased(),
            badgeDifficulty: run.matchedDifficulty,
            isSimulated: s.isSimulated,
            discipline: s.discipline,
            heroMetrics: heroMetrics,
            primaryPoints: effectivePts,
            contextPoints: details.points,
            primaryJumps: runJumps,
            chartPoints: chartPts,
            chartMinAltLabel: TelemetryFormat.altitude(minAlt, unitSystem),
            chartMaxAltLabel: TelemetryFormat.altitude(maxAlt, unitSystem),
            chartMaxSpeedLabel: "\(TelemetryFormat.speedInt(maxSpd, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))",
            activityBreakdown: nil,
            highlights: highlights,
            notesText: notesClean,
            suggestedFileName: "\(safeSession)_run\(runNumber)_\(safeRun)_highlights.pdf"
        )
    }

    static func downsamplePoints(_ points: [TrackPoint], maxCount: Int) -> [TrackPoint] {
        guard points.count > maxCount, maxCount >= 2 else { return points }
        let step = Double(points.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { idx in
            let src = min(points.count - 1, max(0, Int((Double(idx) * step).rounded())))
            return points[src]
        }
    }

    static func sanitizeFileStem(_ raw: String, fallback: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "_-")
        if let hebStart = Unicode.Scalar(0x0590), let hebEnd = Unicode.Scalar(0x05FF) {
            allowed.insert(charactersIn: hebStart...hebEnd)
        }
        let mapped = String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        let collapsed = mapped.replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return collapsed.isEmpty ? fallback : collapsed
    }
}

// MARK: - Native iOS One-Page Alpine Dark Highlights PDF Exporter

enum HighlightsPdfExporter {
    private static let pageW: CGFloat = 595
    private static let pageH: CGFloat = 842
    private static let virtualW: CGFloat = 1190
    private static let virtualH: CGFloat = 1684
    private static let padX: CGFloat = 44
    private static let padTop: CGFloat = 38

    private static let cBg = UIColor(red: 9/255, green: 14/255, blue: 26/255, alpha: 1)
    private static let cSurface = UIColor(red: 19/255, green: 27/255, blue: 46/255, alpha: 1)
    private static let cSurfaceElev = UIColor(red: 28/255, green: 39/255, blue: 66/255, alpha: 1)
    private static let cBorder = UIColor(red: 39/255, green: 53/255, blue: 82/255, alpha: 1)
    private static let cPrimary = UIColor(red: 249/255, green: 115/255, blue: 22/255, alpha: 1)
    private static let cAccent = UIColor(red: 16/255, green: 185/255, blue: 129/255, alpha: 1)
    private static let cTextPrimary = UIColor(red: 248/255, green: 250/255, blue: 252/255, alpha: 1)
    private static let cTextSecondary = UIColor(red: 203/255, green: 213/255, blue: 225/255, alpha: 1)
    private static let cTextMuted = UIColor(red: 148/255, green: 163/255, blue: 184/255, alpha: 1)

    private static let cPisteGreen = UIColor(red: 34/255, green: 197/255, blue: 94/255, alpha: 1)
    private static let cPisteBlue = UIColor(red: 59/255, green: 130/255, blue: 246/255, alpha: 1)
    private static let cPisteRed = UIColor(red: 239/255, green: 68/255, blue: 68/255, alpha: 1)
    private static let cPisteBlack = UIColor(red: 226/255, green: 232/255, blue: 240/255, alpha: 1)
    private static let cFreeride = UIColor(red: 168/255, green: 85/255, blue: 247/255, alpha: 1)
    private static let cLiftAmber = UIColor(red: 245/255, green: 158/255, blue: 11/255, alpha: 1)

    private static let cSpeedLow = UIColor(red: 6/255, green: 182/255, blue: 212/255, alpha: 1)
    private static let cSpeedMid = UIColor(red: 245/255, green: 158/255, blue: 11/255, alpha: 1)
    private static let cSpeedHigh = UIColor(red: 239/255, green: 68/255, blue: 68/255, alpha: 1)

    static func writeTempPdfFile(
        report: HighlightsReportModel,
        resortRepository: GudauriResortRepository?
    ) throws -> URL {
        let data = renderPdfData(report: report, resortRepository: resortRepository)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(report.suggestedFileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func renderPdfData(
        report: HighlightsReportModel,
        resortRepository: GudauriResortRepository?
    ) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: report.title,
            kCGPDFContextCreator as String: "SnowboardMaster Gudauri iOS"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH), format: format)
        return renderer.pdfData { pdfCtx in
            pdfCtx.beginPage()
            let cg = pdfCtx.cgContext
            cg.saveGState()
            cg.scaleBy(x: pageW / virtualW, y: pageH / virtualH)
            drawPoster(cg: cg, report: report, resortRepository: resortRepository)
            cg.restoreGState()
        }
    }

    private static func drawPoster(
        cg: CGContext,
        report: HighlightsReportModel,
        resortRepository: GudauriResortRepository?
    ) {
        let contentW = virtualW - padX * 2
        let hasNotes = !(report.notesText ?? "").isEmpty

        cBg.setFill()
        cg.fill(CGRect(x: 0, y: 0, width: virtualW, height: virtualH))

        var y = padTop
        let headerRect = CGRect(x: padX, y: y, width: contentW, height: 146)
        drawHeaderCard(cg: cg, rect: headerRect, report: report)
        y = headerRect.maxY + 18

        let heroRect = CGRect(x: padX, y: y, width: contentW, height: 218)
        drawHeroGrid(cg: cg, rect: heroRect, tiles: report.heroMetrics)
        y = heroRect.maxY + 18

        let mapH: CGFloat = hasNotes ? 416 : 506
        let chartH: CGFloat = hasNotes ? 298 : 316
        let highH: CGFloat = hasNotes ? 276 : 286
        let gap: CGFloat = hasNotes ? 16 : 18

        let mapRect = CGRect(x: padX, y: y, width: contentW, height: mapH)
        drawMapCard(cg: cg, rect: mapRect, report: report, resortRepository: resortRepository)
        y = mapRect.maxY + gap

        let chartRect = CGRect(x: padX, y: y, width: contentW, height: chartH)
        drawChartCard(cg: cg, rect: chartRect, report: report)
        y = chartRect.maxY + gap

        let highRect = CGRect(x: padX, y: y, width: contentW, height: highH)
        drawHighlightsGrid(cg: cg, rect: highRect, items: report.highlights)
        y = highRect.maxY + gap

        if let notes = report.notesText, !notes.isEmpty {
            let notesRect = CGRect(x: padX, y: y, width: contentW, height: 100)
            drawNotesCard(cg: cg, rect: notesRect, notes: notes)
        }

        drawText("SnowboardMaster Gudauri · Offline Alpine Telemetry", in: CGRect(x: padX, y: virtualH - 36, width: contentW * 0.55, height: 22), size: 14, color: cTextMuted, bold: false)
        drawText("Gudauri Ski Resort · Greater Caucasus, Georgia", in: CGRect(x: padX + contentW * 0.45, y: virtualH - 36, width: contentW * 0.55, height: 22), size: 14, color: cTextMuted, bold: false, align: .right)
    }

    private static func drawHeaderCard(cg: CGContext, rect: CGRect, report: HighlightsReportModel) {
        drawBentoCard(cg: cg, rect: rect, borderColor: cPrimary.withAlphaComponent(0.45))
        let accent = report.badgeDifficulty.map(colorForDifficulty) ?? cPrimary
        fillRounded(cg: cg, rect: CGRect(x: rect.minX + 16, y: rect.minY + 20, width: 7, height: rect.height - 40), radius: 3.5, color: accent)

        let rightBadgeW: CGFloat = 220
        let textLeft = rect.minX + 38
        let textW = rect.width - rightBadgeW - 72

        drawText(report.eyebrow, in: CGRect(x: textLeft, y: rect.minY + 18, width: textW, height: 24), size: 16.5, color: cPrimary, bold: true)
        drawText(report.title, in: CGRect(x: textLeft, y: rect.minY + 46, width: textW, height: 46), size: 33, color: cTextPrimary, bold: true, naturalBidi: true)
        drawText(report.subtitle, in: CGRect(x: textLeft, y: rect.minY + 97, width: textW, height: 28), size: 19, color: cTextSecondary, bold: false, naturalBidi: true)

        let badgeBox = CGRect(x: rect.maxX - rightBadgeW - 18, y: rect.minY + 20, width: rightBadgeW, height: rect.height - 40)
        drawBentoCard(cg: cg, rect: badgeBox, fill: accent.withAlphaComponent(0.14), borderColor: accent.withAlphaComponent(0.62), radius: 18)

        if let sec = report.badgeSecondary {
            drawText(report.badgePrimary, in: CGRect(x: badgeBox.minX + 8, y: badgeBox.minY + 20, width: badgeBox.width - 16, height: 32), size: 24, color: cTextPrimary, bold: true, align: .center)
            drawText(sec, in: CGRect(x: badgeBox.minX + 8, y: badgeBox.minY + 56, width: badgeBox.width - 16, height: 24), size: 16, color: report.badgeDifficulty != nil ? accent : cTextSecondary, bold: true, align: .center)
        } else {
            drawText(report.badgePrimary, in: CGRect(x: badgeBox.minX + 8, y: badgeBox.midY - 16, width: badgeBox.width - 16, height: 32), size: 24, color: cTextPrimary, bold: true, align: .center)
        }
    }

    private static func drawHeroGrid(cg: CGContext, rect: CGRect, tiles: [HeroMetricTileModel]) {
        let cols = 3
        let rows = 2
        let gap: CGFloat = 14
        let tileW = (rect.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let tileH = (rect.height - gap * CGFloat(rows - 1)) / CGFloat(rows)

        for (idx, tile) in tiles.prefix(6).enumerated() {
            let col = idx % cols
            let row = idx / cols
            let tr = CGRect(
                x: rect.minX + CGFloat(col) * (tileW + gap),
                y: rect.minY + CGFloat(row) * (tileH + gap),
                width: tileW,
                height: tileH
            )
            let accent = colorForAccent(tile.accentRole)
            let border = tile.badgeText != nil ? cLiftAmber.withAlphaComponent(0.68) : cBorder
            drawBentoCard(cg: cg, rect: tr, borderColor: border, radius: 18)

            fillCircle(cg: cg, center: CGPoint(x: tr.minX + 22, y: tr.minY + 23), radius: 5.5, color: accent)
            drawText(tile.label, in: CGRect(x: tr.minX + 34, y: tr.minY + 13, width: tr.width - 100, height: 22), size: 14.5, color: cTextMuted, bold: true)

            if let badge = tile.badgeText {
                drawRightPill(cg: cg, right: tr.maxX - 14, top: tr.minY + 11, text: badge, color: cLiftAmber)
            }

            drawText(tile.value, in: CGRect(x: tr.minX + 18, y: tr.minY + 38, width: tr.width - 32, height: 34), size: 28, color: cTextPrimary, bold: true)
            drawText(tile.subtitle, in: CGRect(x: tr.minX + 18, y: tr.minY + 74, width: tr.width - 32, height: 22), size: 15, color: cTextSecondary, bold: false)
        }
    }

    private static func drawMapCard(
        cg: CGContext,
        rect: CGRect,
        report: HighlightsReportModel,
        resortRepository: GudauriResortRepository?
    ) {
        drawBentoCard(cg: cg, rect: rect, radius: 22)
        let vp = rect.insetBy(dx: 12, dy: 12)

        cg.saveGState()
        let clip = UIBezierPath(roundedRect: vp, cornerRadius: 16)
        clip.addClip()

        UIColor(red: 11/255, green: 19/255, blue: 36/255, alpha: 1).setFill()
        cg.fill(vp)

        let proj = WebMercatorMath.buildViewport(
            points: report.primaryPoints,
            targetAspectRatio: Double(vp.width / vp.height)
        )

        var drewSat = false
        if let proj {
            drewSat = drawOfflineSatelliteTiles(cg: cg, viewport: vp, proj: proj)
        }

        if drewSat {
            cBg.withAlphaComponent(0.48).setFill()
            cg.fill(vp)
        } else {
            drawTopoGrid(cg: cg, viewport: vp)
        }

        if let proj {
            if let repo = resortRepository {
                drawResortOverlay(cg: cg, viewport: vp, proj: proj, repo: repo)
            }
            if report.isSingleRun && report.contextPoints.count >= 2 {
                drawContextLine(cg: cg, viewport: vp, proj: proj, points: report.contextPoints)
            }
            if report.primaryPoints.count >= 2 {
                drawSpeedTrack(cg: cg, viewport: vp, proj: proj, points: report.primaryPoints, isSingleRun: report.isSingleRun)
            }
            for jump in report.primaryJumps {
                let (nx, ny) = proj.projectToNormalized(lat: jump.lat, lon: jump.lon)
                drawPin(cg: cg, pt: CGPoint(x: vp.minX + nx * vp.width, y: vp.minY + ny * vp.height), radius: 8.5, color: cFreeride)
            }
            if let first = report.primaryPoints.first, let last = report.primaryPoints.last {
                let (sx, sy) = proj.projectToNormalized(lat: first.lat, lon: first.lon)
                let (ex, ey) = proj.projectToNormalized(lat: last.lat, lon: last.lon)
                drawPin(cg: cg, pt: CGPoint(x: vp.minX + sx * vp.width, y: vp.minY + sy * vp.height), radius: 9.5, color: cAccent)
                drawPin(cg: cg, pt: CGPoint(x: vp.minX + ex * vp.width, y: vp.minY + ey * vp.height), radius: 9.5, color: cPisteRed)
            }
        } else {
            drawText("No GPS track points recorded", in: CGRect(x: vp.minX, y: vp.midY - 16, width: vp.width, height: 32), size: 22, color: cTextMuted, bold: true, align: .center)
        }

        // Top-left label chip
        let mapTitle = drewSat ? "GUDAURI SATELLITE · SPEED TRACK" : "GPS SPEED TRACK"
        let topChip = CGRect(x: vp.minX + 14, y: vp.minY + 14, width: 320, height: 34)
        drawBentoCard(cg: cg, rect: topChip, fill: cSurface.withAlphaComponent(0.84), borderColor: cBorder, radius: 12)
        drawText(mapTitle, in: CGRect(x: topChip.minX + 12, y: topChip.minY + 8, width: topChip.width - 24, height: 20), size: 13.5, color: cTextPrimary, bold: true)

        cg.restoreGState()
    }

    private static func drawOfflineSatelliteTiles(cg: CGContext, viewport: CGRect, proj: MapViewportProjection) -> Bool {
        let leftWx = proj.centerWorldX - proj.worldSpanX / 2.0
        let topWy = proj.centerWorldY - proj.worldSpanY / 2.0
        let scaleX = viewport.width / CGFloat(proj.worldSpanX)
        let scaleY = viewport.height / CGFloat(proj.worldSpanY)
        var anyDrawn = false

        for tx in proj.tileMinX...proj.tileMaxX {
            for ty in proj.tileMinY...proj.tileMaxY {
                let dx = viewport.minX + CGFloat(Double(tx) * 256.0 - leftWx) * scaleX
                let dy = viewport.minY + CGFloat(Double(ty) * 256.0 - topWy) * scaleY
                let dest = CGRect(x: dx, y: dy, width: 256 * scaleX + 0.6, height: 256 * scaleY + 0.6)

                if let img = loadSatelliteTileImage(zoom: proj.zoom, tx: tx, ty: ty) {
                    img.draw(in: dest)
                    anyDrawn = true
                }
            }
        }
        return anyDrawn
    }

    private static func loadSatelliteTileImage(zoom: Int, tx: Int, ty: Int) -> UIImage? {
        let bundleRoot = Bundle.main.bundleURL.appendingPathComponent("WebAssets/assets/map/satellite")
        for z in stride(from: zoom, through: 11, by: -1) {
            let shift = zoom - z
            let px = tx >> shift
            let py = ty >> shift
            let tileURL = bundleRoot.appendingPathComponent("\(z)/\(px)/\(py).jpg")
            if let data = try? Data(contentsOf: tileURL), let full = UIImage(data: data), let cgImg = full.cgImage {
                if shift == 0 { return full }
                let divs = 1 << shift
                let sw = cgImg.width / divs
                let sh = cgImg.height / divs
                let sx = (tx & (divs - 1)) * sw
                let sy = (ty & (divs - 1)) * sh
                if let cropped = cgImg.cropping(to: CGRect(x: sx, y: sy, width: sw, height: sh)) {
                    return UIImage(cgImage: cropped)
                }
            }
        }
        return nil
    }

    private static func drawTopoGrid(cg: CGContext, viewport: CGRect) {
        cg.saveGState()
        cBorder.withAlphaComponent(0.45).setStroke()
        cg.setLineWidth(1.5)
        var x = viewport.minX + 64
        while x < viewport.maxX {
            cg.move(to: CGPoint(x: x, y: viewport.minY))
            cg.addLine(to: CGPoint(x: x, y: viewport.maxY))
            x += 64
        }
        var y = viewport.minY + 64
        while y < viewport.maxY {
            cg.move(to: CGPoint(x: viewport.minX, y: y))
            cg.addLine(to: CGPoint(x: viewport.maxX, y: y))
            y += 64
        }
        cg.strokePath()
        cg.restoreGState()
    }

    private static func drawResortOverlay(cg: CGContext, viewport: CGRect, proj: MapViewportProjection, repo: GudauriResortRepository) {
        cg.saveGState()
        cg.setLineWidth(2.4)
        cg.setLineCap(.round)
        for piste in repo.pistes where piste.coordinates.count >= 2 {
            colorForDifficulty(piste.difficulty).withAlphaComponent(0.36).setStroke()
            strokeGeoCoords(cg: cg, viewport: viewport, proj: proj, coords: piste.coordinates)
        }
        cTextSecondary.withAlphaComponent(0.38).setStroke()
        cg.setLineWidth(1.9)
        cg.setLineDash(phase: 0, lengths: [8, 7])
        for lift in repo.lifts where lift.coordinates.count >= 2 {
            strokeGeoCoords(cg: cg, viewport: viewport, proj: proj, coords: lift.coordinates)
        }
        cg.restoreGState()
    }

    private static func strokeGeoCoords(cg: CGContext, viewport: CGRect, proj: MapViewportProjection, coords: [GeoPoint3D]) {
        let path = UIBezierPath()
        var anyInside = false
        for (idx, c) in coords.enumerated() {
            let (nx, ny) = proj.projectToNormalized(lat: c.lat, lon: c.lon)
            if (-0.25...1.25).contains(nx) && (-0.25...1.25).contains(ny) { anyInside = true }
            let pt = CGPoint(x: viewport.minX + nx * viewport.width, y: viewport.minY + ny * viewport.height)
            if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        if anyInside { path.stroke() }
    }

    private static func drawContextLine(cg: CGContext, viewport: CGRect, proj: MapViewportProjection, points: [TrackPoint]) {
        cg.saveGState()
        let path = UIBezierPath()
        for (idx, pt) in points.enumerated() {
            let (nx, ny) = proj.projectToNormalized(lat: pt.lat, lon: pt.lon)
            let p = CGPoint(x: viewport.minX + nx * viewport.width, y: viewport.minY + ny * viewport.height)
            if idx == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        cTextMuted.withAlphaComponent(0.32).setStroke()
        path.lineWidth = 3.2
        path.lineCapStyle = .round
        path.stroke()
        cg.restoreGState()
    }

    private static func drawSpeedTrack(cg: CGContext, viewport: CGRect, proj: MapViewportProjection, points: [TrackPoint], isSingleRun: Bool) {
        let sampled = HighlightsReportBuilder.downsamplePoints(points, maxCount: 420)
        guard sampled.count >= 2 else { return }

        let projected: [CGPoint] = sampled.map { pt in
            let (nx, ny) = proj.projectToNormalized(lat: pt.lat, lon: pt.lon)
            return CGPoint(x: viewport.minX + nx * viewport.width, y: viewport.minY + ny * viewport.height)
        }

        cg.saveGState()
        let halo = UIBezierPath()
        for (i, p) in projected.enumerated() {
            if i == 0 { halo.move(to: p) } else { halo.addLine(to: p) }
        }
        cBg.withAlphaComponent(0.78).setStroke()
        halo.lineWidth = isSingleRun ? 12.0 : 9.5
        halo.lineCapStyle = .round
        halo.lineJoinStyle = .round
        halo.stroke()

        let maxSpd = max(25.0, sampled.map { $0.speedMps * 3.6 }.max() ?? 25.0)
        for i in 1..<sampled.count {
            let p0 = sampled[i - 1]
            let p1 = sampled[i]
            let segPath = UIBezierPath()
            segPath.move(to: projected[i - 1])
            segPath.addLine(to: projected[i])
            segPath.lineCapStyle = .round

            if !isSingleRun && (p0.segmentType == .LIFT || p1.segmentType == .LIFT) {
                cLiftAmber.withAlphaComponent(0.72).setStroke()
                segPath.lineWidth = 3.4
                segPath.setLineDash([9, 7], count: 2, phase: 0)
            } else {
                let spd = ((p0.speedMps + p1.speedMps) * 0.5) * 3.6
                let norm = CGFloat(min(1.0, max(0.0, spd / maxSpd)))
                speedRampColor(norm).setStroke()
                segPath.lineWidth = isSingleRun ? 7.2 : 5.5
            }
            segPath.stroke()
        }
        cg.restoreGState()
    }

    private static func drawPin(cg: CGContext, pt: CGPoint, radius: CGFloat, color: UIColor) {
        fillCircle(cg: cg, center: pt, radius: radius + 3, color: cTextPrimary)
        fillCircle(cg: cg, center: pt, radius: radius, color: color)
    }

    private static func drawChartCard(cg: CGContext, rect: CGRect, report: HighlightsReportModel) {
        drawBentoCard(cg: cg, rect: rect, radius: 20)
        drawText("ELEVATION & SPEED PROFILE", in: CGRect(x: rect.minX + 20, y: rect.minY + 14, width: 340, height: 22), size: 15, color: cTextMuted, bold: true)

        let legendStr = "Alt (\(report.chartMinAltLabel)–\(report.chartMaxAltLabel))   ·   Peak Speed \(report.chartMaxSpeedLabel)"
        drawText(legendStr, in: CGRect(x: rect.minX + 340, y: rect.minY + 14, width: rect.width - 360, height: 22), size: 14.5, color: cTextSecondary, bold: true, align: .right)

        let hasActivity = report.activityBreakdown != nil
        let plotBottom = hasActivity ? rect.maxY - 72 : rect.maxY - 20
        let plotRect = CGRect(x: rect.minX + 20, y: rect.minY + 46, width: rect.width - 40, height: plotBottom - (rect.minY + 46))

        cg.saveGState()
        cBorder.withAlphaComponent(0.6).setStroke()
        cg.setLineWidth(1.3)
        for g in 0...3 {
            let gy = plotRect.minY + plotRect.height * (CGFloat(g) / 3.0)
            cg.move(to: CGPoint(x: plotRect.minX, y: gy))
            cg.addLine(to: CGPoint(x: plotRect.maxX, y: gy))
        }
        cg.strokePath()
        cg.restoreGState()

        let pts = report.chartPoints
        if pts.count >= 2 {
            let minAlt = pts.map(\.fusedAltM).min()!
            let maxAlt = max(minAlt + 20.0, pts.map(\.fusedAltM).max()!)
            let maxSpd = max(15.0, pts.map { $0.speedMps * 3.6 }.max()!)

            let altPath = UIBezierPath()
            let altFill = UIBezierPath()
            let spdPath = UIBezierPath()

            for (idx, pt) in pts.enumerated() {
                let x = plotRect.minX + (CGFloat(idx) / CGFloat(pts.count - 1)) * plotRect.width
                let altNorm = CGFloat(min(1.0, max(0.0, (pt.fusedAltM - minAlt) / (maxAlt - minAlt))))
                let spdNorm = CGFloat(min(1.0, max(0.0, (pt.speedMps * 3.6) / maxSpd)))
                let yAlt = plotRect.minY + plotRect.height * (1.0 - altNorm)
                let ySpd = plotRect.minY + plotRect.height * (1.0 - spdNorm)

                if idx == 0 {
                    altPath.move(to: CGPoint(x: x, y: yAlt))
                    altFill.move(to: CGPoint(x: x, y: plotRect.maxY))
                    altFill.addLine(to: CGPoint(x: x, y: yAlt))
                    spdPath.move(to: CGPoint(x: x, y: ySpd))
                } else {
                    altPath.addLine(to: CGPoint(x: x, y: yAlt))
                    altFill.addLine(to: CGPoint(x: x, y: yAlt))
                    spdPath.addLine(to: CGPoint(x: x, y: ySpd))
                }
                if idx == pts.count - 1 {
                    altFill.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                    altFill.close()
                }
            }

            cPisteBlue.withAlphaComponent(0.20).setFill()
            altFill.fill()

            cPisteBlue.setStroke()
            altPath.lineWidth = 4.0
            altPath.lineCapStyle = .round
            altPath.stroke()

            cPrimary.setStroke()
            spdPath.lineWidth = 3.2
            spdPath.setLineDash([11, 7], count: 2, phase: 0)
            spdPath.stroke()

            let tStart = pts.first!.timestampMs
            let tSpan = max(1, pts.last!.timestampMs - tStart)
            for jmp in report.primaryJumps {
                let frac = CGFloat(min(1.0, max(0.0, Double(jmp.timestampMs - tStart) / Double(tSpan))))
                drawPin(cg: cg, pt: CGPoint(x: plotRect.minX + frac * plotRect.width, y: plotRect.minY + 12), radius: 5, color: cFreeride)
            }
        }

        if let act = report.activityBreakdown {
            let actRect = CGRect(x: rect.minX + 20, y: plotBottom + 14, width: rect.width - 40, height: 42)
            let barRect = CGRect(x: actRect.minX, y: actRect.midY - 10, width: actRect.width * 0.46, height: 20)
            fillRounded(cg: cg, rect: barRect, radius: 8, color: cSurfaceElev)

            if !act.segmentBlocks.isEmpty {
                cg.saveGState()
                UIBezierPath(roundedRect: barRect, cornerRadius: 8).addClip()
                let totalW = max(0.001, act.segmentBlocks.map(\.1).reduce(0, +))
                var curX = barRect.minX
                for (t, w) in act.segmentBlocks {
                    let bw = (w / totalW) * barRect.width
                    let col: UIColor = (t == .RUN) ? cPisteRed : ((t == .LIFT) ? UIColor(red: 100/255, green: 116/255, blue: 139/255, alpha: 1) : cTextSecondary)
                    col.setFill()
                    cg.fill(CGRect(x: curX, y: barRect.minY, width: max(1, bw - 1.2), height: barRect.height))
                    curX += bw
                }
                cg.restoreGState()
            }

            let summaryText = "Riding \(act.ridingDurationText)   ·   Lifts \(act.liftDurationText)   ·   Rest \(act.restDurationText)"
            drawText(summaryText, in: CGRect(x: barRect.maxX + 18, y: actRect.midY - 11, width: actRect.maxX - barRect.maxX - 18, height: 24), size: 15.5, color: cTextPrimary, bold: true, align: .right)
        }
    }

    private static func drawHighlightsGrid(cg: CGContext, rect: CGRect, items: [HighlightAwardModel]) {
        let gap: CGFloat = 14
        let cardW = (rect.width - gap) / 2
        let cardH = (rect.height - gap) / 2

        for (idx, item) in items.prefix(4).enumerated() {
            let col = idx % 2
            let row = idx / 2
            let cr = CGRect(x: rect.minX + CGFloat(col) * (cardW + gap), y: rect.minY + CGFloat(row) * (cardH + gap), width: cardW, height: cardH)
            let accent = colorForAccent(item.accentRole)
            drawBentoCard(cg: cg, rect: cr, borderColor: accent.withAlphaComponent(0.38), radius: 18)
            fillRounded(cg: cg, rect: CGRect(x: cr.minX + 15, y: cr.minY + 18, width: 6, height: cr.height - 36), radius: 3, color: accent)

            drawText(item.category, in: CGRect(x: cr.minX + 34, y: cr.minY + 15, width: cr.width - 130, height: 22), size: 14.5, color: accent, bold: true)

            if let diff = item.difficulty, diff != .UNKNOWN {
                drawRightPill(cg: cg, right: cr.maxX - 16, top: cr.minY + 13, text: diff.label.uppercased(), color: colorForDifficulty(diff))
            }

            drawText(item.value, in: CGRect(x: cr.minX + 34, y: cr.minY + 42, width: cr.width - 52, height: 36), size: 26, color: cTextPrimary, bold: true, naturalBidi: true)
            drawText(item.subtitle, in: CGRect(x: cr.minX + 34, y: cr.minY + 84, width: cr.width - 52, height: 26), size: 16, color: cTextSecondary, bold: false, naturalBidi: true)
        }
    }

    private static func drawNotesCard(cg: CGContext, rect: CGRect, notes: String) {
        drawBentoCard(cg: cg, rect: rect, radius: 18)
        drawText("SESSION NOTES", in: CGRect(x: rect.minX + 20, y: rect.minY + 12, width: 250, height: 20), size: 14, color: cTextMuted, bold: true)
        let clean = notes.replacingOccurrences(of: "\n", with: " ")
        drawText(clean, in: CGRect(x: rect.minX + 20, y: rect.minY + 35, width: rect.width - 40, height: 54), size: 17, color: cTextSecondary, bold: false, naturalBidi: true, multiline: true)
    }

    // MARK: - Low-level drawing helpers

    private static func drawBentoCard(cg: CGContext, rect: CGRect, fill: UIColor = cSurface, borderColor: UIColor = cBorder, radius: CGFloat = 20) {
        let p = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        fill.setFill()
        p.fill()
        borderColor.setStroke()
        p.lineWidth = 2
        p.stroke()
    }

    private static func fillRounded(cg: CGContext, rect: CGRect, radius: CGFloat, color: UIColor) {
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
    }

    private static func fillCircle(cg: CGContext, center: CGPoint, radius: CGFloat, color: UIColor) {
        color.setFill()
        UIBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    private static func drawRightPill(cg: CGContext, right: CGFloat, top: CGFloat, text: String, color: UIColor) {
        let font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        let w = (text as NSString).size(withAttributes: [.font: font]).width + 20
        let pill = CGRect(x: right - w, y: top, width: w, height: 24)
        drawBentoCard(cg: cg, rect: pill, fill: color.withAlphaComponent(0.22), borderColor: color.withAlphaComponent(0.75), radius: 8)
        drawText(text, in: CGRect(x: pill.minX, y: pill.minY + 4, width: pill.width, height: 18), size: 13, color: cTextPrimary, bold: true, align: .center)
    }

    private static func drawText(
        _ text: String,
        in rect: CGRect,
        size: CGFloat,
        color: UIColor,
        bold: Bool,
        align: NSTextAlignment? = nil,
        naturalBidi: Bool = false,
        multiline: Bool = false
    ) {
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        let style = NSMutableParagraphStyle()
        if let align {
            style.alignment = align
        } else if naturalBidi {
            style.alignment = .natural
            style.baseWritingDirection = .natural
        } else {
            style.alignment = .left
        }
        style.lineBreakMode = multiline ? .byTruncatingTail : .byTruncatingTail

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        let opts: NSStringDrawingOptions = multiline ? [.usesLineFragmentOrigin, .truncatesLastVisibleLine] : [.truncatesLastVisibleLine, .usesLineFragmentOrigin]
        (text as NSString).draw(with: rect, options: opts, attributes: attrs, context: nil)
    }

    private static func colorForAccent(_ role: PdfAccentRole) -> UIColor {
        switch role {
        case .primaryOrange: return cPrimary
        case .accentEmerald: return cAccent
        case .pisteRed: return cPisteRed
        case .pisteBlue: return cPisteBlue
        case .freeridePurple: return cFreeride
        case .liftAmber: return cLiftAmber
        case .neutral: return cTextSecondary
        }
    }

    private static func colorForDifficulty(_ d: PisteDifficulty) -> UIColor {
        switch d {
        case .NOVICE: return cPisteGreen
        case .EASY: return cPisteBlue
        case .INTERMEDIATE: return cPisteRed
        case .ADVANCED: return cPisteBlack
        case .FREERIDE: return cFreeride
        case .UNKNOWN: return cPrimary
        }
    }

    private static func speedRampColor(_ t: CGFloat) -> UIColor {
        if t <= 0.5 {
            return lerp(cSpeedLow, cSpeedMid, t * 2.0)
        } else {
            return lerp(cSpeedMid, cSpeedHigh, (t - 0.5) * 2.0)
        }
    }

    private static func lerp(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        a.getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
        b.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        let f = min(1, max(0, t))
        return UIColor(red: r0 + (r1 - r0) * f, green: g0 + (g1 - g0) * f, blue: b0 + (b1 - b0) * f, alpha: 1)
    }
}
