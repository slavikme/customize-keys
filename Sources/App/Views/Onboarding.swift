import KeysCore
import SwiftUI

enum OnboardingStep: Int, CaseIterable { case welcome, inputMonitoring, control, finish }

struct OnboardingView: View {
    let model: AppModel
    @State var step = OnboardingStep.welcome
    @State private var notificationsAllowed: Bool?

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            Group {
                switch step {
                case .welcome: welcome
                case .inputMonitoring: permission(.inputMonitoring)
                case .control: permission(.control)
                case .finish: finish
                }
            }
            .frame(maxWidth: 560)
            Spacer(minLength: 20)
            HStack(spacing: 8) {
                ForEach(OnboardingStep.allCases, id: \.self) { Capsule().fill($0 == step ? AnyShapeStyle(Theme.warm) : AnyShapeStyle(Color.primary.opacity(0.15))).frame(width: $0 == step ? 26 : 8, height: 8) }
            }
            .padding(.bottom, 26).accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Theme.amber.opacity(0.10), Theme.violet.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .animation(.snappy, value: step)
        // Moves on by itself the moment macOS reports the grant.
        .onChange(of: model.permissions) { advanceIfGranted() }
        .onAppear {
            // After a relaunch to pick up a permission, carry on where the user was.
            if !model.isPreview, step == .welcome, model.permissions.inputMonitoring == .granted { step = .inputMonitoring; advanceIfGranted() }
        }
    }

    private func advanceIfGranted() {
        guard !model.isPreview else { return }
        if step == .inputMonitoring, model.permissions.inputMonitoring == .granted { step = .control }
        if step == .control, model.permissions.control == .granted { step = .finish }
    }

    private func next() {
        step = OnboardingStep(rawValue: step.rawValue + 1) ?? .finish
        advanceIfGranted()
    }

    private func title(_ text: String) -> some View { Text(text).font(.system(size: 30, weight: .bold, design: .rounded)).multilineTextAlignment(.center) }

    private var welcome: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) { Keycap(text: "M1", size: 64); Keycap(symbol: "asterisk", size: 104, isLit: true); Keycap(symbol: "computermouse", size: 64) }.padding(.bottom, 10)
            title("Any key can do anything")
            Text("Pick a key on any keyboard, mouse, keypad or controller, and choose what it does. \(AppInfo.name) stays in the menu bar and takes care of the rest.")
                .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Get started") { next() }.buttonStyle(.borderedProminent).controlSize(.extraLarge).keyboardShortcut(.defaultAction).padding(.top, 10)
            Text("Two permissions, about a minute.").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func permission(_ permission: Permission) -> some View {
        let state = model.permissions[permission], isInput = permission == .inputMonitoring
        VStack(spacing: 18) {
            Keycap(symbol: isInput ? "eye" : "hand.point.up.left.and.text", size: 84, isLit: true)
            title(isInput ? "Let it notice your keys" : "Let it press keys for you")
            Text(isInput
                 ? "macOS asks before any app can see key presses. Only the keys you customize are used. Everything else is ignored: never saved, never sent."
                 : "For keys that press a shortcut, type, click or replace an extra mouse button, and for seeing macOS's volume bar when a key changes the volume. You can skip it and allow it later. macOS describes this as full control of your Mac, because it is a broad permission.")
                .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 12) {
                row(1, "Choose Allow below. System Settings opens at “\(PermissionService.settingsName(permission))”.")
                row(2, PermissionService.settingsStep(permission) + " If it isn't listed, drag its icon in from the small helper window.")
                row(3, "That's it. This screen moves on by itself.")
            }
            .frame(maxWidth: .infinity, alignment: .leading).card()
            if state == .needsRelaunch {
                Button("Relaunch to finish") { model.relaunch() }.buttonStyle(.borderedProminent).controlSize(.extraLarge)
                Text("It's allowed. macOS applies it when the app starts again.").foregroundStyle(.secondary)
            } else {
                HStack {
                    Button(isInput ? "Not now" : "Skip for now") { next(from: permission) }
                    Button(model.waitingFor == permission ? "Open System Settings again" : "Allow…") { model.request(permission) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
                .controlSize(.extraLarge)
                if state == .partial { Label("Almost there. It's allowed for some apps only.", systemImage: "circle.lefthalf.filled").foregroundStyle(.orange) }
                else if model.waitingFor == permission { HStack { ProgressView().controlSize(.small); Text("Waiting for you in System Settings…").foregroundStyle(.secondary) } }
            }
        }
    }

    /// Skipping always moves on, even without the permission.
    private func next(from permission: Permission) { model.stopWaiting(); step = permission == .inputMonitoring ? .control : .finish; advanceIfGranted() }

    private func row(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.callout.bold()).foregroundStyle(.white).frame(width: 22, height: 22).background(Theme.violet, in: .circle)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A connected keyboard whose special keys and lights the app can use.
    private var special: DeviceItem? { model.devices.first { [.active, .starting].contains($0.connected?.vendorState) } }

    private var finish: some View {
        VStack(spacing: 18) {
            Keycap(symbol: "checkmark", size: 84, isLit: true)
            title(model.permissions.inputMonitoring == .granted ? "You're ready" : "Almost ready")
            if model.permissions.inputMonitoring != .granted {
                Text("Keys can't work until you allow Input Monitoring. You can do that at any time in Settings.").foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 14) {
                if let special {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "keyboard").foregroundStyle(Theme.violet)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(special.name)
                            Text("Customize M1 to M4, AI, Copilot and \(special.connected?.turnsRoller == true ? "the roller" : "pressing the roller"), and choose the lighting.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Divider()
                }
                LoginToggle(model: model)
                Divider()
                SettingRow(title: "Notifications", hint: "Hear about it if a key stops working.") {
                    switch notificationsAllowed {
                    case true: Label("On", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case false: Text("Off in System Settings").foregroundStyle(.secondary)
                    default: Button("Turn on") { Task { notificationsAllowed = await model.askForNotifications() } }
                    }
                }
            }
            .card()
            Button("Start customizing") {
                model.edit { $0.settings.onboardingCompleted = true }
                model.showsOnboarding = false
                if let special { model.page = .keys; model.selectedDeviceID = special.id }
            }
            .buttonStyle(.borderedProminent).controlSize(.extraLarge).keyboardShortcut(.defaultAction)
        }
    }
}

/// Floats beside System Settings with the app's icon, ready to drag into the list.
struct PermissionHelper: View {
    let permission: Permission
    let close: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
                .help("Drag into the list in System Settings")
            VStack(alignment: .leading, spacing: 3) {
                Text(PermissionService.settingsStep(permission)).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                Text("Not in the list? Drag this icon into it, or use the + button.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button(action: close) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close")
        }
        .padding(16).frame(width: 440)
        .background(Theme.page, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.coral.opacity(0.5)))
    }
}
