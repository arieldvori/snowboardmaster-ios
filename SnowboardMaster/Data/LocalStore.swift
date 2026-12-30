import Foundation

struct BackupArchivePayload: Codable {
    var version: Int = 1
    var exportedAtMs: Int64
    var preferences: UserPreferences
    var gear: [GearItem]
    var routes: [PlannedRoute]
    var checklist: [ChecklistItem]
    var savedPlaces: [SavedPlace]
    var sessions: [SessionDetails]
}

private struct StoreMetadata: Codable {
    var nextId: Int64 = 100
    var preferences: UserPreferences = UserPreferences()
    var sessions: [Session] = []
    var gear: [GearItem] = []
    var routes: [PlannedRoute] = []
    var checklist: [ChecklistItem] = []
    var savedPlaces: [SavedPlace] = []
    var cachedWeather: GudauriWeatherReport?
    var cachedLiveStatus: GudauriLiveStatus?
    var squadProfile: SquadProfile = SquadProfile()
    var skiMaxDifficulty: SkiDifficultyPreference = .ALL
}

final class LocalStore {
    private let fm = FileManager.default
    private let rootDir: URL
    private let sessionsDir: URL
    private let metaURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let lock = NSLock()
    private var meta: StoreMetadata

    init(customDirectory: URL? = nil) {
        let base = customDirectory ?? {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            return appSupport.appendingPathComponent("SnowboardMasterGudauri", isDirectory: true)
        }()
        self.rootDir = base
        self.sessionsDir = base.appendingPathComponent("sessions", isDirectory: true)
        self.metaURL = base.appendingPathComponent("store_meta.json")

        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()

        try? fm.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: metaURL),
           let loaded = try? decoder.decode(StoreMetadata.self, from: data) {
            self.meta = loaded
        } else {
            self.meta = StoreMetadata()
        }

