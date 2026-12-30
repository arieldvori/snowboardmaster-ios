import AVFoundation
import Combine
import CoreLocation
import CoreMotion
import Foundation

struct LiveTrackingState: Equatable {
    var isTracking: Bool = false
    var isPaused: Bool = false
    var isSimulated: Bool = false
    var activeSessionId: Int64? = nil
    var lastCompletedSessionId: Int64? = nil
    var elapsedSec: Int64 = 0
    var currentSpeedKmh: Float = 0
    var maxSpeedKmh: Float = 0
    var currentAltitudeM: Double = 0
    var verticalDropM: Double = 0
    var totalDistanceM: Double = 0
    var runCount: Int = 0
    var liftCount: Int = 0
    var jumpCount: Int = 0
    var currentGForce: Float = 1.0
    var maxGForce: Float = 1.0
    var activeSegmentType: SegmentType = .IDLE
    var activeSectorOrFeature: String = "Ready at Gudauri"
    var gpsAccuracyM: Float? = nil
    var hasBarometer: Bool = false
    var liveLat: Double? = nil
    var liveLon: Double? = nil
}

final class VoiceCalloutService {
    private let synthesizer = AVSpeechSynthesizer()

    func announceRunFinished(runNumber: Int, segment: Segment, unitSystem: UnitSystem) {
        let speedText: String
        let vertText: String
        if unitSystem == .METRIC {
            speedText = "\(Int(segment.maxSpeedKmh.rounded())) kilometers per hour"
            vertText = "\(Int(segment.verticalDropM.rounded())) meters vertical"
        } else {
            speedText = "\(Int((segment.maxSpeedKmh * 0.621371).rounded())) miles per hour"
            vertText = "\(Int((segment.verticalDropM * 3.28084).rounded())) feet vertical"
        }
        let text = "Run \(runNumber), \(segment.matchedFeatureName). Max speed \(speedText), \(vertText)."
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate

        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers, .mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }
}

