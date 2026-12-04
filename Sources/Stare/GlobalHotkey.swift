import AppKit
import Carbon.HIToolbox
import StareCore

/// Registry behind the single Carbon event handler. It lives at file scope so
/// the C function pointer below captures nothing.
private enum HotkeyRegistry {
    static var actions: [UInt32: () -> Void] = [:]
    /// The action behind each id, for the diagnostic line only: a report that
    /// "the shortcut does nothing" has to separate "the system never delivered
    /// it" from "the handler ran and the route did nothing", and the id alone
    /// says neither.
    static var labels: [UInt32: String] = [:]
    static var nextID: UInt32 = 1
    static var installedHandler: EventHandlerRef?
    static let signature: OSType = 0x5354_4152 // 'STAR'
}

/// Registers the global drawing shortcut. `RegisterEventHotKey` is system-wide
/// and needs no Accessibility or Input Monitoring permission, which is what
/// keeps drawing permission-free.
final class GlobalHotkey {
    private var reference: EventHotKeyRef?
    private let id: UInt32

    /// Convenience for the persisted bindings (T9/S6): maps a
    /// `HotkeyBinding`'s physical key and modifier set onto the Carbon
    /// registration below.
    convenience init?(binding: HotkeyBinding, action: @escaping () -> Void) {
        self.init(
            keyCode: binding.key.keyCode,
            carbonModifiers: binding.modifiers.carbonFlags,
            action: action
        )
    }

    init?(
        keyCode: UInt32,
        carbonModifiers: UInt32,
        label: String? = nil,
        action: @escaping () -> Void
    ) {
        guard Self.installSharedHandlerIfNeeded() else { return nil }

        let id = HotkeyRegistry.nextID
        HotkeyRegistry.nextID += 1
        self.id = id
        HotkeyRegistry.actions[id] = action
        if let label { HotkeyRegistry.labels[id] = label }

        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: HotkeyRegistry.signature, id: id)
        let status = RegisterEventHotKey(
            keyCode,
            carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &reference
        )

        guard status == noErr, let reference else {
            HotkeyRegistry.actions[id] = nil
            HotkeyRegistry.labels[id] = nil
            Diag.log("hotkey refused keyCode=\(keyCode) modifiers=\(carbonModifiers) label=\(label ?? "-") status=\(status)")
            return nil
        }
        self.reference = reference
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        HotkeyRegistry.actions[id] = nil
        HotkeyRegistry.labels[id] = nil
    }

    private static func installSharedHandlerIfNeeded() -> Bool {
        if HotkeyRegistry.installedHandler != nil { return true }

        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }

                var hotKeyID = EventHotKeyID()
                let parameterStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard parameterStatus == noErr,
                      let action = HotkeyRegistry.actions[hotKeyID.id] else {
                    Diag.log("hotkey pressed id=\(hotKeyID.id) unmapped status=\(parameterStatus)")
                    return OSStatus(eventNotHandledErr)
                }

                Diag.log("hotkey pressed id=\(hotKeyID.id) action=\(HotkeyRegistry.labels[hotKeyID.id] ?? "-")")
                DispatchQueue.main.async(execute: action)
                return noErr
            },
            1,
            &spec,
            nil,
            &HotkeyRegistry.installedHandler
        )
        return status == noErr
    }
}

/// A refused global-hotkey registration (T9/S6), reported to the Settings
/// pane so the refusal is visible instead of silent: the system rejected the
/// binding — usually because another app owns it — and the previous binding
/// stayed registered. Runtime state, never persisted.
struct HotkeyRejection: Equatable {
    let action: HotkeyAction
    /// The binding the system refused.
    let binding: HotkeyBinding
}

/// The one place a recording suspends the app's live global registrations
/// (T3/S5). A registered combination is consumed by the system before the
/// recorder's first responder sees the keyDown — which is why the action
/// fired instead of the binding being recorded — so while a keycap records,
/// the app's own registrations go away and come back on capture or cancel.
///
/// `ShortcutRecording` (HotkeyManager.swift) drives `suspend`/`restore` at
/// every recording edge, through the seams the AppDelegate installs at
/// launch onto its own `GlobalHotkeyManager`. The counting keeps the
/// lifecycle balanced for the recorders that replace a waiting recording
/// without cancelling it (a second keycap tap while one waits changes the
/// action in place). Main-actor: every caller already is.
@MainActor
enum GlobalHotkeySuspension {
    private static var suspendHook: (() -> Void)?
    private static var restoreHook: (() -> Void)?
    /// How many recordings are waiting across the app's recorders. The
    /// registrations stand down exactly while this is above zero.
    private static var depth = 0

    /// Wires the hub to the app's live manager. Called once at launch; the
    /// suspend and restore bodies must be idempotent (the manager's are).
    static func install(suspend: @escaping () -> Void, restore: @escaping () -> Void) {
        suspendHook = suspend
        restoreHook = restore
        depth = 0
    }

    /// DEBUG only, for the tests that install their own seams and leave the
    /// hub unset again on the way out.
    #if DEBUG
    static func reset() {
        suspendHook = nil
        restoreHook = nil
        depth = 0
    }
    #endif

    /// Whether any recording currently holds the registrations down.
    static var isSuspended: Bool { depth > 0 }

