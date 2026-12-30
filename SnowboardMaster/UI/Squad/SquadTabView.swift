import SwiftUI

private enum SquadLeaderboardMetric: String, CaseIterable, Identifiable {
    case vertical = "Vertical"
    case speed = "Top Speed"
    case runs = "Runs"
    case distance = "Distance"
    case jump = "Biggest Jump"
    var id: String { rawValue }
}

private struct SquadLeaderboardRow: Identifiable {
    var id: String { member.deviceId }
    let member: SquadMemberState
    let score: Double
    let displayValue: String
}

struct SquadTabView: View {
    @ObservedObject var viewModel: AppViewModel

    @State private var onboardingMode = 0 // 0 = Create, 1 = Join
    @State private var displayName = ""
    @State private var selectedColor = "#F97316"
    @State private var squadName = "Gudauri Crew"
    @State private var joinCode = ""
    @State private var showLeaveAlert = false
    @State private var showMeetingSheet = false
    @State private var leaderboardScope = 0 // 0 = Today, 1 = Whole Trip
    @State private var selectedMetric: SquadLeaderboardMetric = .vertical
    @State private var inviteTextToShare: String?

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }
    private var profile: SquadProfile { viewModel.squadState.profile }
    private var snapshot: SquadSnapshot? { viewModel.squadState.snapshot }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerRow

                    if let err = viewModel.squadState.errorMessage {
                        AlpineCard(palette: p, borderColor: p.liftAmber, padding: 14) {
                            Text(err)
                                .font(.system(size: 13))
                                .foregroundColor(p.liftAmber)
                        }
                    }

                    if !profile.isJoined {
                        onboardingCard
                    } else {
                        inviteAndSharingCard
                        meetingPointCard
                        crewSection
                        leaderboardSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(p.background.ignoresSafeArea())
            .navigationBarHidden(true)
            .onAppear {
                if displayName.isEmpty { displayName = profile.displayName }
                selectedColor = profile.colorHex
                viewModel.enterSquadWatch()
            }
            .onDisappear {
                viewModel.exitSquadWatch()
            }
            .sheet(isPresented: $showMeetingSheet) {
                SquadSetMeetingSheet(
                    liveTracking: viewModel.liveTracking,
                    palette: p
                ) { name, note, timeLabel, lat, lon in
                    viewModel.setMeetingSpot(name: name, note: note, timeLabel: timeLabel, lat: lat, lon: lon)
                    showMeetingSheet = false
                }
            }
            .sheet(item: Binding(
                get: { inviteTextToShare.map { InviteShareWrapper(text: $0) } },
                set: { if $0 == nil { inviteTextToShare = nil } }
            )) { item in
                ActivityShareSheet(items: [item.text])
            }
            .alert("Leave Squad?", isPresented: $showLeaveAlert) {
                Button("Leave", role: .destructive) { viewModel.leaveSquad() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You will stop sharing your live location with this crew.")
            }
        }
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("TRIP CREW")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(p.primary)
                Text(profile.isJoined ? (snapshot?.name ?? profile.squadName ?? "Gudauri Squad") : "Squad & Meetups")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(p.textPrimary)
                    .lineLimit(1)
            }
            Spacer()
            if profile.isJoined {
                HStack(spacing: 8) {
                    Button {
                        viewModel.refreshSquadNow()
                    } label: {
                        Group {
                            if viewModel.squadState.isLoading {
                                ProgressView().tint(p.primary)
                            } else {
                                Image(systemName: "arrow.clockwise").foregroundColor(p.primary)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .background(p.surface)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1))
                        .cornerRadius(12)
                    }
                    Button {
                        showLeaveAlert = true
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .foregroundColor(p.textMuted)
                            .frame(width: 44, height: 44)
                            .background(p.surface)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1))
                            .cornerRadius(12)
                    }
                }
            }
        }
    }

    private var onboardingCard: some View {
        AlpineCard(palette: p, borderColor: p.primary.opacity(0.5)) {
            Text("Ride together on Gudauri — see friends on the 3D map, set a meeting spot with piste/lift navigation, and compete on the leaderboard. No signup or password required.")
                .font(.system(size: 14))
                .foregroundColor(p.textSecondary)

            Spacer().frame(height: 12)
            TextField("Your Rider Name", text: $displayName)
                .textFieldStyle(.roundedBorder)

            Spacer().frame(height: 12)
            Text("MARKER COLOR")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(p.textMuted)
            Spacer().frame(height: 6)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(SquadColorPalette.swatches, id: \.self) { hex in
                        Circle()
                            .fill(colorFromHex(hex, fallback: p.primary))
                            .frame(width: 36, height: 36)
                            .overlay(
                                Circle().stroke(selectedColor.caseInsensitiveCompare(hex) == .orderedSame ? Color.white : p.border, lineWidth: selectedColor.caseInsensitiveCompare(hex) == .orderedSame ? 3 : 1)
                            )
                            .onTapGesture { selectedColor = hex }
                    }
                }
            }

            Spacer().frame(height: 14)
            HStack(spacing: 8) {
                AlpineFilterChip(palette: p, selected: onboardingMode == 0, label: "Create Squad", showCheck: false) { onboardingMode = 0 }
                AlpineFilterChip(palette: p, selected: onboardingMode == 1, label: "Join with Code", showCheck: false) { onboardingMode = 1 }
            }
            Spacer().frame(height: 12)

            if onboardingMode == 0 {
                TextField("Squad Name", text: $squadName)
                    .textFieldStyle(.roundedBorder)
                Spacer().frame(height: 12)
                Button {
                    viewModel.createSquad(squadName: squadName, displayName: displayName, colorHex: selectedColor)
                } label: {
                    Text(viewModel.squadState.isLoading ? "Creating..." : "Create Squad")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(p.onPrimary)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(p.primary)
                        .cornerRadius(14)
                }
                .disabled(displayName.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.squadState.isLoading)
            } else {
                TextField("Invite Code (e.g. GUD-482A)", text: $joinCode)
                    .textInputAutocapitalization(.characters)
                    .textFieldStyle(.roundedBorder)
                Spacer().frame(height: 12)
                Button {
                    viewModel.joinSquad(rawCode: joinCode, displayName: displayName, colorHex: selectedColor)
                } label: {
                    Text(viewModel.squadState.isLoading ? "Joining..." : "Join Squad")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(p.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(p.accent)
                        .cornerRadius(14)
                }
                .disabled(displayName.trimmingCharacters(in: .whitespaces).isEmpty || joinCode.trimmingCharacters(in: .whitespaces).count < 4 || viewModel.squadState.isLoading)
            }
        }
    }

    private var inviteAndSharingCard: some View {
        let code = profile.squadCode ?? ""
        return AlpineCard(palette: p, borderColor: p.primary.opacity(0.45)) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("INVITE CODE")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(p.textMuted)
                    Text(code)
                        .font(.system(size: 24, weight: .bold).monospacedDigit())
                        .foregroundColor(p.primary)
                }
                Spacer()
                Button {
                    inviteTextToShare = "Join my Gudauri ski squad on SnowboardMaster! Code: \(code)"
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Invite").font(.system(size: 14, weight: .bold))
                    }
                    .foregroundColor(p.onPrimary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(p.primary)
                    .cornerRadius(12)
                }
            }

            Divider().background(p.border).padding(.vertical, 10)

            Toggle(isOn: Binding(
                get: { profile.sharingEnabled },
                set: { viewModel.toggleSquadSharing($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Share Live Location")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(p.textPrimary)
                    Text("Battery-saver: only uploads while a teammate views Map or Squad.")
                        .font(.system(size: 12))
                        .foregroundColor(p.textMuted)
                }
            }
            .tint(p.primary)
        }
    }

    private var meetingPointCard: some View {
        let meeting = snapshot?.meeting
        return AlpineCard(palette: p, borderColor: meeting != nil ? p.liftAmber.opacity(0.75) : p.border) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.circle.fill").foregroundColor(p.liftAmber)
                    Text("MEETING POINT")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(p.liftAmber)
                }
                Spacer()
                if let t = meeting?.timeLabel, !t.isEmpty {
                    DifficultyBadge(palette: p, label: t, color: p.liftAmber)
                }
            }
            Spacer().frame(height: 8)

            if let meeting {
                Text(meeting.name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(p.textPrimary)
                if !meeting.note.isEmpty {
                    Text(meeting.note).font(.system(size: 14)).foregroundColor(p.textSecondary)
                }
                if !meeting.setBy.isEmpty {
                    Text("Set by \(meeting.setBy)").font(.system(size: 12)).foregroundColor(p.textMuted)
                }
                Spacer().frame(height: 12)
                Button {
                    viewModel.navigateToMeetingSpot(openMap: true)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        Text("Navigate via Pistes").font(.system(size: 15, weight: .bold))
                    }
                    .foregroundColor(p.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(p.accent)
                    .cornerRadius(14)
                }
                Spacer().frame(height: 8)
                HStack(spacing: 8) {
                    Button("Change") { showMeetingSheet = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(p.surfaceElevated.opacity(0.5))
                        .cornerRadius(12)
                    Button("Clear") { viewModel.clearMeetingSpot() }
                        .foregroundColor(p.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(p.surfaceElevated.opacity(0.5))
                        .cornerRadius(12)
                }
            } else {
                Text("No meeting point set yet")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(p.textPrimary)
                Text("Pick a Gudauri base, cafe, or peak so everyone can navigate there via pistes & lifts.")
                    .font(.system(size: 13))
                    .foregroundColor(p.textMuted)
                Spacer().frame(height: 10)
                Button {
                    showMeetingSheet = true
                } label: {
                    Text("Set Meeting Spot")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(p.onPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(p.primary)
                        .cornerRadius(14)
                }
            }
        }
    }

    private var crewSection: some View {
        let members = snapshot?.members ?? []
        return VStack(alignment: .leading, spacing: 8) {
            Text("CREW (\(members.count))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(p.textMuted)

            ForEach(members) { m in
                let col = colorFromHex(m.colorHex, fallback: p.primary)
                let canLocate = m.sharingEnabled && m.lat != nil && m.lon != nil
                AlpineCard(palette: p, padding: 12) {
                    Button {
                        if canLocate, let lat = m.lat, let lon = m.lon {
                            viewModel.flyToSquadMember(lat: lat, lon: lon)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(col.opacity(0.22)).frame(width: 38, height: 38)
                                Circle().stroke(col, lineWidth: 2).frame(width: 38, height: 38)
                                Text(String(m.displayName.prefix(1)).uppercased())
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(p.textPrimary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.deviceId == profile.deviceId ? "\(m.displayName) (You)" : m.displayName)
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(p.textPrimary)
                                Text(memberSubtitle(m))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundColor(p.textMuted)
                            }
                            Spacer()
                            if canLocate {
                                Image(systemName: "location.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(p.primary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var leaderboardSection: some View {
        let rows = buildLeaderboardRows()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "trophy.fill").foregroundColor(p.liftAmber)
                Text("SQUAD LEADERBOARD (REAL RIDING ONLY)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(p.textMuted)
            }

            HStack(spacing: 8) {
                AlpineFilterChip(palette: p, selected: leaderboardScope == 0, label: "Today", showCheck: false) { leaderboardScope = 0 }
                AlpineFilterChip(palette: p, selected: leaderboardScope == 1, label: "Whole Trip", showCheck: false) { leaderboardScope = 1 }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SquadLeaderboardMetric.allCases) { metric in
                        AlpineFilterChip(palette: p, selected: selectedMetric == metric, label: metric.rawValue, showCheck: false) {
                            selectedMetric = metric
                        }
                    }
                }
            }

            if rows.isEmpty {
                AlpineCard(palette: p) {
                    Text("No real riding stats synced yet (Demo sessions are excluded).")
                        .font(.system(size: 13))
                        .foregroundColor(p.textMuted)
                }
            } else {
                AlpineCard(palette: p) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                        let col = colorFromHex(row.member.colorHex, fallback: p.primary)
                        HStack {
                            Text("#\(idx + 1)")
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                                .foregroundColor(idx == 0 ? p.liftAmber : p.textMuted)
                                .frame(width: 34, alignment: .leading)
                            Circle().fill(col).frame(width: 10, height: 10)
                            Text(row.member.displayName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(row.displayValue)
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                                .foregroundColor(idx == 0 ? p.primary : p.textPrimary)
                        }
                        .padding(.vertical, 6)
                        if idx < rows.count - 1 { Divider().background(p.border.opacity(0.6)) }
                    }
                }
            }
        }
    }

    private func memberSubtitle(_ m: SquadMemberState) -> String {
        if !m.sharingEnabled { return "Location sharing paused" }
        guard m.lat != nil, m.lon != nil, let ts = m.locationUpdatedAtMs else {
            return "No live GPS fix yet"
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let ageMin = max(0, (nowMs - ts) / 60_000)
        let ageText = ageMin < 1 ? "Just now" : (ageMin < 60 ? "\(ageMin)m ago" : "\(ageMin / 60)h ago")
        let place = (m.featureName?.isEmpty == false ? m.featureName! : (m.segmentType ?? "On mountain"))
        let alt = m.altitudeM.map { " · \(TelemetryFormat.altitude($0, u))" } ?? ""
        return "\(place)\(alt) · \(ageText)"
    }

    private func buildLeaderboardRows() -> [SquadLeaderboardRow] {
        let members = snapshot?.members ?? []
        let stats = snapshot?.dailyStats ?? []
        let today = SupabaseSquadClient.todayIsoTbilisi()
        let scoped = leaderboardScope == 0 ? stats.filter { $0.dayIso == today } : stats
        let grouped = Dictionary(grouping: scoped, by: \.deviceId)

        return members.compactMap { member in
            guard let list = grouped[member.deviceId], !list.isEmpty else { return nil }
            let pair: (Double, String)
            switch selectedMetric {
            case .vertical:
                let v = list.map(\.verticalDropM).reduce(0, +)
                pair = (v, TelemetryFormat.altitude(v, u))
            case .speed:
                let s = list.map(\.maxSpeedKmh).max() ?? 0
                pair = (Double(s), "\(TelemetryFormat.speedValue(s, u)) \(TelemetryFormat.speedUnit(u))")
            case .runs:
                let r = list.map(\.runCount).reduce(0, +)
                pair = (Double(r), "\(r) runs")
            case .distance:
                let d = list.map(\.ridingDistanceM).reduce(0, +)
                pair = (d, TelemetryFormat.distance(d, u))
            case .jump:
                let j = list.map(\.biggestJumpAirtimeSec).max() ?? 0
                pair = (Double(j), String(format: "%.2f s", j))
            }
            return SquadLeaderboardRow(member: member, score: pair.0, displayValue: pair.1)
        }.sorted { $0.score > $1.score }
    }
}

private struct InviteShareWrapper: Identifiable {
    let id = UUID()
    let text: String
}

private struct SquadSetMeetingSheet: View {
    let liveTracking: LiveTrackingState
    let palette: AlpinePalette
    let onSave: (String, String, String, Double, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIdx = 0
    @State private var timeLabel = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                if let lat = liveTracking.liveLat, let lon = liveTracking.liveLon, !liveTracking.isSimulated {
                    Section {
                        Button("Use My Current GPS Location") {
                            onSave("My Current Spot", note, timeLabel, lat, lon)
                        }
                        .foregroundColor(palette.accent)
                    }
                }
                Section("Gudauri Presets") {
                    ForEach(Array(GudauriMeetingPresets.all.enumerated()), id: \.element.id) { idx, preset in
                        Button {
                            selectedIdx = idx
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(preset.name).foregroundColor(.primary)
                                    Text(preset.sector).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if selectedIdx == idx {
                                    Image(systemName: "checkmark").foregroundColor(palette.primary)
                                }
                            }
                        }
                    }
                }
                Section("Details (Optional)") {
                    TextField("Time (e.g. 13:30)", text: $timeLabel)
                    TextField("Note (e.g. Lunch table)", text: $note)
                }
            }
            .navigationTitle("Set Meeting Point")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") {
                        let p = GudauriMeetingPresets.all[selectedIdx]
                        onSave(p.name, note, timeLabel, p.lat, p.lon)
                    }
                }
            }
        }
    }
}

private func colorFromHex(_ hex: String, fallback: Color) -> Color {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    guard let val = UInt32(cleaned, radix: 16) else { return fallback }
    return Color(hex: val)
}
