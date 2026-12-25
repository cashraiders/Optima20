import UIKit

extension UIView {
    func keelFirstSuperviewMatching<T: UIView>(_ type: T.Type) -> T? {
        if let view = self as? T {
            return view
        }
        return superview?.keelFirstSuperviewMatching(type)
    }
}
