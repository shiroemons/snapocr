//
//  Logger+SnapOCR.swift
//  SnapOCR
//

import Foundation
import os

extension Logger {
    /// Debug と Release でバンドル ID が異なるので、サブシステムはバンドル ID から決める。
    nonisolated init(category: String) {
        self.init(subsystem: Self.subsystem(for: .main), category: category)
    }

    nonisolated static func subsystem(for bundle: Bundle) -> String {
        bundle.bundleIdentifier ?? "com.shiroemons.snapocr"
    }
}