    /// One recording entered. A recording that replaces a waiting one
    /// (start over start) does not deepen the hold.
    static func suspend() {
        depth += 1
        if depth == 1 { suspendHook?() }
    }

    /// One recording left — capture, refusal, esc or the pane going away.
    static func restore() {
        guard depth > 0 else { return }
        depth -= 1
        if depth == 0 { restoreHook?() }
    }
}

/// Registers the four global hotkeys from the live `HotkeyBindings` (T9/S6).
/// The invariant it holds: for every action there is at most one registration
/// live, and a failed re-registration never drops the previous one — the old
/// hotkey stays armed, so a refused shortcut keeps the app's previous
/// binding working instead of leaving the action unreachable.
final class GlobalHotkeyManager {
    /// One live registration: the Carbon hotkey, the binding it answers to,
    /// and the handler it fires — the handler is kept so a suspension can
    /// restore every registration with the very closure it had (T3/S5).
    private struct LiveBinding {
        let hotkey: GlobalHotkey
        let binding: HotkeyBinding
        let handler: () -> Void
    }

    private var registered: [HotkeyAction: LiveBinding] = [:]
    /// The bindings held down while a keycap records (T3/S5): binding and
    /// handler only — the `GlobalHotkey` itself is NOT kept here, so it
    /// deinits and unregisters its Carbon registration the moment the maps
    /// swap, which is what releases the combination for the recorder.
    private var suspended: [HotkeyAction: (binding: HotkeyBinding, handler: () -> Void)] = [:]

    /// The bindings actually registered right now, as the system sees them.
    var registeredBindings: [HotkeyAction: HotkeyBinding] {
        registered.mapValues(\.binding)
    }

    /// Registers (or re-registers) `action` with `binding`. A binding that is
    /// already registered is left alone — the handler is not replaced, so a
    /// no-op refresh cannot double-fire. A new binding is registered before
    /// the old one is released, and only a successful registration replaces
    /// it: a failure keeps the previous binding live.
    @discardableResult
    func apply(_ binding: HotkeyBinding, to action: HotkeyAction, handler: @escaping () -> Void) -> Bool {
        if let current = registered[action], current.binding == binding { return true }
        guard binding.isValid,
              let hotkey = GlobalHotkey(
                  keyCode: binding.key.keyCode,
                  carbonModifiers: binding.modifiers.carbonFlags,
                  label: action.rawValue,
                  action: handler
              )
        else {
            return false
        }
        registered[action] = LiveBinding(hotkey: hotkey, binding: binding, handler: handler)
        // The previous GlobalHotkey is released here; its deinit unregisters
        // it and removes its handler entry, so nothing leaks or double-fires.
        return true
    }

    /// Applies every action's binding; the per-action outcome is the report
    /// the caller surfaces. Each action is registered independently, so one
    /// refusal leaves the other three working.
    func applyAll(_ bindings: HotkeyBindings, handlers: [HotkeyAction: () -> Void]) -> [HotkeyAction: Bool] {
        var outcomes: [HotkeyAction: Bool] = [:]
        for action in HotkeyAction.allCases {
            outcomes[action] = apply(bindings[action], to: action, handler: handlers[action] ?? {})
        }
        return outcomes
    }

    /// Releases every live registration at once (T3/S5): while a keycap
    /// records, a combination the app already owns must reach the recorder
    /// instead of firing its action, and a registered binding is consumed by
    /// the system before any first responder would see it. The registrations
    /// move aside untouched — the same `GlobalHotkey`s, handlers and
    /// bindings — and the live map empties, which is what releases Carbon's
    /// grip on the combinations.
    ///
    /// Idempotent on purpose: the recording lifecycle holds the depth
    /// (`GlobalHotkeySuspension`), and a second suspend while one is live is
    /// a no-op here.
    func suspendAll() {
        guard suspended.isEmpty else { return }
        // Only the binding and its handler travel; the `GlobalHotkey`s drop
        // with the live map and their deinits unregister the Carbon
        // registrations — keeping the instances would keep the combinations
        // registered, and a restore would then register a duplicate.
        suspended = registered.mapValues { ($0.binding, $0.handler) }
        registered = [:]
        Diag.log("hotkeys suspended count=\(suspended.count)")
    }

    /// Puts back exactly what `suspendAll` held aside (T3/S5): every action
    /// re-registered with the same binding and the same handler closure it
    /// had, so on capture and on cancel — including a refusal and a
    /// recording ended by the pane going away — the previous registrations
    /// work as if nothing had happened. A restore the system refuses is
    /// reported and dropped, the one case the safety invariant cannot cover.
    func restoreAll() {
        let restoring = suspended
        suspended = [:]
        for (action, live) in restoring {
            guard let hotkey = GlobalHotkey(
                keyCode: live.binding.key.keyCode,
                carbonModifiers: live.binding.modifiers.carbonFlags,
                label: action.rawValue,
                action: live.handler
            ) else {
                Diag.log("hotkey restore refused action=\(action.rawValue) binding=\(live.binding.displayTitle)")
                continue
            }
            registered[action] = LiveBinding(hotkey: hotkey, binding: live.binding, handler: live.handler)
        }
        Diag.log("hotkeys restored count=\(registered.count) of \(restoring.count)")
    }
}

