import CoreLocation
import SwiftUI
import UIKit

struct TrackTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStopConfirm = false
    @State private var showChecklist = false
    @State private var showSettings = false

    private var p: AlpinePalette { viewModel.palette }
    private var live: LiveTrackingState { viewModel.liveTracking }
    private var u: UnitSystem { viewModel.preferences.unitSystem }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerRow
                    pocketReadinessCard
                    heroSpeedometerCard
                    liveTelemetryBento
                    checklistShortcutCard
                    primaryControlsSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(p.background.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showChecklist) {
                ChecklistView(viewModel: viewModel)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(viewModel: viewModel)
            }
            .alert("Finish & Save Session?", isPresented: $showStopConfirm) {
                Button("Stop & Save", role: .destructive) {
                    viewModel.stopTracking()
                }
                Button("Keep Riding", role: .cancel) {}
            } message: {
                Text("This stops GPS & barometer tracking and saves your Gudauri runs, lifts, and jumps to your Logbook.")
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SNOWBOARDMASTER · GUDAURI")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundColor(p.primary)
                Text(live.isTracking ? (live.isPaused ? "Session Paused" : "Recording on Mountain") : "Ready to Ride")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(p.textPrimary)
            }

            Spacer()

            HStack(spacing: 8) {
                iconSquareButton(
                    icon: viewModel.preferences.voiceCalloutsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    tint: viewModel.preferences.voiceCalloutsEnabled ? p.primary : p.textMuted
                ) {
                    viewModel.toggleVoiceCallouts()
                }
                iconSquareButton(
                    icon: viewModel.preferences.sunGlareLightMode ? "sun.max.fill" : "moon.stars.fill",
                    tint: p.primary
                ) {
                    viewModel.toggleSunGlareMode()
                }
                iconSquareButton(icon: "gearshape.fill", tint: p.textPrimary) {
                    showSettings = true
                }
            }
        }
    }

    @ViewBuilder
    private var pocketReadinessCard: some View {
        let auth = viewModel.trackingManager.authorizationStatus
        let isAlways = (auth == .authorizedAlways)
        if !isAlways {
            AlpineCard(palette: p, borderColor: p.liftAmber.opacity(0.75), padding: 14) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "location.fill.viewfinder")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(p.liftAmber)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("POCKET TRACKING TIP (iOS)")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundColor(p.liftAmber)
                        Text("Set Location to 'Always' so iPhone keeps recording runs & lifts all day while locked in your jacket pocket.")
                            .font(.system(size: 13))
                            .foregroundColor(p.textSecondary)
                        Spacer().frame(height: 6)
                        HStack(spacing: 8) {
                            Button {
                                if auth == .notDetermined || auth == .authorizedWhenInUse {
                                    viewModel.trackingManager.requestPermissions()
                                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text(auth == .notDetermined ? "Grant Location" : "Allow 'Always' Location")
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
            }
        }
    }

    private var heroSpeedometerCard: some View {
        AlpineCard(
            palette: p,
            borderColor: live.isTracking ? (live.activeSegmentType == .RUN ? p.accent : p.primary) : p.border,
            padding: 18
        ) {
            HStack(alignment: .center) {
                DifficultyBadge(
                    palette: p,
                    label: live.isTracking ? live.activeSegmentType.rawValue : viewModel.preferences.discipline.displayName,
                    color: segmentBadgeColor(live.activeSegmentType)
                )
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(live.hasBarometer ? p.accent : p.textMuted)
                        .frame(width: 7, height: 7)
                    Text(live.hasBarometer ? "Baro + GPS Fusion" : "GPS Elevation")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(p.textMuted)
                }
            }

            Spacer().frame(height: 12)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(TelemetryFormat.speedValue(live.currentSpeedKmh, u))
                    .font(.system(size: 62, weight: .bold).monospacedDigit())
                    .foregroundColor(p.textPrimary)
                Text(TelemetryFormat.speedUnit(u).uppercased())
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(p.primary)
            }

            Spacer().frame(height: 6)

            HStack {
                Image(systemName: "mountain.2.fill")
                    .font(.system(size: 13))
                    .foregroundColor(p.primary)
                Text(live.activeSectorOrFeature)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.textSecondary)
                    .lineLimit(1)
                Spacer()
                Text(TelemetryFormat.duration(live.elapsedSec))
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                    .foregroundColor(p.textPrimary)
            }
        }
    }

    private var liveTelemetryBento: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TelemetryStatTile(
                    palette: p,
                    label: "Top Speed",
                    value: "\(TelemetryFormat.speedValue(live.maxSpeedKmh, u)) \(TelemetryFormat.speedUnit(u))",
                    systemImage: "flame.fill",
                    accentColor: p.pisteRed
                )
                TelemetryStatTile(
                    palette: p,
                    label: "Altitude",
                    value: TelemetryFormat.altitude(live.currentAltitudeM, u),
                    unitOrSub: live.gpsAccuracyM.map { "±\(Int($0.rounded()))m GPS" },
                    systemImage: "arrow.up.and.down",
                    accentColor: p.pisteBlue
                )
            }
            HStack(spacing: 10) {
                TelemetryStatTile(
                    palette: p,
                    label: "Vertical Drop",
                    value: TelemetryFormat.altitude(live.verticalDropM, u),
                    unitOrSub: "\(live.runCount) Runs · \(live.liftCount) Lifts",
                    systemImage: "arrow.down.forward",
                    accentColor: p.accent
                )
                TelemetryStatTile(
                    palette: p,
                    label: "Distance & Air",
                    value: TelemetryFormat.distance(live.totalDistanceM, u),
                    unitOrSub: "\(live.jumpCount) jumps · \(TelemetryFormat.gForce(live.maxGForce))",
                    systemImage: "figure.snowboarding",
                    accentColor: p.freeridePurple
                )
            }
        }
    }

    private var checklistShortcutCard: some View {
        let packed = viewModel.checklistItems.filter(\.isChecked).count
        let total = viewModel.checklistItems.count
        return Button {
            showChecklist = true
        } label: {
            AlpineCard(palette: p, padding: 14) {
                HStack {
                    Image(systemName: "checklist.checked")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(packed == total && total > 0 ? p.accent : p.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gudauri Packing Checklist")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                        Text("\(packed) / \(total) items packed")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundColor(p.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.textMuted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var primaryControlsSection: some View {
        if !live.isTracking {
            VStack(spacing: 10) {
                Button {
                    viewModel.startLiveTracking()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 20, weight: .bold))
                        Text("Start Riding Gudauri")
                            .font(.system(size: 18, weight: .bold))
                    }
                    .foregroundColor(p.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(p.accent)
                    .cornerRadius(18)
                }

                HStack(spacing: 10) {
                    Button {
                        viewModel.startLiveSimulation()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                            Text("Live Demo Sim")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(p.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(p.surface)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
                        .cornerRadius(14)
                    }

                    Button {
                        viewModel.selectedTab = 1
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "map.fill")
                            Text("3D Resort Map")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(p.primary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(p.surface)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
                        .cornerRadius(14)
                    }
                }
            }
        } else {
            HStack(spacing: 12) {
                Button {
                    if live.isPaused {
                        viewModel.resumeTracking()
                    } else {
                        viewModel.pauseTracking()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: live.isPaused ? "play.fill" : "pause.fill")
                        Text(live.isPaused ? "Resume" : "Pause")
                            .font(.system(size: 17, weight: .bold))
                    }
                    .foregroundColor(p.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(p.primary)
                    .cornerRadius(18)
                }

                Button {
                    showStopConfirm = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stop.fill")
                        Text("Finish Day")
                            .font(.system(size: 17, weight: .bold))
                    }
                    .foregroundColor(p.onDestructive)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(p.destructive)
                    .cornerRadius(18)
                }
            }
        }
    }

    private func iconSquareButton(icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 44, height: 44)
                .background(p.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1))
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func segmentBadgeColor(_ type: SegmentType) -> Color {
        guard live.isTracking else { return p.primary }
        switch type {
        case .RUN: return p.accent
        case .LIFT: return p.liftAmber
        case .HIKE: return p.freeridePurple
        case .IDLE: return p.textMuted
        }
    }
}
