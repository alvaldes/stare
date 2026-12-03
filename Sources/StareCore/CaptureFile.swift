import AppKit
import Foundation

/// The file writer (T11/S6; T7/S14 adds save-time
/// downscaling; the v3 shape S4/IA names the remembered `folder`): the
/// capture goes into the preference's remembered folder, named by
/// `CapturePreference.fileName(at:)` in the chosen format, optionally scaled
/// down first per the persisted preference. Downscaling applies to the file
/// write only — the pasteboard path (`CaptureFile.data` and the caller's own
/// copy) never sees the preference and always carries the full capture. The
/// optional save backdrop (T11/S18) is composed onto the image before any
/// downscale, so the padding is never resampled on its own and the capture's
/// corners do not go soft; the clipboard path is unaffected by both.
///
/// `write` encodes the image exactly as before whenever no scaling applies,
/// so a capture saved with the switch off is byte-for-byte identical to
/// today's file.
public enum CaptureFile {
    /// Writes `image` into the preference's folder destination. Returns the
    /// written URL, or nil when the destination is not a usable folder or
    /// the write failed — the caller decides the fallback.
    ///
    /// - Parameter scale: pixels per point of the source canvas, when the
    ///   caller can vouch for it; nil leaves a `.oneX` request unscaled
    ///   (nothing is guessed) while `.maxWidth` still applies.
    /// - Parameter app: the frontmost app's name for the `{app}` name token
    ///   (T10/S17), when the caller knows it; nil leaves the token
    ///   unavailable and the template refused.
    /// - Parameter displayName: the capture's display name for the
    ///   `{display}` name token, with the same nil contract as `app`.
    public static func write(
        _ image: CGImage,
        preference: CapturePreference,
        date: Date,
        calendar: Calendar = .current,
        scale: CGFloat? = nil,
        app: String? = nil,
        displayName: String? = nil
    ) -> URL? {
        // S4/IA: the write happens only when the preference still wants one
        // (saveToFile) and the remembered folder can name a directory; both
        // else nil, and the caller decides the fallback (usually the
        // pasteboard, so a capture is never lost).
        guard preference.saveToFile, preference.isUsableFolder else { return nil }
        // Backdrop first, at full resolution: the padding is composed around
        // the capture before anything resamples, so one downscale resamples
        // capture and padding together and the padding never smears on its
        // own. With the backdrop off this composes nothing and `padded` is
        // the original image, so the default save stays byte for byte. The
        // style carries the background tool too (T4/S1): the wallpaper is
        // read here, because StareCore's renderer never opens a file.
        let style = preference.backdropStyle
        let wallpaper =
            style.background.kind == .wallpaper
            ? CaptureBackdropImage.load(path: style.background.path) : nil
        let padded = CaptureBackdrop.composed(image, style: style, wallpaper: wallpaper) ?? image
        var saved = scaled(padded, preference: preference, scale: scale) ?? padded
        // A composed canvas carries a transparent margin, and a format that
        // cannot carry alpha (JPEG) would encode it as an undefined colour:
        // flatten it onto the backdrop's opaque base before encoding. An
        // uncomposed save keeps today's bytes exactly.
        if preference.format == .jpeg, padded !== image {
            saved = CaptureBackdrop.flattened(saved) ?? saved
        }
        guard let data = data(for: saved, format: preference.format) else { return nil }
        let folder = URL(fileURLWithPath: preference.folder, isDirectory: true)
        let name = preference.fileName(at: date, calendar: calendar, app: app, display: displayName)
        let url = folder.appendingPathComponent(name)
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    /// One representation call, shared by writing and the save panel. Takes
    /// no preference by design: the clipboard path never downscales.
    public static func data(for image: CGImage, format: CaptureFormat) -> Data? {
        let type: NSBitmapImageRep.FileType = format == .png ? .png : .jpeg
        return NSBitmapImageRep(cgImage: image).representation(using: type, properties: [:])
    }

    /// The image rescaled per the preference's downscale settings, or nil
    /// when today's pixels are written as they are.
    private static func scaled(
        _ image: CGImage,
        preference: CapturePreference,
        scale: CGFloat?
    ) -> CGImage? {
        let logicalWidth = scale.flatMap { scale in
            scale > 0 ? CGFloat(image.width) / scale : nil
        }
        let target = CaptureDownscale.targetPixelWidth(
            pixelWidth: image.width,
            logicalWidth: logicalWidth,
            mode: preference.downscaleMode,
            maxPixelWidth: preference.maxSaveWidth
        )
        return target.flatMap { CaptureDownscale.image(image, targetPixelWidth: $0) }
    }
}

/// The drag-out payload the capture surfaces share (T13/T14): the ONE
/// payload the capture card drags out — and, since T13, the history rows too —
/// when a capture is dragged into another app: the capture's real PNG bytes,
/// written through the capture file path's own encoder
/// (`CaptureFile.data(for:format:)`), and a real file that carries them, named
/// in the app's own naming idiom ("Stare-<date>-at-<time>.png").
///
/// The owner's drag report ("el drag de la card no funciona en todas las app
/// porque … arrastrar la imagen desde la card hacia una web no hace nada; desde
/// el history tampoco"): this used to be a file promise alone
/// (`NSFilePromiseProvider`). Finder, Mail and the other promise-aware apps took
/// it; a web page, an editor that
/// only takes image data, and even Stare's own editor pasteboard (which
/// registers `.fileURL`/`.png`/`.tiff` and no promise type) got nothing to take,
/// so the drop landed as a dead drag. A promise is only worth its indirection
/// while the file does not exist yet; a file URL is the one shape every
/// receiver accepts and it is the file the promise would have written anyway —
/// so the drag materializes that file as it begins. One writer, two drag
/// sources: the card and the rows cannot drift apart.
///
/// The capture only lives on disk while it can still be dropped: the file is
/// written when the drag begins, swept once it is older than `dragFileLifetime`,
/// and every drag file goes when the app quits. The encode and the write are
/// synchronous on the drag's own thread — measured 23-29 ms for a 2560×1440
/// capture, 88-96 ms at 5120×2880 and 122-131 ms at 6016×3384 — which is the
/// price of a file URL that already exists when the receiver opens it.
public final class CaptureFileDragSource {
    /// The capture the payload carries — the picture shown, never a rendition
    /// of it.
    let image: CGImage

