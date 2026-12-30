import SwiftUI

struct MapTabView: View {
    @ObservedObject var viewModel: AppViewModel

    @State private var selectedMapMode: Int = 0 // 0 = 3D Terrain, 1 = 2026 Gudauri, 2 = 2026 Kobi
    @State private var showLayersSheet = false
    @State private var showSearchSheet = false
    @State private var showSavedSheet = false
    @State private var showSaveRouteAlert = false
    @State private var showPinPlaceSheet = false
    @State private var showMeetSheet = false
    @State private var meetingPickerEnabled = false
    @State private var routeNameInput = ""

    @State private var recenterTrigger = 0
    @State private var sectorJumpTrigger = 0
    @State private var clearRouteTrigger = 0
    @State private var resetNorthTrigger = 0
    @State private var highlightedGeoJson: String?
    @State private var highlightedLat: Double = 0
    @State private var highlightedLon: Double = 0
    @State private var highlightedTrigger = 0
    @State private var flyToLat: Double = 0
    @State private var flyToLon: Double = 0
    @State private var flyToTrigger = 0
    @State private var savedRouteJsonToLoad: String?
    @State private var savedRouteLoadTrigger = 0

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }

    var body: some View {
        let liftGeo = GeoJsonBridgeFormatter.liftStatusOverlayGeoJson(
            lifts: viewModel.conditionsState.liveStatus?.lifts ?? [],
            resort: viewModel.resortRepository
        )
        let placesGeo = GeoJsonBridgeFormatter.savedPlacesGeoJson(viewModel.savedPlaces)
        let squadGeo = GeoJsonBridgeFormatter.squadMembersGeoJson(
            viewModel.squadState.snapshot?.members ?? [],
            ownDeviceId: viewModel.squadState.profile.deviceId
        )
        let meetGeo = GeoJsonBridgeFormatter.meetingSpotGeoJson(viewModel.squadState.snapshot?.meeting)
        let skiNavGeo = GeoJsonBridgeFormatter.skiNavRouteGeoJson(viewModel.squadState.activeNavRoute)

        ZStack {
            if selectedMapMode == 1 {
                OfficialResortMapView(assetSubpath: "gudauri/gudauri_side_2026.jpg", title: "2026 Gudauri Piste Map", palette: p)
            } else if selectedMapMode == 2 {
                OfficialResortMapView(assetSubpath: "gudauri/kobi_side_2026.jpg", title: "2026 Kobi Side Map", palette: p)
            } else {
                Gudauri3DMapView(
                    terrainMode: viewModel.mapState.terrainMode,
                    sunHour: viewModel.mapState.sunHour,
                    sunMonth: viewModel.mapState.sunMonth,
                    lightTheme: viewModel.preferences.sunGlareLightMode,
                    onlineSatelliteEnabled: viewModel.preferences.onlineSatelliteEnabled,
                    personalHeatmapGeoJson: viewModel.mapState.heatmapGeoJson,
                    showPersonalHeatmap: viewModel.mapState.showPersonalHeatmap,
                    liftStatusGeoJson: liftGeo,
                    showLiftStatusOverlay: viewModel.mapState.showLiftStatusLayer,
                    savedPlacesGeoJson: placesGeo,
                    showSavedPlaces: viewModel.mapState.showSavedPlacesLayer,
                    squadMembersGeoJson: squadGeo,
                    showSquadMembers: viewModel.squadState.profile.isJoined,
                    meetingSpotGeoJson: meetGeo,
                    showMeetingSpot: viewModel.squadState.snapshot?.meeting != nil,
                    skiNavRouteGeoJson: skiNavGeo,
                    fitSkiNavTrigger: viewModel.squadState.fitSkiNavTrigger,
                    meetingPickerEnabled: meetingPickerEnabled,
                    highlightedFeatureGeoJson: highlightedGeoJson,
                    highlightedFeatureLat: highlightedLat,
                    highlightedFeatureLon: highlightedLon,
                    highlightedFeatureTrigger: highlightedTrigger,
                    flyToLat: flyToLat,
                    flyToLon: flyToLon,
                    flyToTrigger: flyToTrigger,
                    savedRouteJsonToLoad: savedRouteJsonToLoad,
                    savedRouteLoadTrigger: savedRouteLoadTrigger,
                    resetNorthTrigger: resetNorthTrigger,
                    liveLat: viewModel.liveTracking.liveLat,
                    liveLon: viewModel.liveTracking.liveLon,
                    recenterTrigger: recenterTrigger,
                    sectorCenter: viewModel.mapState.selectedSector,
                    sectorJumpTrigger: sectorJumpTrigger,
                    is3D: viewModel.mapState.is3D,
                    routePlannerEnabled: viewModel.mapState.routePlannerEnabled,
                    clearRouteTrigger: clearRouteTrigger,
                    onRouteUpdated: { json in
                        viewModel.onRouteDraftUpdatedFromMap(json)
                    },
                    onMeetingPointPicked: { lat, lon in
                        meetingPickerEnabled = false
                        viewModel.setMeetingSpot(name: "Map Meeting Pin", note: "", timeLabel: "", lat: lat, lon: lon)
                    }
                )
                .ignoresSafeArea(edges: .top)
            }

            VStack(spacing: 8) {
                topMapModeBar
                if selectedMapMode == 0 {
                    sectorScrollStrip
                }
                Spacer()
                if selectedMapMode == 0 && viewModel.mapState.routePlannerEnabled {
                    routePlannerHudCard
                } else if selectedMapMode == 0 && meetingPickerEnabled {
                    meetingPickerBanner
                } else if selectedMapMode == 0, let activeNav = viewModel.squadState.activeNavRoute {
                    skiNavHudCard(activeNav)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 12)

            if selectedMapMode == 0 {
                HStack {
                    Spacer()
                    floatingMapButtons
                        .padding(.trailing, 12)
                }
            }
        }
        .onAppear { viewModel.enterSquadWatch() }
        .onDisappear { viewModel.exitSquadWatch() }
        .onChange(of: viewModel.squadState.focusTrigger) { trig in
            if trig > 0 {
                selectedMapMode = 0
                flyToLat = viewModel.squadState.focusLat
                flyToLon = viewModel.squadState.focusLon
                flyToTrigger += 1
            }
        }
        .sheet(isPresented: $showLayersSheet) {
            terrainLayersSheet
        }
        .sheet(isPresented: $showSearchSheet) {
            searchFeaturesSheet
        }
        .sheet(isPresented: $showSavedSheet) {
            savedRoutesAndPlacesSheet
        }
        .sheet(isPresented: $showPinPlaceSheet) {
            pinPlaceDialog
        }
        .sheet(isPresented: $showMeetSheet) {
            mapMeetingSheet
        }
        .alert("Save Planned Line", isPresented: $showSaveRouteAlert) {
            TextField("Line name (e.g. Sadzele West Bowl)", text: $routeNameInput)
            Button("Save") {
                viewModel.savePlannedRoute(name: routeNameInput)
                routeNameInput = ""
                clearRouteTrigger += 1
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var topMapModeBar: some View {
        HStack(spacing: 6) {
            AlpineFilterChip(palette: p, selected: selectedMapMode == 0, label: "3D Terrain", showCheck: false) {
                selectedMapMode = 0
            }
            AlpineFilterChip(palette: p, selected: selectedMapMode == 1, label: "2026 Gudauri", showCheck: false) {
                selectedMapMode = 1
            }
            AlpineFilterChip(palette: p, selected: selectedMapMode == 2, label: "2026 Kobi", showCheck: false) {
                selectedMapMode = 2
            }
            if selectedMapMode == 0 {
                Button {
                    showSearchSheet = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(p.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(p.surface.opacity(0.92))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1))
                        .cornerRadius(12)
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private var sectorScrollStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GudauriSectors.all) { sec in
                    let isSel = viewModel.mapState.selectedSector.id == sec.id
                    Button {
                        viewModel.selectSector(sec)
                        sectorJumpTrigger += 1
                    } label: {
                        Text(sec.name)
                            .font(.system(size: 12, weight: isSel ? .bold : .medium))
                            .foregroundColor(isSel ? p.onPrimary : p.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isSel ? p.primary : p.surface.opacity(0.88))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSel ? p.primary : p.border, lineWidth: 1))
                            .cornerRadius(10)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private var floatingMapButtons: some View {
        VStack(spacing: 8) {
            mapControlBtn(icon: "square.3.layers.3d", active: showLayersSheet) {
                showLayersSheet = true
            }
            mapControlBtn(icon: "view.3d", active: viewModel.mapState.is3D) {
                viewModel.toggle3D()
            }
            mapControlBtn(icon: "safari", active: false) {
                resetNorthTrigger += 1
            }
            mapControlBtn(icon: "location.fill", active: viewModel.liveTracking.liveLat != nil) {
                if viewModel.liveTracking.liveLat != nil {
                    recenterTrigger += 1
                } else {
                    viewModel.showBanner("Start tracking to center on live GPS")
                }
            }
            mapControlBtn(icon: "point.topleft.down.curvedto.point.bottomright.up", active: viewModel.mapState.routePlannerEnabled) {
                viewModel.toggleRoutePlanner()
            }
            mapControlBtn(icon: "mappin.circle.fill", active: viewModel.squadState.snapshot?.meeting != nil || meetingPickerEnabled) {
                if meetingPickerEnabled {
                    meetingPickerEnabled = false
                } else if !viewModel.squadState.profile.isJoined {
                    viewModel.selectedTab = 2
                    viewModel.showBanner("Join or create a squad to set a meeting spot")
                } else {
                    showMeetSheet = true
                }
            }
            mapControlBtn(icon: "mappin.and.ellipse", active: false) {
                showPinPlaceSheet = true
            }
            mapControlBtn(icon: "bookmark.fill", active: !viewModel.plannedRoutes.isEmpty || !viewModel.savedPlaces.isEmpty) {
                showSavedSheet = true
            }
        }
    }

    private func mapControlBtn(icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(active ? p.onPrimary : p.textPrimary)
                .frame(width: 46, height: 46)
                .background(active ? p.primary : p.surface.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(active ? p.primary : p.border, lineWidth: 1))
                .cornerRadius(13)
        }
        .buttonStyle(.plain)
    }

    private var routePlannerHudCard: some View {
        let draft = viewModel.mapState.routeDraft
        return AlpineCard(palette: p, borderColor: p.primary, containerColor: p.surface.opacity(0.95), padding: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ROUTE PLANNER · TAP MAP TO ADD POINTS")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(p.primary)
                    Text("\(draft.waypoints.count) pts · \(TelemetryFormat.distance(draft.distanceM, u)) · Δ\(TelemetryFormat.altitude(draft.verticalChangeM, u)) · \(Int(draft.maxSlopeDeg.rounded()))° max")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundColor(p.textPrimary)
                }
                Spacer()
                if !draft.waypoints.isEmpty {
                    Button("Clear") {
                        clearRouteTrigger += 1
                        viewModel.onRouteDraftUpdatedFromMap(#"{"waypoints":[],"distanceM":0,"verticalChangeM":0,"maxSlopeDeg":0}"#)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.textSecondary)
                    .padding(.trailing, 8)
                }
                if draft.waypoints.count >= 2 {
                    Button {
                        showSaveRouteAlert = true
                    } label: {
                        Text("Save")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(p.onPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(p.primary)
                            .cornerRadius(10)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private var meetingPickerBanner: some View {
        Button {
            meetingPickerEnabled = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "mappin.circle.fill")
                Text("Tap the map to place Meeting Spot (Tap here to cancel)")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundColor(p.onPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(p.liftAmber)
            .cornerRadius(14)
        }
        .padding(.horizontal, 14)
    }

    private func skiNavHudCard(_ nav: SkiNavigationRoute) -> some View {
        let etaMin = max(1, nav.totalDurationSec / 60)
        return AlpineCard(palette: p, borderColor: p.accent, containerColor: p.surface.opacity(0.95), padding: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SKI NAV · \(nav.destinationName)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(p.accent)
                        .lineLimit(1)
                    Text("~\(etaMin) min · \(TelemetryFormat.distance(nav.totalDistanceM, u))")
                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                        .foregroundColor(p.textPrimary)
                }
                Spacer()
                Button {
                    viewModel.clearSkiNavigation()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(p.textMuted)
                        .frame(width: 36, height: 36)
                }
            }

            if let warn = nav.relaxedWarning {
                Text(warn)
                    .font(.system(size: 12))
                    .foregroundColor(p.liftAmber)
                    .padding(.top, 4)
            }

            HStack(spacing: 6) {
                ForEach(SkiDifficultyPreference.allCases) { pref in
                    AlpineFilterChip(palette: p, selected: viewModel.squadState.maxDifficulty == pref, label: pref.shortLabel, showCheck: false) {
                        viewModel.setSkiMaxDifficulty(pref)
                    }
                }
            }
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(nav.steps.enumerated()), id: \.element.id) { idx, step in
                        let col: Color = step.kind == .LIFT ? p.liftAmber : (step.kind == .WALK ? p.textMuted : p.color(for: step.difficulty))
                        let kindText = step.kind == .LIFT ? "Lift" : (step.kind == .PISTE ? "Run" : "Walk")
                        let mins = max(1, step.durationSec / 60)
                        Text("\(idx + 1). \(kindText): \(step.name) (\(mins)m)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(col.opacity(0.18))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(col.opacity(0.7), lineWidth: 1))
                            .cornerRadius(10)
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 14)
    }

    private var mapMeetingSheet: some View {
        NavigationStack {
            List {
                if let active = viewModel.squadState.snapshot?.meeting {
                    Section("Current Meeting Spot") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(active.name).font(.system(size: 16, weight: .bold))
                            if !active.timeLabel.isEmpty { Text(active.timeLabel).font(.caption).foregroundColor(p.liftAmber) }
                        }
                        Button("Navigate via Pistes") {
                            showMeetSheet = false
                            viewModel.navigateToMeetingSpot(openMap: false)
                        }
                        .foregroundColor(p.accent)
                        Button("Clear Meeting Point", role: .destructive) {
                            showMeetSheet = false
                            viewModel.clearMeetingSpot()
                        }
                    }
                }
                Section {
                    Button("Pick Spot Directly on 3D Map") {
                        showMeetSheet = false
                        meetingPickerEnabled = true
                    }
                    .foregroundColor(p.primary)
                }
                Section("Quick Gudauri Presets") {
                    ForEach(GudauriMeetingPresets.all) { preset in
                        Button {
                            showMeetSheet = false
                            viewModel.setMeetingSpot(name: preset.name, note: "", timeLabel: "", lat: preset.lat, lon: preset.lon)
                        } label: {
                            HStack {
                                Text(preset.name).foregroundColor(.primary)
                                Spacer()
                                Text(preset.sector).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Squad Meeting Point")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { showMeetSheet = false } }
            }
        }
    }

    private var terrainLayersSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("TERRAIN LAYER")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(p.textMuted)

                    ForEach(TerrainLayerMode.allCases) { mode in
                        AlpineFilterChip(
                            palette: p,
                            selected: viewModel.mapState.terrainMode == mode,
                            label: mode.title
                        ) {
                            viewModel.setTerrainMode(mode)
                        }
                    }

                    if viewModel.mapState.terrainMode == .SUN_SHADE {
                        AlpineCard(palette: p) {
                            Text("SOLAR SUN & SHADE (\(Int(viewModel.mapState.sunHour)):00 · Month \(viewModel.mapState.sunMonth))")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(p.primary)
                            Slider(
                                value: Binding(
                                    get: { Double(viewModel.mapState.sunHour) },
                                    set: { viewModel.setSunTime(hour: Float($0), month: viewModel.mapState.sunMonth) }
                                ),
                                in: 7...17,
                                step: 0.5
                            )
                            .tint(p.primary)
                        }
                    }

                    Divider().background(p.border)

                    Toggle("Personal Riding Heatmap", isOn: Binding(
                        get: { viewModel.mapState.showPersonalHeatmap },
                        set: { _ in viewModel.togglePersonalHeatmap() }
                    ))
                    .tint(p.primary)
                    .foregroundColor(p.textPrimary)

                    Toggle("Lift Status Pins", isOn: Binding(
                        get: { viewModel.mapState.showLiftStatusLayer },
                        set: { _ in viewModel.toggleLiftStatusOverlay() }
                    ))
                    .tint(p.primary)
                    .foregroundColor(p.textPrimary)

                    Toggle("Saved Places Pins", isOn: Binding(
                        get: { viewModel.mapState.showSavedPlacesLayer },
                        set: { _ in viewModel.toggleSavedPlacesLayer() }
                    ))
                    .tint(p.primary)
                    .foregroundColor(p.textPrimary)

                    Toggle("Online High-Zoom Satellite (z16–17)", isOn: Binding(
                        get: { viewModel.preferences.onlineSatelliteEnabled },
                        set: { _ in viewModel.toggleOnlineSatellite() }
                    ))
                    .tint(p.primary)
                    .foregroundColor(p.textPrimary)
                }
                .padding(20)
            }
            .background(p.background.ignoresSafeArea())
            .navigationTitle("3D Terrain & Overlays")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showLayersSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var searchFeaturesSheet: some View {
        SearchResortFeaturesSheet(
            palette: p,
            repository: viewModel.resortRepository,
            onSelectPiste: { piste in
                let mid = piste.coordinates[piste.coordinates.count / 2]
                highlightedGeoJson = GeoJsonBridgeFormatter.pisteFeatureGeoJson(piste)
                highlightedLat = mid.lat
                highlightedLon = mid.lon
                highlightedTrigger += 1
                showSearchSheet = false
            },
            onSelectLift: { lift in
                let mid = lift.coordinates[lift.coordinates.count / 2]
                highlightedGeoJson = GeoJsonBridgeFormatter.liftFeatureGeoJson(lift)
                highlightedLat = mid.lat
                highlightedLon = mid.lon
                highlightedTrigger += 1
                showSearchSheet = false
            }
        )
    }

    private var savedRoutesAndPlacesSheet: some View {
        NavigationStack {
            List {
                Section("Planned Lines (\(viewModel.plannedRoutes.count))") {
                    if viewModel.plannedRoutes.isEmpty {
                        Text("Tap the route icon on the 3D map to draw & save a freeride or piste line.")
                            .foregroundColor(p.textMuted)
                    }
                    ForEach(viewModel.plannedRoutes) { route in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(route.name)
                                    .font(.system(size: 15, weight: .semibold))
                                Text("\(route.sector) · \(TelemetryFormat.distance(route.distanceM, u)) · \(Int(route.maxSlopeDeg.rounded()))°")
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Show") {
                                savedRouteJsonToLoad = route.waypointsJson
                                savedRouteLoadTrigger += 1
                                showSavedSheet = false
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(p.primary)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                viewModel.deletePlannedRoute(route.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }

                Section("Pinned Places (\(viewModel.savedPlaces.count))") {
                    if viewModel.savedPlaces.isEmpty {
                        Text("No pinned places yet.")
                            .foregroundColor(p.textMuted)
                    }
                    ForEach(viewModel.savedPlaces) { place in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).font(.system(size: 15, weight: .semibold))
                                if !place.note.isEmpty {
                                    Text(place.note).font(.system(size: 12)).foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Button("Fly To") {
                                flyToLat = place.lat
                                flyToLon = place.lon
                                flyToTrigger += 1
                                showSavedSheet = false
                            }
                            .buttonStyle(.bordered)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                viewModel.deleteSavedPlace(place.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Saved Lines & Pins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showSavedSheet = false }
                }
            }
        }
    }

    private var pinPlaceDialog: some View {
        PinPlaceSheetView(
            defaultLat: viewModel.liveTracking.liveLat ?? viewModel.mapState.selectedSector.lat,
            defaultLon: viewModel.liveTracking.liveLon ?? viewModel.mapState.selectedSector.lon
        ) { name, note, lat, lon in
            viewModel.savePlace(name: name, note: note, lat: lat, lon: lon)
            showPinPlaceSheet = false
        }
    }
}

private struct SearchResortFeaturesSheet: View {
    let palette: AlpinePalette
    let repository: GudauriResortRepository
    let onSelectPiste: (ResortPiste) -> Void
    let onSelectLift: (ResortLift) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredLifts = repository.lifts.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.sector.lowercased().contains(q) }
        let filteredPistes = repository.pistes.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.sector.lowercased().contains(q) }

        NavigationStack {
            List {
                Section("Lifts (\(filteredLifts.count))") {
                    ForEach(filteredLifts) { lift in
                        Button {
                            onSelectLift(lift)
                        } label: {
                            HStack {
                                Image(systemName: "cablecar.fill").foregroundColor(palette.liftAmber)
                                VStack(alignment: .leading) {
                                    Text(lift.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.primary)
                                    Text("\(lift.sector) · \(lift.minElevM)–\(lift.maxElevM) m").font(.system(size: 12)).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                Section("Trails (\(filteredPistes.count))") {
                    ForEach(filteredPistes) { piste in
                        Button {
                            onSelectPiste(piste)
                        } label: {
                            HStack {
                                Circle().fill(palette.color(for: piste.difficulty)).frame(width: 10, height: 10)
                                VStack(alignment: .leading) {
                                    Text(piste.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.primary)
                                    Text("\(piste.difficulty.label) · \(piste.sector)").font(.system(size: 12)).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search Gudauri lifts & pistes")
            .navigationTitle("Find Trail or Lift")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

private struct PinPlaceSheetView: View {
    let defaultLat: Double
    let defaultLon: Double
    let onSave: (String, String, Double, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Pin Location (Hotel, Meeting Spot, Stash)") {
                    TextField("Name (e.g. Vitamin Cafe / Powder Stash)", text: $name)
                    TextField("Note (optional)", text: $note)
                    Text(String(format: "Coords: %.5f, %.5f", defaultLat, defaultLon))
                        .font(.footnote.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Pin Place on Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name.trimmingCharacters(in: .whitespacesAndNewlines), note, defaultLat, defaultLon)
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
