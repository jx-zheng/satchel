import CoreGraphics
import Foundation

let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []

func number(_ value: Any?) -> Double {
    (value as? NSNumber)?.doubleValue ?? 0
}

var rows: [[String: Any]] = []
for window in info {
    let owner = window[kCGWindowOwnerName as String] as? String ?? ""
    guard owner == "Satchel" else { continue }
    let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
    rows.append([
        "id": Int(number(window[kCGWindowNumber as String])),
        "layer": Int(number(window[kCGWindowLayer as String])),
        "alpha": number(window[kCGWindowAlpha as String]),
        "x": number(bounds["X"]),
        "y": number(bounds["Y"]),
        "width": number(bounds["Width"]),
        "height": number(bounds["Height"]),
        "name": window[kCGWindowName as String] as? String ?? ""
    ])
}

do {
    let data = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
} catch {
    fputs("could not encode the window list\n", stderr)
    exit(1)
}
