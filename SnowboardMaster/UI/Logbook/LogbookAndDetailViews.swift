import SwiftUI

struct LogbookTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var navPath = NavigationPath()

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }
    private var records: PersonalRecords { viewModel.personalRecords }

    var body: some View {
        NavigationStack(path: $navPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerSection
                    lifetimeTotalsRow
                    if !viewModel.sessions.isEmpty {
                        personalRecordsShelf
                    }
                    Text("RECORDED DAYS")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(p.textMuted)
                        .padding(.top, 4)

                    if viewModel.sessions.isEmpty {
                        emptyLogbookCard
                    } else {
                        ForEach(viewModel.sessions) { session in
                            Button {
                                navPath.append(session.id)
                            } label: {
                                sessionRowCard(session)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(p.background.ignoresSafeArea())
            .navigationBarHidden(true)
            .navigationDestination(for: Int64.self) { sessionId in
                SessionDetailView(viewModel: viewModel, sessionId: sessionId)
            }
            .onChange(of: viewModel.deepLinkedSessionId) { targetId in
                if let id = targetId {
                    navPath = NavigationPath()
                    navPath.append(id)
                    viewModel.deepLinkedSessionId = nil
                }
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("SEASON LOGBOOK")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(p.textMuted)
                Text("Gudauri History & Records")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(p.textPrimary)
                Text("Each saved day splits into Runs, Lifts, Jumps, 3D Replay & Highlights PDF.")
                    .font(.system(size: 13))
                    .foregroundColor(p.textSecondary)
            }
            Spacer()
            Button {
                viewModel.generateInstantDemoDay()
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(p.primary)
                    .frame(width: 44, height: 44)
            }
        }
    }

    private var lifetimeTotalsRow: some View {
        HStack(spacing: 10) {
            TelemetryStatTile(
                palette: p,
                label: "Total Vertical",
                value: TelemetryFormat.altitude(records.totalLifetimeVerticalM, u),
                systemImage: "arrow.up.and.down",
                accentColor: p.accent
            )
            TelemetryStatTile(
                palette: p,
                label: "Sessions / Runs",
                value: "\(records.totalSessions) / \(records.totalRuns)",
                systemImage: "figure.snowboarding",
                accentColor: p.primary
            )
        }
    }

    private var personalRecordsShelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 13))
                    .foregroundColor(p.liftAmber)
                Text("PERSONAL RECORDS")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(p.textMuted)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    TelemetryStatTile(
                        palette: p,
                        label: "Top Speed",
                        value: TelemetryFormat.speedValue(records.topSpeedKmh, u),
                        unitOrSub: TelemetryFormat.speedUnit(u),
                        systemImage: "speedometer",
                        accentColor: p.primary
                    )
                    .frame(width: 150)

                    TelemetryStatTile(
                        palette: p,
                        label: "Best Vert Day",
                        value: TelemetryFormat.altitude(records.biggestVerticalDayM, u),
                        systemImage: "mountain.2.fill",
                        accentColor: p.accent
                    )
                    .frame(width: 150)

                    TelemetryStatTile(
                        palette: p,
                        label: "Longest Run",
                        value: TelemetryFormat.distance(records.longestRunM, u)
                    )
                    .frame(width: 150)

                    TelemetryStatTile(
                        palette: p,
                        label: "Peak Turn G",
                        value: TelemetryFormat.gForce(records.peakGForce)
                    )
                    .frame(width: 140)

                    TelemetryStatTile(
                        palette: p,
                        label: "Max Jump Air",
                        value: String(format: "%.2f s", records.biggestJumpAirtimeSec),
                        accentColor: p.freeridePurple
                    )
                    .frame(width: 145)
                }
            }
        }
    }

    private var emptyLogbookCard: some View {
        AlpineCard(palette: p, borderColor: p.primary.opacity(0.5)) {
            Text("No Gudauri sessions yet")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(p.textPrimary)
            Spacer().frame(height: 6)
            Text("Tap Start on the Track tab on the mountain, or generate a realistic Gudauri demo day now to preview 3D replays, speed maps, and Highlights PDF export.")
                .font(.system(size: 14))
                .foregroundColor(p.textSecondary)
            Spacer().frame(height: 12)
            Button {
                viewModel.generateInstantDemoDay()
            } label: {
                Text("Generate Gudauri Demo Day")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(p.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(p.primary)
                    .cornerRadius(14)
            }
        }
    }

    private func sessionRowCard(_ session: Session) -> some View {
        AlpineCard(palette: p) {
            HStack {
                Image(systemName: session.discipline == .SNOWBOARD ? "figure.snowboarding" : "figure.skiing.downhill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(p.primary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(session.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(p.textPrimary)
                            .lineLimit(1)
                        if session.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: 12))
                                .foregroundColor(p.liftAmber)
                        }
                    }
                    Text(TelemetryFormat.dateTime(session.startTimeMs))
                        .font(.system(size: 13))
                        .foregroundColor(p.textMuted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.textMuted)
            }

            Spacer().frame(height: 10)

            HStack {
                miniMetric("Runs", "\(session.runCount)")
                Spacer()
                miniMetric("Vert", TelemetryFormat.altitude(session.verticalDropM, u))
                Spacer()
                miniMetric("Max", "\(TelemetryFormat.speedInt(session.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))")
                Spacer()
                miniMetric("Jumps", "\(session.jumpCount)")
            }

            if session.isSimulated || !(session.gearName ?? "").isEmpty {
                Spacer().frame(height: 8)
                HStack(spacing: 8) {
                    if session.isSimulated {
                        DifficultyBadge(palette: p, label: "Simulated", color: p.liftAmber)
                    }
                    if let gear = session.gearName, !gear.isEmpty {
                        DifficultyBadge(palette: p, label: gear, color: p.pisteBlue)
                    }
                }
            }
        }
    }

    private func miniMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(p.textMuted)
            Text(value)
                .font(.system(size: 15, weight: .bold).monospacedDigit())
                .foregroundColor(p.textPrimary)
        }
    }
}

