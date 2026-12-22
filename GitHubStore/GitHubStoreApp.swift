import SwiftUI

@main
struct GitHubStoreApp: App {
    @StateObject private var store = AppStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        BackgroundRefresh.register()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .task {
                    await store.bootstrap()
                    BackgroundRefresh.schedule()
                }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                BackgroundRefresh.schedule()
            } else if phase == .active {
                // 回到前台检查一次（内部会跳过未登录/正在刷新）
                Task { await store.refreshFollowing(checkForUpdates: true) }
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
