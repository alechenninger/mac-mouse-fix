import Cocoa
import Carbon.HIToolbox

/// Stored inside a single Hold mapping. Each button can have its own wheel.
struct RadialMenu {
    static let count = 8
    var items: [RadialItem]

    init(windowTiling: Bool = RadialPreset.fill.isAvailable) {
        let defaults: [RadialPreset] = [
            windowTiling ? .fill : .missionControl, .fullScreen,
            windowTiling ? .tileRight : .rightSpace, .nextTab,
            .minimize, .previousTab,
            windowTiling ? .tileLeft : .leftSpace, .closeTab
        ]
        items = defaults.map(RadialItem.preset)
    }

    init(effect: NSDictionary) {
        // Keep the position of a missing or unknown item empty. Shifting adjacent
        // actions to fill gaps could put Close Tab under the wrong gesture.
        let stored = effect["items"] as? [Any] ?? []
        items = (0..<Self.count).map { index in
            guard index < stored.count, let item = stored[index] as? NSDictionary else { return .preset(.none) }
            return RadialItem(stored: item)
        }
    }

    var effect: NSDictionary {
        [kMFActionDictKeyType: kMFActionDictTypeRadialMenu, "items": items.map(\.stored)]
    }
}

enum RadialItem: Equatable {
    case preset(RadialPreset)
    case shortcut(keyCode: UInt16, flags: UInt64, display: String, name: String)
    case systemKey(type: UInt32, flags: UInt64, display: String, name: String)

    fileprivate init(stored: NSDictionary) {
        if let id = stored["preset"] as? String {
            self = .preset(RadialPreset(rawValue: id) ?? .none)
        } else if let flags = stored["flags"] as? UInt64, let display = stored["display"] as? String {
            let name = stored["name"] as? String ?? ""
            if let code = stored["keycode"] as? UInt16 {
                self = .shortcut(keyCode: code, flags: flags, display: display, name: name)
            } else if let type = stored["systemEventType"] as? UInt32 {
                self = .systemKey(type: type, flags: flags, display: display, name: name)
            } else {
                self = .preset(.none)
            }
        } else {
            self = .preset(.none)
        }
    }

    var title: String {
        switch self {
        case .preset(let preset): return preset.title
        case .shortcut(_, _, _, let name), .systemKey(_, _, _, let name):
            return name.isEmpty ? MFLocalizedString("radial-menu.shortcut", comment: "Unnamed radial menu shortcut") : name
        }
    }

    var customName: String {
        switch self {
        case .preset: return ""
        case .shortcut(_, _, _, let name), .systemKey(_, _, _, let name): return name
        }
    }

    func named(_ name: String) -> Self {
        switch self {
        case .preset: return self
        case .shortcut(let code, let flags, let display, _):
            return .shortcut(keyCode: code, flags: flags, display: display, name: name)
        case .systemKey(let type, let flags, let display, _):
            return .systemKey(type: type, flags: flags, display: display, name: name)
        }
    }

    var symbol: String {
        switch self {
        case .preset(let preset): return preset.symbol
        case .shortcut: return "command"
        case .systemKey: return "keyboard"
        }
    }

    var shortcut: String? {
        switch self {
        case .preset(let preset): return preset.keystroke?.display
        case .shortcut(_, _, let display, _), .systemKey(_, _, let display, _): return display
        }
    }

    /// Translate only the selected item into the helper's normal one-shot action format.
    var action: NSDictionary? {
        switch self {
        case .preset(let preset): return preset.action
        case .shortcut(let code, let flags, _, _):
            return Self.keyboardAction(code, flags: flags)
        case .systemKey(let type, let flags, _, _):
            return [kMFActionDictKeyType: kMFActionDictTypeSystemDefinedEvent,
                    kMFActionDictKeySystemDefinedEventVariantType: type,
                    kMFActionDictKeySystemDefinedEventVariantModifierFlags: flags]
        }
    }

    fileprivate var stored: NSDictionary {
        switch self {
        case .preset(let preset): return ["preset": preset.rawValue]
        case .shortcut(let code, let flags, let display, let name):
            return ["keycode": code, "flags": flags, "display": display, "name": name]
        case .systemKey(let type, let flags, let display, let name):
            return ["systemEventType": type, "flags": flags, "display": display, "name": name]
        }
    }

    fileprivate static func keyboardAction(_ code: UInt16, flags: UInt64) -> NSDictionary {
        [kMFActionDictKeyType: kMFActionDictTypeKeyboardShortcut,
         kMFActionDictKeyKeyboardShortcutVariantKeycode: code,
         kMFActionDictKeyKeyboardShortcutVariantModifierFlags: flags]
    }
}

/// Only the stable identifier is persisted, so built-in labels follow the current language.
enum RadialPreset: String, CaseIterable {
    case fill, tileLeft, tileRight, center, restore, fullScreen, minimize, closeWindow
    case previousTab, nextTab, newTab, closeTab, reopenTab
    case missionControl, appExpose, desktop, leftSpace, rightSpace
    case none

    var isAvailable: Bool {
        if #available(macOS 15, *) { return true }
        switch self {
        case .fill, .tileLeft, .tileRight, .center, .restore: return false
        default: return true
        }
    }

