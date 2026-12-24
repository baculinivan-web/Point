import AppKit
import BrowserCore
import BrowserEngine
import SwiftUI

struct SideAppPanelView: View {
    let model: BrowserWindowModel
    let app: BrowserSideApp

    @State private var isAddPopoverPresented = false
    @State private var isEditPopoverPresented = false

    var body: some View {
        HStack(spacing: 0) {
            Divider()

            VStack(spacing: 0) {
                headerBar
                Divider()

                ZStack(alignment: .top) {
                    if let engine = app.engine {
                        WKWebViewHost(
                            webView: engine.webView,
                            onSwipeBack: { false },
                            onSwipeForward: { false }
                        )
                    } else {
                        Color(nsColor: .textBackgroundColor)
                    }

                    if app.isLoading {
                        SideAppLoadingBar(progress: app.progress)
                            .allowsHitTesting(false)
                    }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.displayTitle)
    }

    private var headerBar: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(model.sortedSideApps) { item in
                    Button {
                        model.openSideApp(item.id)
                    } label: {
                        HStack {
                            Label(item.displayTitle, systemImage: item.fallbackSymbolName)
                            if item.id == app.id {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button {
                    isAddPopoverPresented = true
                } label: {
                    Label(BrowserLocalization.string("side_apps_add"), systemImage: "plus")
                }
            } label: {
                HStack(spacing: 7) {
                    SideAppIconView(app: app, size: 18)
                    Text(app.displayTitle)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: true, vertical: false)
            .popover(isPresented: $isAddPopoverPresented, arrowEdge: .bottom) {
                AddSideAppPopover(model: model) {
                    isAddPopoverPresented = false
                }
            }

            Spacer(minLength: 4)

            if model.canSendCurrentPageToSideApp {
                Button {
                    Task {
                        await model.sendCurrentPageContextToActiveSideApp()
                    }
                } label: {
                    Group {
                        if model.isSendingSideAppContext {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SidebarControlStyle())
                .disabled(model.isSendingSideAppContext)
                .help(BrowserLocalization.string(
                    "side_apps_send_page_help",
                    app.displayTitle
                ))
                .accessibilityLabel(BrowserLocalization.string(
                    "side_apps_send_page_help",
                    app.displayTitle
                ))
            }

            Button {
                model.sideAppGoBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarControlStyle())
            .disabled(!app.canGoBack)
            .help(BrowserLocalization.string("back"))

            Button {
                model.sideAppGoForward()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarControlStyle())
            .disabled(!app.canGoForward)
            .help(BrowserLocalization.string("forward"))

            Button {
                if app.isLoading {
                    model.sideAppStop()
                } else {
                    model.sideAppReload()
                }
            } label: {
                Image(systemName: app.isLoading ? "xmark" : "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarControlStyle())
            .help(app.isLoading
                ? BrowserLocalization.string("stop")
                : BrowserLocalization.string("reload"))

            Menu {
                Button(BrowserLocalization.string("side_apps_go_home")) {
                    model.sideAppGoHome()
                }
                Button(BrowserLocalization.string("side_apps_open_in_tab")) {
                    model.openActiveSideAppInTab()
                }
                Divider()
                Toggle(
                    BrowserLocalization.string("side_apps_context_button_enabled"),
                    isOn: Binding(
                        get: { model.isSideAppPageContextButtonEnabled },
                        set: { model.setSideAppPageContextButtonEnabled($0) }
                    )
                )
                Divider()
                Button(BrowserLocalization.string("side_apps_edit")) {
                    isEditPopoverPresented = true
                }
                Button(BrowserLocalization.string("side_apps_remove"), role: .destructive) {
                    model.removeSideApp(app.id)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(BrowserLocalization.string("side_apps_more_actions"))
            .popover(isPresented: $isEditPopoverPresented, arrowEdge: .bottom) {
                EditSideAppPopover(model: model, app: app) {
                    isEditPopoverPresented = false
                }
            }

            Button {
                model.closeSideApp()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarControlStyle())
            .help(BrowserLocalization.string("close"))
            .accessibilityLabel(BrowserLocalization.string("close"))
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
    }
}

struct SideAppResizeHandle: View {
    let width: CGFloat
    let onResize: (CGFloat) -> Void
    let onCommit: (CGFloat) -> Void

    @State private var widthAtDragStart: CGFloat?
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(width: SideAppSettings.resizeHandleWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    isHovering = true
                    NSCursor.resizeLeftRight.set()
                case .ended:
                    isHovering = false
                    NSCursor.arrow.set()
                }
            }
            .onDisappear {
                if isHovering { NSCursor.arrow.set() }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        NSCursor.resizeLeftRight.set()
                        let start = widthAtDragStart ?? width
                        widthAtDragStart = start
                        // Dragging left widens a trailing-edge panel.
                        onResize(start - value.translation.width)
                    }
                    .onEnded { value in
                        let start = widthAtDragStart ?? width
                        onCommit(start - value.translation.width)
                        widthAtDragStart = nil
                        if isHovering {
                            NSCursor.resizeLeftRight.set()
                        } else {
                            NSCursor.arrow.set()
                        }
                    }
            )
            .accessibilityLabel(BrowserLocalization.string("side_apps_resize"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    onCommit(width + 24)
                case .decrement:
                    onCommit(width - 24)
                @unknown default:
                    break
                }
            }
    }
}

private struct SideAppLoadingBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.14))
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * min(max(progress, 0.05), 1))
            }
        }
        .frame(height: 2.5)
        .accessibilityHidden(true)
    }
}

struct SideAppIconView: View {
    let app: BrowserSideApp
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(.quaternary)

