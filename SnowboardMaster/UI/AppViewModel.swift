import Combine
import Foundation
import SwiftUI

struct ShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct MapUiState {
    var terrainMode: TerrainLayerMode = .SATELLITE
    var sunHour: Float = 11.0
    var sunMonth: Int = 2
    var showPersonalHeatmap: Bool = false
    var showLiftStatusLayer: Bool = true
    var showSavedPlacesLayer: Bool = true
    var routePlannerEnabled: Bool = false
    var is3D: Bool = true
    var selectedSector: GudauriSectorCenter = GudauriSectors.all[0]
    var routeDraft: RouteDraftUpdate = RouteDraftUpdate()
    var heatmapGeoJson: String = GeoJsonBridgeFormatter.emptyFeatureCollection
}

struct ConditionsUiState {
    var isLoading: Bool = false
    var weather: GudauriWeatherReport? = nil
    var liveStatus: GudauriLiveStatus? = nil
    var errorMessage: String? = nil
}

@MainActor
final class AppViewModel: ObservableObject {
    let resortRepository: GudauriResortRepository
    let analyticsEngine: SessionAnalyticsEngine
    let simulator: GudauriSimulator
    let store: LocalStore
    let trackingManager: TrackingManager
    private let openMeteoClient = OpenMeteoClient()
    private let conditionsScraper = GudauriConditionsScraper()
    private var cancellables = Set<AnyCancellable>()

    @Published var selectedTab: Int = 0
    @Published var preferences: UserPreferences
    @Published var sessions: [Session] = []
    @Published var gearList: [GearItem] = []
    @Published var plannedRoutes: [PlannedRoute] = []
    @Published var checklistItems: [ChecklistItem] = []
    @Published var savedPlaces: [SavedPlace] = []
    @Published var personalRecords: PersonalRecords = PersonalRecords()
    @Published var mapState = MapUiState()
    @Published var conditionsState = ConditionsUiState()
    @Published var liveTracking = LiveTrackingState()

    @Published var activeShareItem: ShareFileItem?
    @Published var bannerMessage: String?
    @Published var deepLinkedSessionId: Int64?

    var palette: AlpinePalette {
        preferences.sunGlareLightMode ? .sunGlareLight : .alpineDark
    }

