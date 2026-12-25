import Foundation

/// "N facts" / "N meetings" with the project's `.one`/`.other` plural key pairs.
func knowledgeCountText(_ stem: String, _ count: Int) -> String {
    let key = "\(stem).\(count == 1 ? "one" : "other")"
    return String(format: NSLocalizedString(key, comment: "Item count"), count)
}
