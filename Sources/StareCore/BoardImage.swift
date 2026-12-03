import CoreGraphics
import Foundation

/// One image layer on a whiteboard page (T2b/S2). The board's capture history
/// (`⌥⇧I`) can paste a capture onto the open page instead of only copying it,
/// and pages carry captures as layers in a STACK that pans and zooms with
/// the page like the marks do: several per page, in paste order, the newest
/// on top (see `WhiteboardPages.paste`). A layer's rect is stored in **page
/// space** (top-left origin, the same conventions the overlay uses), so
/// `viewRect(for:)` through `BoardTransform` decides where the board shows
/// it at any pan or zoom.
///
/// Everything the board shows includes the whole stack: the layers draw
/// above the page colour and beneath the marks, in paste order, and they are
/// composited into the base the capture and a blur mark's beneath-image both
/// start from, at exactly the pixels the board shows. A layer's placement and
/// its durable source survive the quit through the boot archive (see
/// `BoardImageSource` below), while the pixels live where they always have —
/// the capture history's own store, so the archive stays small (S2). Pasting
/// again appends a new layer on top instead of taking another away (see
/// `composited(_:over:transform:scale:)` for how the whole stack composites).
public struct BoardImage: Equatable, Sendable {

    /// The layer's identity. Contents never identify a layer: a replacement
    /// of the page's layer with the same image at the same rect is a new layer.
    public let id: UUID
    public var image: CGImage
    /// The placement in page space (top-left origin, page points): the rect
    /// the image is drawn into, so the rect's size relative to the image's
    /// own pixel size is the layer's scale.
    public var rect: CGRect

    /// The layer's rotation in radians, about `centre`, positive clockwise in
    /// the page's own top-left space — exactly what a mark's `Stroke.rotation`
    /// is to its anchor, so a capture wears the same convention a mark does.
    /// Zero by default, so every placement that never rotated keeps the exact
    /// geometry it always had; the archive carries it back (S1).
    public var rotation: CGFloat

    /// Where the layer's pixels came from (S3): a capture's history file
    /// name, a dropped file's path — or nil, a layer pasted without any
    /// durable identity (the ⌘V of an image that came from nowhere, S6).
    /// The archive records the source and never the pixels, so a layer that
    /// carries one survives the quit and a layer that does not does not.
    public var source: BoardImageSource?

    public init(image: CGImage, rect: CGRect, rotation: CGFloat = 0, source: BoardImageSource? = nil) {
        self.id = UUID()
        self.image = image
        self.rect = rect
        self.rotation = rotation
        self.source = source
    }

    /// The restore's construction (S1): the archive's OWN id, the resolved
    /// pixels, and the source that named where to get them. A layer built
    /// here is the board putting back exactly the layer the save wrote.
    public init(id: UUID, image: CGImage, rect: CGRect, rotation: CGFloat, source: BoardImageSource? = nil) {
        self.id = id
        self.image = image
        self.rect = rect
        self.rotation = rotation
        self.source = source
    }

    // MARK: - Rotated geometry

    /// The pivot of the layer's rotation: the centre of the unrotated rect.
    /// A rotation never moves the centre, exactly like a mark's anchor is
    /// the pivot of its own.
    public var centre: CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    /// The map a draw or a handle applies to unrotated page points: a turn
    /// about `centre` by `rotation`, the very map `Stroke.rotationTransform`
    /// gives rendering, hit testing and the mark handles, so the two frame
    /// languages cannot drift. Identity at rotation zero.
    public var drawTransform: CGAffineTransform {
        guard rotation != 0 else { return .identity }
        return Stroke.rotationTransform(around: centre, by: rotation)
    }

