import Foundation
import GymBoyCore
import SwiftUI

#if DEBUG
enum PreviewSupport {
    /// 预览用临时库（不污染正式 Application Support 数据）。
    @MainActor
    static func makeModel() -> AppModel {
        AppModel()
    }
}
#endif