    /// The pasteboard type the capture's durable identity rides in (board
    /// persistence S5): a payload built with `captureHistoryFileName` sets
    /// this type, carrying the history file name; the board reads it off the
    /// drop and so can put the capture back where it belongs after a quit.
    public static let captureHistorySourceType = NSPasteboard.PasteboardType(
        "dev.alvaldes.stare.capture-source")

    /// The capture's durable identity (S5): the file name inside the
    /// persisted capture history, when this capture IS one — Stare's own card
    /// and history rows set it, so the board a capture drops onto can put it
    /// back where it belongs after a quit. nil (a payload without one) writes
    /// no identity type: a receiver then knows the pixels only. Read by the
    /// tests, which pin the card's identity threading (S5).
    let captureHistoryFileName: String?

    public init(image: CGImage, captureHistoryFileName: String? = nil) {
        self.image = image
        self.captureHistoryFileName = captureHistoryFileName
    }

    /// The one payload a drag item carries: the capture's bytes and the file
    /// that holds them. A receiver that wants bytes reads `.png`; a receiver
    /// that wants something it can open — a browser drop zone, Finder, Mail, an
    /// upload field — reads `.fileURL` and finds the file already there.
    ///
    /// - Parameter folder: where the drag's file is written. Production takes
    ///   the shared scratch folder; a test points it at a folder of its own, so
    ///   a run never depends on what another run left behind.
    /// - Parameter encoding: the app's own PNG encoder. Production takes
    ///   `CaptureFile.data(for:format:)`; a test swaps it for one that returns
    ///   nothing, which is the only way to reach the TIFF fallback on purpose.
    /// - Parameter log: told why a payload is short of its file, so a drag that
    ///   degrades is diagnosable instead of silent.
    public func pasteboardItem(
        now: Date = Date(),
        calendar: Calendar = .current,
        folder: URL = dragFolder,
        encoding: (CGImage) -> Data? = { CaptureFile.data(for: $0, format: .png) },
        log: (String) -> Void = { _ in }
    ) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        let png = encoding(image)
        if let png {
            item.setData(png, forType: .png)
        } else if let tiff = Self.tiffData(for: image) {
            // A PNG encode that fails still leaves a drop an image receiver
            // takes, instead of an item with no types at all.
            item.setData(tiff, forType: .tiff)
            log("drag payload: PNG encode failed, the item carries TIFF and no file")
        } else {
            log("drag payload: the capture has no PNG or TIFF encoding, the item carries nothing")
            return item
        }
        if let url = Self.dragFile(png, now: now, calendar: calendar, folder: folder, log: log) {
            item.setString(url.absoluteString, forType: .fileURL)
        }
        // The durable identity rides in its own type (S5): a receiver that
        // knows this app reads the name and finds the capture in the history
        // it came from; a foreign receiver ignores a type it does not know.
        if let captureHistoryFileName, !captureHistoryFileName.isEmpty {
            item.setString(captureHistoryFileName, forType: Self.captureHistorySourceType)
        }
        return item
    }

