import AppKit
import Carbon.HIToolbox
import KeysCore
import Observation
import ServiceManagement
import UserNotifications

/// A row in the device list: connected, saved, or both.
struct DeviceItem: Identifiable, Equatable {
    var id: String
    var name: String
    var kind: DeviceKind
    var connected: ConnectedDevice?
    var saved: SavedDevice?
}

struct Trigger: Equatable {
    var name: String
    var summary: String
    var date: Date
}

struct Failure: Equatable {
    var title: String
    var message: String
    var missing: Permission?
}

struct CapturedKey: Equatable {
    var deviceID: String
    var key: KeyID
}

enum Page: String, CaseIterable, Identifiable {
    case keys, configurations, settings, help
    var id: Self { self }
}

/// Connects devices, configuration and actions, and holds what the interface shows.
@Observable
final class AppModel {
    private(set) var config = Config()
    private(set) var problem: ConfigError?
    private(set) var warnings: [String] = []
    /// Devices with a drawing: those shipped with the app, then the user's own.
    private(set) var library: DeviceLibrary
    private(set) var devices: [DeviceItem] = []
    private(set) var permissions = PermissionReading()
    private(set) var loginStatus = SMAppService.Status.notRegistered
    private(set) var lastTrigger: Trigger?
    var failure: Failure?
    /// When each device was last used, for the glow in the list.
    private(set) var activity: [String: Date] = [:]
    /// What each connected device's lights are really doing, by `ConnectedDevice.id`.
    private(set) var lightingNow: [String: LightingStatus] = [:]
    /// Keys that are down, only while the window shows them. Never written anywhere.
    private(set) var held = HeldControls()
    private(set) var captured: CapturedKey?
    private(set) var isCapturing = false
    private(set) var isFirstRun = false

    var page = Page.keys
    var selectedDeviceID: String?
    /// What is picked on the device's drawing, by control id.
    var selectedControls: Set<String> = []
    /// Painting always starts with the brush.
    var isPainting = false { didSet { if isPainting { stopListening() } else { isErasing = false } } }
    var isErasing = false
    /// Whether the selected device's drawing and label are shown up close, instead of its keys.
    var showsInfo = false { didSet { if showsInfo { stopListening() } } }
    /// Whether customized keys are listed instead of drawn.
    var showsList = false { didSet { if !isPreview { UserDefaults.standard.set(showsList, forKey: Self.showsListKey) } } }
    /// Set by the app delegate.
    var isWindowVisible = false { didSet { if !isWindowVisible { held.forgetAll(); stopListening() } } }
    /// While on, pressing keys only picks them on the drawing.
    private(set) var isListening = false
    /// Whether keys really do nothing else meanwhile. False without permission to control the Mac.
    private(set) var isSilencing = false
    var showsOnboarding = false
    var pendingImport: PendingImport?

    struct PendingImport: Identifiable {
        let id = UUID()
        var source: String
        var candidate: ImportCandidate
    }

    private static let showsListKey = "showsKeysAsList", serialsKey = "serialNumbers"
    /// Serial numbers the user typed for the labels on drawings. Kept in this Mac's preferences and not in the config
    /// folder, because people share and publish that folder.
    private var serials: [String: String] = [:] { didSet { if !isPreview { UserDefaults.standard.set(serials, forKey: Self.serialsKey) } } }
    @ObservationIgnored let store: ConfigStore
    @ObservationIgnored let isPreview: Bool
    @ObservationIgnored private let hid = HIDService()
    @ObservationIgnored private let effects = SystemEffects()
    @ObservationIgnored private var blocker: KeyBlocker?
    @ObservationIgnored private let silencer = KeySilencer()
    @ObservationIgnored private var escapeHold: Task<Void, Never>?
    @ObservationIgnored private var listenedLast = Date.distantPast
    @ObservationIgnored private let mouseBlocker = MouseButtonBlocker()
    @ObservationIgnored private lazy var runner = ActionRunner(effects: effects, session: { SystemEffects.sessionState() }) { CGPreflightPostEventAccess() }
    @ObservationIgnored private var gestures = GestureEngine<GestureKey, Mapping>()
    @ObservationIgnored private var gestureTimer: Timer?
    @ObservationIgnored private var tracker = PermissionTracker()
    @ObservationIgnored private var freshReading: PermissionReading?
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private var brightnessTask: Task<Void, Never>?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private let deviceFolders: [URL]
    @ObservationIgnored private var libraryWatcher: FolderWatcher?
    @ObservationIgnored private var lastNotified: [String: Date] = [:]
    @ObservationIgnored private var observers: [Any] = []
    @ObservationIgnored private var session = SessionState.active
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var turnEnds: [GestureKey: Task<Void, Never>] = [:]
    /// Set by the app delegate.
    @ObservationIgnored var showToast: (String, String) -> Void = { _, _ in }
    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored var onPermissionGranted: (Permission) -> Void = { _ in }

