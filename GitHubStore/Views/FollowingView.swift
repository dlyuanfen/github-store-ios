import SwiftUI

struct FollowingView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if !store.isLoggedIn {
                    VStack(spacing: 16) {
                        EmptyStateView(
                            icon: "star",
                            title: "登录后看星标和关注",
                            message: "登录你的 GitHub，你星标（star）和关注（watch）的仓库都会出现在这里，有新版发通知提醒你。")
                        Button("登录 GitHub") {
                            showingSettings = true
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.bottom, 40)
                    }
                } else if store.following.isEmpty && !store.isRefreshingFollowing {
                    EmptyStateView(
                        icon: "star.slash",
                        title: "还没有星标或关注的仓库",
                        message: store.followingError
                            ?? "去 GitHub 给仓库点 star 或 watch，回来下拉刷新就会出现。")
                } else {
                    List {
                        if let error = store.followingError {
                            Section {
                                Label(error, systemImage: "exclamationmark.triangle")
                                    .font(.footnote)
                                    .foregroundColor(.orange)
                            }
                        }
                        Section {
                            ForEach(store.following) { repo in
                                NavigationLink {
                                    RepoDetailView(repo: repo)
                                } label: {
                                    RepoRow(repo: repo, showUpdateDot: true)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button {
                                        store.toggleMute(repo)
                                    } label: {
                                        Label(store.isMuted(repo) ? "开提醒" : "关提醒",
                                              systemImage: store.isMuted(repo)
                                                  ? "bell" : "bell.slash")
                                    }
                                    .tint(store.isMuted(repo) ? .blue : .gray)
                                }
                            }
                        } header: {
                            Text(headerText)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("关注")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if store.isRefreshingFollowing {
                        ProgressView()
                    } else if store.isLoggedIn {
                        Button {
                            Task { await store.refreshFollowing(checkForUpdates: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .refreshable {
                await store.refreshFollowing(checkForUpdates: true)
            }
        }
    }

    private var headerText: String {
        var text = "星标 + 关注 · \(store.following.count) 个仓库"
        if store.unseenUpdateCount > 0 {
            text += " · \(store.unseenUpdateCount) 个有新版"
        }
        if let last = store.lastCheckedAt {
            text += " · 上次检查 \(DateParsing.relative(last))"
        }
        return text
    }
}