    /// The drag's last-resort encoding, used only when the app's own PNG
    /// encoder returns nothing.
    static func tiffData(for image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .tiff, properties: [:])
    }

    /// The dragged file's name, in the app's own capture idiom — the shape
    /// `CapturePreference.legacyFileName` renders for a saved capture
    /// ("Stare-<date>-at-<time>.png"). Built from date components, never from a
    /// `DateFormatter` pattern: in a pattern the literal `at` is the day-period
    /// symbol, and the format the promise used (`yyyy-MM-dd-at-HH-mm-ss`) named
    /// every drag of a half-day `Stare-2026-12-01-PM-.png` — harmless while the
    /// receiver chose the destination file, a silently overwritten capture once
    /// the name became the file's own path.
    public static func dragFileName(at date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        let year = String(format: "%04d", components.year ?? 0)
        return "Stare-\(year)-\(pad(components.month))-\(pad(components.day))"
            + "-at-\(pad(components.hour))-\(pad(components.minute))-\(pad(components.second)).png"
    }

    /// The scratch folder the drags' files live in: the OS temp directory, in
    /// one folder this app owns. A file URL has to name a file that exists when
    /// the receiver opens it, so the copy is written as the drag begins.
    public static let dragFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("Stare Drag", isDirectory: true)

    /// How long a dragged file survives in the scratch folder: long past the
    /// drop that made it — a web upload field reads the dropped file when the
    /// form is submitted — short enough that a capture never sits on disk
    /// indefinitely. `removeAllDragFiles` clears the rest when the app quits.
    static let dragFileLifetime: TimeInterval = 60 * 60

    /// The names one second offers: the idiom, then `-2` … `-99`.
    static let dragFileAttempts = 99

    /// Writes the drag's file and returns it, or nil when the capture has no
    /// PNG encoding or the write fails — the drag then carries the bytes alone,
    /// which is still a drop an image receiver takes. Every nil is logged.
    ///
    /// The name has second resolution, so a second drag inside the same second
    /// takes the next free path: a receiver may still be reading the first one.
    public static func dragFile(
        _ data: Data?,
        now: Date = Date(),
        calendar: Calendar = .current,
        folder: URL = dragFolder,
        log: (String) -> Void = { _ in }
    ) -> URL? {
        guard let data else {
            log("drag file: the capture has no PNG bytes to write")
            return nil
        }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            log("drag file: the scratch folder could not be created: \(error)")
            return nil
        }
        pruneDragFolder(manager: manager, now: now, folder: folder, log: log)
        guard let url = freeDragFileURL(in: folder, now: now, calendar: calendar, manager: manager, log: log) else {
            return nil
        }
        do {
            try data.write(to: url, options: .withoutOverwriting)
            return url
        } catch {
            log("drag file: \(url.lastPathComponent) could not be written: \(error)")
            return nil
        }
    }

    /// The first free name for a drag begun at `now`. Every candidate is
    /// checked, the last one included: a full tail returns nil so the payload
    /// degrades to bytes instead of overwriting a file an earlier drop may
    /// still read.
    static func freeDragFileURL(
        in folder: URL,
        now: Date,
        calendar: Calendar,
        manager: FileManager,
        log: (String) -> Void
    ) -> URL? {
        let name = dragFileName(at: now, calendar: calendar)
        let stem = (name as NSString).deletingPathExtension
        for attempt in 1...dragFileAttempts {
            let candidate = attempt == 1 ? name : "\(stem)-\(attempt).png"
            let url = folder.appendingPathComponent(candidate)
            if !manager.fileExists(atPath: url.path) { return url }
        }
        log("drag file: all \(dragFileAttempts) names for this second are taken, the payload carries the bytes only")
        return nil
    }

    /// Drops the previous drags' files once no drop can still be reading them.
    /// A file younger than `dragFileLifetime` stays: the receiver that takes it
    /// may not have finished copying yet. A file that cannot be removed is
    /// reported, so the bounded-growth guarantee stays observable.
    static func pruneDragFolder(
        manager: FileManager,
        now: Date,
        folder: URL = dragFolder,
        log: (String) -> Void = { _ in }
    ) {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let entries: [URL]
        do {
            entries = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            log("drag file: the scratch folder could not be read: \(error)")
            return
        }
        for entry in entries {
            let written: Date
            do {
                written = try entry.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate ?? .distantPast
            } catch {
                log("drag file: \(entry.lastPathComponent) has no readable date and stays: \(error)")
                continue
            }
            guard now.timeIntervalSince(written) > dragFileLifetime else { continue }
            do {
                try manager.removeItem(at: entry)
            } catch {
                log("drag file: \(entry.lastPathComponent) could not be pruned: \(error)")
            }
        }
    }

    /// Sweeps the files no drop can still read, on the same hour-long rule the
    /// drag path applies. Called when the app launches, so a folder left behind
    /// by a quit that kept a recent drop is not kept forever.
    public static func pruneDragFiles(folder: URL = dragFolder, log: (String) -> Void = { _ in }) {
        pruneDragFolder(manager: .default, now: Date(), folder: folder, log: log)
    }

    /// How long a drag file survives the app quitting: a drop made moments
    /// before the quit can still be submitted (a web form reads its file at
    /// submit), and a second instance quitting must not sweep the first one's
    /// pending drag. Older files go with the app.
    public static let quitGrace: TimeInterval = 5 * 60

    /// Removes the drag files older than `olderThan` — the app quitting is when
    /// a capture stops being droppable, so this bounds what a quit leaves on
    /// disk without taking a file a receiver is still holding.
    public static func removeAllDragFiles(
        olderThan: TimeInterval = quitGrace,
        folder: URL = dragFolder,
        log: (String) -> Void = { _ in }
    ) {
        let manager = FileManager.default
        let entries: [URL]
        do {
            entries = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            log("drag file: the scratch folder could not be read at quit: \(error)")
            return
        }
        let now = Date()
        for entry in entries {
            let written: Date
            do {
                written = try entry.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate ?? .distantPast
            } catch {
                // A file whose date cannot be read is not guessed at: it stays,
                // exactly like the prune's own entry, and says so.
                log("drag file: \(entry.lastPathComponent) has no readable date and stays: \(error)")
                continue
            }
            guard now.timeIntervalSince(written) > olderThan else { continue }
            do {
                try manager.removeItem(at: entry)
            } catch {
                log("drag file: \(entry.lastPathComponent) could not be removed at quit: \(error)")
            }
        }
    }
}
