// Prints the CGWindowID of the largest on-screen window of the app named by the argument
// (default "Agent Board"), for `screencapture -l<id>`.
import CoreGraphics
import Foundation
let name = CommandLine.arguments.dropFirst().first ?? "Agent Board"
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var best: (id: Int, area: Double)?
for w in list where (w[kCGWindowOwnerName as String] as? String) == name {
    let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
    if let id = w[kCGWindowNumber as String] as? Int, (b["Height"] ?? 0) > 100, area > (best?.area ?? 0) { best = (id, area) }
}
if let b = best { print(b.id) } else { exit(1) }
