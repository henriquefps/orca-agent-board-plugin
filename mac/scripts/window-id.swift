// Prints the CGWindowID of the largest on-screen window of the app named by the argument
// (default "Agent Board"), for `screencapture -l<id>`. A second argument keeps only that process id's windows.
import CoreGraphics
import Foundation
let name = CommandLine.arguments.dropFirst().first ?? "Agent Board"
let pid = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) : nil
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var best: (id: Int, area: Double)?
for w in list where (w[kCGWindowOwnerName as String] as? String) == name && (pid == nil || (w[kCGWindowOwnerPID as String] as? Int) == pid) {
    let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
    if let id = w[kCGWindowNumber as String] as? Int, (b["Height"] ?? 0) > 100, area > (best?.area ?? 0) { best = (id, area) }
}
if let b = best { print(b.id) } else { exit(1) }
