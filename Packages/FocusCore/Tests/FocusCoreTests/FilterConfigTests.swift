import Foundation
import Testing
@testable import FocusCore

@Suite("FilterConfig")
struct FilterConfigTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func sampleConfig() throws -> FilterConfig {
        FilterConfig(
            rules: [try DomainRule("youtube.com"), try DomainRule("*.googlevideo.com")],
            session: FocusSession(startedAt: t0, endsAt: t0 + 1500, isLocked: true)
        )
    }

    // MARK: - 判定

    @Test("集中中だけ、ルールに一致するホストをブロックする")
    func shouldBlock() throws {
        let config = try sampleConfig()
        let policy = config.makePolicy()

        #expect(policy.shouldBlock(host: "www.youtube.com", at: t0 + 1))
        #expect(!policy.shouldBlock(host: "www.google.com", at: t0 + 1))
        // セッションの前後はブロックしない
        #expect(!policy.shouldBlock(host: "www.youtube.com", at: t0 - 1))
        #expect(!policy.shouldBlock(host: "www.youtube.com", at: t0 + 1500))
    }

    @Test("セッションがなければ何もブロックしない")
    func noSession() throws {
        let config = FilterConfig(rules: [try DomainRule("youtube.com")], session: nil)
        #expect(!config.makePolicy().shouldBlock(host: "youtube.com", at: t0))
    }

    // MARK: - vendorConfiguration との変換

    @Test("vendorConfiguration に変換して、元に戻せる")
    func roundTrip() throws {
        let config = try sampleConfig()
        let vendor = try config.vendorConfiguration()
        #expect(try FilterConfig(vendorConfiguration: vendor) == config)
    }

    @Test("セッションなし・ルールなしでも元に戻せる")
    func roundTripEmpty() throws {
        let config = FilterConfig(rules: [], session: nil)
        #expect(try FilterConfig(vendorConfiguration: config.vendorConfiguration()) == config)
    }

    @Test("ルールは正規化済みのパターン文字列で保存する")
    func encodedFormat() throws {
        let vendor = try sampleConfig().vendorConfiguration()
        let data = try #require(vendor[FilterConfig.vendorConfigurationKey] as? Data)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(json["version"] as? Int == FilterConfig.currentVersion)
        #expect(json["rules"] as? [String] == ["youtube.com", "*.googlevideo.com"])
    }

    @Test("設定がない、または壊れていればエラーにする")
    func invalidVendorConfiguration() {
        #expect(throws: FilterConfigError.missing) {
            try FilterConfig(vendorConfiguration: nil)
        }
        #expect(throws: FilterConfigError.missing) {
            try FilterConfig(vendorConfiguration: ["other": 1])
        }
        #expect(throws: FilterConfigError.corrupted) {
            try FilterConfig(vendorConfiguration: [FilterConfig.vendorConfigurationKey: Data("not json".utf8)])
        }
    }

    @Test("不正なルールを含む設定はエラーにする")
    func invalidRule() {
        let json = #"{"version":1,"rules":["you tube.com"]}"#
        #expect(throws: FilterConfigError.corrupted) {
            try FilterConfig(vendorConfiguration: [FilterConfig.vendorConfigurationKey: Data(json.utf8)])
        }
    }

    @Test("新しいバージョンのアプリが書いた設定は、未対応としてエラーにする")
    func unsupportedVersion() {
        let json = #"{"version":99,"rules":[],"somethingNew":true}"#
        #expect(throws: FilterConfigError.unsupportedVersion(99)) {
            try FilterConfig(vendorConfiguration: [FilterConfig.vendorConfigurationKey: Data(json.utf8)])
        }
    }
}
