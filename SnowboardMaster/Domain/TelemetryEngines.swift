import Foundation

final class ElevationFusionEngine {
    private var lastBaroAltM: Double?
    private var fusedAltM: Double?
    private let seaLevelPressureHpa: Float = 1013.25
    private var baroSamples = 0

    func pressureToRelativeAltitudeMeters(_ pressureHpa: Float) -> Double {
        44330.0 * (1.0 - pow(Double(pressureHpa / seaLevelPressureHpa), 1.0 / 5.255))
    }

    @discardableResult
    func onPressureSample(_ pressureHpa: Float) -> Double? {
        guard pressureHpa.isFinite, pressureHpa > 300, pressureHpa < 1100 else {
            return fusedAltM
        }
        let rawBaro = pressureToRelativeAltitudeMeters(pressureHpa)
        baroSamples += 1
        let prevBaro = lastBaroAltM
        lastBaroAltM = rawBaro

        if let prevBaro, let currentFused = fusedAltM {
            let delta = rawBaro - prevBaro
            if abs(delta) < 15.0 {
                fusedAltM = currentFused + delta
            }
        }
        return fusedAltM
    }

    func onGpsAltitude(_ gpsAltM: Double, accuracyM: Float) -> Double {
        guard gpsAltM.isFinite, accuracyM.isFinite else {
            return fusedAltM ?? 0.0
        }
        guard let current = fusedAltM else {
            fusedAltM = gpsAltM
            return gpsAltM
        }
        let hasBaro = baroSamples > 0
        let alpha: Double
        if hasBaro && accuracyM <= 12 {
            alpha = 0.04
        } else if hasBaro && accuracyM <= 25 {
            alpha = 0.015
        } else if hasBaro {
            alpha = 0.005
        } else if accuracyM <= 12 {
            alpha = 0.35
        } else if accuracyM <= 25 {
            alpha = 0.20
        } else {
            alpha = 0.10
        }
        let updated = current * (1.0 - alpha) + gpsAltM * alpha
        fusedAltM = updated
        return updated
    }

    func currentFusedAltitude() -> Double? { fusedAltM }

    func reset() {
        lastBaroAltM = nil
        fusedAltM = nil
        baroSamples = 0
    }
}

final class ImuTelemetryDetector {
    private static let gravityMps2: Float = 9.80665
    private static let freefallGThreshold: Float = 0.35
    private static let landingGThreshold: Float = 2.2
    private static let impactGThreshold: Float = 4.6
    private static let minAirtimeMs: Int64 = 250
    private static let maxAirtimeMs: Int64 = 3000
    private static let jumpCooldownMs: Int64 = 1800
    private static let impactCooldownMs: Int64 = 5000

    private var inFreefall = false
    private var freefallStartMs: Int64 = 0
    private var lastJumpMs: Int64 = 0
    private var lastImpactMs: Int64 = 0
    private var lastHighGMs: Int64 = 0
    private var pendingImpactPeakG: Float = 0

    private(set) var latestGForce: Float = 1.0

    struct DetectionResult {
        let gForce: Float
        let jump: JumpEvent?
        let impact: ImpactEvent?
    }

    func onAccelerometerSampleG(
        gx: Double,
        gy: Double,
        gz: Double,
        timestampMs: Int64,
        activeSegment: SegmentType,
        lat: Double,
        lon: Double,
        speedMps: Float
    ) -> DetectionResult {
        let g = Self.gravityMps2
        return onAccelerometerSampleMps2(
            ax: Float(gx) * g,
            ay: Float(gy) * g,
            az: Float(gz) * g,
            timestampMs: timestampMs,
            activeSegment: activeSegment,
            lat: lat,
            lon: lon,
            speedMps: speedMps
        )
    }

