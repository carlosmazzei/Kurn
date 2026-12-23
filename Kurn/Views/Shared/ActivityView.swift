//
//  ActivityView.swift
//  Kurn
//
//  UIActivityViewController bridge for sharing the exported Markdown file.
//

import SwiftUI
import UIKit

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    var cleansUpFiles = true

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        guard cleansUpFiles else { return controller }
        let fileURLs = items.compactMap { $0 as? URL }.filter { $0.isFileURL }
        controller.completionWithItemsHandler = { _, _, _, _ in
            // Each exported file lives in its own UUID-named temp
            // subdirectory (see ExportTemporaryFile), so removing
            // that directory cleans up the file without touching any other
            // export's path.
            for url in fileURLs {
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
