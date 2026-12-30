import SwiftUI
import UniformTypeIdentifiers

struct WebPreviewTarget: Identifiable {
    let id = UUID()
    let title: String
    let url: URL
}

struct GudauriConditionsTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var selectedBandIdx: Int = 1
    @State private var showSettings = false
    @State private var safariTarget: WebPreviewTarget?

    private var p: AlpinePalette { viewModel.palette }
    private var u: UnitSystem { viewModel.preferences.unitSystem }

    var body: some View {
        let state = viewModel.conditionsState
        let bands = state.weather?.bands ?? []
        let activeBand = (selectedBandIdx >= 0 && selectedBandIdx < bands.count) ? bands[selectedBandIdx] : bands.first

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerRow(isLoading: state.isLoading)

                    if let err = state.errorMessage {
                        AlpineCard(palette: p, borderColor: p.liftAmber, padding: 14) {
                            Text(err)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(p.liftAmber)
                        }
                    }

                    if let weather = state.weather {
                        windRiskCard(weather.windHoldRisk)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(bands.enumerated()), id: \.element.id) { idx, band in
                                    AlpineFilterChip(
                                        palette: p,
                                        selected: selectedBandIdx == idx,
                                        label: band.bandName,
                                        subtitle: TelemetryFormat.altitude(Double(band.elevationM), u),
                                        showCheck: false
                                    ) {
                                        selectedBandIdx = idx
                                    }
                                }
                            }
                        }

                        if let band = activeBand {
                            bandTelemetrySection(band)
                            forecastSection(band.dailyForecast)
                        }
                    } else if state.isLoading {
                        AlpineCard(palette: p) {
                            HStack(spacing: 12) {
                                ProgressView().tint(p.primary)
                                Text("Loading Gudauri altitude weather & lifts...")
                                    .foregroundColor(p.textSecondary)
                            }
                        }
                    }

                    if let live = state.liveStatus {
                        liftsSection(live)
                    }

                    webcamsSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(p.background.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showSettings) {
                SettingsView(viewModel: viewModel)
            }
            .sheet(item: $safariTarget) { target in
                InAppSafariSheet(url: target.url)
                    .ignoresSafeArea()
            }
        }
    }

    private func headerRow(isLoading: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("GUDAURI LIVE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(p.textMuted)
                Text("Mountain Conditions")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(p.textPrimary)
            }
            Spacer()
            HStack(spacing: 8) {
                Button {
                    if !isLoading { viewModel.refreshConditions() }
                } label: {
                    Group {
                        if isLoading {
                            ProgressView().tint(p.primary)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(p.primary)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(p.surface)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1))
                    .cornerRadius(12)
                }

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(p.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(p.surface)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1))
                        .cornerRadius(12)
                }
            }
        }
    }

    private func windRiskCard(_ risk: WindHoldRisk) -> some View {
        let color: Color = risk == .HIGH ? p.destructive : (risk == .MODERATE ? p.liftAmber : p.accent)
        return AlpineCard(palette: p, borderColor: color.opacity(0.75), padding: 14) {
            HStack(spacing: 10) {
                Image(systemName: "wind")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(color)
                Text(risk.label)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(p.textPrimary)
            }
        }
    }

    private func bandTelemetrySection(_ band: AltitudeWeather) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TelemetryStatTile(
                    palette: p,
                    label: band.conditionLabel,
                    value: TelemetryFormat.temp(band.tempC, u),
                    unitOrSub: "Feels \(TelemetryFormat.temp(band.apparentTempC, u))",
                    systemImage: "thermometer.snowflake",
                    accentColor: p.pisteBlue
                )
                TelemetryStatTile(
                    palette: p,
                    label: "Wind & Gusts",
                    value: "\(TelemetryFormat.speedInt(Float(band.windSpeedKmh), u)) \(TelemetryFormat.speedUnit(u))",
                    unitOrSub: "Gusts \(TelemetryFormat.speedInt(Float(band.windGustKmh), u)) \(TelemetryFormat.speedUnit(u))",
                    systemImage: "wind",
                    accentColor: p.liftAmber
                )
            }
            HStack(spacing: 10) {
                TelemetryStatTile(
                    palette: p,
                    label: "Fresh Snow 24h / 72h",
                    value: "\(TelemetryFormat.snowDepth(band.freshSnow24hCm, u)) / \(TelemetryFormat.snowDepth(band.freshSnow72hCm, u))",
                    unitOrSub: "Base \(TelemetryFormat.snowDepth(band.snowDepthCm, u))",
                    systemImage: "snowflake",
                    accentColor: p.primary
                )
                TelemetryStatTile(
                    palette: p,
                    label: "Freezing Level",
                    value: TelemetryFormat.altitude(Double(band.freezingLevelM), u),
                    systemImage: "mountain.2.fill",
                    accentColor: p.accent
                )
            }
        }
    }

    private func forecastSection(_ days: [DailySnowDay]) -> some View {
        AlpineCard(palette: p) {
            Text("7-DAY GUDAURI SNOW FORECAST")
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(p.textMuted)
            Spacer().frame(height: 8)

            ForEach(Array(days.enumerated()), id: \.element.id) { idx, day in
                HStack {
                    Text(day.dateIso)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundColor(p.textPrimary)
                        .frame(width: 96, alignment: .leading)
                    Text(OpenMeteoClient.wmoCodeLabel(day.weatherCode))
                        .font(.system(size: 12))
                        .foregroundColor(p.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    if day.snowfallCm >= 0.5 {
                        DifficultyBadge(palette: p, label: "+\(TelemetryFormat.snowDepth(day.snowfallCm, u))", color: p.pisteBlue)
                    }
                    Text("\(TelemetryFormat.temp(day.tempMinC, u)) / \(TelemetryFormat.temp(day.tempMaxC, u))")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundColor(p.textPrimary)
                        .frame(width: 82, alignment: .trailing)
                }
                .padding(.vertical, 6)

                if idx < days.count - 1 {
                    Divider().background(p.border.opacity(0.6))
                }
            }
        }
    }

    private func liftsSection(_ live: GudauriLiveStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("GUDAURI LIFTS STATUS")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(p.textMuted)
                Spacer()
                if let url = URL(string: live.liveUrl) {
                    Button("Open Live Page") {
                        safariTarget = WebPreviewTarget(title: "Gudauri Lifts Today", url: url)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.primary)
                }
            }

            ForEach(live.lifts) { lift in
                let badgeCol: Color = lift.status == .OPEN ? p.accent : (lift.status == .WIND_HOLD ? p.liftAmber : (lift.status == .CLOSED ? p.destructive : p.textMuted))
                AlpineCard(palette: p, padding: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lift.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                            Text("\(lift.sector) · \(lift.elevationRange)")
                                .font(.system(size: 12))
                                .foregroundColor(p.textMuted)
                            if !lift.note.isEmpty {
                                Text(lift.note)
                                    .font(.system(size: 11))
                                    .foregroundColor(p.textSecondary)
                            }
                        }
                        Spacer()
                        DifficultyBadge(palette: p, label: lift.status.label, color: badgeCol)
                    }
                }
            }
        }
    }

    private var webcamsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LIVE GUDAURI WEBCAMS")
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(p.textMuted)

            ForEach(GudauriWebcamsCatalog.items) { cam in
                Button {
                    if let url = URL(string: cam.streamOrPageUrl) {
                        safariTarget = WebPreviewTarget(title: cam.title, url: url)
                    }
                } label: {
                    AlpineCard(palette: p, padding: 14) {
                        HStack {
                            Image(systemName: "video.fill")
                                .foregroundColor(p.primary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cam.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                Text("\(cam.sector) · \(cam.elevationM) m")
                                    .font(.system(size: 12))
                                    .foregroundColor(p.textMuted)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(p.primary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - RTL Hebrew Gudauri Packing Checklist

struct ChecklistView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: ChecklistCategory?
    @State private var showAddSheet = false
    @State private var showResetAlert = false
    @State private var newItemTitle = ""
    @State private var newItemCategory: ChecklistCategory = .RIDING_GEAR

    private var p: AlpinePalette { viewModel.palette }

    var body: some View {
        let items = viewModel.checklistItems
        let total = items.count
        let checked = items.filter(\.isChecked).count
        let pct = total > 0 ? Int((Double(checked) / Double(total) * 100.0).rounded()) : 0
        let visible = selectedCategory == nil ? items : items.filter { $0.category == selectedCategory }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    AlpineCard(palette: p, borderColor: (checked == total && total > 0) ? p.accent : p.border) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(checked == total && total > 0 ? "מוכן לגודאורי!" : "התקדמות אריזה")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(checked == total && total > 0 ? p.accent : p.textMuted)
                                Text("\(checked) מתוך \(total) נארזו")
                                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                                    .foregroundColor(p.textPrimary)
                            }
                            Spacer()
                            DifficultyBadge(palette: p, label: "\(pct)%", color: checked == total && total > 0 ? p.accent : p.primary)
                        }
                        Spacer().frame(height: 10)
                        ProgressView(value: total > 0 ? Double(checked) / Double(total) : 0)
                            .tint(checked == total && total > 0 ? p.accent : p.primary)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            AlpineFilterChip(palette: p, selected: selectedCategory == nil, label: "הכל", showCheck: false) {
                                selectedCategory = nil
                            }
                            ForEach(ChecklistCategory.allCases) { cat in
                                AlpineFilterChip(palette: p, selected: selectedCategory == cat, label: cat.hebrewTitle, showCheck: false) {
                                    selectedCategory = cat
                                }
                            }
                        }
                    }

                    ForEach(ChecklistCategory.allCases) { cat in
                        let catItems = visible.filter { $0.category == cat }
                        if !catItems.isEmpty {
                            HStack {
                                Text(cat.hebrewTitle)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(p.textMuted)
                                Spacer()
                                Text("\(catItems.filter(\.isChecked).count)/\(catItems.count)")
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundColor(p.textMuted)
                            }
                            .padding(.top, 4)

                            ForEach(catItems) { item in
                                AlpineCard(palette: p, borderColor: item.isChecked ? p.accent.opacity(0.4) : p.border, padding: 12) {
                                    HStack(spacing: 12) {
                                        Button {
                                            viewModel.toggleChecklistItem(item.id, checked: !item.isChecked)
                                        } label: {
                                            Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 22))
                                                .foregroundColor(item.isChecked ? p.accent : p.textMuted)
                                        }
                                        .buttonStyle(.plain)

                                        Text(item.title)
                                            .font(.system(size: 15, weight: .medium))
                                            .strikethrough(item.isChecked)
                                            .foregroundColor(item.isChecked ? p.textMuted : p.textPrimary)

                                        Spacer()

                                        Button {
                                            viewModel.deleteChecklistItem(item.id)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14))
                                                .foregroundColor(p.textMuted)
                                                .frame(width: 36, height: 36)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .environment(\.layoutDirection, .rightToLeft)
            .background(p.background.ignoresSafeArea())
            .navigationTitle("צ׳קליסט ציוד לגודאורי")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if checked > 0 {
                        Button {
                            showResetAlert = true
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                    }
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                NavigationStack {
                    Form {
                        Section("שם הפריט") {
                            TextField("למשל: מוט סלפי לגו־פרו", text: $newItemTitle)
                        }
                        Section("קטגוריה") {
                            Picker("קטגוריה", selection: $newItemCategory) {
                                ForEach(ChecklistCategory.allCases) { cat in
                                    Text(cat.hebrewTitle).tag(cat)
                                }
                            }
                        }
                    }
                    .environment(\.layoutDirection, .rightToLeft)
                    .navigationTitle("הוספת פריט")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("ביטול") { showAddSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("הוספה") {
                                let clean = newItemTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !clean.isEmpty {
                                    viewModel.addChecklistItem(title: clean, category: newItemCategory)
                                    newItemTitle = ""
                                    showAddSheet = false
                                }
                            }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .alert("לאפס את כל הסימונים?", isPresented: $showResetAlert) {
                Button("איפוס", role: .destructive) {
                    viewModel.resetChecklistChecks()
                }
                Button("ביטול", role: .cancel) {}
            }
        }
    }
}

// MARK: - Settings, Gear Locker, Demo Simulator & JSON Backup

struct SettingsView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showAddGear = false
    @State private var gearName = ""
    @State private var gearLength = "158"
    @State private var gearStance = ""
    @State private var gearDiscipline: Discipline = .SNOWBOARD
    @State private var showImportPicker = false

    private var p: AlpinePalette { viewModel.palette }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AlpineCard(palette: p) {
                        Text("RIDING PREFERENCES")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.primary)
                        Spacer().frame(height: 10)

                        HStack(spacing: 8) {
                            ForEach(Discipline.allCases) { d in
                                AlpineFilterChip(palette: p, selected: viewModel.preferences.discipline == d, label: d.displayName) {
                                    viewModel.setDiscipline(d)
                                }
                            }
                        }
                        Spacer().frame(height: 8)
                        HStack(spacing: 8) {
                            ForEach(UnitSystem.allCases) { u in
                                AlpineFilterChip(palette: p, selected: viewModel.preferences.unitSystem == u, label: u.displayName) {
                                    viewModel.setUnitSystem(u)
                                }
                            }
                        }

                        Spacer().frame(height: 12)
                        Toggle("Sun-Glare Light Mode", isOn: Binding(
                            get: { viewModel.preferences.sunGlareLightMode },
                            set: { _ in viewModel.toggleSunGlareMode() }
                        ))
                        .tint(p.primary)
                        .foregroundColor(p.textPrimary)

                        Toggle("Run Voice Callouts", isOn: Binding(
                            get: { viewModel.preferences.voiceCalloutsEnabled },
                            set: { _ in viewModel.toggleVoiceCallouts() }
                        ))
                        .tint(p.primary)
                        .foregroundColor(p.textPrimary)

                        Toggle("Online High-Zoom Satellite", isOn: Binding(
                            get: { viewModel.preferences.onlineSatelliteEnabled },
                            set: { _ in viewModel.toggleOnlineSatellite() }
                        ))
                        .tint(p.primary)
                        .foregroundColor(p.textPrimary)
                    }

                    // Gear Locker
                    AlpineCard(palette: p) {
                        HStack {
                            Text("GEAR LOCKER")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(p.primary)
                            Spacer()
                            Button("+ Add Gear") { showAddGear = true }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(p.primary)
                        }
                        Spacer().frame(height: 8)
                        ForEach(viewModel.gearList) { gear in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(gear.name)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                    Text("\(gear.discipline.displayName) · \(gear.lengthCm) cm \(gear.stanceOrFlex)")
                                        .font(.system(size: 12))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                if gear.isDefault {
                                    DifficultyBadge(palette: p, label: "Default", color: p.accent)
                                } else {
                                    Button("Set Default") {
                                        viewModel.setDefaultGear(gear.id)
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(p.primary)
                                }
                                Button {
                                    viewModel.deleteGear(gear.id)
                                } label: {
                                    Image(systemName: "trash").foregroundColor(p.textMuted)
                                }
                                .padding(.leading, 6)
                            }
                            .padding(.vertical, 6)
                        }
                    }

                    // Simulator & Offline Pack Info
                    AlpineCard(palette: p) {
                        Text("GUDAURI OFFLINE PACK & SIMULATOR")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.primary)
                        Spacer().frame(height: 4)
                        Text("Bundled: \(viewModel.resortRepository.pistes.count) Gudauri pistes · \(viewModel.resortRepository.lifts.count) lifts · Offline DEM & Satellite z11–z15")
                            .font(.system(size: 13))
                            .foregroundColor(p.textSecondary)
                        Spacer().frame(height: 12)

                        VStack(spacing: 8) {
                            Button {
                                dismiss()
                                viewModel.generateInstantDemoDay()
                            } label: {
                                Text("Generate Instant Gudauri Demo Day")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(p.onPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(p.primary)
                                    .cornerRadius(12)
                            }

                            Button {
                                dismiss()
                                viewModel.startLiveSimulation()
                            } label: {
                                Text("Start Live Moving Simulation")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(p.surfaceElevated)
                                    .cornerRadius(12)
                            }

                            Button {
                                viewModel.clearSimulatedSessions()
                            } label: {
                                Text("Delete Demo Sessions")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(p.destructive)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                        }
                    }

                    // Backup & Restore
                    AlpineCard(palette: p) {
                        Text("BACKUP & RESTORE (JSON)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.primary)
                        Spacer().frame(height: 10)
                        HStack(spacing: 10) {
                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    viewModel.shareFullBackupJson()
                                }
                            } label: {
                                Text("Export Backup")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(p.surfaceElevated)
                                    .cornerRadius(12)
                            }

                            Button {
                                showImportPicker = true
                            } label: {
                                Text("Import Backup")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(p.surfaceElevated)
                                    .cornerRadius(12)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(p.background.ignoresSafeArea())
            .navigationTitle("Settings & Tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddGear) {
                NavigationStack {
                    Form {
                        TextField("Board or Ski name", text: $gearName)
                        Picker("Discipline", selection: $gearDiscipline) {
                            ForEach(Discipline.allCases) { d in
                                Text(d.displayName).tag(d)
                            }
                        }
                        TextField("Length (cm)", text: $gearLength)
                            .keyboardType(.numberPad)
                        TextField("Stance / Flex notes", text: $gearStance)
                    }
                    .navigationTitle("Add Gear")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showAddGear = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                let clean = gearName.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !clean.isEmpty {
                                    viewModel.addGear(
                                        name: clean,
                                        discipline: gearDiscipline,
                                        lengthCm: Int(gearLength) ?? 158,
                                        stanceOrFlex: gearStance
                                    )
                                    gearName = ""
                                    showAddGear = false
                                }
                            }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [UTType.json, UTType.data]
            ) { result in
                if case .success(let url) = result {
                    viewModel.importBackupJson(from: url)
                }
            }
        }
    }
}
