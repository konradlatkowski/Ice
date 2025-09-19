//
//  MenuBarSection.swift
//  Ice
//

import Cocoa

/// A unique identifier for a menu bar section configuration.
struct MenuBarSectionID: Hashable, Codable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }
}

extension MenuBarSectionID: ExpressibleByStringLiteral {
    init(stringLiteral value: StringLiteralType) {
        self.init(rawValue: value)
    }
}

extension MenuBarSectionID {
    static let visible: Self = "visible"
    static let hidden: Self = "hidden"
    static let alwaysHidden: Self = "alwaysHidden"
}

/// Metadata describing a menu bar section configuration.
struct MenuBarFolderConfiguration: Identifiable, Hashable, Codable {
    enum ControlItemKind: String, Codable {
        case iceIcon
        case hidden
        case alwaysHidden

        var controlItemIdentifier: ControlItem.Identifier {
            switch self {
            case .iceIcon: .iceIcon
            case .hidden: .hidden
            case .alwaysHidden: .alwaysHidden
            }
        }
    }

    let identifier: MenuBarSectionID
    let localizedTitle: String
    let controlItemKind: ControlItemKind
    let ordering: Int

    var id: MenuBarSectionID { identifier }

    var displayString: String { localizedTitle }

    var logString: String { "\(localizedTitle.lowercased()) section" }
}

extension MenuBarFolderConfiguration {
    static let legacyVisible = MenuBarFolderConfiguration(
        identifier: .visible,
        localizedTitle: "Visible",
        controlItemKind: .iceIcon,
        ordering: 0
    )

    static let legacyHidden = MenuBarFolderConfiguration(
        identifier: .hidden,
        localizedTitle: "Hidden",
        controlItemKind: .hidden,
        ordering: 1
    )

    static let legacyAlwaysHidden = MenuBarFolderConfiguration(
        identifier: .alwaysHidden,
        localizedTitle: "Always-Hidden",
        controlItemKind: .alwaysHidden,
        ordering: 2
    )

    static let legacyPresets: [MenuBarFolderConfiguration] = [
        .legacyVisible,
        .legacyHidden,
        .legacyAlwaysHidden,
    ]
}

/// A representation of a section in a menu bar.
@MainActor
final class MenuBarSection {
    /// Metadata describing the section.
    let configuration: MenuBarFolderConfiguration

    /// The control item that manages the section.
    let controlItem: ControlItem

    /// The shared app state.
    private weak var appState: AppState?

    /// A timer that manages rehiding the section.
    private var rehideTimer: Timer?

    /// An event monitor that handles starting the rehide timer when the mouse
    /// is outside of the menu bar.
    private var rehideMonitor: UniversalEventMonitor?

    /// A Boolean value that indicates whether the Ice Bar should be used.
    private var useIceBar: Bool {
        appState?.settingsManager.generalSettingsManager.useIceBar ?? false
    }

    /// A weak reference to the menu bar manager's Ice Bar panel.
    private weak var iceBarPanel: IceBarPanel? {
        appState?.menuBarManager.iceBarPanel
    }

    /// The best screen to show the Ice Bar on.
    private weak var screenForIceBar: NSScreen? {
        guard let appState else {
            return nil
        }
        if appState.isActiveSpaceFullscreen {
            return NSScreen.screenWithMouse ?? NSScreen.main
        } else {
            return NSScreen.main
        }
    }

    /// A Boolean value that indicates whether the section is hidden.
    var isHidden: Bool {
        if useIceBar {
            if controlItem.state == .showItems {
                return false
            }
            switch identifier {
            case .visible, .hidden:
                return iceBarPanel?.currentSection != .hidden
            case .alwaysHidden:
                return iceBarPanel?.currentSection != .alwaysHidden
            default:
                return controlItem.state == .hideItems
            }
        }
        switch identifier {
        case .visible, .hidden:
            if iceBarPanel?.currentSection == .hidden {
                return false
            }
            return controlItem.state == .hideItems
        case .alwaysHidden:
            if iceBarPanel?.currentSection == .alwaysHidden {
                return false
            }
            return controlItem.state == .hideItems
        default:
            return controlItem.state == .hideItems
        }
    }

    /// A Boolean value that indicates whether the section is enabled.
    var isEnabled: Bool {
        if identifier == .visible {
            // The visible section should always be enabled.
            return true
        }
        return controlItem.isAddedToMenuBar
    }

    /// The identifier for the section.
    var identifier: MenuBarSectionID { configuration.identifier }

    /// A localized title describing the section.
    var localizedTitle: String { configuration.localizedTitle }

    /// A string to use for displaying the section name.
    var displayString: String { configuration.displayString }

    /// A string to use for logging purposes.
    var logString: String { configuration.logString }

    /// Creates a section with the given configuration, control item, and app state.
    init(configuration: MenuBarFolderConfiguration, controlItem: ControlItem, appState: AppState) {
        self.configuration = configuration
        self.controlItem = controlItem
        self.appState = appState
    }

