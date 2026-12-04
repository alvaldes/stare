import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// T2/S2–S3: the sidebar header's What's new line, the General pane's Screen
/// Recording banner, and the General row's sidebar dot.
///
/// The assertions read behaviour, not rendering guesses: the URL the What's
/// new link opens is decided by a pure function over the update checker's own
/// status, the banner's presence is a rule over the permission state, and the
/// banner's effect on the pane and the dot's colour on the sidebar are
/// observed on real headless renders through the same seams the other
/// settings tests use.
@MainActor
final class SettingsSidebarIATests: XCTestCase {

    /// An in-memory `PreferenceStore`, so no probe touches the user's real
    /// preferences.
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    /// A permission client that answers without touching TCC.
    private final class StubClient: ScreenRecordingClient {
        var preflightAnswer = false
        var canCaptureAnswer = false
        func preflight() -> Bool { preflightAnswer }
        func request() -> Bool { preflightAnswer }
        func canCapture() -> Bool { canCaptureAnswer }
        func openPrivacySettings() {}
    }

    /// A model for a headless probe render: in-memory store, and an update
    /// schedule of `.never` so the Updates card's `onAppear` due-check never
    /// reaches the network.
    private static func makeProbeModel() throws -> PreferencesModel {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.updateSchedule = .never
        return model
    }

    /// The proven-granted and denied probes the renders compare.
    private static func grantedProbe() throws -> PermissionProbe {
        let client = grantedStubClient()
        let permission = ScreenRecordingPermission(client: client)
        permission.probe()
        let probe = PermissionProbe(permission: permission)
        XCTAssertEqual(probe.access, .granted, "fixture: the granted state is proven")
        return probe
    }

    private static func grantedStubClient() -> StubClient {
        let client = StubClient()
        client.preflightAnswer = true
        client.canCaptureAnswer = true
        return client
    }

