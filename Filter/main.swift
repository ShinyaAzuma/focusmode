import Foundation
import NetworkExtension

// System Extension として起動し、Info.plist の NEProviderClasses に書いたクラスを動かす
autoreleasepool {
    NEProvider.startSystemExtensionMode()
}

dispatchMain()