    /// Creates a section with the given configuration and app state.
    convenience init(configuration: MenuBarFolderConfiguration, appState: AppState) {
        let controlItem = ControlItem(
            identifier: configuration.controlItemKind.controlItemIdentifier,
            appState: appState
        )
        self.init(configuration: configuration, controlItem: controlItem, appState: appState)
    }

    /// Shows the section.
    func show() {
        guard
            let appState,
            isHidden
        else {
            return
        }
        guard controlItem.isAddedToMenuBar else {
            // The section is disabled.
            // TODO: Can we use isEnabled for this check?
            return
        }
        switch identifier {
        case .visible where useIceBar, .hidden where useIceBar:
            Task {
                if let screenForIceBar {
                    await iceBarPanel?.show(section: .hidden, on: screenForIceBar)
                }
                for section in appState.menuBarManager.sections {
                    section.controlItem.state = .hideItems
                }
            }
        case .alwaysHidden where useIceBar:
            Task {
                if let screenForIceBar {
                    await iceBarPanel?.show(section: .alwaysHidden, on: screenForIceBar)
                }
                for section in appState.menuBarManager.sections {
                    section.controlItem.state = .hideItems
                }
            }
        case .visible:
            iceBarPanel?.close()
            guard let hiddenSection = appState.menuBarManager.section(withID: .hidden) else {
                return
            }
            controlItem.state = .showItems
            hiddenSection.controlItem.state = .showItems
        case .hidden:
            iceBarPanel?.close()
            guard let visibleSection = appState.menuBarManager.section(withID: .visible) else {
                return
            }
            controlItem.state = .showItems
            visibleSection.controlItem.state = .showItems
        case .alwaysHidden:
            iceBarPanel?.close()
            guard
                let hiddenSection = appState.menuBarManager.section(withID: .hidden),
                let visibleSection = appState.menuBarManager.section(withID: .visible)
            else {
                return
            }
            controlItem.state = .showItems
            hiddenSection.controlItem.state = .showItems
            visibleSection.controlItem.state = .showItems
        default:
            iceBarPanel?.close()
            controlItem.state = .showItems
        }
        startRehideChecks()
    }

    /// Hides the section.
    func hide() {
        guard
            let appState,
            !isHidden
        else {
            return
        }
        iceBarPanel?.close()
        switch identifier {
        case _ where useIceBar:
            for section in appState.menuBarManager.sections {
                section.controlItem.state = .hideItems
            }
        case .visible:
            guard
                let hiddenSection = appState.menuBarManager.section(withID: .hidden),
                let alwaysHiddenSection = appState.menuBarManager.section(withID: .alwaysHidden)
            else {
                return
            }
            controlItem.state = .hideItems
            hiddenSection.controlItem.state = .hideItems
            alwaysHiddenSection.controlItem.state = .hideItems
        case .hidden:
            guard
                let visibleSection = appState.menuBarManager.section(withID: .visible),
                let alwaysHiddenSection = appState.menuBarManager.section(withID: .alwaysHidden)
            else {
                return
            }
            controlItem.state = .hideItems
            visibleSection.controlItem.state = .hideItems
            alwaysHiddenSection.controlItem.state = .hideItems
        case .alwaysHidden:
            controlItem.state = .hideItems
        default:
            controlItem.state = .hideItems
        }
        appState.allowShowOnHover()
        stopRehideChecks()
    }

    /// Toggles the visibility of the section.
    func toggle() {
        if isHidden {
            show()
        } else {
            hide()
        }
    }

    /// Starts running checks to determine when to rehide the section.
    private func startRehideChecks() {
        rehideTimer?.invalidate()
        rehideMonitor?.stop()

        guard
            let appState,
            appState.settingsManager.generalSettingsManager.autoRehide,
            case .timed = appState.settingsManager.generalSettingsManager.rehideStrategy
        else {
            return
        }

        rehideMonitor = UniversalEventMonitor(mask: .mouseMoved) { [weak self] event in
            guard
                let self,
                let screen = NSScreen.main
            else {
                return event
            }
            if NSEvent.mouseLocation.y < screen.visibleFrame.maxY {
                if rehideTimer == nil {
                    rehideTimer = .scheduledTimer(
                        withTimeInterval: appState.settingsManager.generalSettingsManager.rehideInterval,
                        repeats: false
                    ) { [weak self] _ in
                        guard
                            let self,
                            let screen = NSScreen.main
                        else {
                            return
                        }
                        if NSEvent.mouseLocation.y < screen.visibleFrame.maxY {
                            Task {
                                await self.hide()
                            }
                        } else {
                            Task {
                                await self.startRehideChecks()
                            }
                        }
                    }
                }
            } else {
                rehideTimer?.invalidate()
                rehideTimer = nil
            }
            return event
        }

        rehideMonitor?.start()
    }

    /// Stops running checks to determine when to rehide the section.
    private func stopRehideChecks() {
        rehideTimer?.invalidate()
        rehideMonitor?.stop()
        rehideTimer = nil
        rehideMonitor = nil
    }
}

// MARK: MenuBarSection: BindingExposable
extension MenuBarSection: BindingExposable { }

// MARK: - Logger
private extension Logger {
    static let menuBarSection = Logger(category: "MenuBarSection")
}