    func onAccelerometerSampleMps2(
        ax: Float,
        ay: Float,
        az: Float,
        timestampMs: Int64,
        activeSegment: SegmentType,
        lat: Double,
        lon: Double,
        speedMps: Float
    ) -> DetectionResult {
        guard ax.isFinite, ay.isFinite, az.isFinite, speedMps.isFinite else {
            return DetectionResult(gForce: latestGForce, jump: nil, impact: nil)
        }
        let mag = sqrt(ax * ax + ay * ay + az * az)
        let gForce = min(12.0, max(0.0, mag / Self.gravityMps2))
        latestGForce = gForce

        guard activeSegment == .RUN else {
            inFreefall = false
            pendingImpactPeakG = 0
            return DetectionResult(gForce: gForce, jump: nil, impact: nil)
        }

        var detectedJump: JumpEvent?
        var detectedImpact: ImpactEvent?

        if !inFreefall {
            if gForce < Self.freefallGThreshold && (timestampMs - lastJumpMs) > Self.jumpCooldownMs && speedMps > 3.0 {
                inFreefall = true
                freefallStartMs = timestampMs
            }
        } else {
            let airtimeMs = timestampMs - freefallStartMs
            if airtimeMs > Self.maxAirtimeMs {
                inFreefall = false
            } else if gForce >= Self.landingGThreshold {
                inFreefall = false
                if airtimeMs >= Self.minAirtimeMs {
                    let airtimeSec = Float(airtimeMs) / 1000.0
                    let estHeightM = min(18.0, max(0.15, 0.125 * Self.gravityMps2 * airtimeSec * airtimeSec))
                    let estDistM = min(80.0, max(1.0, speedMps * airtimeSec))
                    lastJumpMs = timestampMs
                    detectedJump = JumpEvent(
                        timestampMs: timestampMs,
                        lat: lat,
                        lon: lon,
                        airtimeSec: airtimeSec,
                        estimatedHeightM: estHeightM,
                        estimatedDistanceM: estDistM,
                        takeoffSpeedKmh: speedMps * 3.6
                    )
                }
            } else if gForce >= 0.75 && airtimeMs < Self.minAirtimeMs {
                inFreefall = false
            }
        }

        if gForce >= Self.impactGThreshold && (timestampMs - lastImpactMs) > Self.impactCooldownMs {
            lastHighGMs = timestampMs
            pendingImpactPeakG = max(pendingImpactPeakG, gForce)
        }
        if pendingImpactPeakG > 0 {
            if timestampMs - lastHighGMs > 2500 {
                pendingImpactPeakG = 0
            } else if speedMps < 1.3 && timestampMs - lastHighGMs >= 700 {
                detectedImpact = ImpactEvent(
                    timestampMs: timestampMs,
                    lat: lat,
                    lon: lon,
                    peakG: pendingImpactPeakG
                )
                lastImpactMs = timestampMs
                pendingImpactPeakG = 0
            }
        }

        return DetectionResult(gForce: gForce, jump: detectedJump, impact: detectedImpact)
    }

    func reset() {
        inFreefall = false
        freefallStartMs = 0
        lastJumpMs = 0
        lastImpactMs = 0
        lastHighGMs = 0
        pendingImpactPeakG = 0
        latestGForce = 1.0
    }
}

final class SegmentClassifier {
    private let resortRepository: GudauriResortRepository
    private var recentWindow: [TrackPoint] = []
    private var currentState: SegmentType = .IDLE
    private var candidateState: SegmentType?
    private var candidateCount: Int = 0

    init(resortRepository: GudauriResortRepository) {
        self.resortRepository = resortRepository
    }

    func currentSegmentType() -> SegmentType { currentState }

    func classifyNext(_ point: TrackPoint) -> SegmentType {
        recentWindow.append(point)
        if recentWindow.count > 8 {
            recentWindow.removeFirst(recentWindow.count - 8)
        }
        guard recentWindow.count >= 2, let first = recentWindow.first else {
            currentState = .IDLE
            return currentState
        }

        let dtSec = Double(max(1000, point.timestampMs - first.timestampMs)) / 1000.0
        let dAltM = point.fusedAltM - first.fusedAltM
        let vSpeedMps = dAltM / dtSec

        let tail = recentWindow.suffix(3)
        let avgSpeedMps = tail.map(\.speedMps).reduce(0, +) / Float(tail.count)
        let liftMatch = resortRepository.matchNearestLift(lat: point.lat, lon: point.lon, bearingDeg: point.bearingDeg, maxDistanceM: 45.0)
        let onLiftPath = liftMatch != nil

        let rawDetected: SegmentType
        if avgSpeedMps < 0.9 && abs(vSpeedMps) < 0.25 {
            rawDetected = .IDLE
        } else if vSpeedMps <= -0.45 && avgSpeedMps >= 1.8 {
            rawDetected = .RUN
        } else if currentState == .RUN && avgSpeedMps >= 3.2 && vSpeedMps <= 0.25 {
            rawDetected = .RUN
        } else if vSpeedMps >= 0.35 {
            if onLiftPath && (liftMatch?.bearingAligned == true || avgSpeedMps >= 1.6) {
                rawDetected = .LIFT
            } else if onLiftPath && avgSpeedMps >= 1.8 {
                rawDetected = .LIFT
            } else {
                rawDetected = .HIKE
            }
        } else if onLiftPath && avgSpeedMps >= 1.5 && vSpeedMps >= -0.15 {
            rawDetected = .LIFT
        } else if avgSpeedMps >= 0.9 && avgSpeedMps <= 3.0 && vSpeedMps > -0.2 {
            rawDetected = .HIKE
        } else {
            rawDetected = currentState
        }

        if rawDetected == currentState {
            candidateState = nil
            candidateCount = 0
            return currentState
        }

        let requiredConfirmations: Int
        if currentState == .IDLE && rawDetected == .RUN {
            requiredConfirmations = 2
        } else if rawDetected == .IDLE {
            requiredConfirmations = 4
        } else if currentState == .RUN && rawDetected == .LIFT {
            requiredConfirmations = 3
        } else {
            requiredConfirmations = 3
        }

        if candidateState == rawDetected {
            candidateCount += 1
            if candidateCount >= requiredConfirmations {
                currentState = rawDetected
                candidateState = nil
                candidateCount = 0
            }
        } else {
            candidateState = rawDetected
            candidateCount = 1
        }

        return currentState
    }

