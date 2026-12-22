import Foundation

/// 带进度的文件下载。下载完移到 App 的 Documents/Downloads。
final class Downloader: NSObject, ObservableObject {
    /// assetID -> 0...1
    @Published private(set) var progress: [Int: Double] = [:]
    @Published private(set) var activeIDs: Set<Int> = []

    var token: String?

    private var continuations: [Int: CheckedContinuation<URL, Error>] = [:]
    private var stagingURLs: [Int: URL] = [:]

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    static var downloadsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func isDownloading(_ assetID: Int) -> Bool { activeIDs.contains(assetID) }

    func download(asset: ReleaseAsset) async throws -> URL {
        guard let url = asset.downloadURL else {
            throw GitHubError.network("下载地址无效")
        }
        if activeIDs.contains(asset.id) {
            throw GitHubError.network("这个文件正在下载")
        }
        await MainActor.run {
            activeIDs.insert(asset.id)
            progress[asset.id] = 0
        }
        var req = URLRequest(url: url)
        req.setValue("GitHubStore-iOS/\(Config.appVersion)", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let task = session.downloadTask(with: req)
        task.taskDescription = "\(asset.id)"
        return try await withCheckedThrowingContinuation { continuation in
            continuations[asset.id] = continuation
            task.resume()
        }
    }

    private func finish(assetID: Int, result: Result<URL, Error>) {
        let continuation = continuations.removeValue(forKey: assetID)
        stagingURLs.removeValue(forKey: assetID)
        DispatchQueue.main.async {
            self.activeIDs.remove(assetID)
            self.progress.removeValue(forKey: assetID)
        }
        continuation?.resume(with: result)
    }
}

extension Downloader: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let description = downloadTask.taskDescription,
              let assetID = Int(description),
              totalBytesExpectedToWrite > 0 else { return }
        let value = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async {
            self.progress[assetID] = value
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let description = downloadTask.taskDescription,
              let assetID = Int(description) else { return }
        // location 在回调返回后会被系统删除，先同步挪走
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("download-\(assetID)-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: staging)
            stagingURLs[assetID] = staging
        } catch {
            finish(assetID: assetID, result: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let description = task.taskDescription,
              let assetID = Int(description) else { return }
        if let error {
            finish(assetID: assetID, result: .failure(error))
            return
        }
        if let http = task.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            finish(assetID: assetID,
                   result: .failure(GitHubError.http(http.statusCode, "下载失败")))
            return
        }
        guard let staging = stagingURLs[assetID] else {
            finish(assetID: assetID, result: .failure(GitHubError.network("下载文件丢失")))
            return
        }
        finish(assetID: assetID, result: .success(staging))
    }
}