    /// The four corners of the layer as the board shows it, in page space,
    /// in the rect's own reading order — top-left, top-right, bottom-left,
    /// bottom-right — the same corner order a mark's handles walk. These are
    /// the grip points a rotated frame answers with.
    public var corners: [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
        ].map { $0.applying(drawTransform) }
    }

    /// Axis-aligned bounds of the layer once rotated, for culling and body
    /// hits — the same shape a mark's `displayBounds` answers with: exactly
    /// the rect at rotation zero, larger than it whenever the corners spill
    /// over the box.
    public var displayBounds: CGRect {
        guard rotation != 0 else { return rect }
        var result = CGRect.null
        for corner in corners {
            result = result.union(CGRect(origin: corner, size: .zero))
        }
        return result
    }

    /// Carries a point from page space INTO the layer's own unrotated space:
    /// the query point is turned back about `centre` first, so a hit-test can
    /// then run against the unrotated rect and the layer is hit where it
    /// looks. The inverse of `point(toPage:)`; identity at rotation zero.
    public func point(fromPage point: CGPoint) -> CGPoint {
        guard rotation != 0 else { return point }
        return point.applying(Stroke.rotationTransform(around: centre, by: -rotation))
    }

    /// Carries a point of the layer's own unrotated space back out to page
    /// space — where the layer draws it. The inverse of `point(fromPage:)`;
    /// identity at rotation zero.
    public func point(toPage point: CGPoint) -> CGPoint {
        guard rotation != 0 else { return point }
        return point.applying(drawTransform)
    }

    /// Whether a page-space pointer is inside the layer as the board shows
    /// it: the point is carried into the layer's own space and answered by
    /// the unrotated rect — the same answer a rotated mark gives its own
    /// hit-test. The single source of truth for "pressed within the shape";
    /// anything that needs a grab reach insets the mapped point, it does not
    /// re-derive the rotation.
    public func contains(_ point: CGPoint) -> Bool {
        rect.contains(self.point(fromPage: point))
    }

    // MARK: - Placement geometry

    /// The clamped placement a new paste uses: centred on the visible view
    /// area at the image's own pixel size, fitted whole when it does not fit,
    /// clamped into that area by the capture editor's own clamp
    /// (`CanvasComposition.clampedPlacement`, the same math a drop or a ⌘V
    /// paste goes through there), then mapped into page space through
    /// `transform` so it pans and zooms with the page.
    /// The centre deliberately does not depend on the pointer, exactly like
    /// the editor's paste: a keyboard gesture with a defined centre.
    public static func pasted(
        _ image: CGImage,
        inView visibleViewRect: CGRect,
        transform: BoardTransform,
        source: BoardImageSource? = nil
    ) -> BoardImage {
        let own = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        let area = visibleViewRect.standardized
        guard area.width > 0, area.height > 0, area.width.isFinite, area.height.isFinite else {
            // No visible area to centre in — a paste while the board has no
            // laid-out canvas. Centring on nothing would put the layer at a
            // negative half-size the user could never find, so it lands at
            // the page origin at its own pixel size instead.
            let atOrigin = CGRect(origin: .zero, size: own)
            return BoardImage(image: image, rect: transform.rect(toPage: atOrigin), source: source)
        }
        // The fit and the clamp both happen in PAGE space, which is where every
        // later clamp of this layer runs (a move and a resize drag). Doing them
        // in view space left the paste admitting a placement the first drag then
        // pushed: the grab minimum is 16 POINTS, so at zoom 2 the paste allowed
        // 8 page points from the edge and the drag demanded 16.
        // The FIT is measured in view points — the image lands at its own pixel
        // size on screen, whatever the page's zoom — and the RESULT is clamped in
        // page space, which is where every later clamp of this layer runs (a move
        // and a resize drag). Clamping the view rect instead left the paste
        // accepting a placement the first drag then pushed: the grab minimum is
        // 16 POINTS, so at zoom 2 the paste allowed 8 page points from the edge
        // and the drag demanded 16.
        let size = fittedSize(
            own,
            in: CGSize(
                width: area.width * Self.insertedAreaFraction,
                height: area.height * Self.insertedAreaFraction
            )
        )
        let centred = CGRect(
            x: area.midX - size.width / 2,
            y: area.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let pageArea = transform.rect(toPage: area)
        let centredPage = transform.rect(toPage: centred)
        return BoardImage(image: image, rect: CanvasComposition.clampedPlacement(centredPage, in: pageArea), source: source)
    }

    /// The most of the visible area a fresh paste may take. A capture bigger
    /// than this shrinks to it, so a pasted screenshot reads as an object on
    /// the page instead of covering the board edge to edge (the owner's second
    /// pass: "no ocupe la pantalla completa"). An image that fits at its own
    /// size is never enlarged.
    public static let insertedAreaFraction: CGFloat = 0.6

    /// The image's own pixel size, scaled DOWN by ONE factor when it does not
    /// fit the area it is inserted into, so it keeps its shape. An image that
    /// fits is left at its own size.
    ///
    /// The shared clamp cannot do this by itself: it caps each axis at the
    /// canvas independently, which squeezes the picture AND leaves the origin
    /// where the wider size had put it — the layer ends up distorted and off
    /// centre, filling the page edge to edge.
    public static func fittedSize(_ own: CGSize, in area: CGSize) -> CGSize {
        guard own.width > 0, own.height > 0, area.width > 0, area.height > 0 else { return own }
        let scale = min(1, area.width / own.width, area.height / own.height)
        return CGSize(width: own.width * scale, height: own.height * scale)
    }

    /// The layer's place in the view: where the board draws it (and where a
    /// capture or a blur beneath-image composites it) at the page's transform.
    public func viewRect(for transform: BoardTransform) -> CGRect {
        transform.rect(fromPage: rect)
    }

    // MARK: - Compositing

    /// Returns `base` with the layer composited where the board's view shows
    /// it, at `scale` image pixels per view point — the same mapping the marks
    /// go through in `MarkCompositor.composite`, so a capture and a blur mark's
    /// beneath-image include the layer at exactly the pixels the board shows.
    /// The placements are top-left origin like the view; the bitmap context is
    /// bottom-left, so the draw is flipped the same way
    /// `CanvasComposition.flattened` flips its layers. A layer that hangs off
    /// the base is CLIPPED, not squeezed: the draw happens at the full scaled
    /// rect's own scale and the context clips to the visible intersection —
    /// the same semantics as the board view's `context.draw` clipping — so
    /// the pixels shown are exactly the pixels the view shows.
    ///
    /// A degenerate or fully off-base placement returns `base` unchanged — the
    /// layer clips to the base, it never enlarges it.
    public func composited(over base: CGImage, transform: BoardTransform, scale: CGFloat) -> CGImage? {
        guard base.width > 0, base.height > 0 else { return nil }
        let view = viewRect(for: transform)
        // The clip is the TURNED shape's axis-aligned bounds: clipping to the
        // unrotated rect would cut the corners off a rotated capture
        // (image-frame-rotation S4).
        let clipView = rotation == 0 ? view : transform.rect(fromPage: displayBounds)
        guard !view.isNull, view.width.isFinite, view.height.isFinite else { return base }
        let full = CGRect(x: 0, y: 0, width: CGFloat(base.width), height: CGFloat(base.height))
        let scaledView = view.applying(CGAffineTransform(scaleX: scale, y: scale))
        let scaledClip = clipView.applying(CGAffineTransform(scaleX: scale, y: scale))
        let pixels = scaledClip.intersection(full)
        guard !pixels.isNull, !pixels.isEmpty else { return base }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: base.width,
                height: base.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.draw(base, in: full)
        // Bottom-left coordinates: flip both the clip and the draw rect.
        let flippedScaledView = CGRect(
            x: scaledView.minX,
            y: CGFloat(base.height) - scaledView.maxY,
            width: scaledView.width,
            height: scaledView.height
        )
        context.saveGState()
        context.clip(to: CGRect(
            x: pixels.minX,
            y: CGFloat(base.height) - pixels.maxY,
            width: pixels.width,
            height: pixels.height
        ))
        // A turned layer paints about its own centre. The bitmap runs
        // bottom-left, so the turn is negated to match the top-left page space
        // the angle is stored in (image-frame-rotation S4).
        if rotation != 0 {
            let centre = CGPoint(
                x: scaledView.midX,
                y: CGFloat(base.height) - scaledView.midY
            )
            context.translateBy(x: centre.x, y: centre.y)
            context.rotate(by: -rotation)
            context.translateBy(x: -centre.x, y: -centre.y)
        }
        // Scale comes from the FULL scaled rect — the squeeze would show
        // pixels the view never showed.
        context.draw(image, in: flippedScaledView)
        context.restoreGState()
        return context.makeImage()
    }

    /// Composites a page's WHOLE image stack over `base`, in paste order: the
    /// earliest layer first, the newest last — the same order the board's
    /// view paints them, so the topmost layer covers exactly where it covers
    /// on screen. An empty stack returns `base` unchanged; the first failure
    /// (a nil base or a failed context) fails the whole composition. This is
    /// what the board capture's page composition and a blur mark's
    /// beneath-image both run their page's stack through; a single layer is
    /// just `[layer]`.
    public static func composited(
        _ images: [BoardImage], over base: CGImage, transform: BoardTransform, scale: CGFloat
    ) -> CGImage? {
        guard base.width > 0, base.height > 0 else { return nil }
        var current = base
        for layer in images {
            guard let next = layer.composited(over: current, transform: transform, scale: scale)
            else { return nil }
            current = next
        }
        return current
    }
}