    func reset() {
        recentWindow.removeAll()
        currentState = .IDLE
        candidateState = nil
        candidateCount = 0
    }
}

final class SessionAnalyticsEngine {
    private let resortRepository: GudauriResortRepository

    init(resortRepository: GudauriResortRepository) {
        self.resortRepository = resortRepository
    }

    func buildSessionDetails(
        sessionId: Int64,
        title: String,
        rawPoints: [TrackPoint],
        jumps: [JumpEvent],
        impacts: [ImpactEvent],
        discipline: Discipline,
        gearId: Int64?,
        gearName: String?,
        notes: String,
        isSimulated: Bool,
        isFavorite: Bool = false
    ) -> SessionDetails {
        guard !rawPoints.isEmpty else {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let empty = Session(
                id: sessionId,
                title: title,
                startTimeMs: nowMs,
                endTimeMs: nowMs,
                durationSec: 0,
                ridingTimeSec: 0,
                liftTimeSec: 0,
                hikeTimeSec: 0,
                idleTimeSec: 0,
                runCount: 0,
                liftCount: 0,
                totalDistanceM: 0,
                ridingDistanceM: 0,
                verticalDropM: 0,
                verticalClimbM: 0,
                maxSpeedKmh: 0,
                avgRidingSpeedKmh: 0,
                maxAltitudeM: 0,
                minAltitudeM: 0,
                maxSlopeDeg: 0,
                maxGForce: 1.0,
                jumpCount: 0,
                impactCount: 0,
                offPistePercent: 0,
                discipline: discipline,
                gearId: gearId,
                gearName: gearName,
                notes: notes,
                isSimulated: isSimulated,
                isFavorite: isFavorite
            )
            return SessionDetails(session: empty, segments: [], points: [], jumps: [], impacts: [])
        }

        let sortedPoints = rawPoints.sorted { $0.timestampMs < $1.timestampMs }
        let enrichedPoints = computeSlopes(sortedPoints)

        var rawGroups: [(SegmentType, [TrackPoint])] = []
        for pt in enrichedPoints {
            if let lastIdx = rawGroups.indices.last, rawGroups[lastIdx].0 == pt.segmentType {
                rawGroups[lastIdx].1.append(pt)
            } else {
                rawGroups.append((pt.segmentType, [pt]))
            }
        }

        var mergedGroups: [(SegmentType, [TrackPoint])] = []
        var i = 0
        while i < rawGroups.count {
            let current = rawGroups[i]
            let next = (i + 1 < rawGroups.count) ? rawGroups[i + 1] : nil
            let afterNext = (i + 2 < rawGroups.count) ? rawGroups[i + 2] : nil
            if current.0 == .RUN,
               let next, (next.0 == .IDLE || next.0 == .HIKE),
               let afterNext, afterNext.0 == .RUN,
               let curLast = current.1.last, let afterFirst = afterNext.1.first {
                let gapSec = (afterFirst.timestampMs - curLast.timestampMs) / 1000
                if (0...25).contains(gapSec) {
                    var combined: [TrackPoint] = []
                    combined.append(contentsOf: current.1)
                    combined.append(contentsOf: next.1.map { var p = $0; p.segmentType = .RUN; return p })
                    combined.append(contentsOf: afterNext.1)
                    rawGroups[i + 2] = (.RUN, combined)
                    i += 2
                    continue
                }
            }
            mergedGroups.append(current)
            i += 1
        }

        let normalizedGroups: [(SegmentType, [TrackPoint])] = mergedGroups.map { type, pts in
            let first = pts.first!
            let last = pts.last!
            let durSec = max(1, (last.timestampMs - first.timestampMs) / 1000)
            let drop = first.fusedAltM - last.fusedAltM
            let climb = last.fusedAltM - first.fusedAltM
            let effectiveType: SegmentType
            if type == .RUN && (durSec < 12 || (drop < 18.0 && pts.count < 6)) {
                effectiveType = .IDLE
            } else if type == .LIFT && (durSec < 15 || climb < 15.0) {
                effectiveType = .IDLE
            } else {
                effectiveType = type
            }
            return (effectiveType, pts)
        }

        var finalGroups: [(SegmentType, [TrackPoint])] = []
        for (type, pts) in normalizedGroups {
            if let lastIdx = finalGroups.indices.last, finalGroups[lastIdx].0 == type {
                finalGroups[lastIdx].1.append(contentsOf: pts)
            } else {
                finalGroups.append((type, pts))
            }
        }

        let segments = finalGroups.enumerated().map { idx, pair in
            buildSegment(sessionId: sessionId, index: idx, type: pair.0, pts: pair.1, allJumps: jumps)
        }

        let runs = segments.filter { $0.type == .RUN }
        let lifts = segments.filter { $0.type == .LIFT }
        let hikes = segments.filter { $0.type == .HIKE }
        let idles = segments.filter { $0.type == .IDLE }

        let startMs = enrichedPoints.first!.timestampMs
        let endMs = enrichedPoints.last!.timestampMs
        let totalDurationSec = max(1, (endMs - startMs) / 1000)
        let ridingTimeSec = runs.map(\.durationSec).reduce(0, +)
        let liftTimeSec = lifts.map(\.durationSec).reduce(0, +)
        let hikeTimeSec = hikes.map(\.durationSec).reduce(0, +)
        let idleTimeSec = idles.map(\.durationSec).reduce(0, +)

        let ridingDistanceM = runs.map(\.distanceM).reduce(0, +)
        let totalDistanceM = segments.map(\.distanceM).reduce(0, +)
        let verticalDropM = runs.map(\.verticalDropM).reduce(0, +)
        let verticalClimbM = lifts.map(\.verticalClimbM).reduce(0, +) + hikes.map(\.verticalClimbM).reduce(0, +)
        let maxSpeedKmh = runs.map(\.maxSpeedKmh).max() ?? 0
        let avgRidingSpeedKmh: Float = ridingTimeSec > 0
            ? Float((ridingDistanceM / Double(ridingTimeSec)) * 3.6)
            : 0

        let weightedOffPiste: Float
        if !runs.isEmpty && ridingDistanceM > 1.0 {
            let weighted = runs.map { Double($0.offPistePercent) * $0.distanceM }.reduce(0, +) / ridingDistanceM
            weightedOffPiste = min(100, max(0, Float(weighted)))
        } else {
            weightedOffPiste = 0
        }

        let session = Session(
            id: sessionId,
            title: title,
            startTimeMs: startMs,
            endTimeMs: endMs,
            durationSec: totalDurationSec,
            ridingTimeSec: ridingTimeSec,
            liftTimeSec: liftTimeSec,
            hikeTimeSec: hikeTimeSec,
            idleTimeSec: idleTimeSec,
            runCount: runs.count,
            liftCount: lifts.count,
            totalDistanceM: totalDistanceM,
            ridingDistanceM: ridingDistanceM,
            verticalDropM: verticalDropM,
            verticalClimbM: verticalClimbM,
            maxSpeedKmh: maxSpeedKmh,
            avgRidingSpeedKmh: avgRidingSpeedKmh,
            maxAltitudeM: enrichedPoints.map(\.fusedAltM).max() ?? 0,
            minAltitudeM: enrichedPoints.map(\.fusedAltM).min() ?? 0,
            maxSlopeDeg: runs.map(\.maxSlopeDeg).max() ?? 0,
            maxGForce: runs.map(\.maxGForce).max() ?? 1.0,
            jumpCount: jumps.count,
            impactCount: impacts.count,
            offPistePercent: weightedOffPiste,
            discipline: discipline,
            gearId: gearId,
            gearName: gearName,
            notes: notes,
            isSimulated: isSimulated,
            isFavorite: isFavorite
        )

        var nextPtId: Int64 = 1
        let finalPoints: [TrackPoint] = finalGroups.flatMap { type, pts in
            pts.map { raw in
                var p = raw
                p.id = nextPtId
                p.sessionId = sessionId
                p.segmentType = type
                nextPtId += 1
                return p
            }
        }

        let taggedJumps = jumps.enumerated().map { idx, j in
            var copy = j
            copy.id = Int64(idx + 1)
            copy.sessionId = sessionId
            return copy
        }
        let taggedImpacts = impacts.enumerated().map { idx, imp in
            var copy = imp
            copy.id = Int64(idx + 1)
            copy.sessionId = sessionId
            return copy
        }

        return SessionDetails(session: session, segments: segments, points: finalPoints, jumps: taggedJumps, impacts: taggedImpacts)
    }

