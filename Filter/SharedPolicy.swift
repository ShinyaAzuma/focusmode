import FocusCore
import os

/// 拡張のプロセス内で共有する判定です。
///
/// 通信フィルタ（``FilterDataProvider``）と DNS プロキシ（``DNSProxyProvider``）は同じ
/// System Extension のプロセスで動きます。アプリから設定を受け取るのは通信フィルタだけで、
/// DNS プロキシはここから同じ判定を読みます。どちらも任意のスレッドから呼ばれるため、ロックで守ります。
enum SharedPolicy {
    private static let storage = OSAllocatedUnfairLock<FilterPolicy?>(initialState: nil)

    static var current: FilterPolicy? {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}