            if let favicon = app.favicon {
                FaviconArtwork(image: favicon)
                    .padding(size * 0.14)
            } else {
                Image(systemName: app.fallbackSymbolName)
                    .font(.system(size: size * 0.52, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct SidebarSideAppsDock: View {
    let model: BrowserWindowModel

    @State private var isAddPopoverPresented = false
    @State private var editingApp: BrowserSideApp?

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(model.sortedSideApps) { app in
                        sideAppButton(app)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                isAddPopoverPresented = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(SidebarControlStyle())
            .help(BrowserLocalization.string("side_apps_add"))
            .accessibilityLabel(BrowserLocalization.string("side_apps_add"))
            .popover(isPresented: $isAddPopoverPresented, arrowEdge: .top) {
                AddSideAppPopover(model: model) {
                    isAddPopoverPresented = false
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
        .popover(item: $editingApp, arrowEdge: .top) { app in
            EditSideAppPopover(model: model, app: app) {
                editingApp = nil
            }
        }
    }

    private func sideAppButton(_ app: BrowserSideApp) -> some View {
        let isActive = model.activeSideAppID == app.id
        return Button {
            model.toggleSideApp(app.id)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                SideAppIconView(app: app, size: 22)
                    .frame(width: 30, height: 30)
                    .background {
                        if isActive {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.accentColor.opacity(0.2))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                                }
                        }
                    }

                if app.engine != nil {
                    Circle()
                        .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.55))
                        .frame(width: 5, height: 5)
                        .offset(x: -2, y: -2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(SidebarControlStyle(showsHover: !isActive))
        .help(app.displayTitle)
        .accessibilityLabel(app.displayTitle)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .contextMenu {
            Button(isActive
                ? BrowserLocalization.string("close")
                : BrowserLocalization.string("side_apps_open")) {
                model.toggleSideApp(app.id)
            }
            if isActive, model.canSendCurrentPageToSideApp {
                Button(BrowserLocalization.string(
                    "side_apps_send_page_help",
                    app.displayTitle
                )) {
                    Task { await model.sendCurrentPageContextToActiveSideApp() }
                }
            }
            if app.engine != nil {
                Button(BrowserLocalization.string("reload")) {
                    model.openSideApp(app.id)
                    model.sideAppReload()
                }
            }
            Button(BrowserLocalization.string("side_apps_open_in_tab")) {
                _ = model.openTab(url: app.effectiveURL, inBackground: false)
            }
            Divider()
            Button(BrowserLocalization.string("side_apps_move_left")) {
                model.moveSideApp(app.id, by: -1)
            }
            .disabled(model.sortedSideApps.first?.id == app.id)
            Button(BrowserLocalization.string("side_apps_move_right")) {
                model.moveSideApp(app.id, by: 1)
            }
            .disabled(model.sortedSideApps.last?.id == app.id)
            Divider()
            Button(BrowserLocalization.string("side_apps_edit")) {
                editingApp = app
            }
            Button(BrowserLocalization.string("side_apps_remove"), role: .destructive) {
                model.removeSideApp(app.id)
            }
        }
    }
}

struct AddSideAppPopover: View {
    let model: BrowserWindowModel
    let onDismiss: () -> Void

    @State private var urlInput = ""
    @State private var titleInput = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(BrowserLocalization.string("side_apps_add_title"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text(BrowserLocalization.string("side_apps_presets"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                    spacing: 6
                ) {
                    ForEach(SideAppPreset.catalog) { preset in
                        presetButton(preset)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text(BrowserLocalization.string("side_apps_custom_url"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField(
                    BrowserLocalization.string("side_apps_url_placeholder"),
                    text: $urlInput
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit(submitCustom)

                TextField(
                    BrowserLocalization.string("side_apps_name_placeholder"),
                    text: $titleInput
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit(submitCustom)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    Button(BrowserLocalization.string("cancel"), action: onDismiss)
                    Button(BrowserLocalization.string("side_apps_add_action"), action: submitCustom)
                        .buttonStyle(.borderedProminent)
                        .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func presetButton(_ preset: SideAppPreset) -> some View {
        let alreadyAdded = model.sideApps.contains {
            $0.url.host?.lowercased() == preset.url.host?.lowercased()
                && $0.url.path == preset.url.path
        }
        return Button {
            _ = model.addSideAppPreset(preset, openImmediately: true)
            onDismiss()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: preset.symbolName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(preset.aiProvider != nil ? Color.accentColor : .secondary)
                    .frame(width: 16)
                Text(preset.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if alreadyAdded {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                Color.primary.opacity(alreadyAdded ? 0.08 : 0.045),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func submitCustom() {
        switch model.addSideApp(title: titleInput, urlString: urlInput, openImmediately: true) {
        case .success:
            errorMessage = nil
            onDismiss()
        case let .failure(error):
            errorMessage = error.localizedMessage
        }
    }
}

struct EditSideAppPopover: View {
    let model: BrowserWindowModel
    let app: BrowserSideApp
    let onDismiss: () -> Void

    @State private var titleInput = ""
    @State private var urlInput = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(BrowserLocalization.string("side_apps_edit"))
                .font(.headline)

            TextField(
                BrowserLocalization.string("side_apps_name_placeholder"),
                text: $titleInput
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit(save)

            TextField(
                BrowserLocalization.string("side_apps_url_placeholder"),
                text: $urlInput
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit(save)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(BrowserLocalization.string("cancel"), action: onDismiss)
                Button(BrowserLocalization.string("done"), action: save)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 280)
        .onAppear {
            titleInput = app.title
            urlInput = app.url.absoluteString
        }
    }

    private func save() {
        switch model.updateSideApp(app.id, title: titleInput, urlString: urlInput) {
        case .success:
            errorMessage = nil
            onDismiss()
        case let .failure(error):
            errorMessage = error.localizedMessage
        }
    }
}
