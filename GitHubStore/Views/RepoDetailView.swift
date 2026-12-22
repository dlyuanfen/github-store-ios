import SwiftUI

struct RepoDetailView: View {
    @EnvironmentObject private var store: AppStore
    let repo: Repository

    @State private var releases: [Release] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showAllAssets = false
    @State private var expandedReleaseIDs: Set<Int> = []
    @State private var shareItem: DownloadsView.ShareItem?
    @State private var downloadError: String?

    var body: some View {
        List {
            headerSection
            if isLoading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("加载版本中…")
                        Spacer()
                    }
                }
            } else if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Button("重试") {
                        Task { await load() }
                    }
                }
            } else if releases.isEmpty {
                Section {
                    Text("这个仓库还没有发布 release。")
                        .foregroundColor(.secondary)
                }
            } else {
                ForEach(releases) { release in
                    releaseSection(release)
                }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Toggle("全部资产", isOn: $showAllAssets)
                    .toggleStyle(.button)
                    .font(.caption)
            }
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
        .task { await load() }
        .refreshable { await load() }
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 14) {
                RepoAvatar(repo: repo, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(repo.fullName)
                        .font(.headline)
                        .lineLimit(2)
                    HStack(spacing: 10) {
                        if repo.stargazersCount > 0 {
                            Label(Format.stars(repo.stargazersCount),
                                  systemImage: "star.fill")
                        }
                        if let language = repo.language {
                            Text(language)
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
            if let desc = repo.repoDescription, !desc.isEmpty {
                Text(desc).font(.subheadline)
            }
            HStack(spacing: 12) {
                if let url = URL(string: repo.htmlURL) {
                    Link(destination: url) {
                        Label("在 GitHub 打开", systemImage: "safari")
                    }
                }
                Spacer()
                if store.following.contains(where: { $0.fullName == repo.fullName }) {
                    Button {
                        store.toggleMute(repo)
                    } label: {
                        Label(store.isMuted(repo) ? "开提醒" : "关提醒",
                              systemImage: store.isMuted(repo) ? "bell" : "bell.slash")
                    }
                }
            }
            .font(.subheadline)
        }
    }

    @ViewBuilder
    private func releaseSection(_ release: Release) -> some View {
        Section {
            if let body = release.body,
               !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(body)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(expandedReleaseIDs.contains(release.id) ? nil : 4)
                    Button(expandedReleaseIDs.contains(release.id) ? "收起" : "展开更新说明") {
                        if expandedReleaseIDs.contains(release.id) {
                            expandedReleaseIDs.remove(release.id)
                        } else {
                            expandedReleaseIDs.insert(release.id)
                        }
                    }
                    .font(.footnote)
                }
            }
            let assets = showAllAssets ? release.assets : release.installableAssets
            if assets.isEmpty {
                Text(showAllAssets ? "这个版本没有附件。" : "这个版本没有 IPA / 插件资产，点右上角看全部资产。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(assets) { asset in
                    AssetRow(asset: asset) {
                        await download(asset, release: release)
                    } onShare: { url in
                        shareItem = DownloadsView.ShareItem(url: url)
                    }
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text(release.displayName)
                if release.prerelease {
                    Text("预发布")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.2))
                        .foregroundColor(.orange)
                        .clipShape(Capsule())
                }
                Spacer()
                Text(DateParsing.day(release.publishedDate))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func load() async {
        isLoading = releases.isEmpty
        errorMessage = nil
        do {
            releases = try await store.api.releases(fullName: repo.fullName)
            if let latest = releases.first {
                store.cacheLatest(latest, for: repo.fullName)
            }
            store.markSeen(repo)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
        isLoading = false
    }

    private func download(_ asset: ReleaseAsset, release: Release) async {
        do {
            let url = try await store.download(asset: asset, repo: repo,
                                               tag: release.tagName)
            shareItem = DownloadsView.ShareItem(url: url)
        } catch {
            downloadError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }
}

/// 资产行：文件名/大小 + 下载胶囊按钮（带进度）或分享按钮
private struct AssetRow: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var downloader: Downloader
    let asset: ReleaseAsset
    let onDownload: () async -> Void
    let onShare: (URL) -> Void

    init(asset: ReleaseAsset,
         onDownload: @escaping () async -> Void,
         onShare: @escaping (URL) -> Void) {
        self.asset = asset
        self.onDownload = onDownload
        self.onShare = onShare
        self.downloader = AppStore.shared.downloader
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Text("\(asset.kindLabel) · \(Format.bytes(asset.size))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let progress = downloader.progress[asset.id] {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                }
            }
            Spacer()
            if downloader.isDownloading(asset.id) {
                Text("\(Int((downloader.progress[asset.id] ?? 0) * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            } else if let existing = store.downloadedFile(for: asset) {
                Button("分享") {
                    onShare(store.fileURL(for: existing))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("下载") {
                    Task { await onDownload() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .clipShape(Capsule())
            }
        }
        .padding(.vertical, 2)
    }
}
