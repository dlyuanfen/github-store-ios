import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var shareItem: ShareItem?

    struct ShareItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.downloads.isEmpty {
                    EmptyStateView(
                        icon: "arrow.down.circle",
                        title: "还没有下载",
                        message: "在仓库详情里下载的 IPA / 插件会出现在这里，可以分享给 SideStore、全能签或 Gnoix。")
                } else {
                    List {
                        ForEach(store.downloads) { download in
                            HStack(spacing: 12) {
                                Image(systemName: iconName(for: download.fileName))
                                    .font(.title2)
                                    .foregroundColor(.accentColor)
                                    .frame(width: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(download.fileName)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                    Text("\(download.repoFullName) · \(download.tag)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    Text("\(Format.bytes(download.size)) · \(DateParsing.day(download.downloadedAt))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("分享") {
                                    shareItem = ShareItem(url: store.fileURL(for: download))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 2)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.deleteDownload(download)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("下载")
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
        }
    }

    private func iconName(for fileName: String) -> String {
        fileName.lowercased().hasSuffix(".gnoixplugin")
            ? "puzzlepiece.extension"
            : "app.badge"
    }
}