// MARK: - Session Detail Screen (with Highlights PDF & GPX Share)

private struct SelectedRunSelection: Identifiable {
    var id: String { "\(runNumber)_\(segment.id)" }
    let runNumber: Int
    let segment: Segment
}

struct SessionDetailView: View {
    @ObservedObject var viewModel: AppViewModel
    let sessionId: Int64

    @Environment(\.dismiss) private var dismiss
    @State private var details: SessionDetails?
    @State private var showShareSheet = false
    @State private var includeNotesInPdf = true
    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false
    @State private var showMapPreview = true
    @State private var selectedRun: SelectedRunSelection?
    @State private var showReplay = false
    @State private var showCompare = false

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }

    var body: some View {
        Group {
            if let details {
                detailScrollContent(details)
            } else {
                ZStack {
                    p.background.ignoresSafeArea()
                    Text("Loading session...")
                        .foregroundColor(p.textMuted)
                }
            }
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle(details?.session.title ?? "Day Summary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if let d = details {
                    Button {
                        viewModel.toggleSessionFavorite(d.session.id, favorite: !d.session.isFavorite)
                        reloadDetails()
                    } label: {
                        Image(systemName: d.session.isFavorite ? "star.fill" : "star")
                            .foregroundColor(d.session.isFavorite ? p.liftAmber : p.textPrimary)
                    }

                    Button {
                        showEditSheet = true
                    } label: {
                        Image(systemName: "pencil")
                            .foregroundColor(p.textPrimary)
                    }

                    Button {
                        showShareSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundColor(p.primary)
                    }

                    Button {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(p.destructive)
                    }
                }
            }
        }
        .onAppear {
            reloadDetails()
        }
        .sheet(isPresented: $showShareSheet) {
            if let d = details {
                sessionShareBottomSheet(d)
            }
        }
        .sheet(item: $selectedRun) { sel in
            if let d = details {
                runDetailBottomSheet(details: d, runNumber: sel.runNumber, run: sel.segment)
            }
        }
        .sheet(isPresented: $showEditSheet) {
            if let d = details {
                EditSessionSheet(
                    session: d.session,
                    gearList: viewModel.gearList
                ) { newTitle, newNotes, newGear in
                    viewModel.updateSessionNotes(sessionId: d.session.id, title: newTitle, notes: newNotes, gear: newGear)
                    reloadDetails()
                }
            }
        }
        .fullScreenCover(isPresented: $showReplay) {
            if let d = details {
                Replay3DView(viewModel: viewModel, details: d)
            }
        }
        .sheet(isPresented: $showCompare) {
            if let d = details {
                CompareSessionsView(viewModel: viewModel, detailsA: d)
            }
        }
        .alert("Delete Session?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                viewModel.deleteSession(sessionId)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes this session from your iPhone.")
        }
    }

    private func reloadDetails() {
        details = viewModel.loadSessionDetails(sessionId)
    }

    private func detailScrollContent(_ d: SessionDetails) -> some View {
        let s = d.session
        let runs = d.segments.filter { $0.type == .RUN }
        let lifts = d.segments.filter { $0.type == .LIFT }
        let tallest = runs.enumerated().max { $0.element.verticalDropM < $1.element.verticalDropM }
        let fastest = runs.enumerated().max { $0.element.maxSpeedKmh < $1.element.maxSpeedKmh }
        let longest = runs.enumerated().max { $0.element.distanceM < $1.element.distanceM }
        let trackGeo = GeoJsonBridgeFormatter.speedColoredTrackGeoJson(d.points)
        let jumpsGeo = GeoJsonBridgeFormatter.jumpsGeoJson(d.jumps)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                VStack(alignment: .leading, spacing: 4) {
                    Text(TelemetryFormat.dayLabel(s.startTimeMs))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    let gearPart = (s.gearName?.isEmpty == false) ? " · \(s.gearName!)" : ""
                    Text("\(s.title) · \(s.discipline.displayName)\(gearPart)")
                        .font(.system(size: 14))
                        .foregroundColor(p.textSecondary)
                    if s.isSimulated {
                        DifficultyBadge(palette: p, label: "Simulated Demo", color: p.liftAmber)
                    }
                }

                // Compare & 3D Replay circular buttons + Quick Share PDF pill
                HStack {
                    Spacer()
                    SlopesCircularAction(palette: p, systemImage: "arrow.left.arrow.right", label: "Compare") {
                        showCompare = true
                    }
                    Spacer()
                    SlopesCircularAction(palette: p, systemImage: "play.fill", label: "3D Replay") {
                        showReplay = true
                    }
                    Spacer()
                    SlopesCircularAction(palette: p, systemImage: "doc.richtext.fill", label: "Share PDF") {
                        showShareSheet = true
                    }
                    Spacer()
                }
                .padding(.vertical, 4)

                // Horizontal Summary Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        compactMetricPill("Avg Speed", "\(TelemetryFormat.speedValue(s.avgRidingSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))", "speedometer", p.primary)
                        compactMetricPill("Total Time", TelemetryFormat.duration(s.durationSec), "timer", p.primary)
                        compactMetricPill("Distance", TelemetryFormat.distance(s.totalDistanceM, u), "map.fill", p.accent)
                        compactMetricPill("Vertical", TelemetryFormat.altitude(s.verticalDropM, u), "mountain.2.fill", p.accent)
                        compactMetricPill("Jumps", "\(s.jumpCount) · \(TelemetryFormat.gForce(s.maxGForce))", "flame.fill", p.freeridePurple)
                    }
                }

                // 2x2 Record Pills
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        SlopesRecordPill(
                            palette: p,
                            label: "Tallest Run",
                            value: TelemetryFormat.altitude(tallest?.element.verticalDropM ?? 0, u),
                            systemImage: "arrow.down",
                            tint: p.primary
                        ) {
                            if let tallest { selectedRun = SelectedRunSelection(runNumber: tallest.offset + 1, segment: tallest.element) }
                        }
                        SlopesRecordPill(
                            palette: p,
                            label: "Top Speed",
                            value: "\(TelemetryFormat.speedValue(s.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))",
                            systemImage: "flame.fill",
                            tint: p.pisteRed
                        ) {
                            if let fastest { selectedRun = SelectedRunSelection(runNumber: fastest.offset + 1, segment: fastest.element) }
                        }
                    }
                    HStack(spacing: 10) {
                        SlopesRecordPill(
                            palette: p,
                            label: "Longest Run",
                            value: TelemetryFormat.distance(longest?.element.distanceM ?? 0, u),
                            systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                            tint: p.accent
                        ) {
                            if let longest { selectedRun = SelectedRunSelection(runNumber: longest.offset + 1, segment: longest.element) }
                        }
                        SlopesRecordPill(
                            palette: p,
                            label: "Peak Alt",
                            value: TelemetryFormat.altitude(s.maxAltitudeM, u),
                            systemImage: "mountain.2.fill",
                            tint: p.primary
                        ) {
                            showMapPreview = true
                        }
                    }
                }

                // Activity Timeline Card
                activityTimelineCard(segments: d.segments, ridingSec: s.ridingTimeSec, liftSec: s.liftTimeSec, restSec: s.idleTimeSec + s.hikeTimeSec)

                // Map toggle + Embedded 3D Map
                HStack {
                    Text("RUNS (\(runs.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(p.textMuted)
                    Spacer()
                    Button(showMapPreview ? "Hide Map" : "Show on Map") {
                        showMapPreview.toggle()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.primary)
                }

                if showMapPreview && !d.points.isEmpty {
                    AlpineCard(palette: p, padding: 10) {
                        Gudauri3DMapView(
                            terrainMode: .SATELLITE,
                            lightTheme: viewModel.preferences.sunGlareLightMode,
                            onlineSatelliteEnabled: viewModel.preferences.onlineSatelliteEnabled,
                            sessionTrackGeoJson: trackGeo,
                            sessionJumpsGeoJson: jumpsGeo,
                            fitTrackBounds: true
                        )
                        .frame(height: 220)
                        .cornerRadius(12)
                    }
                }

                // Runs Table
                if !runs.isEmpty {
                    runsTableCard(runs: runs)
                }

                // Interactive Elevation & Speed Profile Chart
                if d.points.count >= 4 {
                    ElevationSpeedChartView(palette: p, points: d.points, jumps: d.jumps, unitSystem: u)
                }

                // Lifts Ridden
                if !lifts.isEmpty {
                    Text("LIFTS RIDDEN (\(lifts.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(p.textMuted)

                    ForEach(lifts) { lift in
                        AlpineCard(palette: p, padding: 14) {
                            HStack {
                                Image(systemName: "cablecar.fill")
                                    .foregroundColor(p.liftAmber)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lift.matchedFeatureName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                    Text(lift.matchedSector)
                                        .font(.system(size: 12))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Text("+\(TelemetryFormat.altitude(lift.verticalClimbM, u)) · \(TelemetryFormat.duration(lift.durationSec))")
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .foregroundColor(p.liftAmber)
                            }
                        }
                    }
                }

                // Notes
                if !s.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    AlpineCard(palette: p) {
                        Text("NOTES")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.textMuted)
                        Spacer().frame(height: 4)
                        Text(s.notes)
                            .font(.system(size: 14))
                            .foregroundColor(p.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func compactMetricPill(_ label: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(p.textMuted)
                Text(value)
                    .font(.system(size: 15, weight: .bold).monospacedDigit())
                    .foregroundColor(p.textPrimary)
            }
            ZStack {
                Circle().fill(tint.opacity(0.16)).frame(width: 28, height: 28)
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundColor(tint)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(p.surface)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.border, lineWidth: 1))
        .cornerRadius(16)
    }

    private func activityTimelineCard(segments: [Segment], ridingSec: Int64, liftSec: Int64, restSec: Int64) -> some View {
        let total = max(1, segments.map { max(1, $0.durationSec) }.reduce(0, +))
        return AlpineCard(palette: p) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    if segments.isEmpty {
                        Rectangle().fill(Color.gray.opacity(0.4))
                    } else {
                        ForEach(segments) { seg in
                            let frac = max(0.02, CGFloat(seg.durationSec) / CGFloat(total))
                            let col: Color = seg.type == .RUN ? p.pisteRed : (seg.type == .LIFT ? Color(hex: 0x64748B) : Color(hex: 0xCBD5E1).opacity(0.75))
                            RoundedRectangle(cornerRadius: 4)
                                .fill(col)
                                .frame(width: max(3, frac * (geo.size.width - CGFloat(segments.count * 2))))
                        }
                    }
                }
            }
            .frame(height: 24)
            .padding(2)
            .background(p.surfaceElevated)
            .cornerRadius(8)

            Spacer().frame(height: 14)

            HStack {
                Spacer()
                timelineStat("bed.double.fill", "Rest", TelemetryFormat.duration(restSec), Color(hex: 0xCBD5E1))
                Spacer()
                timelineStat("cablecar.fill", "Lifts", TelemetryFormat.duration(liftSec), Color(hex: 0x64748B))
                Spacer()
                timelineStat("figure.snowboarding", "Riding", TelemetryFormat.duration(ridingSec), p.pisteRed)
                Spacer()
            }
        }
    }

    private func timelineStat(_ icon: String, _ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(color).frame(width: 40, height: 40)
                Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundColor(Color(hex: 0x090E1A))
            }
            Text(label).font(.system(size: 11)).foregroundColor(p.textMuted)
            Text(value).font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundColor(p.textPrimary)
        }
    }

    private func runsTableCard(runs: [Segment]) -> some View {
        AlpineCard(palette: p) {
            HStack {
                Text("#").frame(width: 24, alignment: .leading)
                Text("START").frame(width: 48, alignment: .leading)
                Text("DUR").frame(width: 48, alignment: .leading)
                Text("VERT").frame(maxWidth: .infinity, alignment: .trailing)
                Text("MAX").frame(maxWidth: .infinity, alignment: .trailing)
                Text("TRAIL").frame(width: 72, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(p.textMuted)
            .padding(.bottom, 6)

            Divider().background(p.border)

            ForEach(Array(runs.enumerated()), id: \.element.id) { idx, run in
                Button {
                    selectedRun = SelectedRunSelection(runNumber: idx + 1, segment: run)
                } label: {
                    HStack {
                        Text("\(idx + 1)")
                            .font(.system(size: 13, weight: .bold).monospacedDigit())
                            .foregroundColor(p.textPrimary)
                            .frame(width: 24, alignment: .leading)
                        Text(TelemetryFormat.timeOnly(run.startTimeMs))
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundColor(p.textSecondary)
                            .frame(width: 48, alignment: .leading)
                        Text(TelemetryFormat.duration(run.durationSec))
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundColor(p.textSecondary)
                            .frame(width: 48, alignment: .leading)
                        Text(TelemetryFormat.altitude(run.verticalDropM, u))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundColor(p.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(TelemetryFormat.speedInt(run.maxSpeedKmh, u))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundColor(p.primary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        HStack(spacing: 4) {
                            Circle().fill(p.color(for: run.matchedDifficulty)).frame(width: 7, height: 7)
                            Text(String(run.matchedFeatureName.prefix(8)))
                                .font(.system(size: 11))
                                .foregroundColor(p.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(width: 72, alignment: .trailing)
                    }
                    .frame(minHeight: 46)
                }
                .buttonStyle(.plain)

                if idx < runs.count - 1 {
                    Divider().background(p.border.opacity(0.6))
                }
            }
        }
    }

    // MARK: - Share Session Sheet (Highlights PDF + Include Notes toggle + Raw GPX)

    private func sessionShareBottomSheet(_ d: SessionDetails) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SHARE SESSION")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.7)
                .foregroundColor(p.primary)

            Text(d.session.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(p.textPrimary)
                .lineLimit(1)

            Text("Export a one-page Alpine Dark Highlights PDF poster for saving or sharing, or export the raw GPS track.")
                .font(.system(size: 14))
                .foregroundColor(p.textSecondary)

            if !d.session.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                includeNotesToggleRow
            }

            Button {
                showShareSheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    viewModel.shareHighlightsPdf(details: d, segment: nil, runNumber: nil, includeNotes: includeNotesInPdf)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext.fill")
                    Text("Share Highlights PDF")
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundColor(p.onPrimary)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(p.primary)
                .cornerRadius(16)
            }

            Button {
                showShareSheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    viewModel.shareGpx(details: d, segment: nil)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                    Text("Share Raw GPX Track")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(p.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(p.surfaceElevated.opacity(0.4))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
                .cornerRadius(14)
            }

            Spacer(minLength: 4)
        }
        .padding(20)
        .background(p.surface.ignoresSafeArea())
        .presentationDetents([.height(d.session.notes.isEmpty ? 290 : 355)])
    }

    // MARK: - Single Run Bottom Sheet (Share PDF + Export GPX side-by-side)

    private func runDetailBottomSheet(details d: SessionDetails, runNumber: Int, run: Segment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RUN #\(runNumber)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(p.primary)
                    Text(run.matchedFeatureName)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Text(run.matchedSector)
                        .font(.system(size: 13))
                        .foregroundColor(p.textMuted)
                }
                Spacer()
                DifficultyBadge(palette: p, label: run.matchedDifficulty.label, color: p.color(for: run.matchedDifficulty))
            }

            Divider().background(p.border)

            HStack {
                runStatCell("Max Speed", "\(TelemetryFormat.speedValue(run.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))")
                Spacer()
                runStatCell("Avg Speed", "\(TelemetryFormat.speedValue(run.avgSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))")
                Spacer()
                runStatCell("Vertical", TelemetryFormat.altitude(run.verticalDropM, u))
            }
            HStack {
                runStatCell("Distance", TelemetryFormat.distance(run.distanceM, u))
                Spacer()
                runStatCell("Max Slope", "\(Int(run.maxSlopeDeg.rounded()))°")
                Spacer()
                runStatCell("Off-Piste", "\(Int(run.offPistePercent.rounded()))%")
            }
            HStack {
                runStatCell("Duration", TelemetryFormat.duration(run.durationSec))
                Spacer()
                runStatCell("Peak G", TelemetryFormat.gForce(run.maxGForce))
                Spacer()
                runStatCell("Jumps", "\(run.jumpCount)")
            }

            if !d.session.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                includeNotesToggleRow
            }

            HStack(spacing: 10) {
                Button {
                    let includeNotes = includeNotesInPdf
                    selectedRun = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        viewModel.shareHighlightsPdf(details: d, segment: run, runNumber: runNumber, includeNotes: includeNotes)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.richtext.fill")
                        Text("Share PDF")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundColor(p.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(p.primary)
                    .cornerRadius(14)
                }

                Button {
                    selectedRun = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        viewModel.shareGpx(details: d, segment: run)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        Text("Export GPX")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundColor(p.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(p.surfaceElevated.opacity(0.4))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
                    .cornerRadius(14)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(20)
        .background(p.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    private var includeNotesToggleRow: some View {
        Toggle(isOn: $includeNotesInPdf) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Include Notes")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.textPrimary)
                Text("Show snow & riding notes on the PDF")
                    .font(.system(size: 12))
                    .foregroundColor(p.textMuted)
            }
        }
        .tint(p.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(p.surfaceElevated.opacity(0.55))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
        .cornerRadius(14)
    }

    private func runStatCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(p.textMuted)
            Text(value)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundColor(p.textPrimary)
        }
    }
}

private struct EditSessionSheet: View {
    let session: Session
    let gearList: [GearItem]
    let onSave: (String, String, GearItem?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var titleInput: String
    @State private var notesInput: String
    @State private var selectedGearId: Int64?

    init(session: Session, gearList: [GearItem], onSave: @escaping (String, String, GearItem?) -> Void) {
        self.session = session
        self.gearList = gearList
        self.onSave = onSave
        _titleInput = State(initialValue: session.title)
        _notesInput = State(initialValue: session.notes)
        _selectedGearId = State(initialValue: session.gearId)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Session Title") {
                    TextField("Title", text: $titleInput)
                }
                Section("Snow & Riding Notes") {
                    TextEditor(text: $notesInput)
                        .frame(minHeight: 90)
                }
                if !gearList.isEmpty {
                    Section("Gear") {
                        ForEach(gearList) { g in
                            Button {
                                selectedGearId = g.id
                            } label: {
                                HStack {
                                    Text(g.name).foregroundColor(.primary)
                                    Spacer()
                                    if selectedGearId == g.id {
                                        Image(systemName: "checkmark").foregroundColor(.orange)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Edit Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let safeTitle = titleInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        let gear = gearList.first { $0.id == selectedGearId }
                        onSave(safeTitle.isEmpty ? session.title : safeTitle, notesInput, gear)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Interactive Elevation & Speed Profile Chart

struct ElevationSpeedChartView: View {
    let palette: AlpinePalette
    let points: [TrackPoint]
    let jumps: [JumpEvent]
    let unitSystem: UnitSystem

    @State private var scrubFraction: CGFloat = 0.5

    var body: some View {
        let sampled = HighlightsReportBuilder.downsamplePoints(points, maxCount: 200)
        let idx = min(max(0, Int((scrubFraction * CGFloat(max(1, sampled.count - 1))).rounded())), max(0, sampled.count - 1))
        let selected = sampled.isEmpty ? nil : sampled[idx]

        AlpineCard(palette: palette) {
            HStack {
                Text("ELEVATION & SPEED PROFILE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(palette.textMuted)
                Spacer()
                HStack(spacing: 10) {
                    legendDot("Alt", palette.pisteBlue)
                    legendDot("Speed", palette.primary)
                }
            }

            if let sel = selected {
                Spacer().frame(height: 8)
                HStack {
                    Text("Alt: \(TelemetryFormat.altitude(sel.fusedAltM, unitSystem))")
                        .foregroundColor(palette.pisteBlue)
                    Spacer()
                    Text("Speed: \(TelemetryFormat.speedValue(sel.speedMps * 3.6, unitSystem)) \(TelemetryFormat.speedUnit(unitSystem))")
                        .foregroundColor(palette.primary)
                    Spacer()
                    Text("Slope: \(Int(sel.slopeDeg.rounded()))°")
                        .foregroundColor(palette.textSecondary)
                }
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
            }

            Spacer().frame(height: 10)

            GeometryReader { geo in
                Canvas { ctx, size in
                    guard sampled.count >= 2 else { return }
                    let padY: CGFloat = 8
                    let plotH = size.height - padY * 2
                    let minAlt = sampled.map(\.fusedAltM).min() ?? 2000
                    let maxAlt = max(minAlt + 20, sampled.map(\.fusedAltM).max() ?? 3000)
                    let maxSpd = max(15.0, sampled.map { $0.speedMps * 3.6 }.max() ?? 15.0)

                    for g in 0...3 {
                        let y = padY + plotH * (CGFloat(g) / 3.0)
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: y))
                        line.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(line, with: .color(palette.border), lineWidth: 1)
                    }

                    var altPath = Path()
                    var fillPath = Path()
                    var spdPath = Path()

                    for (i, pt) in sampled.enumerated() {
                        let x = (CGFloat(i) / CGFloat(sampled.count - 1)) * size.width
                        let altNorm = CGFloat((pt.fusedAltM - minAlt) / (maxAlt - minAlt))
                        let spdNorm = CGFloat((pt.speedMps * 3.6) / maxSpd)
                        let yAlt = padY + plotH * (1.0 - min(1, max(0, altNorm)))
                        let ySpd = padY + plotH * (1.0 - min(1, max(0, spdNorm)))

                        if i == 0 {
                            altPath.move(to: CGPoint(x: x, y: yAlt))
                            fillPath.move(to: CGPoint(x: x, y: size.height))
                            fillPath.addLine(to: CGPoint(x: x, y: yAlt))
                            spdPath.move(to: CGPoint(x: x, y: ySpd))
                        } else {
                            altPath.addLine(to: CGPoint(x: x, y: yAlt))
                            fillPath.addLine(to: CGPoint(x: x, y: yAlt))
                            spdPath.addLine(to: CGPoint(x: x, y: ySpd))
                        }
                        if i == sampled.count - 1 {
                            fillPath.addLine(to: CGPoint(x: x, y: size.height))
                            fillPath.closeSubpath()
                        }
                    }

                    ctx.fill(fillPath, with: .color(palette.pisteBlue.opacity(0.18)))
                    ctx.stroke(altPath, with: .color(palette.pisteBlue), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                    ctx.stroke(spdPath, with: .color(palette.primary), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [8, 5]))

                    let tStart = sampled.first!.timestampMs
                    let tSpan = max(1, sampled.last!.timestampMs - tStart)
                    for jmp in jumps {
                        let f = CGFloat(min(1, max(0, Double(jmp.timestampMs - tStart) / Double(tSpan))))
                        let jx = f * size.width
                        ctx.fill(Path(ellipseIn: CGRect(x: jx - 4, y: padY + 4, width: 8, height: 8)), with: .color(palette.freeridePurple))
                    }

                    let cx = scrubFraction * size.width
                    var cursor = Path()
                    cursor.move(to: CGPoint(x: cx, y: 0))
                    cursor.addLine(to: CGPoint(x: cx, y: size.height))
                    ctx.stroke(cursor, with: .color(palette.textPrimary.opacity(0.65)), lineWidth: 1.5)
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            scrubFraction = min(1, max(0, val.location.x / max(1, geo.size.width)))
                        }
                )
            }
            .frame(height: 165)
        }
    }

    private func legendDot(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 4)
            Text(label).font(.system(size: 11)).foregroundColor(palette.textSecondary)
        }
    }
}

// MARK: - Full-Screen 3D MapLibre Replay View

struct Replay3DView: View {
    @ObservedObject var viewModel: AppViewModel
    let details: SessionDetails

    @Environment(\.dismiss) private var dismiss
    @State private var isPlaying = true
    @State private var is3DFollow = false
    @State private var speedMult = 4
    @State private var currentIndex = 0
    @State private var seekIndex = 0
    @State private var seekTrigger = 0

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }

    var body: some View {
        let pts = details.points
        let currentPt = (currentIndex >= 0 && currentIndex < pts.count) ? pts[currentIndex] : pts.first
        let trackGeo = GeoJsonBridgeFormatter.speedColoredTrackGeoJson(pts)
        let jumpsGeo = GeoJsonBridgeFormatter.jumpsGeoJson(details.jumps)
        let replayJson = GeoJsonBridgeFormatter.replayPayloadJson(pts)

        ZStack {
            Gudauri3DMapView(
                lightTheme: viewModel.preferences.sunGlareLightMode,
                onlineSatelliteEnabled: viewModel.preferences.onlineSatelliteEnabled,
                sessionTrackGeoJson: trackGeo,
                sessionJumpsGeoJson: jumpsGeo,
                replayPointsJson: replayJson,
                replayPlaying: isPlaying,
                replaySpeed: speedMult,
                replay3DMode: is3DFollow,
                replaySeekIndex: seekIndex,
                replaySeekTrigger: seekTrigger,
                onReplayTick: { idx in currentIndex = idx },
                onReplayEnded: { isPlaying = false }
            )
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(p.textPrimary)
                            .frame(width: 46, height: 46)
                            .background(p.surface.opacity(0.92))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
                            .cornerRadius(14)
                    }

                    Spacer()

                    if let pt = currentPt {
                        HStack(spacing: 14) {
                            hudCell("SPEED", "\(TelemetryFormat.speedInt(pt.speedMps * 3.6, u)) \(TelemetryFormat.speedUnit(u))", p.primary)
                            hudCell("ALT", TelemetryFormat.altitude(pt.fusedAltM, u), p.textPrimary)
                            hudCell("STATE", pt.segmentType.rawValue, p.accent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(p.surface.opacity(0.92))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
                        .cornerRadius(14)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                AlpineCard(palette: p, containerColor: p.surface.opacity(0.94), padding: 14) {
                    if pts.count > 1 {
                        Slider(
                            value: Binding(
                                get: { Double(currentIndex) },
                                set: { next in
                                    let idx = Int(next.rounded())
                                    currentIndex = idx
                                    seekIndex = idx
                                    seekTrigger += 1
                                }
                            ),
                            in: 0...Double(pts.count - 1)
                        )
                        .tint(p.primary)
                    }

                    HStack(spacing: 10) {
                        Button {
                            isPlaying.toggle()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(p.onPrimary)
                                .frame(width: 48, height: 48)
                                .background(p.primary)
                                .cornerRadius(14)
                        }

                        ForEach([1, 4, 8, 16], id: \.self) { mult in
                            AlpineFilterChip(palette: p, selected: speedMult == mult, label: "\(mult)x", showCheck: false) {
                                speedMult = mult
                            }
                        }

                        Spacer()

                        AlpineFilterChip(palette: p, selected: is3DFollow, label: "3D Cam", showCheck: false) {
                            is3DFollow.toggle()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    private func hudCell(_ label: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundColor(p.textMuted)
            Text(val).font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundColor(col)
        }
    }
}

// MARK: - Compare Sessions & Runs Sheet

struct CompareSessionsView: View {
    @ObservedObject var viewModel: AppViewModel
    let detailsA: SessionDetails

    @Environment(\.dismiss) private var dismiss
    @State private var mode: Int = 0 // 0 = Days, 1 = Runs
    @State private var selectedSessionBId: Int64?
    @State private var runAIdx: Int = 0
    @State private var runBIdx: Int = 1

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }

    var body: some View {
        let otherSessions = viewModel.sessions.filter { $0.id != detailsA.session.id }
        let runsA = detailsA.segments.filter { $0.type == .RUN }
        let sessionB = otherSessions.first(where: { $0.id == selectedSessionBId }) ?? otherSessions.first

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        AlpineFilterChip(palette: p, selected: mode == 0, label: "Compare Days") { mode = 0 }
                        AlpineFilterChip(palette: p, selected: mode == 1, label: "Compare Runs") { mode = 1 }
                    }

                    if mode == 0 {
                        if let b = sessionB {
                            if otherSessions.count > 1 {
                                Picker("Compare against", selection: Binding(
                                    get: { b.id },
                                    set: { selectedSessionBId = $0 }
                                )) {
                                    ForEach(otherSessions) { s in
                                        Text(s.title).tag(s.id)
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                            compareRow("Vertical Drop", TelemetryFormat.altitude(detailsA.session.verticalDropM, u), TelemetryFormat.altitude(b.verticalDropM, u))
                            compareRow("Top Speed", "\(TelemetryFormat.speedValue(detailsA.session.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))", "\(TelemetryFormat.speedValue(b.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))")
                            compareRow("Riding Distance", TelemetryFormat.distance(detailsA.session.ridingDistanceM, u), TelemetryFormat.distance(b.ridingDistanceM, u))
                            compareRow("Runs", "\(detailsA.session.runCount)", "\(b.runCount)")
                            compareRow("Jumps", "\(detailsA.session.jumpCount)", "\(b.jumpCount)")
                        } else {
                            AlpineCard(palette: p) {
                                Text("Record or generate at least 2 sessions to compare full days, or switch to 'Compare Runs' above.")
                                    .font(.system(size: 14))
                                    .foregroundColor(p.textSecondary)
                            }
                        }
                    } else {
                        if runsA.count >= 2 {
                            let safeA = min(runAIdx, runsA.count - 1)
                            let safeB = min(runBIdx, runsA.count - 1)
                            let rA = runsA[safeA]
                            let rB = runsA[safeB]

                            HStack {
                                Picker("Run A", selection: $runAIdx) {
                                    ForEach(0..<runsA.count, id: \.self) { i in
                                        Text("Run #\(i + 1) · \(runsA[i].matchedFeatureName)").tag(i)
                                    }
                                }
                                Spacer()
                                Picker("Run B", selection: $runBIdx) {
                                    ForEach(0..<runsA.count, id: \.self) { i in
                                        Text("Run #\(i + 1) · \(runsA[i].matchedFeatureName)").tag(i)
                                    }
                                }
                            }
                            compareRow("Max Speed", "\(TelemetryFormat.speedValue(rA.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))", "\(TelemetryFormat.speedValue(rB.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))")
                            compareRow("Vertical Drop", TelemetryFormat.altitude(rA.verticalDropM, u), TelemetryFormat.altitude(rB.verticalDropM, u))
                            compareRow("Distance", TelemetryFormat.distance(rA.distanceM, u), TelemetryFormat.distance(rB.distanceM, u))
                            compareRow("Duration", TelemetryFormat.duration(rA.durationSec), TelemetryFormat.duration(rB.durationSec))
                            compareRow("Max Slope", "\(Int(rA.maxSlopeDeg.rounded()))°", "\(Int(rB.maxSlopeDeg.rounded()))°")
                        } else {
                            AlpineCard(palette: p) {
                                Text("Need at least 2 runs in this session to compare runs.")
                                    .font(.system(size: 14))
                                    .foregroundColor(p.textSecondary)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(p.background.ignoresSafeArea())
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if otherSessions.isEmpty && runsA.count >= 2 {
                    mode = 1
                }
            }
        }
    }

    private func compareRow(_ label: String, _ valA: String, _ valB: String) -> some View {
        AlpineCard(palette: p, padding: 14) {
            Text(label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(p.textMuted)
            Spacer().frame(height: 6)
            HStack {
                Text(valA)
                    .font(.system(size: 18, weight: .bold).monospacedDigit())
                    .foregroundColor(p.primary)
                Spacer()
                Text("vs")
                    .font(.system(size: 12))
                    .foregroundColor(p.textMuted)
                Spacer()
                Text(valB)
                    .font(.system(size: 18, weight: .bold).monospacedDigit())
                    .foregroundColor(p.accent)
            }
        }
    }
}
