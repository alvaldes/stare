import AppKit

/// The drag payload's file, read through the one pasteboard shape AppKit
/// stores for `public.file-url` (a URL string) and, when a test is done with
/// it, removed — a test never leaves a probe file in the app's scratch folder.
enum DragPayloadTestSupport {
    static func fileURL(of item: NSPasteboardItem?) -> URL? {
        guard let string = item?.string(forType: .fileURL) else { return nil }
        return URL(string: string)
    }

    static func removeFile(of item: NSPasteboardItem?) {
        guard let url = fileURL(of: item) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
