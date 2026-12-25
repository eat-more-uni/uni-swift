import Foundation

nonisolated struct ReelPage: Equatable {
    let caption: String?
    let videoURL: URL?
    let thumbnailURL: URL?

    init(html: String) {
        caption = Self.metaContent(property: "og:description", in: html).map(Self.captionText)
        videoURL = Self.firstVideoURL(in: html)
        thumbnailURL = Self.metaContent(property: "og:image", in: html).flatMap(URL.init(string:))
    }

    static func captionText(fromDescription description: String) -> String {
        let pattern = #"^[^"]*?:\s*"(.*)"\.?\s*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = expression.firstMatch(in: description, range: NSRange(description.startIndex..., in: description)),
              let range = Range(match.range(at: 1), in: description) else {
            return description
        }
        return String(description[range])
    }

    private static func metaContent(property: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            #"<meta[^>]*?property\s*=\s*["']\#(escaped)["'][^>]*?content\s*=\s*"([^"]*)""#,
            #"<meta[^>]*?content\s*=\s*"([^"]*)"[^>]*?property\s*=\s*["']\#(escaped)["']"#,
        ]
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
                  let match = expression.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html) else { continue }
            let text = decodeEntities(String(html[range])).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    private static func firstVideoURL(in html: String) -> URL? {
        let pattern = #""video_versions"\s*:\s*\[\s*\{[^{}]*?"url"\s*:\s*("(?:[^"\\]|\\.)*")"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = expression.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html),
              let decoded = try? JSONDecoder().decode(String.self, from: Data(html[range].utf8)) else {
            return nil
        }
        return URL(string: decoded)
    }

    private static func decodeEntities(_ text: String) -> String {
        let named = ["&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">"]
        var result = text
        for (entity, value) in named { result = result.replacingOccurrences(of: entity, with: value) }
        if let expression = try? NSRegularExpression(pattern: #"&#(x?)([0-9A-Fa-f]+);"#) {
            let source = result
            var output = ""
            var cursor = source.startIndex
            for match in expression.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                guard let whole = Range(match.range, in: source),
                      let digits = Range(match.range(at: 2), in: source) else { continue }
                let isHex = match.range(at: 1).length > 0
                output += source[cursor..<whole.lowerBound]
                if let scalar = UInt32(source[digits], radix: isHex ? 16 : 10).flatMap(Unicode.Scalar.init) {
                    output.unicodeScalars.append(scalar)
                } else {
                    output += source[whole]
                }
                cursor = whole.upperBound
            }
            output += source[cursor...]
            result = output
        }
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }
}
