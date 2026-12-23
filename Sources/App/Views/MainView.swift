import KeysCore
import SwiftUI

struct MainView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if model.showsOnboarding { OnboardingView(model: model) } else {
                HStack(spacing: 0) {
                    Sidebar(model: model)
                    Divider()
                    VStack(spacing: 0) {
                        VStack(spacing: 8) { Issues(model: model) }.padding(.horizontal, 24).padding(.top, 14)
                        switch model.page {
                        case .keys: KeysPage(model: model)
                        case .configurations: ConfigurationsPage(model: model)
                        case .settings: SettingsPage(model: model)
                        case .help: HelpPage(model: model)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .background(Theme.page)
        .tint(Theme.violet)
        .sheet(item: $model.pendingImport) { ImportReview(model: model, pending: $0) }
    }
}

private struct Sidebar: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Keycap(symbol: "asterisk", size: 30, isLit: true)
                Text(AppInfo.name).font(.system(.headline, design: .rounded))
            }
            .padding(.bottom, 16).padding(.leading, 6)
            item(.keys, "Keys", "keyboard")
            item(.configurations, "Configurations", "square.stack.3d.up")
            item(.settings, "Settings", "gearshape")
            item(.help, "Help", "questionmark.circle")
            Spacer()
            VStack(alignment: .leading, spacing: 6) {
                Text("Active configuration").font(.caption).foregroundStyle(.secondary)
                ConfigurationMenu(model: model)
            }
            .padding(.horizontal, 6)
        }
        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 16)
        .frame(width: 196)
        .background(Color.primary.opacity(0.035))
    }

    private func item(_ page: Page, _ title: String, _ symbol: String) -> some View {
        let isSelected = model.page == page
        return Button { model.page = page } label: {
            Label { Text(title) } icon: { Image(systemName: symbol).frame(width: 20) }
                .fontWeight(isSelected ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 7)
                .background(isSelected ? Theme.violet.opacity(0.16) : .clear, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ConfigurationMenu: View {
    let model: AppModel

    var body: some View {
        Menu(model.config.active?.name ?? "None") {
            ForEach(model.config.configurations) { configuration in
                Toggle(configuration.name, isOn: Binding(get: { configuration.id == model.config.activeConfiguration }, set: { _ in model.activate(configuration.id) }))
            }
        }
        .help("Choose which configuration your keys use")
    }
}
