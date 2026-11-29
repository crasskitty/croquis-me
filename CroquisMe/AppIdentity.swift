import CoreGraphics
import Foundation

enum AppIdentity {
    /// Working name. Change it here and in Info.plist (CFBundleDisplayName) to rename the app.
    static let displayName = "My Croquis Catalog"
    static let bundleID = "com.ashleyneale.croquisme"

    /// The drawing page every design uses, in points (3:4, like an iPad held upright).
    static let pageSize = CGSize(width: 768, height: 1024)
}
