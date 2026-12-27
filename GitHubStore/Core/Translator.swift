import Foundation

/// 介绍 / 更新说明自动翻译成中文。
/// 主路径是系统翻译（见 Views 里的 AutoTranslatedText，iOS 17.4+，免 Key）；
/// 这里提供文本清洗、分段与旧系统用的在线兜底。
enum Translator {
    /// 已经是中文为主的文本不用翻译。
    static func isMostlyChinese(_ text: String) -> Bool {
        var han = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                han += 1
            } else if (65...90).contains(scalar.value) || (97...122).contains(scalar.value) {
                latin += 1
            }
        }
        if han == 0 { return false }
        return han * 2 >= latin
    }

    /// 去掉 Markdown 标记，保留可读文本，避免把链接地址翻进去。
    static func cleaned(_ text: String) -> String {
        var result = text
        // 图片 ![alt](url) 整段去掉；链接 [text](url) 只留 text
        result = result.replacingOccurrences(
            of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        // 裸链接去掉
        result = result.replacingOccurrences(
            of: #"https?://\S+"#, with: "", options: .regularExpression)
        var lines: [String] = []
        for rawLine in result.components(separatedBy: "\n") {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { continue }
            line = line.replacingOccurrences(
                of: #"^#{1,6}\s*"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: "**", with: "")
            line = line.replacingOccurrences(of: "__", with: "")
            line = line.replacingOccurrences(of: "`", with: "")
            lines.append(line)
        }
        return lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 按段落分段，每段不超过上限，避免单次翻译过长失败。
    static func chunks(_ text: String, limit: Int = 900) -> [String] {
        var result: [String] = []
        var current = ""
        for paragraph in text.components(separatedBy: "\n") {
            let piece = paragraph.trimmingCharacters(in: .whitespaces)
            if piece.isEmpty {
                if !current.isEmpty { result.append(current); current = "" }
                continue
            }
            if current.count + piece.count + 1 > limit, !current.isEmpty {
                result.append(current)
                current = ""
            }
            if piece.count > limit {
                var rest = piece
                while rest.count > limit {
                    let cut = rest.index(rest.startIndex, offsetBy: limit)
                    result.append(String(rest[..<cut]))
                    rest = String(rest[cut...])
                }
                current = rest
            } else {
                current = current.isEmpty ? piece : current + "\n" + piece
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private struct MyMemoryResponse: Decodable {
        struct DataPart: Decodable { let translatedText: String }
        let responseData: DataPart
        let responseStatus: Int?
    }

    /// 旧系统兜底：免费在线翻译（有额度限制，失败时界面保留原文并提示重试）。
    static func translateOnline(_ text: String) async throws -> String {
        var translated: [String] = []
        for chunk in chunks(cleaned(text), limit: 450) {
            var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
            components.queryItems = [
                URLQueryItem(name: "q", value: chunk),
                URLQueryItem(name: "langpair", value: "en|zh-CN"),
            ]
            guard let url = components.url else { throw URLError(.badURL) }
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(MyMemoryResponse.self, from: data)
            let value = decoded.responseData.translatedText
            if decoded.responseStatus == 429 || value.contains("MYMEMORY WARNING") {
                throw NSError(domain: "Translator", code: 429,
                              userInfo: [NSLocalizedDescriptionKey: "在线翻译额度已用完，请稍后再试。"])
            }
            translated.append(value)
        }
        return translated.joined(separator: "\n")
    }
}
