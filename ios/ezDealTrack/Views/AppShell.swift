import SwiftUI

struct AppShell: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var showingSettings = false
    @State private var showingNewDeal = false

    var body: some View {
        ZStack {
            EZTheme.background.ignoresSafeArea()
            if store.sessionState == .restoring || (store.user != nil && store.lastSynced == nil && !store.isDemo) {
                VStack(spacing: 20) {
                    BrandMark()
                    if let error = store.error {
                        InlineError(message: error)
                        Button("Try again") { Task { await store.bootstrap() } }
                            .buttonStyle(EZPrimaryButton()).disabled(store.isLoading)
                        Button("Sign out on this iPhone") { Task { await store.logout() } }
                            .font(.subheadline).disabled(store.isLoading)
                    } else {
                        ProgressView().tint(EZTheme.accent)
                        Text("Opening your workspace…").font(.subheadline).foregroundStyle(EZTheme.muted)
                    }
                }.padding(28)
            } else if store.user != nil {
                workspace
            } else {
                AuthView()
            }
            if scenePhase != .active {
                EZTheme.background.ignoresSafeArea().overlay(BrandMark())
            }
        }
        .task {
            if ProcessInfo.processInfo.arguments.contains("--demo") { store.enterDemo() }
            else { await store.bootstrap() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, store.user != nil, !store.isDemo {
                Task { await store.refresh() }
            }
        }
        .onChange(of: store.user?.id) { previous, current in
            if previous != nil, previous != current {
                ReminderService.clearAll()
                tab = 0
                showingSettings = false
                showingNewDeal = false
            }
        }
        .onChange(of: store.deals) { _, deals in
            if let userID = store.user?.id, !store.isDemo {
                ReminderService.removeObsolete(userID: userID, activeDealIDs: Set(deals.filter { !$0.isDelivered }.map(\.id)))
            }
        }
    }

    private var workspace: some View {
        TabView(selection: $tab) {
            navigation {
                TodayView(showNewDeal: $showingNewDeal)
            }.tabItem { Label("Today", systemImage: "sun.max.fill") }.tag(0)
            navigation {
                DealsView(showNewDeal: $showingNewDeal)
            }.tabItem { Label("Deals", systemImage: "square.stack.3d.up.fill") }.tag(1)
            navigation {
                AgendaView()
            }.tabItem { Label("Agenda", systemImage: "calendar") }.tag(2)
            navigation {
                ProgressScreen()
            }.tabItem { Label("Progress", systemImage: "chart.bar.xaxis") }.tag(3)
        }
        .toolbarBackground(EZTheme.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingNewDeal) { DealEditor(deal: Deal(), isNew: true) }
    }

    private func navigation<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 2) {
                            Text("ez").foregroundStyle(EZTheme.accent)
                            Text("DealTrack").foregroundStyle(.white)
                        }.font(.system(.headline, design: .rounded).weight(.bold))
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityElement(children: .combine)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingSettings = true } label: {
                            Image(systemName: "person.crop.circle").font(.title3).foregroundStyle(EZTheme.muted)
                        }.accessibilityLabel("Account and settings")
                            .accessibilityIdentifier("settingsButton")
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if store.isDemo {
                        HStack {
                            Label("Demo workspace", systemImage: "sparkles")
                            Spacer()
                            Text("Sample data")
                        }
                        .font(.caption).foregroundStyle(EZTheme.accent)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background(EZTheme.accent.opacity(0.08))
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let error = store.error {
                        HStack(alignment: .top) {
                            InlineError(message: error)
                            Button { store.clearError() } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(EZTheme.muted)
                            }.padding(.top, 16).accessibilityLabel("Dismiss error")
                        }.padding(.horizontal, 16).padding(.bottom, 8).background(EZTheme.background)
                    }
                }
                .ezScreen()
        }
    }
}

struct BrandMark: View {
    var body: some View {
        VStack(spacing: 14) {
            Image("BrandMark").resizable().scaledToFit().frame(width: 86, height: 86).accessibilityHidden(true)
            HStack(spacing: 0) {
                Text("ez").foregroundStyle(EZTheme.accent)
                Text("DealTrack").foregroundStyle(.white)
            }.font(.system(.largeTitle, design: .rounded).weight(.bold))
        }
    }
}
