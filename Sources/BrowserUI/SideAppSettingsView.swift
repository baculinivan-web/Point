import BrowserCore
import SwiftUI

struct SideAppSettingsView: View {
    @Bindable var model: BrowserWindowModel
    let topics: Set<SettingsTopic>
    @Bindable private var mcp = PointMCPService.shared

    @State private var customURLInput = ""
    @State private var customTitleInput = ""
    @State private var customURLError: String?
    @State private var relayURLInput = ""
    @State private var relayURLError: String?
    @State private var didCopyURL = false
    @State private var showsConnectionLink = false

    private var selectedProvider: SideAppAIProvider? {
        model.configuredSideAppAIProvider
    }

    private var mcpDescriptor: PointMCPProviderDescriptor? {
        selectedProvider.flatMap(PointMCPProviderDescriptor.descriptor(for:))
    }

    var body: some View {
        VStack(spacing: 16) {
            if topics.contains(.sideApp) {
                currentAppSection
                customAppSection
            }
            if topics.contains(.integration) {
                mcpIntegrationSection
            }
        }
        .onAppear {
            syncInputsFromModel()
        }
        .onChange(of: model.sideApp.url) { _, _ in
            syncInputsFromModel()
        }
    }

    private var currentAppSection: some View {
        SettingsCard("side_app_selected_section") {
            HStack(spacing: 12) {
                SideAppIconView(app: model.sideApp, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.sideApp.displayTitle)
                        .font(.headline)
                    Text(model.sideApp.url.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Menu {
                    Button(BrowserLocalization.string("reload")) {
                        model.openSideApp()
                        model.sideAppReload()
                    }
                    Button(BrowserLocalization.string("side_apps_go_home")) {
                        model.openSideApp()
                        model.sideAppGoHome()
                    }
                    Button(BrowserLocalization.string("side_apps_open_in_tab")) {
                        model.openSideAppInTab()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(BrowserLocalization.string("side_apps_more_actions"))
                Button(BrowserLocalization.string(model.isSideAppPanelOpen ? "close" : "side_apps_open")) {
                    model.toggleSideApp()
                }
                .buttonStyle(.borderedProminent)
            }
            SettingsDetail(BrowserLocalization.string("side_app_single_hint"))
            Divider()
            Text(BrowserLocalization.string("side_apps_presets")).fontWeight(.medium)
            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: 155), spacing: 8)
                ],
                spacing: 8
            ) {
                ForEach(SideAppPreset.catalog) { preset in
                    presetCard(preset)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func presetCard(_ preset: SideAppPreset) -> some View {
        let isSelected = preset.matches(model.sideApp.url)
        return Button {
            model.selectSideAppPreset(preset)
        } label: {
            HStack(spacing: 7) {
                SideAppServiceIcon(preset: preset, size: 22)
                Text(preset.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.90)
                Spacer(minLength: 2)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .foregroundStyle(isSelected ? Color.accentColor : .primary)
            .background(
                isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var customAppSection: some View {
        SettingsCard("side_apps_custom_url") {
            TextField(
                BrowserLocalization.string("side_apps_url_placeholder"),
                text: $customURLInput
            )
            .controlSize(.large)
            .onSubmit(applyCustomURL)

            TextField(
                BrowserLocalization.string("side_apps_name_placeholder"),
                text: $customTitleInput
            )
            .controlSize(.large)
            .onSubmit(applyCustomURL)

            if let customURLError {
                Text(customURLError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(BrowserLocalization.string("side_app_apply_custom"), action: applyCustomURL)
                    .disabled(customURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var mcpIntegrationSection: some View {
        SettingsCard("mcp_section_title") {
            if model.isPrivate {
                Text(BrowserLocalization.string("mcp_private_disabled"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Toggle(
                    BrowserLocalization.string("mcp_enable_toggle"),
                    isOn: Binding(
                        get: { mcp.isEnabled },
                        set: { mcp.setEnabled($0) }
                    )
                )

                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(statusText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                SettingsDetail(BrowserLocalization.string("mcp_section_detail"))
                Divider()

                if let descriptor = mcpDescriptor {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Button {
                                mcp.connectToSelectedAI(in: model)
                            } label: {
                                Label(
                                    BrowserLocalization.string(
                                        "mcp_connect_to_ai",
                                        descriptor.provider.displayName
                                    ),
                                    systemImage: "sparkles"
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(mcp.isAutoConnecting)

                            if mcp.isAutoConnecting {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }

                        Text(BrowserLocalization.string(descriptor.setupHintKey))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if descriptor.hasCaveatNote {
                            Text(BrowserLocalization.string("mcp_gemini_caveat"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let message = mcp.lastAutoConnectMessage {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                DisclosureGroup(BrowserLocalization.string("mcp_capability_url_label"),
                                isExpanded: $showsConnectionLink) {
                    // Creating the link touches Keychain. A search match alone should never do that.
                    if showsConnectionLink { connectionLink }
                }

                DisclosureGroup(BrowserLocalization.string("mcp_advanced_relay")) {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(
                            PointMCPRelaySettings.defaultRelayBaseURLString,
                            text: $relayURLInput
                        )
                        .onSubmit(applyRelayURL)

                        if let relayURLError {
                            Text(relayURLError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        HStack(spacing: 8) {
                            Button(BrowserLocalization.string("mcp_relay_save"), action: applyRelayURL)
                            Button(BrowserLocalization.string("mcp_relay_reset_default")) {
                                mcp.resetRelayBaseURLToDefault()
                                relayURLInput = mcp.relayBaseURLString
                                relayURLError = nil
                            }
                        }
                        .controlSize(.small)

                        Text(BrowserLocalization.string("mcp_relay_hint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    private var connectionLink: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(mcp.maskedCapabilityURL)
                .font(.caption.monospaced())
                .foregroundStyle(.primary)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                Button {
                    if mcp.copyCapabilityURL() {
                        didCopyURL = true
                        model.showToast(BrowserLocalization.string("mcp_url_copied"))
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            didCopyURL = false
                        }
                    }
                } label: {
                    Label(
                        BrowserLocalization.string(
                            didCopyURL ? "mcp_url_copied_short" : "mcp_copy_url"
                        ),
                        systemImage: didCopyURL ? "checkmark" : "doc.on.doc"
                    )
                }

                Button(BrowserLocalization.string("mcp_reset_url"), role: .destructive) {
                    mcp.regenerateCapabilitySecret()
                    model.showToast(BrowserLocalization.string("mcp_url_reset_done"))
                }
            }
            .controlSize(.small)
        }
        .padding(.top, 8)
    }

    private var statusColor: Color {
        switch mcp.connectionState {
        case .connected: .green
        case .connecting, .reconnecting: .orange
        case .offline: .red
        case .disabled: .secondary.opacity(0.5)
        }
    }

    private var statusText: String {
        switch mcp.connectionState {
        case .disabled:
            BrowserLocalization.string("mcp_status_disabled")
        case .connecting:
            BrowserLocalization.string("mcp_status_connecting")
        case .connected:
            BrowserLocalization.string("mcp_status_connected")
        case .reconnecting:
            BrowserLocalization.string("mcp_status_reconnecting")
        case let .offline(reason):
            BrowserLocalization.string("mcp_status_offline", reason)
        }
    }

    private func syncInputsFromModel() {
        customURLInput = model.sideApp.url.absoluteString
        customTitleInput = model.sideApp.title
        relayURLInput = mcp.relayBaseURLString
    }

    private func applyCustomURL() {
        switch model.configureSideApp(title: customTitleInput, urlString: customURLInput) {
        case .success:
            customURLError = nil
            syncInputsFromModel()
        case let .failure(error):
            customURLError = error.localizedMessage
        }
    }

    private func applyRelayURL() {
        if mcp.setRelayBaseURL(relayURLInput) {
            relayURLError = nil
            relayURLInput = mcp.relayBaseURLString
        } else {
            relayURLError = BrowserLocalization.string("mcp_invalid_relay_url")
        }
    }
}