    func computePersonalRecords(sessions: [Session], runSegments: [Segment], jumps: [JumpEvent]) -> PersonalRecords {
        let realOrAll = sessions
        let topSession = realOrAll.max { $0.maxSpeedKmh < $1.maxSpeedKmh }
        return PersonalRecords(
            topSpeedKmh: topSession?.maxSpeedKmh ?? 0,
            topSpeedSessionTitle: topSession?.title ?? "",
            biggestVerticalDayM: realOrAll.map(\.verticalDropM).max() ?? 0,
            longestRunM: runSegments.map(\.distanceM).max() ?? 0,
            biggestJumpAirtimeSec: jumps.map(\.airtimeSec).max() ?? 0,
            peakGForce: realOrAll.map(\.maxGForce).max() ?? 1.0,
            mostRunsDay: realOrAll.map(\.runCount).max() ?? 0,
            totalLifetimeVerticalM: realOrAll.map(\.verticalDropM).reduce(0, +),
            totalLifetimeDistanceM: realOrAll.map(\.ridingDistanceM).reduce(0, +),
            totalSessions: realOrAll.count,
            totalRuns: realOrAll.map(\.runCount).reduce(0, +)
        )
    }

    private func computeSlopes(_ points: [TrackPoint]) -> [TrackPoint] {
        guard points.count >= 2 else { return points }
        var result: [TrackPoint] = []
        result.reserveCapacity(points.count)
        for (idx, pt) in points.enumerated() {
            if idx == 0 {
                result.append(pt)
            } else {
                let prev = result[idx - 1]
                let dist = GeoMath.haversineMeters(lat1: prev.lat, lon1: prev.lon, lat2: pt.lat, lon2: pt.lon)
                let dAlt = pt.fusedAltM - prev.fusedAltM
                let slope = dist >= 2.0 ? GeoMath.slopeDegrees(horizontalMeters: dist, verticalMeters: dAlt) : prev.slopeDeg
                var updated = pt
                updated.slopeDeg = slope
                result.append(updated)
            }
        }
        return result
    }