/// Where an image layer's pixels came from (S3): the durable identity the
/// archive carries INSTEAD of pixels, so the archive stays one small JSON
/// blob while the pixels stay where they have always been. Two things are a
/// source and nothing else is: a capture's file name inside the persisted
/// capture history — resolved through `CaptureHistoryStore.image(for:)` —
/// and a file dropped from Finder, kept by its own path. A layer that has
/// neither (⌘V of a clipboard image that came from nowhere) has no source
/// and cannot survive the quit (S6).
public enum BoardImageSource: Codable, Equatable, Sendable {
    /// The persisted capture history's own file name, inside its
    /// `captures/` folder.
    case captureHistory(fileName: String)
    /// A file dropped from Finder (or pasted from a file URL): the path the
    /// file itself names.
    case file(path: String)
}

/// Where a picked capture-history item goes (T2b/S2): into the open
/// whiteboard as the current page's image layer, or to the clipboard the way
/// a pick always behaved when no board is open. The pure decision the panel's
/// pick seam routes through, kept out of the window order so it can be tested
/// as a unit.
public enum HistoryPickDestination: Equatable, Sendable {
    case whiteboardPage
    case clipboard

    /// The board takes the pick only while it is open AND the board actually
    /// has a view to paste into — while the board is being rebuilt no canvas
    /// exists, and the pick falls back to the clipboard instead of being
    /// silently dropped.
    public static func destination(isBoardActive: Bool, hasBoardView: Bool) -> HistoryPickDestination {
        isBoardActive && hasBoardView ? .whiteboardPage : .clipboard
    }

    public static func destination(isBoardActive: Bool) -> HistoryPickDestination {
        destination(isBoardActive: isBoardActive, hasBoardView: true)
    }
}

