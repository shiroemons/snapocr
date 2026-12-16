import SwiftUI

extension Binding {
    func setHover(_ hovering: Bool) where Value == Bool {
        wrappedValue = hovering
    }

    func hoverAction<ID: Equatable>(for id: ID) -> (Bool) -> Void where Value == ID? {
        { hovering in
            if hovering {
                wrappedValue = id
            } else if wrappedValue == id {
                // 前の項目の退出通知が遅れても、新しい強調表示を消さない。
                wrappedValue = nil
            }
        }
    }
}