        seedDefaultsIfNeeded()
    }

    private func seedDefaultsIfNeeded() {
        var changed = false
        if meta.gear.isEmpty {
            let id = allocateIdLocked()
            meta.gear.append(
                GearItem(
                    id: id,
                    name: "Gudauri All-Mountain Board",
                    discipline: .SNOWBOARD,
                    lengthCm: 158,
                    stanceOrFlex: "Regular · 56 cm · +15/-9°",
                    isDefault: true
                )
            )
            changed = true
        }
        if meta.checklist.isEmpty {
            for (title, cat) in DefaultChecklistCatalog.seeds {
                let id = allocateIdLocked()
                meta.checklist.append(
                    ChecklistItem(id: id, title: title, category: cat, isChecked: false, isCustom: false)
                )
            }
            changed = true
        }
        if changed {
            persistMetaLocked()
        }
    }

    private func allocateIdLocked() -> Int64 {
        meta.nextId += 1
        return meta.nextId
    }

    func allocateNextId() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let id = allocateIdLocked()
        persistMetaLocked()
        return id
    }

    private func persistMetaLocked() {
        guard let data = try? encoder.encode(meta) else { return }
        try? data.write(to: metaURL, options: .atomic)
    }

    private func sessionFileURL(_ sessionId: Int64) -> URL {
        sessionsDir.appendingPathComponent("session_\(sessionId).json")
    }

    // MARK: - Snapshot getters

    func preferences() -> UserPreferences {
        lock.lock(); defer { lock.unlock() }
        return meta.preferences
    }

    func updatePreferences(_ transform: (inout UserPreferences) -> Void) -> UserPreferences {
        lock.lock(); defer { lock.unlock() }
        transform(&meta.preferences)
        persistMetaLocked()
        return meta.preferences
    }

    func sessions() -> [Session] {
        lock.lock(); defer { lock.unlock() }
        return meta.sessions.sorted { $0.startTimeMs > $1.startTimeMs }
    }

    func gear() -> [GearItem] {
        lock.lock(); defer { lock.unlock() }
        return meta.gear
    }

    func defaultGear(for discipline: Discipline) -> GearItem? {
        let list = gear()
        return list.first(where: { $0.isDefault && $0.discipline == discipline })
            ?? list.first(where: { $0.discipline == discipline })
            ?? list.first(where: { $0.isDefault })
            ?? list.first
    }

    func routes() -> [PlannedRoute] {
        lock.lock(); defer { lock.unlock() }
        return meta.routes.sorted { $0.createdAtMs > $1.createdAtMs }
    }

    func checklist() -> [ChecklistItem] {
        lock.lock(); defer { lock.unlock() }
        return meta.checklist
    }

    func savedPlaces() -> [SavedPlace] {
        lock.lock(); defer { lock.unlock() }
        return meta.savedPlaces.sorted { $0.createdAtMs > $1.createdAtMs }
    }

    func cachedWeather() -> GudauriWeatherReport? {
        lock.lock(); defer { lock.unlock() }
        return meta.cachedWeather
    }

    func cachedLiveStatus() -> GudauriLiveStatus? {
        lock.lock(); defer { lock.unlock() }
        return meta.cachedLiveStatus
    }

    func saveWeatherCache(_ report: GudauriWeatherReport) {
        lock.lock(); defer { lock.unlock() }
        var cached = report
        cached.isFromCache = true
        meta.cachedWeather = cached
        persistMetaLocked()
    }

    func saveLiveStatusCache(_ status: GudauriLiveStatus) {
        lock.lock(); defer { lock.unlock() }
        meta.cachedLiveStatus = status
        persistMetaLocked()
    }

    func squadProfile() -> SquadProfile {
        lock.lock(); defer { lock.unlock() }
        if meta.squadProfile.deviceId.isEmpty {
            meta.squadProfile.deviceId = UUID().uuidString
            persistMetaLocked()
        }
        return meta.squadProfile
    }

    func saveSquadProfile(_ profile: SquadProfile) {
        lock.lock(); defer { lock.unlock() }
        meta.squadProfile = profile
        persistMetaLocked()
    }

    func skiMaxDifficulty() -> SkiDifficultyPreference {
        lock.lock(); defer { lock.unlock() }
        return meta.skiMaxDifficulty
    }

    func saveSkiMaxDifficulty(_ pref: SkiDifficultyPreference) {
        lock.lock(); defer { lock.unlock() }
        meta.skiMaxDifficulty = pref
        persistMetaLocked()
    }

    // MARK: - Sessions CRUD

    @discardableResult
    func saveCompleteSession(_ details: SessionDetails) -> Int64 {
        lock.lock()
        defer { lock.unlock() }

        var copy = details
        let id = copy.session.id > 0 ? copy.session.id : allocateIdLocked()
        copy.session.id = id
        copy.segments = copy.segments.enumerated().map { idx, seg in
            var s = seg
            s.sessionId = id
            if s.id == 0 { s.id = id * 1000 + Int64(idx + 1) }
            return s
        }
        copy.points = copy.points.enumerated().map { idx, pt in
            var p = pt
            p.sessionId = id
            if p.id == 0 { p.id = Int64(idx + 1) }
            return p
        }
        copy.jumps = copy.jumps.enumerated().map { idx, j in
            var jmp = j
            jmp.sessionId = id
            if jmp.id == 0 { jmp.id = Int64(idx + 1) }
            return jmp
        }
        copy.impacts = copy.impacts.enumerated().map { idx, imp in
            var im = imp
            im.sessionId = id
            if im.id == 0 { im.id = Int64(idx + 1) }
            return im
        }

        if let existingIdx = meta.sessions.firstIndex(where: { $0.id == id }) {
            meta.sessions[existingIdx] = copy.session
        } else {
            meta.sessions.append(copy.session)
        }
        persistMetaLocked()

        if let data = try? encoder.encode(copy) {
            try? data.write(to: sessionFileURL(id), options: .atomic)
        }
        return id
    }

    func loadSessionDetails(_ sessionId: Int64) -> SessionDetails? {
        lock.lock()
        let url = sessionFileURL(sessionId)
        let summary = meta.sessions.first(where: { $0.id == sessionId })
        lock.unlock()

        guard let data = try? Data(contentsOf: url),
              var decoded = try? decoder.decode(SessionDetails.self, from: data) else {
            return nil
        }
        if let summary {
            decoded.session = summary
        }
        return decoded
    }

    func setSessionFavorite(_ sessionId: Int64, favorite: Bool) {
        lock.lock()
        if let idx = meta.sessions.firstIndex(where: { $0.id == sessionId }) {
            meta.sessions[idx].isFavorite = favorite
            persistMetaLocked()
        }
        lock.unlock()

        if var details = loadSessionDetails(sessionId) {
            details.session.isFavorite = favorite
            _ = saveCompleteSession(details)
        }
    }

    func updateSessionNotesAndGear(_ sessionId: Int64, title: String, notes: String, gear: GearItem?) {
        lock.lock()
        if let idx = meta.sessions.firstIndex(where: { $0.id == sessionId }) {
            meta.sessions[idx].title = title
            meta.sessions[idx].notes = notes
            meta.sessions[idx].gearId = gear?.id
            meta.sessions[idx].gearName = gear?.name
            persistMetaLocked()
        }
        lock.unlock()

        if var details = loadSessionDetails(sessionId) {
            details.session.title = title
            details.session.notes = notes
            details.session.gearId = gear?.id
            details.session.gearName = gear?.name
            _ = saveCompleteSession(details)
        }
    }

    func deleteSession(_ sessionId: Int64) {
        lock.lock()
        meta.sessions.removeAll { $0.id == sessionId }
        persistMetaLocked()
        let url = sessionFileURL(sessionId)
        lock.unlock()
        try? fm.removeItem(at: url)
    }

    func deleteSimulatedSessions(excluding activeSessionId: Int64?) -> Int {
        lock.lock()
        let targets = meta.sessions.filter { $0.isSimulated && $0.id != activeSessionId }.map(\.id)
        meta.sessions.removeAll { targets.contains($0.id) }
        persistMetaLocked()
        lock.unlock()

        for id in targets {
            try? fm.removeItem(at: sessionFileURL(id))
        }
        return targets.count
    }

    func allRidingPointsForHeatmap() -> [TrackPoint] {
        let nonSimSessions = sessions().filter { !$0.isSimulated }
        var pts: [TrackPoint] = []
        for s in nonSimSessions {
            if let details = loadSessionDetails(s.id) {
                pts.append(contentsOf: details.points.filter { $0.segmentType == .RUN })
            }
        }
        return pts
    }

    func computePersonalRecords(using engine: SessionAnalyticsEngine) -> PersonalRecords {
        let allSessions = sessions()
        var allRuns: [Segment] = []
        var allJumps: [JumpEvent] = []
        for s in allSessions {
            if let d = loadSessionDetails(s.id) {
                allRuns.append(contentsOf: d.segments.filter { $0.type == .RUN })
                allJumps.append(contentsOf: d.jumps)
            }
        }
        return engine.computePersonalRecords(sessions: allSessions, runSegments: allRuns, jumps: allJumps)
    }

    // MARK: - Gear, Routes, Checklist, Places

    func addGear(name: String, discipline: Discipline, lengthCm: Int, stanceOrFlex: String) {
        lock.lock(); defer { lock.unlock() }
        let id = allocateIdLocked()
        let isFirst = meta.gear.isEmpty
        meta.gear.append(GearItem(id: id, name: name, discipline: discipline, lengthCm: lengthCm, stanceOrFlex: stanceOrFlex, isDefault: isFirst))
        persistMetaLocked()
    }

    func setDefaultGear(_ id: Int64) {
        lock.lock(); defer { lock.unlock() }
        for i in meta.gear.indices {
            meta.gear[i].isDefault = (meta.gear[i].id == id)
        }
        persistMetaLocked()
    }

    func deleteGear(_ id: Int64) {
        lock.lock(); defer { lock.unlock() }
        meta.gear.removeAll { $0.id == id }
        if !meta.gear.isEmpty && !meta.gear.contains(where: \.isDefault) {
            meta.gear[0].isDefault = true
        }
        persistMetaLocked()
    }

    func saveRoute(_ route: PlannedRoute) {
        lock.lock(); defer { lock.unlock() }
        var copy = route
        if copy.id == 0 { copy.id = allocateIdLocked() }
        meta.routes.append(copy)
        persistMetaLocked()
    }

    func deleteRoute(_ id: Int64) {
        lock.lock(); defer { lock.unlock() }
        meta.routes.removeAll { $0.id == id }
        persistMetaLocked()
    }

    func toggleChecklistItem(_ id: Int64, checked: Bool) {
        lock.lock(); defer { lock.unlock() }
        if let idx = meta.checklist.firstIndex(where: { $0.id == id }) {
            meta.checklist[idx].isChecked = checked
            persistMetaLocked()
        }
    }

    func addChecklistItem(title: String, category: ChecklistCategory) {
        lock.lock(); defer { lock.unlock() }
        let id = allocateIdLocked()
        meta.checklist.append(ChecklistItem(id: id, title: title, category: category, isChecked: false, isCustom: true))
        persistMetaLocked()
    }

    func deleteChecklistItem(_ id: Int64) {
        lock.lock(); defer { lock.unlock() }
        meta.checklist.removeAll { $0.id == id }
        persistMetaLocked()
    }

    func resetChecklistChecks() {
        lock.lock(); defer { lock.unlock() }
        for i in meta.checklist.indices {
            meta.checklist[i].isChecked = false
        }
        persistMetaLocked()
    }

    func savePlace(_ place: SavedPlace) {
        lock.lock(); defer { lock.unlock() }
        var copy = place
        if copy.id == 0 { copy.id = allocateIdLocked() }
        meta.savedPlaces.append(copy)
        persistMetaLocked()
    }

    func deleteSavedPlace(_ id: Int64) {
        lock.lock(); defer { lock.unlock() }
        meta.savedPlaces.removeAll { $0.id == id }
        persistMetaLocked()
    }

    // MARK: - Full JSON Backup Export / Import

    func exportBackupJsonData() throws -> Data {
        let allDetails = sessions().compactMap { loadSessionDetails($0.id) }
        let archive = BackupArchivePayload(
            exportedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            preferences: preferences(),
            gear: gear(),
            routes: routes(),
            checklist: checklist(),
            savedPlaces: savedPlaces(),
            sessions: allDetails
        )
        let pretty = JSONEncoder()
        pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try pretty.encode(archive)
    }

    func importBackupJsonData(_ data: Data) throws -> Int {
        let archive = try decoder.decode(BackupArchivePayload.self, from: data)
        var importedCount = 0
        for var details in archive.sessions {
            details.session.id = 0
            _ = saveCompleteSession(details)
            importedCount += 1
        }
        lock.lock()
        for var g in archive.gear where !meta.gear.contains(where: { $0.name == g.name }) {
            g.id = allocateIdLocked()
            g.isDefault = false
            meta.gear.append(g)
        }
        for var r in archive.routes where !meta.routes.contains(where: { $0.name == r.name && $0.createdAtMs == r.createdAtMs }) {
            r.id = allocateIdLocked()
            meta.routes.append(r)
        }
        for var p in archive.savedPlaces where !meta.savedPlaces.contains(where: { $0.name == p.name }) {
            p.id = allocateIdLocked()
            meta.savedPlaces.append(p)
        }
        persistMetaLocked()
        lock.unlock()
        return importedCount
    }
}
