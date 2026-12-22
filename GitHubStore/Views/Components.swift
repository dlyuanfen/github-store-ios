import SwiftUI
import UIKit

struct RepoAvatar: View {
    let repo: Repository
    var size: CGFloat = 48

    var body: some View {
        AsyncImage(url: repo.avatarURL) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                ZStack {
                    Color(.secondarySystemFill)
                    Text(String(repo.name.prefix(1)).uppercased())
                        .font(.headline)
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// 仓库行：图标 + 名称/全名/版本信息 + 右侧胶囊（下载或红点）
struct RepoRow: View {
    @EnvironmentObject private var store: AppStore
    let repo: Repository
    var showUpdateDot: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            RepoAvatar(repo: repo)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(repo.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if showUpdateDot && store.hasUnseenUpdate(repo) {
                        Circle().fill(Color.red).frame(width: 8, height: 8)
                    }
                    if store.isMuted(repo) {
                        Image(systemName: "bell.slash")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Text(repo.fullName)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(Color(.tertiaryLabel))
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let latest = store.latestCache[repo.fullName] {
            parts.append(latest.tag)
            let when = DateParsing.relative(DateParsing.parse(latest.publishedAt))
            if !when.isEmpty { parts.append(when) }
        } else if repo.stargazersCount > 0 {
            parts.append("★ \(Format.stars(repo.stargazersCount))")
        }
        if let language = repo.language, !language.isEmpty {
            parts.append(language)
        }
        return parts.joined(separator: " · ")
    }
}

/// 系统分享 sheet（分享给 SideStore / 全能签 / Gnoix 等）
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
