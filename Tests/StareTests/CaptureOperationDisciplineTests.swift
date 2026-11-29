import AppKit
import XCTest

@testable import Stare
import StareCore

// T11 (B11): the operation discipline against the REAL type —
// `OneSnapshotCapture`: ONE shareable-content snapshot per operation, ONE
// screenshot per display, pixels reused on repeat asks, failures never cached
// as pixels, permission refused before any machinery.
//
// Deliberately NOT a @MainActor suite: nothing here touches the app
// controller, and a MainActor test would make the operation's injected
// closures MainActor-affine — the detached capture task would await the main
// actor, the thread the capture's own semaphore parks, and hang on the first
// ask (measured here, not assumed). The production operation is nonisolated;
// the discipline is measured the same way it ships.
final class CaptureOperationDisciplineTests: XCTestCase {
    func testOneOperationTakesTheShareableContentSnapshotOnceForEveryDisplayItTouches() {
        var enumerations = 0
        var snapshotsSeen: [CGDirectDisplayID: Int] = [:]
        var shots: [CGDirectDisplayID: Int] = [:]
        let operation = OneSnapshotCapture<Int>(
            hasPermission: { true },
            enumerate: {
                enumerations += 1
                return enumerations
            },
            shoot: { displayID, snapshot in
                snapshotsSeen[displayID] = snapshot
                shots[displayID, default: 0] += 1
                return probeImage(colour: .firstShot)
            })

        _ = try? operation.captureDisplay(11)
        _ = try? operation.captureDisplay(22)

        XCTAssertEqual(enumerations, 1, "ONE snapshot per operation — no second enumeration")
        XCTAssertEqual(
            snapshotsSeen[11], snapshotsSeen[22],
            "every display of the operation reads the SAME snapshot")
        XCTAssertEqual(shots, [11: 1, 22: 1], "one screenshot per display")
    }

    func testARepeatAskOfTheSameDisplayReturnsTheSamePixelsWithoutAnotherShot() {
        var enumerations = 0
        var shots = 0
        let operation = OneSnapshotCapture<Int>(
            hasPermission: { true },
            enumerate: { enumerations += 1; return enumerations },
            shoot: { _, _ in
                shots += 1
                return probeImage(colour: .firstShot)
            })

        let pixels = try! operation.captureDisplay(33)
        let again = try! operation.captureDisplay(33)

        XCTAssertTrue(pixels === again, "the repeat ask returns the VERY pixels, not a copy")
        XCTAssertEqual(shots, 1, "one screenshot — the operation photographs its display once")
        XCTAssertEqual(enumerations, 1)
    }

    func testAFailedShotCachesNothingAndReworkStillSharesTheSnapshot() {
        var enumerations = 0
        var attempts = 0
        let operation = OneSnapshotCapture<Int>(
            hasPermission: { true },
            enumerate: { enumerations += 1; return enumerations },
            shoot: { _, _ in
                attempts += 1
                if attempts == 1 {
                    throw CaptureError.displayUnavailable
                }
                return probeImage(colour: .secondShot)
            })

        XCTAssertThrowsError(try operation.captureDisplay(44), "the failure raises")

        XCTAssertNoThrow(try operation.captureDisplay(44), "the retry is the next ask's answer")
        XCTAssertEqual(attempts, 2, "a failed shot is retried, not cached as failure")
        XCTAssertEqual(enumerations, 1, "the retry reuses the operation's ONE snapshot")
    }

    func testAFailedEnumerationIsRetakenByTheNextAsk() {
        var enumerations = 0
        let operation = OneSnapshotCapture<Int>(
            hasPermission: { true },
            enumerate: {
                enumerations += 1
                if enumerations == 1 {
                    throw CaptureError.displayUnavailable
                }
                return enumerations
            },
            shoot: { _, _ in probeImage(colour: .firstShot) })

        XCTAssertThrowsError(
            try operation.captureDisplay(55), "the failing snapshot raises")
        XCTAssertNoThrow(
            try operation.captureDisplay(55), "the next ask re-takes the snapshot")
        XCTAssertEqual(enumerations, 2, "a failed enumeration is neither stored nor kept")
    }

    func testThePermissionGateRunsBeforeAnySnapshot() {
        var enumerations = 0
        let operation = OneSnapshotCapture<Int>(
            hasPermission: { false },
            enumerate: { enumerations += 1; return enumerations },
            shoot: { _, _ in probeImage(colour: .firstShot) })

        XCTAssertThrowsError(try operation.captureDisplay(66)) { error in
            XCTAssertEqual(
                error as? CaptureError, CaptureError.permissionDenied,
                "the gate the plain capture always ran, run here too")
        }
        XCTAssertEqual(
            enumerations, 0,
            "a refused operation never touches the capture machinery at all")
    }

    func testANewOperationCarriesNothingFromThePreviousOne() {
        var enumerations = 0
        let makeOperation: () -> OneSnapshotCapture<Int> = {
            OneSnapshotCapture<Int>(
                hasPermission: { true },
                enumerate: { enumerations += 1; return enumerations },
                shoot: { _, _ in probeImage(colour: .firstShot) })
        }
        let first = makeOperation()
        _ = try! first.captureDisplay(77)
        let firstEnumeration = enumerations

        let second = makeOperation()
        _ = try! second.captureDisplay(77)

        XCTAssertEqual(
            enumerations, firstEnumeration + 1,
            "a fresh operation enumerates its OWN snapshot — a press never inherits " +
            "the pixels (or the content) of the press before it")
    }
}

/// The runner has no Screen Recording, so the discipline tests hand the
/// operation its own probe images; everything they assert is about the
/// operation's snapshot and shot counts, never about ScreenCaptureKit. A
/// FREE function, deliberately: a static or instance method of a @MainActor
/// class would make the detached capture task await the main actor — the
/// thread the capture's own semaphore parks — and hang every test.
func probeImage(colour: Colour) -> CGImage {
    let width = 16, height = 8
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(
        CGColor(srgbRed: colour.red, green: colour.green, blue: colour.blue, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// The probe colours the discipline tests name; the shot's colour is every
/// test's evidence, so the palette stays small and readable.
struct Colour: Equatable {
    let red, green, blue: CGFloat
    /// Every display's first shot of a press — the shot whose pixels the
    /// reuse must answer with.
    static let firstShot = Colour(red: 1, green: 0, blue: 0)
    static let secondShot = Colour(red: 0, green: 1, blue: 0)
    /// The route-counting fake's shot palette: a press's later photographs
    /// (its incorrect ones) name themselves by colour.
    static let thirdShot = Colour(red: 0, green: 0, blue: 1)
    static let fourthShot = Colour(red: 1, green: 1, blue: 0)
    static let all = [firstShot, secondShot, thirdShot, fourthShot]
}
