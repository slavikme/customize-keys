import KeysCore
import SwiftUI

/// What appears when the menu bar icon is clicked.
struct MenuBarView: View {
    let model: AppModel
    let open: (Page) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Keycap(symbol: "asterisk", size: 30, isLit: !model.config.settings.paused)
                VStack(alignment: .leading, spacing: 0) {
                    Text(AppInfo.name).font(.system(.headline, design: .rounded))
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Use my customized keys", isOn: Binding(get: { !model.config.settings.paused }, set: { on in model.edit { $0.settings.paused = !on } }))
                    .toggleStyle(.switch).labelsHidden().help("Turn your customized keys on or off")
            }
            CompactIssues(model: model, open: open)
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text("Configuration"); Spacer(); ConfigurationMenu(model: model).fixedSize() }
                Divider()
                HStack(alignment: .top) {
                    Text("Last key")
                    Spacer()
                    if let last = model.lastTrigger {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(last.name).fontWeight(.medium)
                            Text(last.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing)
                        }
                    } else { Text("None yet").foregroundStyle(.secondary) }
                }
            }
            .card(padding: 11)
            HStack {
                Button("Customize keys…") { open(.keys) }.buttonStyle(.borderedProminent)
                Spacer()
                Button { open(.settings) } label: { Image(systemName: "gearshape") }.help("Settings").accessibilityLabel("Settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help("Quit \(AppInfo.name)").accessibilityLabel("Quit")
            }
        }
        .padding(14).frame(width: 320).tint(Theme.violet).background(Theme.page)
    }

    private var status: String {
        if model.config.settings.paused { return "Paused" }
        if model.permissions.inputMonitoring != .granted { return "Waiting for permission" }
        let count = model.config.active?.mappings.filter(\.enabled).count ?? 0
        let connected = model.devices.count { $0.connected != nil }
        return "\(count) \(count == 1 ? "key" : "keys") on, \(connected) \(connected == 1 ? "device" : "devices") connected"
    }
}

/// One line per problem, each with its fix.
private struct CompactIssues: View {
    let model: AppModel
    let open: (Page) -> Void

    var body: some View {
        VStack(spacing: 6) {
            if model.problem != nil { line("Mistake in the config file", "Show") { open(.keys) } }
            ForEach(model.missingPermissions, id: \.self) { permission in
                if model.permissions[permission] == .needsRelaunch { line("Relaunch to finish", "Relaunch") { model.relaunch() } }
                else { line(permission == .inputMonitoring ? "Can't see your keys" : "Can't press keys for you", "Fix") { model.request(permission) } }
            }
            if let failure = model.failure, failure.missing == nil { line(failure.title, "Show") { open(.keys) } }
        }
    }

    private func line(_ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Label { Text(text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }.lineLimit(1)
            Spacer()
            Button(button, action: action).controlSize(.small)
        }
        .font(.callout).padding(.horizontal, 10).padding(.vertical, 7).background(Color.orange.opacity(0.1), in: .rect(cornerRadius: 9))
    }
}

struct Toast: View {
    let text: String
    let symbol: String
    var body: some View {
        Label(text, systemImage: symbol).font(.system(.title3, design: .rounded, weight: .semibold)).lineLimit(3)
            .padding(.horizontal, 22).padding(.vertical, 14).frame(maxWidth: 460).fixedSize()
            .background(Theme.page, in: .rect(cornerRadius: 24)).overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.line)).compositingGroup().shadow(color: .black.opacity(0.3), radius: 12, y: 4).padding(24)
    }
}