    private struct GestureKey: Hashable { var device: String, key: KeyID }

    init(folder: URL = AppInfo.configFolder, isPreview: Bool = false) {
        store = ConfigStore(folder: folder)
        deviceFolders = [Bundle.main.url(forResource: "Devices", withExtension: nil), folder.appending(path: "devices")].compactMap(\.self)
        library = DeviceLibrary(folders: deviceFolders)
        self.isPreview = isPreview
        if !isPreview {
            showsList = UserDefaults.standard.bool(forKey: Self.showsListKey)
            serials = UserDefaults.standard.dictionary(forKey: Self.serialsKey) as? [String: String] ?? [:]
        }
    }

    // MARK: Starting and stopping

    func start() {
        store.onChange = { [weak self] in self?.configChanged() }
        do { isFirstRun = try store.start() } catch {
            failure = Failure(title: "The config folder can't be used", message: error.localizedDescription)
        }
        writeCompanionFiles()
        blocker = KeyBlocker(folder: store.folder)
        effects.onSwitchConfiguration = { [weak self] in try self?.switchConfiguration($0) }
        effects.onMessage = { [weak self] in self?.showToast($0, $1) }
        hid.onDevicesChanged = { [weak self] in self?.devicesChanged() }
        hid.lighting = { [weak self] in self?.config.device(for: $0)?.lighting }
        hid.keyLights = { [weak self] in self?.library.entry(for: $0)?.file.lights }
        hid.onLighting = { [weak self] in self?.lightingNow[$0] = $1; self?.writeStatusSoon() }
        hid.onBrightness = { [weak self] in self?.brightnessChanged(on: $0, level: $1) }
        hid.onFn = { [weak self] in self?.updateBlocking() }
        hid.onKey = { [weak self] in self?.received($0, $1, $2) }
        libraryWatcher = DeviceLibrary.watch(deviceFolders) { [weak self] in self?.reloadLibrary() }
        configChanged()
        hid.start()
        refreshPermissions()
        refreshLoginStatus()
        showsOnboarding = !config.settings.onboardingCompleted

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hid.reassertVendors() }
            },
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.held.forgetAll(); self?.stopListening() }
            },
            // Keys can be blocked in some apps only.
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateBlocking() }
            },
            // Leaving System Settings is when a permission has most likely changed.
            workspace.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated { if id == "com.apple.systempreferences" { self?.checkFreshPermissions() } }
            },
        ]
        observers += [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification].map {
            workspace.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refreshSession() } }
        }
        observers += ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"].map {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name($0), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSession() }
            }
        }
        refreshSession()
    }

    /// Locking gives every key its usual job back, so a password can be typed, and drops half-finished presses.
    private func refreshSession() {
        let now = SystemEffects.sessionState()
        guard now != session else { return }
        session = now
        held.forgetAll()
        stopListening()
        isCapturing = false
        gestureTimer?.invalidate()
        gestures = GestureEngine()
        updateBlocking()
    }

    func stop() {
        guard !isPreview else { return }
        // First, because the keyboard may take a moment to answer.
        silencer.stop()
        hid.stop()
        blocker?.apply([])
    }

    private func poll() {
        tick += 1
        refreshSession()
        // Forgotten, or the keyboard is gone.
        if isListening, Date.now.timeIntervalSince(listenedLast) > 120 || devices.first(where: { $0.id == selectedDeviceID })?.connected == nil { stopListening() }
        if IsSecureEventInputEnabled() { held.forgetAll(); stopListening() }
        refreshPermissions()
        // A separate check is only worth starting while the user is likely to be granting something.
        if showsOnboarding || isWaitingForGrant, tick % 2 == 0 { checkFreshPermissions() }
        refreshLoginStatus()
    }

    // MARK: Configuration

    private func configChanged() {
        let before = config
        config = store.config
        if problem != store.problem, let new = store.problem { notify("config", title: "Your config file has a mistake", body: new.localizedDescription) }
        problem = store.problem
        updateWarnings()
        hid.vendorsEnabled = !config.settings.paused
        hid.updateLighting()
        if before.activeConfiguration != config.activeConfiguration || before.settings.paused != config.settings.paused {
            gestures = GestureEngine()
        }
        if before.settings.paused != config.settings.paused { held.forgetAll() }
        devicesChanged()
    }

    private func updateWarnings() { warnings = store.warnings + library.problems.map { "Device “\($0.folder)”: \($0.message)" } }

    private func reloadLibrary() {
        library = DeviceLibrary(folders: deviceFolders)
        updateWarnings()
        // Without a drawing there is nothing to pick on, and no button to stop.
        if devices.first(where: { $0.id == selectedDeviceID }).flatMap(entry) == nil { stopListening(); showsInfo = false }
        hid.updateLighting()
        writeStatusSoon()
    }

    /// Makes a change and saves it. Returns whether that worked.
    @discardableResult
    func edit(_ change: (inout Config) -> Void) -> Bool {
        do { try store.update(change); return true } catch {
            failure = Failure(title: "Your change wasn't saved", message: error.localizedDescription)
            return false
        }
    }

    func activate(_ id: String) {
        guard id != config.activeConfiguration else { return }
        if edit({ $0.activeConfiguration = id }) { showToast(config.active?.name ?? id, "square.stack.3d.up.fill") }
    }

    private func switchConfiguration(_ target: String) throws {
        try store.update { if target == "next" { $0.activateNext() } else { $0.activeConfiguration = target } }
        showToast(config.active?.name ?? target, "square.stack.3d.up.fill")
    }

    func editActive(_ change: (inout Configuration) -> Void) -> Bool {
        edit { config in
            guard let index = config.configurations.firstIndex(where: { $0.id == config.activeConfiguration }) else { return }
            change(&config.configurations[index])
        }
    }

    func restore(_ backup: ConfigStore.Backup? = nil) {
        do { try store.restore(backup) } catch { failure = Failure(title: "That version couldn't be restored", message: error.localizedDescription) }
    }

    func beginImport(from url: URL) {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            pendingImport = PendingImport(source: url.lastPathComponent, candidate: try Config.readImport(text))
        } catch { failure = Failure(title: "“\(url.lastPathComponent)” can't be imported", message: error.localizedDescription) }
    }

    /// Called once the user has reviewed what an import can do.
    func finishImport(_ pending: PendingImport) {
        edit { config in
            _ = config.add(pending.candidate)
        }
        pendingImport = nil
    }

    // MARK: Devices

    private func devicesChanged() {
        guard !isPreview else { return }
        var items: [DeviceItem] = []
        for device in hid.devices {
            let saved = config.device(for: device.hardware)
            if let saved, items.contains(where: { $0.saved?.id == saved.id }) { continue }
            items.append(DeviceItem(id: saved?.id ?? "hw:\(device.id)", name: saved?.name ?? device.detectedName, kind: device.kind, connected: device, saved: saved))
        }
        for saved in config.devices where !items.contains(where: { $0.saved?.id == saved.id }) {
            items.append(DeviceItem(id: saved.id, name: saved.name, kind: guessKind(saved), connected: nil, saved: saved))
        }
        // A device that was just saved changes id. Keep it selected.
        if let selected = devices.first(where: { $0.id == selectedDeviceID }), !items.contains(where: { $0.id == selected.id }) {
            selectedDeviceID = items.first { $0.connected != nil && $0.connected?.id == selected.connected?.id }?.id
        }
        if items != devices { devices = items }
        if selectedDeviceID == nil {
            selectedDeviceID = (items.first { !mappings(for: $0.id).isEmpty && $0.connected != nil } ?? items.first)?.id
        }
        for id in lightingNow.keys where !hid.devices.contains(where: { $0.id == id }) { lightingNow[id] = nil }
        gestures.forget { key in !hid.devices.contains { $0.id == key.device } }
        held.forget { id in !hid.devices.contains { $0.id == id } }
        updateBlocking()
        writeStatusSoon()
    }

    /// The device's drawing and details, if there are any.
    func entry(for item: DeviceItem) -> DeviceLibrary.Entry? {
        item.connected.flatMap { library.entry(for: $0.hardware) } ?? item.saved.flatMap { library.entry(for: $0.match) }
    }

    /// Where its keys' lights are, if single keys can be coloured. A device file alone isn't enough: the app must know the model too.
    func keyLights(for item: DeviceItem) -> KeyLights? {
        guard let hardware = item.connected?.hardware, RazerProtocol.model(vendorID: hardware.vendorID, productID: hardware.productID) != nil else { return nil }
        return library.entry(for: hardware)?.file.lights
    }

    /// Devices of the same model share a drawing. Only twins need to be told apart.
    private func serialKey(_ item: DeviceItem) -> String? {
        if let saved = item.saved, saved.match.serial != nil { return "device:\(saved.id)" }
        return entry(for: item).map(Self.serialKey)
    }

    private static func serialKey(_ entry: DeviceLibrary.Entry) -> String { "drawing:\(entry.file.maker) \(entry.file.name)" }

    func serial(of item: DeviceItem) -> String { serialKey(item).flatMap { serials[$0] } ?? "" }

    func setSerial(_ text: String, for item: DeviceItem) {
        guard let key = serialKey(item) else { return }
        let text = SerialNumber.cleaned(text)
        serials[key] = text.isEmpty ? nil : text
    }

    /// Why this control can't be used on the device's connection, or nil if it can.
    func unavailable(_ control: DeviceDrawing.Control, on item: DeviceItem) -> String? {
        guard let key = control.key, let hardware = item.connected?.hardware, let product = hardware.productID else { return nil }
        return RazerProtocol.model(vendorID: hardware.vendorID, productID: product)?.unavailable(key, productID: product)
    }

    /// Why this control can't get an action, or nil if it can.
    func reasonNotCustomizable(_ control: DeviceDrawing.Control, on item: DeviceItem) -> String? {
        guard let key = control.key else { return "The app can't recognize this key, so it can't be customized." }
        if key.isLightOnly { return "\(control.name) is used for the keyboard's own functions, so it can't be customized." }
        return unavailable(control, on: item).map { $0 + "." }
    }

    func mappings(of control: DeviceDrawing.Control, on item: DeviceItem) -> [Mapping] { mappings(for: item.id).filter { $0.key == control.key } }

    func setLayout(_ layout: String, for item: DeviceItem) {
        edit { config in
            guard let id = self.savedID(for: item, in: &config), let index = config.devices.firstIndex(where: { $0.id == id }) else { return }
            config.devices[index].layout = layout
        }
    }

    private func guessKind(_ saved: SavedDevice) -> DeviceKind {
        let keys = config.configurations.flatMap(\.mappings).filter { $0.device == saved.id }.map(\.key)
        return keys.contains { if case .usage(KeyID.buttonPage, _) = $0 { true } else { false } } ? .mouse : .keyboard
    }

    func mappings(for deviceID: String) -> [Mapping] { config.active?.mappings.filter { $0.device == deviceID } ?? [] }

    func rename(_ item: DeviceItem, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != item.name else { return }
        edit { config in
            let final = name.isEmpty ? item.connected?.detectedName ?? item.name : name
            guard let id = self.savedID(for: item, in: &config), let index = config.devices.firstIndex(where: { $0.id == id }) else { return }
            config.devices[index].name = final
        }
    }

    /// The device's id in the config file, saving it first if this is its first customization.
    func savedID(for item: DeviceItem, in config: inout Config) -> String? {
        if let saved = item.saved { return saved.id }
        guard let device = item.connected else { return nil }
        let hasTwin = hid.devices.contains {
            $0.id != device.id && $0.hardware.vendorID == device.hardware.vendorID && $0.hardware.productID == device.hardware.productID && $0.hardware.serial != device.hardware.serial
        }
        return config.saveDevice(device.hardware, name: item.name, hasTwin: hasTwin)
    }

    /// For when the window comes to the front, since not every change is announced.
    func refreshLighting() { if !isPreview { hid.refreshLighting() } }

    /// Nil stops managing the lighting and leaves it as it is.
    func setLighting(_ lighting: Lighting?, for item: DeviceItem) {
        guard lighting != item.saved?.lighting else { return }
        edit { config in
            guard let id = self.savedID(for: item, in: &config), let index = config.devices.firstIndex(where: { $0.id == id }) else { return }
            config.devices[index].lighting = lighting
        }
    }

    /// Follows a change made on the keyboard, so the next reconnect doesn't undo it. Waits for the last of a run of
    /// steps, and for the keyboard to still be there, since one that is dropping out may report nonsense.
    private func brightnessChanged(on id: String, level: UInt8) {
        brightnessTask?.cancel()
        brightnessTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let device = hid.devices.first(where: { $0.id == id }), let saved = config.device(for: device.hardware),
                  let lighting = saved.lighting, lighting.following(level: level) != lighting else { return }
            edit { config in
                guard let index = config.devices.firstIndex(where: { $0.id == saved.id }) else { return }
                config.devices[index].lighting = config.devices[index].lighting?.following(level: level)
            }
        }
    }

    func forget(_ item: DeviceItem) {
        guard let id = item.saved?.id else { return }
        setSerial("", for: item)
        edit { config in
            config.devices.removeAll { $0.id == id }
            for index in config.configurations.indices { config.configurations[index].mappings.removeAll { $0.device == id } }
        }
        // Numbers that nothing shows anymore, because a drawing was renamed or a device was removed from the file.
        let used = Set(library.entries.map(Self.serialKey) + config.devices.map { "device:\($0.id)" })
        serials = serials.filter { used.contains($0.key) }
    }

    private func updateBlocking() {
        guard let active = config.active else { return }
        let isActing = !config.settings.paused && session == .active, front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let blocked = hid.devices.map { device in
            let own = config.device(for: device.hardware).map { active.blockedKeys(device: $0.id, frontApp: front) } ?? []
            // With Fn, these change the brightness and shouldn't also reach macOS.
            let withFn = hid.isFnHeld(on: device.id) ? Set(RazerProtocol.brightnessKeys.keys) : []
            // Caps Lock changes before an event tap sees it.
            let whileListening: Set<KeyID> = isSilencing ? [KeyID("keyboard.capsLock")!] : []
            return (device: device, keys: (isActing ? own.union(withFn) : []).union(whileListening))
        }
        blocker?.apply(blocked)
        mouseBlocker.setButtons(Set(blocked.flatMap(\.keys).compactMap(\.blockableMouseButton)))
    }

    // MARK: Keys

    // MARK: Listening

    /// Without this permission no key would be picked, and all of them would be dead.
    var canListen: Bool { permissions.inputMonitoring == .granted }

    func startListening() {
        guard !isListening, session == .active, canListen else { return }
        guard !IsSecureEventInputEnabled() else {
            failure = Failure(title: "Can't listen right now", message: "Another app is keeping key presses private, such as a password field or Terminal's Secure Keyboard Entry. Close it, then try again.")
            return
        }
        isPainting = false
        isListening = true
        listenedLast = .now
        hid.isListening = true
        gestureTimer?.invalidate()
        gestures = GestureEngine()
        silencer.escape = { [weak self] in self?.escape(isDown: $0) }
        if permissions.control == .granted { silencer.start() }
        isSilencing = silencer.isOn
        updateBlocking()
    }

    /// Gives all keys back. Safe to call at any time.
    func stopListening() {
        guard isListening else { return }
        silencer.stop()
        isListening = false; isSilencing = false
        hid.isListening = false
        escape(isDown: false)
        updateBlocking()
    }

    /// Holding Escape is a way out for people who don't use a pointer.
    private func escape(isDown: Bool) {
        guard isDown else { escapeHold?.cancel(); escapeHold = nil; return }
        // Not again when the key repeats.
        guard escapeHold == nil else { return }
        escapeHold = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { stopListening() }
        }
    }

    private func listened(_ key: KeyID, on device: ConnectedDevice, _ phase: KeyPhase) {
        listenedLast = .now
        if key == KeyID("keyboard.escape") { escape(isDown: phase == .down) }
        guard phase != .up, let item = devices.first(where: { $0.id == selectedDeviceID }), item.connected?.id == device.id,
              let drawing = entry(for: item)?.drawing(item.saved?.layout) else { return }
        selectedControls = drawing.picked(selectedControls, pressing: key, held: held.keys(on: device.id))
    }

    func startCapture() { stopListening(); captured = nil; isCapturing = true }
    func stopCapture() { isCapturing = false }

    private func received(_ device: ConnectedDevice, _ key: KeyID, _ phase: KeyPhase) {
        let saved = config.device(for: device.hardware)
        guard session == .active else {
            // Only media keys work while locked, and nothing is shown or captured.
            if session == .locked, !config.settings.paused, phase != .up,
               let mapping = options(for: key, on: device, savedDevice: saved?.id)[.press], session.allows(mapping.action) { perform(mapping) }
            return
        }
        showHeld(key, on: device.id, phase)
        let itemID = saved?.id ?? "hw:\(device.id)"
        if phase != .up, activity[itemID].map({ Date.now.timeIntervalSince($0) > 0.15 }) ?? true { activity[itemID] = .now }

        if isListening { return listened(key, on: device, phase) }
        if isCapturing {
            // The left button is how the user reaches Cancel.
            if phase != .up, key != .usage(page: KeyID.buttonPage, usage: 1), !key.isLightOnly {
                isCapturing = false
                captured = CapturedKey(deviceID: itemID, key: key)
            }
            return
        }
        guard !config.settings.paused else { return }
        let id = GestureKey(device: device.id, key: key), now = ProcessInfo.processInfo.systemUptime
        var fired: [Mapping] = []
        if phase != .up {
            let options = options(for: key, on: device, savedDevice: saved?.id)
            if let button = key.blockableMouseButton, options.values.contains(where: \.blockOriginal) { mouseBlocker.pressed(button) }
            fired += gestures.press(id, options: options, at: now)
        }
        if phase != .down { fired += gestures.release(id, at: now) }
        fired.forEach(perform)
        scheduleGestureTimer()
    }

    /// Moves the key on the drawing. Never while a password is being typed, or when nobody can see it.
    private func showHeld(_ key: KeyID, on device: String, _ phase: KeyPhase) {
        guard isWindowVisible, !IsSecureEventInputEnabled() else { return held.forgetAll() }
        guard phase != .up else { return held.up(key, on: device) }
        held.down(key, on: device)
        guard phase == .tick else { return }
        // A turn has no release.
        let id = GestureKey(device: device, key: key)
        turnEnds[id]?.cancel()
        turnEnds[id] = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            held.up(key, on: device)
            turnEnds[id] = nil
        }
    }

    private func options(for key: KeyID, on device: ConnectedDevice, savedDevice: String?) -> [Gesture: Mapping] {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let options = savedDevice.flatMap { config.active?.options(device: $0, key: key, frontApp: front) } ?? [:]
        // A roller that still scrolls keeps to that, rather than changing the volume too.
        if options.isEmpty, !(key.isMomentary && device.rollerScrolls), case .vendor(let module, let name) = key,
           let native = VendorCatalog.key(module: module, id: name)?.nativeMedia {
            // The special mode turned this key's own job off, so do it on the key's behalf.
            return [.press: Mapping(id: "native", device: "", key: key, name: key.displayName, action: .media(native))]
        }
        return options
    }

    private func scheduleGestureTimer() {
        gestureTimer?.invalidate()
        guard let deadline = gestures.nextDeadline else { return }
        let timer = Timer(timeInterval: max(0.001, deadline - ProcessInfo.processInfo.systemUptime), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.gestures.advance(to: ProcessInfo.processInfo.systemUptime).forEach(self.perform)
                self.scheduleGestureTimer()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        gestureTimer = timer
    }

    func summary(_ mapping: Mapping) -> String { mapping.summary ?? summary(mapping.action) }

    func summary(_ action: KeyAction) -> String {
        action.summary(appName: Self.appName) { id in self.config.configurations.first { $0.id == id }?.name ?? id }
    }

    static func appName(_ app: String) -> String {
        guard let url = SystemEffects.appURL(app) else { return KeyAction.plainAppName(app) }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func perform(_ mapping: Mapping) {
        // A long sequence shouldn't pile up on itself when its key is pressed again.
        if case .sequence = mapping.action, !running.insert(mapping.id).inserted { return }
        lastTrigger = Trigger(name: mapping.name, summary: summary(mapping), date: .now)
        Task {
            defer { running.remove(mapping.id) }
            do { try await runner.run(mapping.action) } catch is CancellationError {} catch {
                let failure = Failure(title: "\(mapping.name) didn't work", message: error.localizedDescription, missing: (error as? ActionFailure)?.missing)
                self.failure = failure
                notify("action:\(mapping.id)", title: failure.title, body: failure.message)
            }
        }
    }

    // MARK: Permissions

    /// The permission the user is turning on in System Settings right now.
    private(set) var waitingFor: Permission?
    var isWaitingForGrant: Bool { waitingFor != nil }
    func stopWaiting() { waitingFor = nil }

    private func refreshPermissions() {
        let own = PermissionService.read()
        let reading = freshReading.map(own.merged) ?? own
        if reading != permissions { permissions = reading }
        if let waiting = waitingFor, reading[waiting] == .needsRelaunch { waitingFor = nil; onPermissionGranted(waiting) }
        for change in tracker.update(reading) {
            switch change {
            case .granted(let permission):
                if waitingFor == permission { waitingFor = nil }
                hid.refresh()
                updateBlocking()
                if failure?.missing == permission { failure = nil }
                onPermissionGranted(permission)
            case .revoked(let permission):
                stopListening()
                hid.refresh()
                guard PermissionTracker.isNeeded(permission, by: config) else { continue }
                notify("permission", title: "\(AppInfo.name) lost a permission",
                       body: "\(PermissionService.settingsName(permission)) was turned off, so some keys have stopped working. Click to fix it.")
            }
            writeStatusSoon()
        }
    }

    private func checkFreshPermissions() {
        Task {
            guard let fresh = await PermissionService.readFresh() else { return }
            freshReading = fresh
            refreshPermissions()
        }
    }

    func request(_ permission: Permission) {
        waitingFor = permission
        PermissionService.request(permission)
        // Give macOS's own prompt a moment to appear first, then have the right page ready behind it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PermissionService.openSettings(permission) }
    }

    var missingPermissions: [Permission] {
        Permission.allCases.filter { permissions[$0] != .granted && PermissionTracker.isNeeded($0, by: config) }
    }

    func relaunch() {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        // Waits for this copy to exit, since only one may run.
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.1; done; open \"$1\"", String(getpid()), Bundle.main.bundlePath]
        do { try process.run(); NSApp.terminate(nil) } catch { failure = Failure(title: "Couldn't relaunch", message: error.localizedDescription) }
    }

    // MARK: System integration

    private func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        if status != loginStatus { loginStatus = status }
    }

    func setStartsAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            failure = Failure(title: "Start at login couldn't be changed", message: error.localizedDescription)
        }
        refreshLoginStatus()
    }

    func askForNotifications() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
    }

    private func notify(_ kind: String, title: String, body: String) {
        guard !isPreview, config.settings.notifications, lastNotified[kind].map({ Date.now.timeIntervalSince($0) > 30 }) ?? true else { return }
        lastNotified[kind] = .now
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: kind, content: content, trigger: nil))
    }

    // MARK: Files for people and AIs

    private func writeCompanionFiles() {
        for name in ["config.schema.json", "AI-GUIDE.md"] {
            guard let source = Bundle.main.url(forResource: name, withExtension: nil), let text = try? String(contentsOf: source, encoding: .utf8) else { continue }
            let target = store.folder.appending(path: name)
            if (try? String(contentsOf: target, encoding: .utf8)) != text { try? ConfigStore.secureWrite(text, to: target) }
        }
    }

    private func writeStatusSoon() {
        guard !isPreview else { return }
        statusTask?.cancel()
        statusTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            try? ConfigStore.secureWrite(statusText(), to: store.folder.appending(path: "status.json"))
        }
    }

    private func lightingJSON(_ item: DeviceItem) -> JSONValue? {
        guard case .known(let now)? = item.connected.flatMap({ lightingNow[$0.id] }), let shown = Lighting.shown(chosen: nil, now: now) else { return nil }
        return .fields([("on", .bool(shown.on)), ("color", now.color.map { .string($0.text) }), ("brightness", .number(shown.on ? Double(shown.brightness) : 0))])
    }

    /// Describes the app's state. Never includes keys that were pressed.
    private func statusText() -> String {
        func hex(_ id: Int) -> JSONValue { .string("0x" + String(format: "%04X", id)) }
        let connected = devices.filter { $0.connected != nil }.map { item -> JSONValue in
            let match = item.saved?.match ?? item.connected!.hardware.match()
            return .fields([
                ("detectedName", .string(item.connected!.detectedName)), ("kind", .string(item.kind.label)),
                ("savedAs", item.saved.map { .string($0.id) }),
                ("match", .fields([
                    ("vendorID", match.vendorID.map(hex)), ("productIDs", match.productIDs.isEmpty ? nil : .array(match.productIDs.map(hex))),
                    ("product", match.product.map(JSONValue.string)), ("serial", match.serial.map(JSONValue.string)),
                ])),
                ("specialKeys", item.connected?.vendorState == nil ? nil : .array(RazerProtocol.keys.map { .string("\(RazerProtocol.moduleID).\($0.id)") })),
                ("supportsLighting", item.connected?.vendorState == nil ? nil : .bool(true)),
                ("lightableKeys", keyLights(for: item).map { .array($0.positions.keys.map(\.description).sorted().map(JSONValue.string)) }),
                ("lightingNow", lightingJSON(item)),
            ])
        }
        return JSONValue.fields([
            ("note", .string("Written by \(AppInfo.name). Edit config.json instead.")),
            ("updated", .string(Date.now.formatted(.iso8601))),
            ("config", .fields([
                ("state", .string(problem == nil ? "ok" : "error")), ("error", problem.map { .string($0.localizedDescription) }),
                ("warnings", warnings.isEmpty ? nil : .array(warnings.map(JSONValue.string))), ("activeConfiguration", .string(config.activeConfiguration)),
            ])),
            ("permissions", .fields(Permission.allCases.map { ($0.rawValue, .string(permissions[$0].rawValue)) })),
            ("connectedDevices", .array(connected)),
        ]).serialized()
    }
}

// MARK: - Sample data for screenshots

extension AppModel {
    func loadPreview(_ config: Config, devices: [DeviceItem], permissions: PermissionReading, activity: [String: Date] = [:],
                     problem: ConfigError? = nil, lastTrigger: Trigger? = nil, captured: CapturedKey? = nil, capturing: Bool = false,
                     lightingNow: [String: LightingStatus] = [:], held: HeldControls = .init(), listening: Bool = false) {
        self.config = config; self.devices = devices; self.permissions = permissions; self.activity = activity
        self.problem = problem; self.lastTrigger = lastTrigger
        self.captured = captured; self.lightingNow = lightingNow; self.held = held; isListening = listening; isSilencing = listening; isCapturing = capturing; loginStatus = .enabled
    }
}