    private static func deniedProbe() throws -> PermissionProbe {
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: StubClient()))
        XCTAssertEqual(probe.access, .denied, "fixture: the denied state is the fresh default")
        return probe
    }

    // MARK: - The What's new line (S2)

    /// The header link must open exactly the release notes the update checker
    /// already links to — `UpdateRelease.pageURL`, the page the Updates
    /// card's Download link opens. Before a check has named one, it opens the
    /// repository's own release page, derived from the feed it polls, and
    /// never a second invented address.
    func testTheWhatsNewLineOpensTheReleaseNotesTheUpdateCheckerLinksTo() {
        XCTAssertEqual(SettingsView.whatsNewLinkTitle, "What's new")

        let release = UpdateRelease(
            version: SemanticVersion(major: 9, minor: 0, patch: 0)!,
            pageURL: URL(string: "https://github.com/alvaldes/stare/releases/tag/v9.0.0")!,
            highlights: []
        )
        let checked = UpdateStatus(available: release, lastCheck: Date(), lastCheckFailed: false)
        XCTAssertEqual(
            SettingsView.whatsNewURL(for: checked), release.pageURL,
            "the What's new link reuses the very page the update checker links to, never a second release page"
        )

        let unchecked = UpdateStatus(available: nil, lastCheck: nil, lastCheckFailed: false)
        XCTAssertEqual(
            SettingsView.whatsNewURL(for: unchecked),
            SettingsView.releasesPageURL,
            "without a known newer release, the link opens the repository's release page"
        )
        XCTAssertEqual(
            SettingsView.releasesPageURL.absoluteString,
            "https://github.com/alvaldes/stare/releases/latest",
            "the fallback names the same repository GitHubUpdateFeed polls, not an invented address"
        )
    }

    // MARK: - The General pane's permission banner (S3)

    /// When Screen Recording is missing — off, or granted but pending a
    /// restart — the pane shows the banner; when the permission is proven,
    /// it does not. The banner's button says exactly what it opens, and the
    /// banner's one status line is the state's own word.
    func testTheBannerRuleAndCopy() {
        XCTAssertTrue(
            SettingsPermissionBanner.isNeeded(for: .denied),
            "Screen Recording off: the banner shows"
        )
        XCTAssertTrue(
            SettingsPermissionBanner.isNeeded(for: .grantedPendingRestart),
            "a pending-restart Stare cannot capture yet either — the banner shows"
        )
        XCTAssertFalse(
            SettingsPermissionBanner.isNeeded(for: .granted),
            "a proven Screen Recording draws no banner"
        )
        XCTAssertEqual(
            SettingsPermissionBanner.openSettingsButtonTitle,
            "Open System Settings…",
            "the banner's one button goes to the System Settings pane the grant lives in"
        )
        // owner pass round two, S14: the banner carries its own Refresh — the
        // real-capture probe stays in reach without scrolling to the
        // Permissions card.
        XCTAssertEqual(
            SettingsPermissionBanner.refreshButtonTitle,
            "Refresh",
            "the banner's state has its own proven path in reach")
        XCTAssertEqual(SettingsPermissionBanner.title, "Screen Recording is needed")
        XCTAssertEqual(
            SettingsPermissionBanner.message(for: .denied),
            "Stare needs Screen Recording to draw over the screen."
        )
        XCTAssertEqual(
            SettingsPermissionBanner.message(for: .grantedPendingRestart),
            "This Stare cannot capture yet — restart or refresh below."
        )
    }

    /// The removed Permissions pane's controls stay reachable in General
    /// (S12): the Screen Recording status row with its Refresh button, and
    /// the setup guide — pinned by the same constants the pane renders with.
    func testGeneralCarriesTheControlsTheRemovedPermissionPaneOwned() {
        XCTAssertEqual(GeneralPane.permissionsCardTitle, "Permissions")
        XCTAssertEqual(GeneralPane.refreshButtonTitle, "Refresh")
        XCTAssertEqual(GeneralPane.guideCardTitle, "Setup Guide")
        XCTAssertEqual(GeneralPane.guideRowTitle, "Show the guide again")
        XCTAssertEqual(GeneralPane.openGuideButtonTitle, "Open the Guide")
        XCTAssertEqual(
            GeneralPane.permissionDotLabel,
            "Screen Recording is needed",
            "the sidebar's General row names the reason it shows the dot"
        )
    }

    /// owner pass 2026-12-04, S2: the Setup Guide card is a development door —
    /// the General pane renders it only in a DEBUG build, so a shipped build
    /// never shows it while the guide itself and its memory route stay
    /// reachable in production. The suite runs in DEBUG, so the non-DEBUG half
    /// cannot be observed by running it: the wrap itself is pinned at the
    /// source, the way the shell's button seams are pinned.
    func testTheSetupGuideCardIsADevelopmentDoor() throws {
        #if DEBUG
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/Stare/SettingsView.swift"), encoding: .utf8)

        // The body's use of the card sits inside the flag.
        XCTAssertTrue(
            source.contains("#if DEBUG\n                setupGuideCard\n#endif"),
            "the General pane's setupGuideCard must render only through a DEBUG build flag"
        )

        // And the card's own property sits inside one too: above the property
        // definition, the nearest build flag must be an opened `#if DEBUG`,
        // not a closed `#endif`.
        let property = "private var setupGuideCard"
        let propertyIndex = try XCTUnwrap(
            source.range(of: property)?.lowerBound,
            "fixture: the General pane's setup guide card property lost its name"
        )
        let before = source[source.startIndex..<propertyIndex]
        let lastIfDebug = before.range(of: "#if DEBUG", options: .backwards)
        let lastEndif = before.range(of: "#endif", options: .backwards)
        let openWrap = try XCTUnwrap(
            lastIfDebug,
            "the setup guide card's property must sit inside `#if DEBUG`(owner pass 2026-12-04, S2)"
        )
        XCTAssertTrue(
            lastEndif.map { $0.lowerBound < openWrap.lowerBound } ?? true,
            "the setup guide card's property must sit inside `#if DEBUG`(owner pass 2026-12-04, S2)"
        )
        #else
        throw XCTSkip("the suite builds DEBUG; the release half is pinned by the source itself")
        #endif
    }

    /// The banner's height is observed, not reasoned: the same pane rendered
    /// headless with a proven permission and with a missing one — the missing
    /// one is one banner taller. This is the conditional in the real render
    /// path: an implementation that showed the banner always, or never,
    /// cannot satisfy it.
    func testTheBannerTopsThePaneOnlyWhileThePermissionIsMissing() throws {
        let grantedHeight = try Self.paneHeight(permission: try Self.grantedProbe())
        let deniedHeight = try Self.paneHeight(permission: try Self.deniedProbe())

        XCTAssertGreaterThan(
            deniedHeight - grantedHeight, 24,
            "the denied pane is a banner taller than the granted pane — the banner tops the pane only while the permission is missing"
        )
    }

    // MARK: - Renders

    /// The General pane rendered headless at the shell's own width, its
    /// intrinsic height read back after layout.
    private static func paneHeight(permission: PermissionProbe) throws -> CGFloat {
        let pane = SettingsView.pane(
            for: .general,
            width: 766,
            model: try makeProbeModel(),
            permission: permission
        )
        let hosting = NSHostingView(rootView: pane)
        let width = 766 + 2 * SettingsMetrics.panePadding
        hosting.frame = CGRect(origin: .zero, size: CGSize(width: width, height: 900))
        hosting.layoutSubtreeIfNeeded()
        let height = hosting.fittingSize.height
        XCTAssertGreaterThan(height, 0, "the pane laid out to nothing")
        return height
    }

    /// The General sidebar row shows an orange dot while Screen Recording is
    /// missing, and none once it is proven (S3). Observed on the real shell's
    /// pixels: the sidebar carries no other orange, so a hue scan of its
    /// column is a faithful read of whether the dot drew.
    func testTheGeneralSidebarRowShowsOrangeDotOnlyWhileThePermissionIsMissing() throws {
        let grantedScan = try Self.sidebarScan(permission: try Self.grantedProbe())
        XCTAssertEqual(
            Self.orangePixelCount(in: grantedScan), 0,
            "a proven permission draws no dot on the General row"
        )

        let deniedScan = try Self.sidebarScan(permission: try Self.deniedProbe())
        XCTAssertGreaterThanOrEqual(
            Self.orangePixelCount(in: deniedScan), 24,
            "while Screen Recording is missing, the General row carries the orange dot"
        )
    }

    /// The Settings shell rendered headless at its floor size, the sidebar's
    /// own pixels as a `PixelScan` (the shared helper the bar preview tests
    /// use).
    private static func sidebarScan(permission: PermissionProbe) throws -> PixelScan {
        let shell = SettingsView(
            model: try makeProbeModel(),
            permission: permission,
            minimumContentSize: SettingsWindowController.minimumContentSize
        )
        let hosting = NSHostingView(rootView: shell)
        let size = SettingsWindowController.minimumContentSize
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        let representation = try XCTUnwrap(
            hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
        )
        hosting.cacheDisplay(in: hosting.bounds, to: representation)

        let image = try XCTUnwrap(representation.cgImage)
        let width = image.width, height = image.height
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let buffer = try XCTUnwrap(context.data)
        let pointer = buffer.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let data = Array(UnsafeBufferPointer(start: pointer, count: width * height * 4))
        return PixelScan(
            scale: CGFloat(width) / size.width, width: width, height: height, data: data
        )
    }

    /// The count of orange pixels in the sidebar's own column (the leftmost
    /// `SettingsMetrics.sidebarWidth` points). The app mark, the texts and the
    /// controls carry no orange, so every orange pixel here is the General
    /// row's dot.
    private static func orangePixelCount(in scan: PixelScan) -> Int {
        let sidebar = Int(SettingsMetrics.sidebarWidth * scan.scale)
        var count = 0
        for y in 0..<scan.height {
            for x in 0..<min(sidebar, scan.width) {
                let rgb = scan.rgb(x: x, y: y)
                guard rgb.a > 128 else { continue }
                // System orange (255,149,0) with antialiasing slack.
                if Double(rgb.r) > 170, Double(rgb.r) > Double(rgb.g) * 1.15,
                    Double(rgb.r) > Double(rgb.b) * 2, Double(rgb.b) < 110
                {
                    count += 1
                }
            }
        }
        return count
    }
}