final class TrackingManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var state = LiveTrackingState()
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    var onSessionCompleted: ((Int64) -> Void)?

    private let locationManager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.snowboardmaster.gudauri.imu"
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private let resortRepository: GudauriResortRepository
    private let analyticsEngine: SessionAnalyticsEngine
    private let simulator: GudauriSimulator
    private let store: LocalStore
    private let squadClient = SupabaseSquadClient()
    private let voiceService = VoiceCalloutService()
    private var squadWatchTask: Task<Void, Never>?
    private var lastSquadUploadMs: Int64 = 0

    private let elevationEngine = ElevationFusionEngine()
    private let imuDetector = ImuTelemetryDetector()
    private lazy var segmentClassifier = SegmentClassifier(resortRepository: resortRepository)

    private var recordedPoints: [TrackPoint] = []
    private var recordedJumps: [JumpEvent] = []
    private var recordedImpacts: [ImpactEvent] = []
    private var activeRunPointsBuffer: [TrackPoint] = []
    private var completedRunsCount: Int = 0
    private var completedLiftsCount: Int = 0

    private var sessionStartMs: Int64 = 0
    private var accumulatedPausedMs: Int64 = 0
    private var pauseBeganMs: Int64?
    private var activeTitle: String = "Gudauri Session"
    private var activeDiscipline: Discipline = .SNOWBOARD
    private var activeGear: GearItem?

    private var tickTimer: Timer?
    private var simTimer: Timer?
    private var simSamples: [GudauriSimulator.SimSample] = []
    private var simCursor: Int = 0
    private var lastCheckpointMs: Int64 = 0

    init(
        resortRepository: GudauriResortRepository,
        analyticsEngine: SessionAnalyticsEngine,
        simulator: GudauriSimulator,
        store: LocalStore
    ) {
        self.resortRepository = resortRepository
        self.analyticsEngine = analyticsEngine
        self.simulator = simulator
        self.store = store
        super.init()

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 2.0
        locationManager.activityType = .otherNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = locationManager.authorizationStatus
        state.hasBarometer = CMAltimeter.isRelativeAltitudeAvailable()
    }

    func requestPermissions() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        default:
            break
        }
    }

    func startLiveTracking() {
        guard !state.isTracking else { return }
        requestPermissions()
        beginSession(isSimulated: false)

        if hasBackgroundCapability() {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
        }
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()

        if CMAltimeter.isRelativeAltitudeAvailable() {
            state.hasBarometer = true
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, error in
                guard let self, error == nil, let data else { return }
                // pressure is in kilopascals (kPa); 1 kPa = 10 hPa
                let hpa = data.pressure.floatValue * 10.0
                if let fused = self.elevationEngine.onPressureSample(hpa) {
                    self.state.currentAltitudeM = fused
                }
            }
        }

        if motionManager.isAccelerometerAvailable {
            motionManager.accelerometerUpdateInterval = 1.0 / 50.0
            motionManager.startAccelerometerUpdates(to: motionQueue) { [weak self] data, error in
                guard let self, error == nil, let acc = data?.acceleration else { return }
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                let lat = self.state.liveLat ?? 42.4782
                let lon = self.state.liveLon ?? 44.4961
                let spdMps = self.state.currentSpeedKmh / 3.6
                let seg = self.state.activeSegmentType

                let res = self.imuDetector.onAccelerometerSampleG(
                    gx: acc.x,
                    gy: acc.y,
                    gz: acc.z,
                    timestampMs: nowMs,
                    activeSegment: seg,
                    lat: lat,
                    lon: lon,
                    speedMps: spdMps
                )
                DispatchQueue.main.async {
                    guard self.state.isTracking, !self.state.isPaused else { return }
                    self.state.currentGForce = res.gForce
                    self.state.maxGForce = max(self.state.maxGForce, res.gForce)
                    if let jump = res.jump {
                        self.recordedJumps.append(jump)
                        self.state.jumpCount = self.recordedJumps.count
                    }
                    if let impact = res.impact {
                        self.recordedImpacts.append(impact)
                    }
                }
            }
        }

        startSquadWatchLoop()
    }

    private func startSquadWatchLoop() {
        squadWatchTask?.cancel()
        squadWatchTask = Task { [weak self] in
            var activeWatchUntilMs: Int64 = 0
            while !Task.isCancelled {
                guard let self else { return }
                let snap = self.state
                if !snap.isTracking || snap.isSimulated { return }
                if !snap.isPaused {
                    let profile = self.store.squadProfile()
                    if profile.isJoined, profile.sharingEnabled, let code = profile.squadCode {
                        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                        if nowMs > activeWatchUntilMs {
                            if let reqAt = await self.squadClient.fetchLocationRequestedAtMs(code: code),
                               nowMs - reqAt <= 180_000 {
                                activeWatchUntilMs = reqAt + 180_000
                            }
                        }
                        if nowMs <= activeWatchUntilMs,
                           nowMs - self.lastSquadUploadMs >= 15_000,
                           let lat = snap.liveLat, let lon = snap.liveLon {
                            self.lastSquadUploadMs = nowMs
                            try? await self.squadClient.upsertMemberLocation(
                                squadCode: code,
                                profile: profile,
                                lat: lat,
                                lon: lon,
                                altitudeM: snap.currentAltitudeM,
                                speedKmh: snap.currentSpeedKmh,
                                segmentType: snap.activeSegmentType.rawValue,
                                featureName: snap.activeSectorOrFeature
                            )
                        }
                        let delayNs: UInt64 = (Int64(Date().timeIntervalSince1970 * 1000) <= activeWatchUntilMs) ? 15_000_000_000 : 60_000_000_000
                        try? await Task.sleep(nanoseconds: delayNs)
                        continue
                    }
                }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    func startLiveSimulation() {
        guard !state.isTracking else { return }
        beginSession(isSimulated: true)
        simSamples = simulator.generateTrajectory(startTimeMs: sessionStartMs)
        simCursor = 0

        simTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            guard let self, self.state.isTracking, !self.state.isPaused else { return }
            guard self.simCursor < self.simSamples.count else {
                self.stopTracking()
                return
            }
            let sample = self.simSamples[self.simCursor]
            self.simCursor += 1
            var pt = sample.point
            pt.timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
            if let jmp = sample.jump {
                var j = jmp
                j.timestampMs = pt.timestampMs
                self.recordedJumps.append(j)
                self.state.jumpCount = self.recordedJumps.count
            }
            self.ingestTrackPoint(pt)
        }
    }

    func pauseTracking() {
        guard state.isTracking, !state.isPaused else { return }
        pauseBeganMs = Int64(Date().timeIntervalSince1970 * 1000)
        state.isPaused = true
    }

    func resumeTracking() {
        guard state.isTracking, state.isPaused else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let began = pauseBeganMs {
            accumulatedPausedMs += max(0, nowMs - began)
        }
        pauseBeganMs = nil
        state.isPaused = false
    }

    func stopTracking() {
        guard state.isTracking else { return }
        let sessionId = state.activeSessionId ?? store.allocateNextId()
        let wasSim = state.isSimulated

        teardownSensorsAndTimers()

        let details = analyticsEngine.buildSessionDetails(
            sessionId: sessionId,
            title: activeTitle,
            rawPoints: recordedPoints,
            jumps: recordedJumps,
            impacts: recordedImpacts,
            discipline: activeDiscipline,
            gearId: activeGear?.id,
            gearName: activeGear?.name,
            notes: wasSim ? "Live simulated Gudauri session on iPhone." : "",
            isSimulated: wasSim
        )

        var savedId: Int64?
        if !details.points.isEmpty {
            savedId = store.saveCompleteSession(details)
            if !wasSim {
                let profile = store.squadProfile()
                if profile.isJoined, let code = profile.squadCode {
                    let todayIso = SupabaseSquadClient.todayIsoTbilisi()
                    let allRealToday = store.sessions().filter { !$0.isSimulated && SupabaseSquadClient.todayIsoTbilisi(epochMs: $0.startTimeMs) == todayIso }
                    var bestJump: Float = 0
                    for rs in allRealToday {
                        if let d = store.loadSessionDetails(rs.id) {
                            bestJump = max(bestJump, d.jumps.map(\.airtimeSec).max() ?? 0)
                        }
                    }
                    let stat = SquadDailyStat(
                        deviceId: profile.deviceId,
                        dayIso: todayIso,
                        verticalDropM: allRealToday.map(\.verticalDropM).reduce(0, +),
                        maxSpeedKmh: allRealToday.map(\.maxSpeedKmh).max() ?? 0,
                        runCount: allRealToday.map(\.runCount).reduce(0, +),
                        ridingDistanceM: allRealToday.map(\.ridingDistanceM).reduce(0, +),
                        biggestJumpAirtimeSec: bestJump
                    )
                    Task {
                        try? await self.squadClient.upsertDailyStats(squadCode: code, stat: stat)
                    }
                }
            }
        } else {
            store.deleteSession(sessionId)
        }

        state = LiveTrackingState(
            hasBarometer: CMAltimeter.isRelativeAltitudeAvailable(),
            lastCompletedSessionId: savedId
        )

        if let savedId {
            onSessionCompleted?(savedId)
        }
    }

    private func beginSession(isSimulated: Bool) {
        let prefs = store.preferences()
        let sessionId = store.allocateNextId()
        activeDiscipline = prefs.discipline
        activeGear = store.defaultGear(for: prefs.discipline)

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "MMM d"
        let dayPart = fmt.string(from: Date())
        activeTitle = isSimulated ? "Gudauri Live Sim (\(dayPart))" : "Gudauri Session (\(dayPart))"

        elevationEngine.reset()
        imuDetector.reset()
        segmentClassifier.reset()
        recordedPoints.removeAll()
        recordedJumps.removeAll()
        recordedImpacts.removeAll()
        activeRunPointsBuffer.removeAll()
        completedRunsCount = 0
        completedLiftsCount = 0

        sessionStartMs = Int64(Date().timeIntervalSince1970 * 1000)
        accumulatedPausedMs = 0
        pauseBeganMs = nil
        lastCheckpointMs = sessionStartMs

        state = LiveTrackingState(
            isTracking: true,
            isPaused: false,
            isSimulated: isSimulated,
            activeSessionId: sessionId,
            lastCompletedSessionId: state.lastCompletedSessionId,
            activeSectorOrFeature: isSimulated ? "Simulating Gudauri..." : "Acquiring GPS...",
            hasBarometer: CMAltimeter.isRelativeAltitudeAvailable()
        )

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, self.state.isTracking, !self.state.isPaused else { return }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            self.state.elapsedSec = max(0, (nowMs - self.sessionStartMs - self.accumulatedPausedMs) / 1000)
        }
    }

    private func teardownSensorsAndTimers() {
        squadWatchTask?.cancel()
        squadWatchTask = nil
        tickTimer?.invalidate()
        tickTimer = nil
        simTimer?.invalidate()
        simTimer = nil
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false
        altimeter.stopRelativeAltitudeUpdates()
        motionManager.stopAccelerometerUpdates()
        voiceService.stop()
    }

    private func hasBackgroundCapability() -> Bool {
        guard let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] else {
            return false
        }
        return modes.contains("location")
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.authorizationStatus = manager.authorizationStatus
            if manager.authorizationStatus == .authorizedWhenInUse && self.state.isTracking {
                manager.requestAlwaysAuthorization()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard state.isTracking, !state.isPaused, !state.isSimulated else { return }
        for loc in locations {
            guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 65 else { continue }
            let nowMs = Int64(loc.timestamp.timeIntervalSince1970 * 1000)
            let rawAlt = loc.verticalAccuracy >= 0 ? loc.altitude : (elevationEngine.currentFusedAltitude() ?? 2200.0)
            let fusedAlt = elevationEngine.onGpsAltitude(rawAlt, accuracyM: Float(max(4.0, loc.horizontalAccuracy)))
            let rawSpeed = loc.speed >= 0 ? Float(loc.speed) : 0
            let bearing = loc.course >= 0 ? Float(loc.course) : 0

            let draft = TrackPoint(
                timestampMs: nowMs,
                lat: loc.coordinate.latitude,
                lon: loc.coordinate.longitude,
                rawGpsAltM: rawAlt,
                fusedAltM: fusedAlt,
                speedMps: rawSpeed,
                bearingDeg: bearing,
                accuracyM: Float(loc.horizontalAccuracy),
                gForce: imuDetector.latestGForce
            )
            let classified = segmentClassifier.classifyNext(draft)
            var finalPt = draft
            finalPt.segmentType = classified

            DispatchQueue.main.async {
                self.ingestTrackPoint(finalPt)
            }
        }
    }

    private func ingestTrackPoint(_ point: TrackPoint) {
        let prev = recordedPoints.last
        let prevSeg = state.activeSegmentType
        let nextSeg = state.isSimulated ? point.segmentType : segmentClassifier.currentSegmentType()

        var pt = point
        pt.segmentType = nextSeg

        if let prev {
            let stepM = GeoMath.haversineMeters(lat1: prev.lat, lon1: prev.lon, lat2: pt.lat, lon2: pt.lon)
            let dtSec = max(0.5, Double(pt.timestampMs - prev.timestampMs) / 1000.0)
            if stepM / dtSec <= 55.0 {
                state.totalDistanceM += stepM
                let dAlt = pt.fusedAltM - prev.fusedAltM
                if nextSeg == .RUN && dAlt < 0 {
                    state.verticalDropM += -dAlt
                }
            }
        }

        if nextSeg == .RUN {
            activeRunPointsBuffer.append(pt)
        } else if prevSeg == .RUN && !activeRunPointsBuffer.isEmpty {
            let dur = ((activeRunPointsBuffer.last!.timestampMs - activeRunPointsBuffer.first!.timestampMs) / 1000)
            let drop = activeRunPointsBuffer.first!.fusedAltM - activeRunPointsBuffer.last!.fusedAltM
            if dur >= 12 && drop >= 18.0 {
                completedRunsCount += 1
                state.runCount = completedRunsCount
                let prefs = store.preferences()
                if prefs.voiceCalloutsEnabled {
                    let miniDetails = analyticsEngine.buildSessionDetails(
                        sessionId: state.activeSessionId ?? 0,
                        title: activeTitle,
                        rawPoints: activeRunPointsBuffer,
                        jumps: [],
                        impacts: [],
                        discipline: activeDiscipline,
                        gearId: nil,
                        gearName: nil,
                        notes: "",
                        isSimulated: state.isSimulated
                    )
                    if let finishedRun = miniDetails.segments.first(where: { $0.type == .RUN }) {
                        voiceService.announceRunFinished(runNumber: completedRunsCount, segment: finishedRun, unitSystem: prefs.unitSystem)
                    }
                }
            }
            activeRunPointsBuffer.removeAll()
        }

        if prevSeg != .LIFT && nextSeg == .LIFT {
            completedLiftsCount += 1
            state.liftCount = completedLiftsCount
        }

        recordedPoints.append(pt)

        let speedKmh = pt.speedMps * 3.6
        state.currentSpeedKmh = speedKmh
        if nextSeg == .RUN {
            state.maxSpeedKmh = max(state.maxSpeedKmh, speedKmh)
        }
        state.currentAltitudeM = pt.fusedAltM
        state.currentGForce = pt.gForce
        state.maxGForce = max(state.maxGForce, pt.gForce)
        state.activeSegmentType = nextSeg
        state.gpsAccuracyM = pt.accuracyM
        state.liveLat = pt.lat
        state.liveLon = pt.lon

        // Feature / sector label
        if nextSeg == .LIFT, let lm = resortRepository.matchNearestLift(lat: pt.lat, lon: pt.lon, maxDistanceM: 65) {
            state.activeSectorOrFeature = lm.lift.name
        } else if nextSeg == .RUN, let pm = resortRepository.matchNearestPiste(lat: pt.lat, lon: pt.lon, maxDistanceM: 55) {
            state.activeSectorOrFeature = "\(pm.piste.name) (\(pm.piste.difficulty.label))"
        } else {
            state.activeSectorOrFeature = resortRepository.inferSector(lat: pt.lat, lon: pt.lon)
        }

        // Crash-safe periodic checkpoint every 15 seconds
        if pt.timestampMs - lastCheckpointMs >= 15_000, let activeId = state.activeSessionId {
            lastCheckpointMs = pt.timestampMs
            let snapshot = analyticsEngine.buildSessionDetails(
                sessionId: activeId,
                title: activeTitle,
                rawPoints: recordedPoints,
                jumps: recordedJumps,
                impacts: recordedImpacts,
                discipline: activeDiscipline,
                gearId: activeGear?.id,
                gearName: activeGear?.name,
                notes: "",
                isSimulated: state.isSimulated
            )
            _ = store.saveCompleteSession(snapshot)
        }
    }
}