    var title: String {
        switch self {
        case .fill: return MFLocalizedString("radial-menu.preset.fill-window", comment: "Expand the window to fill the desktop")
        case .tileLeft: return MFLocalizedString("radial-menu.preset.tile-left", comment: "Move the window to the left half")
        case .tileRight: return MFLocalizedString("radial-menu.preset.tile-right", comment: "Move the window to the right half")
        case .center: return MFLocalizedString("radial-menu.preset.center-window", comment: "")
        case .restore: return MFLocalizedString("radial-menu.preset.previous-size", comment: "Return the window to its previous size")
        case .fullScreen: return MFLocalizedString("radial-menu.preset.full-screen", comment: "Toggle full screen")
        case .minimize: return MFLocalizedString("radial-menu.preset.minimize", comment: "")
        case .closeWindow: return MFLocalizedString("radial-menu.preset.close-window", comment: "")
        case .previousTab: return MFLocalizedString("radial-menu.preset.previous-tab", comment: "")
        case .nextTab: return MFLocalizedString("radial-menu.preset.next-tab", comment: "")
        case .newTab: return MFLocalizedString("radial-menu.preset.new-tab", comment: "")
        case .closeTab: return MFLocalizedString("radial-menu.preset.close-tab", comment: "")
        case .reopenTab: return MFLocalizedString("radial-menu.preset.reopen-tab", comment: "")
        case .missionControl: return MFLocalizedString("effect.mission-control", comment: "")
        case .appExpose: return MFLocalizedString("effect.app-expose", comment: "")
        case .desktop: return MFLocalizedString("effect.desktop", comment: "")
        case .leftSpace: return MFLocalizedString("effect.left-space", comment: "")
        case .rightSpace: return MFLocalizedString("effect.right-space", comment: "")
        case .none: return MFLocalizedString("radial-menu.preset.no-action", comment: "")
        }
    }

    var symbol: String {
        switch self {
        case .fill: return "arrow.up.left.and.arrow.down.right"
        case .tileLeft: return "rectangle.lefthalf.filled"
        case .tileRight: return "rectangle.righthalf.filled"
        case .center: return "rectangle.center.inset.filled"
        case .restore: return "arrow.uturn.backward"
        case .fullScreen: return "arrow.up.left.and.arrow.down.right.square"
        case .minimize: return "minus.circle"
        case .closeWindow: return "xmark.rectangle"
        case .previousTab: return "chevron.backward.square"
        case .nextTab: return "chevron.forward.square"
        case .newTab: return "plus.square"
        case .closeTab: return "xmark.circle"
        case .reopenTab: return "arrow.counterclockwise"
        case .missionControl: return "rectangle.3.group"
        case .appExpose: return "macwindow.on.rectangle"
        case .desktop: return "desktopcomputer"
        case .leftSpace: return "arrow.left.to.line"
        case .rightSpace: return "arrow.right.to.line"
        case .none: return "circle.dotted"
        }
    }

    fileprivate var keystroke: (code: Int, flags: CGEventFlags, display: String)? {
        switch self {
        case .fill: return (kVK_ANSI_F, [.maskSecondaryFn, .maskControl], "fn ⌃F")
        case .tileLeft: return (kVK_LeftArrow, [.maskSecondaryFn, .maskControl], "fn ⌃←")
        case .tileRight: return (kVK_RightArrow, [.maskSecondaryFn, .maskControl], "fn ⌃→")
        case .center: return (kVK_ANSI_C, [.maskSecondaryFn, .maskControl], "fn ⌃C")
        case .restore: return (kVK_ANSI_R, [.maskSecondaryFn, .maskControl], "fn ⌃R")
        case .fullScreen: return (kVK_ANSI_F, [.maskControl, .maskCommand], "⌃⌘F")
        case .minimize: return (kVK_ANSI_M, .maskCommand, "⌘M")
        case .closeWindow: return (kVK_ANSI_W, [.maskShift, .maskCommand], "⇧⌘W")
        case .previousTab: return (kVK_ANSI_LeftBracket, [.maskShift, .maskCommand], "⇧⌘[")
        case .nextTab: return (kVK_ANSI_RightBracket, [.maskShift, .maskCommand], "⇧⌘]")
        case .newTab: return (kVK_ANSI_T, .maskCommand, "⌘T")
        case .closeTab: return (kVK_ANSI_W, .maskCommand, "⌘W")
        case .reopenTab: return (kVK_ANSI_T, [.maskShift, .maskCommand], "⇧⌘T")
        default: return nil
        }
    }

    fileprivate var action: NSDictionary? {
        guard isAvailable else { return nil }
        if let keystroke {
            return RadialItem.keyboardAction(UInt16(keystroke.code), flags: keystroke.flags.rawValue)
        }
        let key: MFSymbolicHotkey
        switch self {
        case .missionControl: key = kMFSHMissionControl
        case .appExpose: key = kMFSHAppExpose
        case .desktop: key = kMFSHShowDesktop
        case .leftSpace: key = kMFSHMoveLeftASpace
        case .rightSpace: key = kMFSHMoveRightASpace
        default: return nil
        }
        return [kMFActionDictKeyType: kMFActionDictTypeSymbolicHotkey, kMFActionDictKeyGenericVariant: key.rawValue]
    }
}
