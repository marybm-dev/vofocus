import SwiftUI

@main
struct DemoApp: App {
    init() {
        FocusLogger.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView(launchScenario: Scenario.fromLaunchArguments())
        }
    }
}

/// Launched with `-VOScenario <name>`: shows that scenario alone, with no navigation
/// chrome, so the focus order is deterministic. Otherwise shows a menu of scenarios.
struct RootView: View {
    let launchScenario: Scenario?

    var body: some View {
        if let launchScenario {
            launchScenario.view
        } else {
            NavigationStack {
                List(Scenario.allCases) { scenario in
                    NavigationLink {
                        scenario.view
                            .navigationTitle(scenario.title)
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack(spacing: 14) {
                            DemoIcon(systemName: scenario.symbol, color: scenario.color)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(scenario.title).font(.body.weight(.medium))
                                Text(scenario.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .navigationTitle("VOFocus Demo")
            }
        }
    }
}
