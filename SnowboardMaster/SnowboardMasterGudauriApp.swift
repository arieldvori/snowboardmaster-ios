import SwiftUI

@main
struct SnowboardMasterGudauriApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            RootContentView(viewModel: viewModel)
                .preferredColorScheme(viewModel.preferences.sunGlareLightMode ? .light : .dark)
        }
    }
}

struct RootContentView: View {
    @ObservedObject var viewModel: AppViewModel

    private var p: AlpinePalette { viewModel.palette }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $viewModel.selectedTab) {
                TrackTabView(viewModel: viewModel)
                    .tabItem {
                        Label("Track", systemImage: "figure.snowboarding")
                    }
                    .tag(0)

                MapTabView(viewModel: viewModel)
                    .tabItem {
                        Label("Map", systemImage: "map.fill")
                    }
                    .tag(1)

                SquadTabView(viewModel: viewModel)
                    .tabItem {
                        Label("Squad", systemImage: "person.3.fill")
                    }
                    .tag(2)

                LogbookTabView(viewModel: viewModel)
                    .tabItem {
                        Label("Log", systemImage: "clock.arrow.circlepath")
                    }
                    .tag(3)

                GudauriConditionsTabView(viewModel: viewModel)
                    .tabItem {
                        Label("Gudauri", systemImage: "snowflake")
                    }
                    .tag(4)
            }
            .tint(p.primary)

            if let msg = viewModel.bannerMessage {
                Text(msg)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(p.surface.opacity(0.96))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.primary, lineWidth: 1))
                    .cornerRadius(14)
                    .shadow(radius: 8)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: $viewModel.activeShareItem) { item in
            ActivityShareSheet(items: [item.url])
        }
    }
}