    private func buildSegment(
        sessionId: Int64,
        index: Int,
        type: SegmentType,
        pts: [TrackPoint],
        allJumps: [JumpEvent]
    ) -> Segment {
        let first = pts.first!
        let last = pts.last!
        let startMs = first.timestampMs
        let endMs = last.timestampMs
        let durationSec = max(1, (endMs - startMs) / 1000)

        var dist = 0.0
        var drop = 0.0
        var climb = 0.0
        if pts.count >= 2 {
            for i in 1..<pts.count {
                let a = pts[i - 1]
                let b = pts[i]
                let stepDist = GeoMath.haversineMeters(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
                let dtSec = max(0.5, Double(b.timestampMs - a.timestampMs) / 1000.0)
                if (stepDist / dtSec) <= 55.0 {
                    dist += stepDist
                    let dAlt = b.fusedAltM - a.fusedAltM
                    if dAlt < 0 { drop += -dAlt } else { climb += dAlt }
                }
            }
        }

        let speedsKmh = pts.map { $0.speedMps * 3.6 }
        let maxSpeed = speedsKmh.max() ?? 0
        let avgSpeed: Float = durationSec > 0 ? Float((dist / Double(durationSec)) * 3.6) : 0
        let slopes = pts.map(\.slopeDeg).filter { $0 > 0.5 && $0 < 70.0 }
        let maxSlope = slopes.max() ?? 0
        let avgSlope: Float = slopes.isEmpty ? 0 : (slopes.reduce(0, +) / Float(slopes.count))
        let maxG = pts.map(\.gForce).max() ?? 1.0
        let segJumps = allJumps.filter { (startMs...endMs).contains($0.timestampMs) }.count
        let segId = sessionId * 1000 + Int64(index + 1)

        switch type {
        case .RUN:
            let summary = resortRepository.summarizeRun(points: pts)
            return Segment(
                id: segId,
                sessionId: sessionId,
                indexInSession: index,
                type: .RUN,
                startTimeMs: startMs,
                endTimeMs: endMs,
                durationSec: durationSec,
                distanceM: dist,
                verticalDropM: max(drop, max(0.0, first.fusedAltM - last.fusedAltM)),
                verticalClimbM: climb,
                maxSpeedKmh: maxSpeed,
                avgSpeedKmh: avgSpeed,
                maxSlopeDeg: maxSlope,
                avgSlopeDeg: avgSlope,
                maxGForce: maxG,
                jumpCount: segJumps,
                matchedFeatureName: summary.primaryName,
                matchedDifficulty: summary.difficulty,
                matchedSector: summary.sector,
                offPistePercent: summary.offPistePercent
            )

        case .LIFT:
            let mid = pts[pts.count / 2]
            let liftMatch = resortRepository.matchNearestLift(lat: mid.lat, lon: mid.lon, maxDistanceM: 80.0)
            let sector = liftMatch?.lift.sector ?? resortRepository.inferSector(lat: mid.lat, lon: mid.lon)
            return Segment(
                id: segId,
                sessionId: sessionId,
                indexInSession: index,
                type: .LIFT,
                startTimeMs: startMs,
                endTimeMs: endMs,
                durationSec: durationSec,
                distanceM: dist,
                verticalDropM: drop,
                verticalClimbM: max(climb, max(0.0, last.fusedAltM - first.fusedAltM)),
                maxSpeedKmh: maxSpeed,
                avgSpeedKmh: avgSpeed,
                maxSlopeDeg: maxSlope,
                avgSlopeDeg: avgSlope,
                maxGForce: maxG,
                jumpCount: 0,
                matchedFeatureName: liftMatch?.lift.name ?? "Lift · \(sector)",
                matchedDifficulty: .UNKNOWN,
                matchedSector: sector,
                offPistePercent: 0
            )

        case .HIKE:
            let mid = pts[pts.count / 2]
            let sector = resortRepository.inferSector(lat: mid.lat, lon: mid.lon)
            return Segment(
                id: segId,
                sessionId: sessionId,
                indexInSession: index,
                type: .HIKE,
                startTimeMs: startMs,
                endTimeMs: endMs,
                durationSec: durationSec,
                distanceM: dist,
                verticalDropM: drop,
                verticalClimbM: climb,
                maxSpeedKmh: maxSpeed,
                avgSpeedKmh: avgSpeed,
                maxSlopeDeg: maxSlope,
                avgSlopeDeg: avgSlope,
                maxGForce: maxG,
                jumpCount: 0,
                matchedFeatureName: "Hike · \(sector)",
                matchedDifficulty: .UNKNOWN,
                matchedSector: sector,
                offPistePercent: 100
            )

        case .IDLE:
            let mid = pts[pts.count / 2]
            let sector = resortRepository.inferSector(lat: mid.lat, lon: mid.lon)
            return Segment(
                id: segId,
                sessionId: sessionId,
                indexInSession: index,
                type: .IDLE,
                startTimeMs: startMs,
                endTimeMs: endMs,
                durationSec: durationSec,
                distanceM: dist,
                verticalDropM: 0,
                verticalClimbM: 0,
                maxSpeedKmh: maxSpeed,
                avgSpeedKmh: avgSpeed,
                maxSlopeDeg: 0,
                avgSlopeDeg: 0,
                maxGForce: 1.0,
                jumpCount: 0,
                matchedFeatureName: "Idle · \(sector)",
                matchedDifficulty: .UNKNOWN,
                matchedSector: sector,
                offPistePercent: 0
            )
        }
    }
}

final class GudauriSimulator {
    struct SimSample {
        let point: TrackPoint
        let jump: JumpEvent?
    }

