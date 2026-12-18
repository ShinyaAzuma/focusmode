/// RFC 3492 の Punycode エンコーダです。
///
/// 国際化ドメイン名（例: `日本語.jp`）は、通信上は `xn--wgv71a119e.jp` のような
/// ASCII 表記で現れます。ルールと通信のホスト名を同じ表記で比べるために使います。
enum Punycode {
    private static let base = 36
    private static let tMin = 1
    private static let tMax = 26
    private static let skew = 38
    private static let damp = 700
    private static let initialBias = 72
    private static let initialN = 0x80

    /// 1 つのラベルを Punycode に変換します。`xn--` 接頭辞は付けません。
    static func encode(_ input: String) -> String {
        let codePoints = input.unicodeScalars.map { Int($0.value) }
        var output = String(String.UnicodeScalarView(input.unicodeScalars.filter(\.isASCII)))

        let basicCount = output.unicodeScalars.count
        var handled = basicCount
        if basicCount > 0 {
            output.append("-")
        }

        var n = initialN
        var delta = 0
        var bias = initialBias

        while handled < codePoints.count {
            // まだ処理していない最小のコードポイント
            let m = codePoints.filter { $0 >= n }.min()!
            delta += (m - n) * (handled + 1)
            n = m

            for c in codePoints {
                if c < n {
                    delta += 1
                }
                guard c == n else { continue }

                var q = delta
                var k = base
                while true {
                    let t = threshold(k: k, bias: bias)
                    if q < t { break }
                    output.append(digit(t + (q - t) % (base - t)))
                    q = (q - t) / (base - t)
                    k += base
                }
                output.append(digit(q))
                bias = adapt(delta: delta, numPoints: handled + 1, firstTime: handled == basicCount)
                delta = 0
                handled += 1
            }
            delta += 1
            n += 1
        }
        return output
    }

    private static func threshold(k: Int, bias: Int) -> Int {
        if k <= bias { return tMin }
        if k >= bias + tMax { return tMax }
        return k - bias
    }

    private static func adapt(delta: Int, numPoints: Int, firstTime: Bool) -> Int {
        var delta = firstTime ? delta / damp : delta / 2
        delta += delta / numPoints
        var k = 0
        while delta > ((base - tMin) * tMax) / 2 {
            delta /= base - tMin
            k += base
        }
        return k + (base - tMin + 1) * delta / (delta + skew)
    }

    private static func digit(_ d: Int) -> Character {
        let scalar = d < 26 ? 0x61 + d : 0x30 + (d - 26)
        return Character(Unicode.Scalar(UInt8(scalar)))
    }
}
