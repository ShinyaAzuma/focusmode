import Foundation

/// ドメイン名として解釈できなかった理由です。
public enum DomainNameError: Error, Equatable, Sendable {
    /// 空、または空白だけの入力です。
    case empty
    /// ドメイン名に使えない文字を含んでいます。
    case invalidCharacter
    /// `a..b` や `.a` のように、空のラベルを含んでいます。
    case emptyLabel
    /// ラベルがハイフンで始まる、または終わっています。
    case invalidHyphen
    /// ラベルが 63 文字を超えています。
    case labelTooLong
    /// ドメイン名全体が 253 文字を超えています。
    case nameTooLong
}

/// ドメイン名の正規化です。
///
/// ユーザーが入力したルールと、通信から得たホスト名（`remoteHostname` や TLS の SNI）を
/// 同じ表記にそろえて比較するために使います。
public enum DomainName {
    private static let maxLabelLength = 63
    private static let maxNameLength = 253

    /// IDNA で `.` と同じ扱いになる区切り文字です（NFKC で `.` にならないもの）。
    private static let alternativeDots: [Character] = ["\u{3002}", "\u{FF61}"]

    /// 入力をドメイン名として正規化し、小文字の ASCII 表記（国際化ドメイン名は `xn--` 形式）で返します。
    ///
    /// - URL を貼り付けた場合は、ホスト名だけを取り出します。
    /// - 全角英数字は半角に、大文字は小文字にそろえ、末尾のドットは取り除きます。
    public static func normalize(_ input: String) throws(DomainNameError) -> String {
        var text = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCompatibilityMapping
            .lowercased()
        for dot in alternativeDots {
            text = text.replacingOccurrences(of: String(dot), with: ".")
        }

        let host = extractHost(from: text)
        guard !host.isEmpty else { throw .empty }

        var labels: [String] = []
        for label in host.split(separator: ".", omittingEmptySubsequences: false) {
            labels.append(try normalizeLabel(label))
        }

        let name = labels.joined(separator: ".")
        guard name.count <= maxNameLength else { throw .nameTooLong }
        return name
    }

    /// URL のスキーム・認証情報・ポート・パスを取り除き、ホスト名の部分だけを返します。
    private static func extractHost(from text: String) -> Substring {
        var host = Substring(text)
        if let schemeEnd = host.range(of: "://") {
            host = host[schemeEnd.upperBound...]
        }
        if let pathStart = host.firstIndex(where: { "/?#".contains($0) }) {
            host = host[..<pathStart]
        }
        if let at = host.lastIndex(of: "@") {
            host = host[host.index(after: at)...]
        }
        // コロンが 1 つだけで、その後ろが数字ならポート番号とみなす（IPv6 は対象外）
        if host.count(where: { $0 == ":" }) == 1, let colon = host.firstIndex(of: ":") {
            let port = host[host.index(after: colon)...]
            if !port.isEmpty, port.allSatisfy(\.isASCIIDigit) {
                host = host[..<colon]
            }
        }
        if host.hasSuffix(".") {
            host = host.dropLast()
        }
        return host
    }

    private static func normalizeLabel(_ label: Substring) throws(DomainNameError) -> String {
        guard !label.isEmpty else { throw .emptyLabel }

        for scalar in label.unicodeScalars {
            if scalar.isASCII {
                guard isAllowedASCII(scalar) else { throw .invalidCharacter }
            } else {
                guard isAllowedNonASCII(scalar) else { throw .invalidCharacter }
            }
        }

        let ascii = label.unicodeScalars.allSatisfy(\.isASCII)
            ? String(label)
            : "xn--" + Punycode.encode(String(label))

        guard !ascii.hasPrefix("-"), !ascii.hasSuffix("-") else { throw .invalidHyphen }
        guard ascii.count <= maxLabelLength else { throw .labelTooLong }
        return ascii
    }

    /// 小文字化した後の ASCII で許可する文字です。実在するホスト名に合わせ、`_` も許可します。
    private static func isAllowedASCII(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "a"..."z", "0"..."9", "-", "_":
            true
        default:
            false
        }
    }

    /// 国際化ドメイン名で許可する文字です。文字・数字・結合文字に限り、記号や空白は拒否します。
    private static func isAllowedNonASCII(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isAlphabetic {
            return true
        }
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber:
            return true
        default:
            return false
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool {
        isASCII && isNumber
    }
}
