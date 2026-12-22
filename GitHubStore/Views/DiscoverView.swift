import SwiftUI

/// 内置仓库（发现页默认内容）
enum BuiltinRepos {
    struct Entry: Identifiable {
        var id: String { repo.fullName }
        let repo: Repository
        let kind: Kind
    }

    enum Kind: String, CaseIterable {
        case all = "全部"
        case ipa = "IPA"
        case plugin = "Gnoix 插件"
    }

    static let entries: [Entry] = [
        Entry(repo: make(name: "imusic", fullName: "dlyuanfen/antunes-gnoix-plugin",
                         desc: "imusic Gnoix 插件"),
              kind: .plugin),
        Entry(repo: make(name: "imusic IPA", fullName: "dlyuanfen/antunes-ipa",
                         desc: "imusic IPA（签名安装）"),
              kind: .ipa),
        Entry(repo: make(name: "红果", fullName: "dlyuanfen/hongguo-gnoix-plugin",
                         desc: "红果 Gnoix 插件"),
              kind: .plugin),
    ]

    private static func make(name: String, fullName: String, desc: String) -> Repository {
        let owner = String(fullName.split(separator: "/").first ?? "")
        return Repository(
            id: -abs(fullName.hashValue % 1_000_000),
            name: name,
            fullName: fullName,
            ownerLogin: owner,
            ownerAvatarURL: "https://github.com/\(owner).png?size=96",
            repoDescription: desc,
            stargazersCount: 0,
            language: "Swift",
            htmlURL: "https://github.com/\(fullName)",
            pushedAt: nil)
    }
}

struct DiscoverView: View {
    @EnvironmentObject private var store: AppStore
    @State private var filter: BuiltinRepos.Kind = .all
    @State private var showingSettings = false

    private var visibleEntries: [BuiltinRepos.Entry] {
        filter == .all
            ? BuiltinRepos.entries
            : BuiltinRepos.entries.filter { $0.kind == filter }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("分类", selection: $filter) {
                        ForEach(BuiltinRepos.Kind.allCases, id: \.self) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                }
                Section("我的仓库") {
                    ForEach(visibleEntries) { entry in
                        NavigationLink {
                            RepoDetailView(repo: entry.repo)
                        } label: {
                            RepoRow(repo: entry.repo)
                        }
                    }
                }
                Section {
                    Text(store.isLoggedIn
                         ? "星标和关注的仓库在「关注」页，有新版会提醒你。"
                         : "登录 GitHub 后，星标和关注的仓库有新版会提醒你。点右上角齿轮登录。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("GitHub 商店")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .task {
                await loadBuiltinLatest()
            }
            .refreshable {
                await loadBuiltinLatest()
            }
        }
    }

    /// 给内置仓库补最新版本信息（行副标题显示）
    private func loadBuiltinLatest() async {
        for entry in BuiltinRepos.entries {
            if store.latestCache[entry.repo.fullName] == nil,
               let release = try? await store.api.latestRelease(
                   fullName: entry.repo.fullName) {
                store.cacheLatest(release, for: entry.repo.fullName)
            }
        }
    }
}
