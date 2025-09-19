//
//  SettingsManager.swift
//  Ice
//

import Combine

@MainActor
final class SettingsManager: ObservableObject {
    /// The manager for general settings.
    let generalSettingsManager: GeneralSettingsManager

    /// The manager for advanced settings.
    let advancedSettingsManager: AdvancedSettingsManager

    /// The manager for hotkey settings.
    let hotkeySettingsManager: HotkeySettingsManager

    /// The manager for menu bar folder settings.
    let menuBarFoldersSettingsManager: MenuBarFoldersSettingsManager

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// The shared app state.
    private(set) weak var appState: AppState?

    init(appState: AppState) {
        self.generalSettingsManager = GeneralSettingsManager(appState: appState)
        self.advancedSettingsManager = AdvancedSettingsManager(appState: appState)
        self.hotkeySettingsManager = HotkeySettingsManager(appState: appState)
        self.menuBarFoldersSettingsManager = MenuBarFoldersSettingsManager(appState: appState)
        self.appState = appState
    }

    func performSetup() {
        configureCancellables()
        generalSettingsManager.performSetup()
        advancedSettingsManager.performSetup()
        hotkeySettingsManager.performSetup()
        menuBarFoldersSettingsManager.performSetup()
    }

    private func configureCancellables() {
        var c = Set<AnyCancellable>()

        generalSettingsManager.objectWillChange
            .sink { [weak self] in
                self?.objectWillChange.send()
            }
            .store(in: &c)
        advancedSettingsManager.objectWillChange
            .sink { [weak self] in
                self?.objectWillChange.send()
            }
            .store(in: &c)
        hotkeySettingsManager.objectWillChange
            .sink { [weak self] in
                self?.objectWillChange.send()
            }
            .store(in: &c)
        menuBarFoldersSettingsManager.objectWillChange
            .sink { [weak self] in
                self?.objectWillChange.send()
            }
            .store(in: &c)

        cancellables = c
    }
}

// MARK: SettingsManager: BindingExposable
extension SettingsManager: BindingExposable { }

// MARK: - MenuBarFoldersSettingsManager

@MainActor
final class MenuBarFoldersSettingsManager: ObservableObject {
    /// The stored menu bar folder configurations.
    @Published var configurations = MenuBarFolderConfiguration.legacyPresets

    /// The encoder used for serializing configurations.
    private let encoder = JSONEncoder()

    /// The decoder used for deserializing configurations.
    private let decoder = JSONDecoder()

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    init(appState _: AppState) { }

    func performSetup() {
        loadConfigurations()
        configureCancellables()
    }

    private func loadConfigurations() {
        if let data = Defaults.data(forKey: .menuBarFolders) {
            do {
                let decoded = try decoder.decode([MenuBarFolderConfiguration].self, from: data)
                configurations = decoded.sorted(by: { $0.ordering < $1.ordering })
                return
            } catch {
                Logger.menuBarFoldersSettingsManager.error("Failed to decode menu bar folder configurations: \(error)")
            }
        }

        configurations = MenuBarFolderConfiguration.legacyPresets
        do {
            let data = try encoder.encode(configurations)
            Defaults.set(data, forKey: .menuBarFolders)
        } catch {
            Logger.menuBarFoldersSettingsManager.error("Failed to encode default menu bar folder configurations: \(error)")
            configurations = MenuBarFolderConfiguration.legacyPresets
        }
    }

    private func configureCancellables() {
        var c = Set<AnyCancellable>()

        $configurations
            .dropFirst()
            .sink { [weak self] configurations in
                guard let self else {
                    return
                }
                let sorted = configurations.sorted(by: { $0.ordering < $1.ordering })
                if sorted != configurations {
                    configurations = sorted
                    return
                }
                do {
                    let data = try encoder.encode(sorted)
                    Defaults.set(data, forKey: .menuBarFolders)
                } catch {
                    Logger.menuBarFoldersSettingsManager.error("Failed to encode menu bar folder configurations: \(error)")
                }
            }
            .store(in: &c)

        cancellables = c
    }
}

private extension Logger {
    static let menuBarFoldersSettingsManager = Logger(category: "MenuBarFoldersSettingsManager")
}