    private let resortRepository: GudauriResortRepository
    private let analyticsEngine: SessionAnalyticsEngine

    init(resortRepository: GudauriResortRepository, analyticsEngine: SessionAnalyticsEngine) {
        self.resortRepository = resortRepository
        self.analyticsEngine = analyticsEngine
    }

    func buildInstantFullDaySession(
        sessionId: Int64,
        discipline: Discipline,
        gearId: Int64?,
        gearName: String?
    ) -> SessionDetails {
        let baseTime = Int64(Date().timeIntervalSince1970 * 1000) - 4 * 3_600_000
        let samples = generateTrajectory(startTimeMs: baseTime)
        let points = samples.map(\.point)
        let jumps = samples.compactMap(\.jump)

        return analyticsEngine.buildSessionDetails(
            sessionId: sessionId,
            title: "Gudauri Powder & Kudebi Demo",
            rawPoints: points,
            jumps: jumps,
            impacts: [],
            discipline: discipline,
            gearId: gearId,
            gearName: gearName,
            notes: "Simulated Gudauri day: Gudaura Gondola -> Kudebi Red -> Sadzele Lift -> Sadzele Freeride.",
            isSimulated: true
        )
    }

    func generateTrajectory(startTimeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> [SimSample] {
        let gudauraLift = findLiftOrFallback(
            nameHint: "goodaura",
            altHint: "gudaura",
            fallback: [
                GeoPoint3D(lat: 42.4782, lon: 44.4961, elevationM: 2185.0),
                GeoPoint3D(lat: 42.4855, lon: 44.4968, elevationM: 2755.0)
            ]
        )
        let kudebiLift = findLiftOrFallback(
            nameHint: "kudebi",
            altHint: nil,
            fallback: [
                GeoPoint3D(lat: 42.4848, lon: 44.4972, elevationM: 2690.0),
                GeoPoint3D(lat: 42.4938, lon: 44.5024, elevationM: 3006.0)
            ]
        )
        let kudebiPiste = findPisteOrFallback(
            sectorHint: "Kudebi",
            fallback: [
                GeoPoint3D(lat: 42.4938, lon: 44.5024, elevationM: 3006.0),
                GeoPoint3D(lat: 42.4902, lon: 44.4988, elevationM: 2820.0),
                GeoPoint3D(lat: 42.4865, lon: 44.4974, elevationM: 2640.0),
                GeoPoint3D(lat: 42.4810, lon: 44.4965, elevationM: 2410.0),
                GeoPoint3D(lat: 42.4782, lon: 44.4961, elevationM: 2185.0)
            ]
        )
        let sadzeleLift = findLiftOrFallback(
            nameHint: "sadzele",
            altHint: nil,
            fallback: [
                GeoPoint3D(lat: 42.4870, lon: 44.4945, elevationM: 2710.0),
                GeoPoint3D(lat: 42.5028, lon: 44.4922, elevationM: 3268.0)
            ]
        )
        let sadzeleFreeride = [
            GeoPoint3D(lat: 42.5028, lon: 44.4922, elevationM: 3268.0),
            GeoPoint3D(lat: 42.4988, lon: 44.4875, elevationM: 3055.0),
            GeoPoint3D(lat: 42.4942, lon: 44.4842, elevationM: 2845.0),
            GeoPoint3D(lat: 42.4895, lon: 44.4835, elevationM: 2630.0),
            GeoPoint3D(lat: 42.4840, lon: 44.4882, elevationM: 2420.0),
            GeoPoint3D(lat: 42.4782, lon: 44.4961, elevationM: 2185.0)
        ]

        var out: [SimSample] = []
        var t = startTimeMs
        t = appendIdle(&out, anchor: gudauraLift.first!, startMs: t, durationSec: 25)
        t = appendPath(&out, waypoints: gudauraLift, startMs: t, speedMps: 5.2, type: .LIFT, withCarves: false, withJumps: false)
        t = appendPath(&out, waypoints: kudebiLift, startMs: t, speedMps: 4.2, type: .LIFT, withCarves: false, withJumps: false)
        t = appendPath(&out, waypoints: kudebiPiste, startMs: t, speedMps: 14.5, type: .RUN, withCarves: true, withJumps: true)
        t = appendIdle(&out, anchor: gudauraLift.first!, startMs: t, durationSec: 20)
        t = appendPath(&out, waypoints: gudauraLift, startMs: t, speedMps: 5.4, type: .LIFT, withCarves: false, withJumps: false)
        t = appendPath(&out, waypoints: sadzeleLift, startMs: t, speedMps: 4.0, type: .LIFT, withCarves: false, withJumps: false)
        _ = appendPath(&out, waypoints: sadzeleFreeride, startMs: t, speedMps: 16.2, type: .RUN, withCarves: true, withJumps: true)
        return out
    }

    private func findLiftOrFallback(nameHint: String, altHint: String?, fallback: [GeoPoint3D]) -> [GeoPoint3D] {
        guard let found = resortRepository.lifts.first(where: { lift in
            let lower = lift.name.lowercased()
            let matches = lower.contains(nameHint) || (altHint != nil && lower.contains(altHint!))
            return matches && lift.coordinates.count >= 2
        }) else {
            return fallback
        }
        return found.coordinates.first!.elevationM <= found.coordinates.last!.elevationM
            ? found.coordinates
            : Array(found.coordinates.reversed())
    }

    private func findPisteOrFallback(sectorHint: String, fallback: [GeoPoint3D]) -> [GeoPoint3D] {
        guard let found = resortRepository.pistes.first(where: { piste in
            piste.sector.caseInsensitiveCompare(sectorHint) == .orderedSame && piste.coordinates.count >= 3
        }) else {
            return fallback
        }
        return found.coordinates.first!.elevationM >= found.coordinates.last!.elevationM
            ? found.coordinates
            : Array(found.coordinates.reversed())
    }

    private func appendIdle(_ out: inout [SimSample], anchor: GeoPoint3D, startMs: Int64, durationSec: Int) -> Int64 {
        var t = startMs
        var s = 0
        while s < durationSec {
            out.append(
                SimSample(
                    point: TrackPoint(
                        timestampMs: t,
                        lat: anchor.lat,
                        lon: anchor.lon,
                        rawGpsAltM: anchor.elevationM,
                        fusedAltM: anchor.elevationM,
                        speedMps: 0.2,
                        bearingDeg: 0,
                        accuracyM: 4,
                        gForce: 1.0,
                        segmentType: .IDLE
                    ),
                    jump: nil
                )
            )
            t += 2000
            s += 2
        }
        return t
    }

    private func appendPath(
        _ out: inout [SimSample],
        waypoints: [GeoPoint3D],
        startMs: Int64,
        speedMps: Float,
        type: SegmentType,
        withCarves: Bool,
        withJumps: Bool
    ) -> Int64 {
        var t = startMs
        var stepIdx = 0
        for i in 0..<(waypoints.count - 1) {
            let a = waypoints[i]
            let b = waypoints[i + 1]
            let segDist = max(10.0, GeoMath.haversineMeters(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon))
            let segBearing = GeoMath.bearingDegrees(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
            let steps = max(3, Int((segDist / Double(speedMps)) / 2.0))

            for s in 0..<steps {
                let frac = Double(s) / Double(steps)
                let latBase = a.lat + (b.lat - a.lat) * frac
                let lonBase = a.lon + (b.lon - a.lon) * frac
                let alt = a.elevationM + (b.elevationM - a.elevationM) * frac
                let carveOffsetLon = withCarves ? sin(Double(stepIdx) * 0.45) * 0.00018 : 0.0
                let speed: Float = withCarves
                    ? max(4.0, speedMps * (0.85 + 0.30 * Float(sin(Double(stepIdx) * 0.31))))
                    : speedMps
                let gForce: Float = withCarves
                    ? (1.1 + Float(abs(cos(Double(stepIdx) * 0.45))) * 0.95)
                    : 1.0

                var jump: JumpEvent?
                if withJumps && (stepIdx == steps / 2 || stepIdx == (steps * 3) / 2) {
                    let airtime: Float = (stepIdx % 2 == 0) ? 0.72 : 0.54
                    jump = JumpEvent(
                        timestampMs: t,
                        lat: latBase,
                        lon: lonBase + carveOffsetLon,
                        airtimeSec: airtime,
                        estimatedHeightM: 0.125 * 9.81 * airtime * airtime,
                        estimatedDistanceM: speed * airtime,
                        takeoffSpeedKmh: speed * 3.6
                    )
                }

                out.append(
                    SimSample(
                        point: TrackPoint(
                            timestampMs: t,
                            lat: latBase,
                            lon: lonBase + carveOffsetLon,
                            rawGpsAltM: alt + (s % 2 == 0 ? 2.2 : -2.2),
                            fusedAltM: alt,
                            speedMps: speed,
                            bearingDeg: segBearing,
                            accuracyM: 4.5,
                            gForce: gForce,
                            segmentType: type
                        ),
                        jump: jump
                    )
                )
                t += 2000
                stepIdx += 1
            }
        }
        return t
    }
}