    init() {
        let repo = GudauriResortRepository.loadFromBundle()
        let analytics = SessionAnalyticsEngine(resortRepository: repo)
        let sim = GudauriSimulator(resortRepository: repo, analyticsEngine: analytics)
        let localStore = LocalStore()
        let tracker = TrackingManager(
            resortRepository: repo,
            analyticsEngine: analytics,
            simulator: sim,
            store: localStore
        )

        self.resortRepository = repo
        self.analyticsEngine = analytics
        self.simulator = sim
        self.store = localStore
        self.trackingManager = tracker
        self.preferences = localStore.preferences()

        // Warm up localhost asset server immediately
        _ = LocalAssetServer.shared

        tracker.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] next in
                self?.liveTracking = next
            }
            .store(in: &cancellables)

        tracker.onSessionCompleted = { [weak self] completedId in
            Task { @MainActor in
                self?.reloadAllLocalData()
                self?.showBanner("Session saved to Logbook")
                self?.selectedTab = 2
                self?.deepLinkedSessionId = completedId
            }
        }

        reloadAllLocalData()
        loadCachedConditionsThenRefresh()
    }

    func reloadAllLocalData() {
        preferences = store.preferences()
        sessions = store.sessions()
        gearList = store.gear()
        plannedRoutes = store.routes()
        checklistItems = store.checklist()
        savedPlaces = store.savedPlaces()
        personalRecords = store.computePersonalRecords(using: analyticsEngine)
        let heatmapPts = store.allRidingPointsForHeatmap()
        mapState.heatmapGeoJson = GeoJsonBridgeFormatter.heatmapGeoJson(heatmapPts)
    }

    func showBanner(_ message: String) {
        bannerMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if self.bannerMessage == message {
                self.bannerMessage = nil
            }
        }
    }

    // MARK: - Conditions

    private func loadCachedConditionsThenRefresh() {
        let cachedW = store.cachedWeather()
        let cachedL = store.cachedLiveStatus()
        if cachedW != nil || cachedL != nil {
            conditionsState.weather = cachedW
            conditionsState.liveStatus = cachedL
        }
        refreshConditions()
    }

    func refreshConditions() {
        conditionsState.isLoading = true
        conditionsState.errorMessage = nil

        Task {
            let weatherResult: GudauriWeatherReport?
            var weatherFailed = false
            do {
                let fetched = try await openMeteoClient.fetchGudauriWeather()
                store.saveWeatherCache(fetched)
                weatherResult = fetched
            } catch {
                weatherFailed = true
                weatherResult = conditionsState.weather
            }

            let fetchedLive = await conditionsScraper.fetchLiveStatus(windHoldRisk: weatherResult?.windHoldRisk)
            let effectiveLive: GudauriLiveStatus
            if !fetchedLive.isFallback || conditionsState.liveStatus == nil {
                effectiveLive = fetchedLive
            } else {
                effectiveLive = conditionsState.liveStatus!
            }
            if !effectiveLive.isFallback {
                store.saveLiveStatusCache(effectiveLive)
            }

            conditionsState = ConditionsUiState(
                isLoading: false,
                weather: weatherResult,
                liveStatus: effectiveLive,
                errorMessage: weatherFailed
                    ? (weatherResult != nil ? "Offline — showing cached Gudauri forecast" : "Offline — connect to load Gudauri forecast & lifts")
                    : nil
            )
        }
    }

    // MARK: - Tracking & Demo

    func startLiveTracking() { trackingManager.startLiveTracking() }
    func startLiveSimulation() {
        trackingManager.startLiveSimulation()
        selectedTab = 0
    }
    func pauseTracking() { trackingManager.pauseTracking() }
    func resumeTracking() { trackingManager.resumeTracking() }
    func stopTracking() { trackingManager.stopTracking() }

    func generateInstantDemoDay() {
        let gear = store.defaultGear(for: preferences.discipline)
        let id = store.allocateNextId()
        let demo = simulator.buildInstantFullDaySession(
            sessionId: id,
            discipline: preferences.discipline,
            gearId: gear?.id,
            gearName: gear?.name
        )
        let savedId = store.saveCompleteSession(demo)
        reloadAllLocalData()
        showBanner("Demo Gudauri day added (\(demo.session.runCount) runs)")
        selectedTab = 2
        deepLinkedSessionId = savedId
    }

    func clearSimulatedSessions() {
        let count = store.deleteSimulatedSessions(excluding: liveTracking.activeSessionId)
        reloadAllLocalData()
        showBanner(count > 0 ? "Deleted \(count) demo session(s)" : "No deletable demo sessions")
    }

    // MARK: - Preferences

    func setDiscipline(_ d: Discipline) {
        preferences = store.updatePreferences { $0.discipline = d }
    }

    func setUnitSystem(_ u: UnitSystem) {
        preferences = store.updatePreferences { $0.unitSystem = u }
    }

    func toggleSunGlareMode() {
        preferences = store.updatePreferences { $0.sunGlareLightMode.toggle() }
    }

    func toggleVoiceCallouts() {
        preferences = store.updatePreferences { $0.voiceCalloutsEnabled.toggle() }
    }

    func toggleOnlineSatellite() {
        preferences = store.updatePreferences { $0.onlineSatelliteEnabled.toggle() }
    }

    // MARK: - Map Controls

    func setTerrainMode(_ mode: TerrainLayerMode) { mapState.terrainMode = mode }
    func setSunTime(hour: Float, month: Int) {
        mapState.sunHour = hour
        mapState.sunMonth = month
    }
    func togglePersonalHeatmap() {
        mapState.showPersonalHeatmap.toggle()
        if mapState.showPersonalHeatmap && store.allRidingPointsForHeatmap().isEmpty {
            showBanner("No real riding tracks yet — demo sessions excluded")
        }
    }
    func toggleLiftStatusOverlay() { mapState.showLiftStatusLayer.toggle() }
    func toggleSavedPlacesLayer() { mapState.showSavedPlacesLayer.toggle() }
    func toggleRoutePlanner() { mapState.routePlannerEnabled.toggle() }
    func toggle3D() { mapState.is3D.toggle() }
    func selectSector(_ sector: GudauriSectorCenter) { mapState.selectedSector = sector }

    func onRouteDraftUpdatedFromMap(_ rawJson: String) {
        guard let data = rawJson.data(using: .utf8),
              let draft = try? JSONDecoder().decode(RouteDraftUpdate.self, from: data) else { return }
        mapState.routeDraft = draft
    }

    func savePlannedRoute(name: String) {
        let draft = mapState.routeDraft
        guard draft.waypoints.count >= 2,
              let encoded = try? JSONEncoder().encode(draft),
              let rawJson = String(data: encoded, encoding: .utf8) else { return }
        let mid = draft.waypoints[draft.waypoints.count / 2]
        let sector = resortRepository.inferSector(lat: mid.lat, lon: mid.lon)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        store.saveRoute(
            PlannedRoute(
                name: cleanName.isEmpty ? "Gudauri Line (\(sector))" : cleanName,
                createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                waypointsJson: rawJson,
                distanceM: draft.distanceM,
                verticalChangeM: draft.verticalChangeM,
                maxSlopeDeg: draft.maxSlopeDeg,
                sector: sector
            )
        )
        mapState.routePlannerEnabled = false
        mapState.routeDraft = RouteDraftUpdate()
        reloadAllLocalData()
        showBanner("Saved route in \(sector)")
    }

    func deletePlannedRoute(_ id: Int64) {
        store.deleteRoute(id)
        reloadAllLocalData()
    }

    func savePlace(name: String, note: String, lat: Double, lon: Double) {
        store.savePlace(SavedPlace(name: name, note: note, lat: lat, lon: lon))
        reloadAllLocalData()
        showBanner("Pinned '\(name)' on map")
    }

    func deleteSavedPlace(_ id: Int64) {
        store.deleteSavedPlace(id)
        reloadAllLocalData()
    }

    // MARK: - Sessions, Gear & Checklist

    func loadSessionDetails(_ id: Int64) -> SessionDetails? {
        store.loadSessionDetails(id)
    }

    func toggleSessionFavorite(_ id: Int64, favorite: Bool) {
        store.setSessionFavorite(id, favorite: favorite)
        reloadAllLocalData()
    }

    func updateSessionNotes(sessionId: Int64, title: String, notes: String, gear: GearItem?) {
        store.updateSessionNotesAndGear(sessionId, title: title, notes: notes, gear: gear)
        reloadAllLocalData()
        showBanner("Session updated")
    }

    func deleteSession(_ id: Int64) {
        if id == liveTracking.activeSessionId {
            showBanner("Stop recording before deleting the active session")
            return
        }
        store.deleteSession(id)
        reloadAllLocalData()
        showBanner("Session deleted")
    }

    func addGear(name: String, discipline: Discipline, lengthCm: Int, stanceOrFlex: String) {
        store.addGear(name: name, discipline: discipline, lengthCm: lengthCm, stanceOrFlex: stanceOrFlex)
        reloadAllLocalData()
    }

    func setDefaultGear(_ id: Int64) {
        store.setDefaultGear(id)
        reloadAllLocalData()
    }

    func deleteGear(_ id: Int64) {
        store.deleteGear(id)
        reloadAllLocalData()
    }

    func toggleChecklistItem(_ id: Int64, checked: Bool) {
        store.toggleChecklistItem(id, checked: checked)
        checklistItems = store.checklist()
    }

    func addChecklistItem(title: String, category: ChecklistCategory) {
        store.addChecklistItem(title: title, category: category)
        checklistItems = store.checklist()
    }

    func deleteChecklistItem(_ id: Int64) {
        store.deleteChecklistItem(id)
        checklistItems = store.checklist()
    }

    func resetChecklistChecks() {
        store.resetChecklistChecks()
        checklistItems = store.checklist()
        showBanner("הצ׳קליסט אופס לחופשה הבאה")
    }

    // MARK: - Share Highlights PDF, GPX & JSON Backup

    func shareHighlightsPdf(
        details: SessionDetails,
        segment: Segment? = nil,
        runNumber: Int? = nil,
        includeNotes: Bool = true
    ) {
        do {
            let report = HighlightsReportBuilder.build(
                details: details,
                unitSystem: preferences.unitSystem,
                personalRecords: personalRecords,
                segmentFilter: segment,
                runNumber: runNumber,
                includeNotes: includeNotes
            )
            let pdfURL = try HighlightsPdfExporter.writeTempPdfFile(report: report, resortRepository: resortRepository)
            activeShareItem = ShareFileItem(url: pdfURL)
        } catch {
            showBanner("PDF export failed: \(error.localizedDescription)")
        }
    }

    func shareGpx(details: SessionDetails, segment: Segment? = nil) {
        do {
            let gpxURL = try GpxExporter.writeTempGpxFile(details: details, segmentFilter: segment)
            activeShareItem = ShareFileItem(url: gpxURL)
        } catch {
            showBanner("GPX export failed: \(error.localizedDescription)")
        }
    }

    func shareFullBackupJson() {
        do {
            let data = try store.exportBackupJsonData()
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("snowboardmaster-gudauri-backup.json")
            try data.write(to: url, options: .atomic)
            activeShareItem = ShareFileItem(url: url)
        } catch {
            showBanner("Backup export failed: \(error.localizedDescription)")
        }
    }

    func importBackupJson(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let count = try store.importBackupJsonData(data)
            reloadAllLocalData()
            showBanner("Restored \(count) session(s)")
        } catch {
            showBanner("Restore failed: \(error.localizedDescription)")
        }
    }
}
