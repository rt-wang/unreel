import Foundation

#if DEBUG
/// Debug-only load timing. Prints `UNREEL timing <ms since launch> <label>`.
enum Timing {
    static let launch = CFAbsoluteTimeGetCurrent()
    static var tap: CFAbsoluteTime?

    static func mark(_ label: String) {
        let now = CFAbsoluteTimeGetCurrent()
        let sinceTap = tap.map { String(format: " tap+%.0f", ($0 == 0 ? 0 : (now - $0) * 1000)) } ?? ""
        print(String(format: "UNREEL timing %.0f%@ %@", (now - launch) * 1000, sinceTap, label))
    }
}
#endif
