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
        Entry(repo: make(name: "imusic", fullName: "dlyuanfen/imusic",
                         desc: "imusic 插件 + IPA"),
              kind: .plugin),
        Entry(repo: make(name: "阅读", fullName: "dlyuanfen/yuedu",
                         desc: "阅读插件 + IPA"),
              kind: .plugin),
        Entry(repo: make(name: "红果", fullName: "dlyuanfen/hongguo",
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
    @State private var shareItem: ShareItem?
    @State private var downloadError: String?

    private struct ShareItem: Identifiable {
        let id = UUID()
        let url: URL
    }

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
                ForEach(store.sourceSections) { section in
                    let items = filter == .ipa ? section.ipas
                        : filter == .plugin ? section.plugins
                        : section.plugins + section.ipas
                    if !items.isEmpty || section.error != nil {
                        Section(section.name) {
                            if items.isEmpty {
                                Text(section.error ?? "正在加载订阅源…")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                            ForEach(items) { plugin in
                                SourcePluginRow(plugin: plugin, sourceName: section.name) { url in
                                    shareItem = ShareItem(url: url)
                                } onError: { message in
                                    downloadError = message
                                }
                            }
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
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert("下载失败", isPresented: Binding(
                get: { downloadError != nil },
                set: { if !$0 { downloadError = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(downloadError ?? "")
            }
            .task {
                await loadBuiltinLatest()
                await store.refreshPluginSource()
            }
            .refreshable {
                await loadBuiltinLatest()
                await store.refreshPluginSource()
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

/// 插件源一行：名称/版本/大小/更新说明 + 下载按钮（带进度，下载完分享给 Gnoix）
struct SourcePluginRow: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var downloader: Downloader
    let plugin: SourcePlugin
    let sourceName: String
    let onDownloaded: (URL) -> Void
    let onError: (String) -> Void

    init(plugin: SourcePlugin,
         sourceName: String,
         onDownloaded: @escaping (URL) -> Void,
         onError: @escaping (String) -> Void) {
        self.plugin = plugin
        self.sourceName = sourceName
        self.onDownloaded = onDownloaded
        self.onError = onError
        self.downloader = AppStore.shared.downloader
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color(.secondarySystemFill)
                Image(systemName: plugin.filename.hasSuffix(".ipa") ? "app.badge" : "puzzlepiece.extension")
                    .foregroundColor(.secondary)
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                if let changelog = plugin.changelog, !changelog.isEmpty {
                    Text(changelog)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                if let progress = downloader.progress[plugin.asset.id] {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                }
            }
            Spacer()
            downloadButton
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        var parts = ["v\(plugin.version)", "Gnoix 插件"]
        if let size = plugin.fileSize, size > 0 {
            parts.append(Format.bytes(size))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var downloadButton: some View {
        if downloader.isDownloading(plugin.asset.id) {
            Text("\(Int((downloader.progress[plugin.asset.id] ?? 0) * 100))%")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
        } else if let existing = store.downloadedFile(for: plugin.asset),
                  existing.tag == plugin.version {
            Button {
                onDownloaded(store.fileURL(for: existing))
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
        } else {
            Button {
                Task { await download() }
            } label: {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.borderless)
        }
    }

    private func download() async {
        do {
            let url = try await store.download(sourcePlugin: plugin, sourceName: sourceName)
            onDownloaded(url)
        } catch {
            onError((error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription)
        }
    }
}
