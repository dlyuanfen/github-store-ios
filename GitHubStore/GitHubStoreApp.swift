import SwiftUI

@main
struct GitHubStoreApp: App {
    @StateObject private var store = AppStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Notifications.configure()
        BackgroundRefresh.register()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .task {
                    await store.bootstrap()
                    BackgroundRefresh.schedule()
                    // 前台自动刷新：每 15 分钟检查一次关注仓库，有新版弹窗
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
                        await store.autoCheckIfNeeded()
                    }
                }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                BackgroundRefresh.schedule()
            } else if phase == .active {
                // 回到前台：距上次检查超过 15 分钟才查（内部跳过未登录/正在刷新）
                Task { await store.autoCheckIfNeeded() }
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        TabView {
            DiscoverView()
                .tabItem { Label("发现", systemImage: "house") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            FollowingView()
                .tabItem { Label("关注", systemImage: "star") }
                .badge(store.unseenUpdateCount)
            DownloadsView()
                .tabItem { Label("下载", systemImage: "arrow.down.circle") }
        }
    }
}
