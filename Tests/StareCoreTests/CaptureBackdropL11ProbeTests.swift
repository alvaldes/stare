import XCTest
import CoreGraphics
@testable import StareCore

/// L11 probe (temporary, removed after measurement): the shadow halo's
/// actual pixels below the capture — where the dark band starts, peaks and
/// ends — at the shipped geometry (distance 6, diffusion 12) and the owner's
/// long-distance look (32/12, 32/24), over white, gradient and nothing.
final class CaptureBackdropL11ProbeTests: XCTestCase {

    private func raster(_ image: CGImage) -> (bytes: [UInt8], width: Int, height: Int) {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (bytes, image.width, image.height)
    }

    /// A 200×120 solid blue capture (the halo then sits on every side).
    private var capture: CGImage {
        let width = 200, height = 120
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                bytes[i] = 20; bytes[i + 1] = 90; bytes[i + 2] = 220; bytes[i + 3] = 255
            }
        }
        return CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!.makeImage()!
    }

    private func style(_ background: CaptureBackdropBackground, distance: Double, diffusion: Double)
        -> CaptureBackdropStyle {
        var style = CaptureBackdropStyle()
        style.background = background
        style.padding = 0
        style.cornerRadius = 0
        style.shadowStrength = 1
        style.shadowAngle = 180
        style.shadowDistance = distance
        style.shadowDiffusion = diffusion
        return style
    }

    private func darkening(_ data: (bytes: [UInt8], width: Int, height: Int), x: Int, y: Int) -> Int {
        let i = (y * data.width + x) * 4
        let minChannel = min(data.bytes[i], data.bytes[i + 1], data.bytes[i + 2])
        return 255 - Int(minChannel)
    }

    /// The band BELOW the capture's bottom edge (pushed side, running from
    /// the edge outward), the bands LEFT and RIGHT (at the capture's middle
    /// row, running outward), and ABOVE (the halo's far side), all at the
    /// capture's centre column: 255 minus the minimum channel.
    private func darkeningProfile(_ composed: CGImage, captureRect: CGRect) -> String {
        let data = raster(composed)
        let rectTop = Int(CGFloat(composed.height) - captureRect.maxY)
        let rectBottom = Int(CGFloat(composed.height) - captureRect.minY)
        let rectLeft = Int(captureRect.minX)
        let rectRight = Int(captureRect.maxX)
        let x = Int(captureRect.midX)
        var below: [String] = []
        for d in [0, 1, 2, 3, 4, 6, 8, 10, 14, 18, 22, 26, 30, 32, 34, 36, 40, 44, 48] {
            let y = min(rectBottom + d, data.height - 1)
            below.append("\(d):\(darkening(data, x: x, y: y))")
        }
        var left: [String] = [], right: [String] = []
        for d in [0, 1, 2, 4, 8, 16, 32, 44] {
            left.append("\(d):\(darkening(data, x: max(rectLeft - d, 0), y: Int((rectTop + rectBottom) / 2)))")
            right.append("\(d):\(darkening(data, x: min(rectRight + d, data.width - 1), y: Int((rectTop + rectBottom) / 2)))")
        }
        var above: [String] = []
        for d in [1, 2, 4, 8, 16, 32] {
            let y = max(rectTop - d, 0)
            above.append("\(d):\(darkening(data, x: x, y: y))")
        }
        return "below: " + below.joined(separator: " ")
             + " | left: " + left.joined(separator: " ")
             + " | right: " + right.joined(separator: " ")
             + " | above: " + above.joined(separator: " ")
    }

    private func rectOf(_ composed: CGImage, _ layout: CaptureBackdropLayout) -> CGRect {
        let scale = CGFloat(composed.width) / layout.canvas.width
        return CGRect(
            x: CGFloat(layout.imageRect.minX) * scale,
            y: CGFloat(layout.imageRect.minY) * scale,
            width: CGFloat(layout.imageRect.width) * scale,
            height: CGFloat(layout.imageRect.height) * scale)
    }

    func testProbeTheHalosReachPerBackground() throws {
        let captureImage = capture
        let bgs: [(String, CaptureBackdropBackground)] = [
            ("white", CaptureBackdropBackground(kind: .plainColour, index: 1)),
            ("gradient", CaptureBackdropBackground(kind: .gradient, index: 1)),
            ("none", .none),
        ]
        for (bgName, bg) in bgs {
            for (distance, diffusion) in [(6.0, 12.0), (32.0, 12.0), (32.0, 24.0)] {
                let styleSnapshot = style(bg, distance: distance, diffusion: diffusion)
                let layout = CaptureBackdrop.layout(
                    for: CGSize(width: captureImage.width, height: captureImage.height),
                    style: styleSnapshot)
                let composed = try XCTUnwrap(
                    CaptureBackdrop.composed(captureImage, style: styleSnapshot))
                print(
                    "[L11] bg=\(bgName) dist=\(distance) diff=\(diffusion) canvas=\(composed.width)x\(composed.height) capRect=\(layout.imageRect) —",
                    darkeningProfile(composed, captureRect: rectOf(composed, layout)))
            }
        }
        // The bent (preview) context at 0.5: the same look, smaller canvas.
        let previewStyle = style(
            CaptureBackdropBackground(kind: .plainColour, index: 1),
            distance: 32, diffusion: 12)
        let previewLayout = CaptureBackdrop.layout(
            for: CGSize(width: captureImage.width, height: captureImage.height), style: previewStyle)
        let preview = try XCTUnwrap(
            CaptureBackdrop.composed(captureImage, style: previewStyle, scale: 0.5))
        print("[L11] PREVIEW-0.5 white dist=32 diff=12 canvas=\(preview.width)x\(preview.height) capRect=\(rectOf(preview, previewLayout)) —",
              darkeningProfile(preview, captureRect: rectOf(preview, previewLayout)))
        XCTFail("probe complete — numbers printed above")
    }
}
