import FelanCore
import SwiftUI

/// Content of the menu bar panel: home, setup or stopped screen plus the voice dock.
struct PanelRootView: View {
  @Bindable var model: AppModel
  @FocusState private var searchFocused: Bool
  private var palette = PanelPalette()

  var body: some View {
    // A hidden panel keeps its window, and SwiftUI keeps laying out content that is never shown, which
    // costs a third of a core during calls. Building the content only while open avoids that.
    if model.panelOpen { content }
  }

  private var content: some View {
    GlassEffectContainer(spacing: 0) {
      VStack(spacing: 0) {
        if model.daemon == .stopped || model.daemon == .starting {
          stopped
        } else if model.screen == .setup {
          SetupContent(model: model)
        } else {
          home
        }
      }
      .font(.system(size: 13))
      .frame(width: 376)
      .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
  }

  private var home: some View {
    VStack(spacing: 0) {
      PanelHeader(title: "Felan", summary: summary) {
        if !model.sessions.isEmpty { NewSessionMenu(model: model, prominent: false) }
        appMenu
      }
      if !model.sessions.isEmpty { search }
      // Row status times tick on their own each second; the list only needs minutes.
      TimelineView(.periodic(from: .now, by: 60)) { context in
        SessionPanelContent(model: model, now: context.date, clearSearch: clearSearch)
      }
      VoiceDock(model: model)
    }
  }

  private var stopped: some View {
    VStack(spacing: 0) {
      PanelHeader(title: "Felan", summary: summary, dimMark: true) { appMenu }
      Text("Start the daemon to see your sessions and use voice.")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
      HStack(spacing: 8) {
        PanelActionButton("Show logs", height: 36, action: model.showLogs)
        PanelActionButton("Start daemon", tone: .primary, height: 36, action: model.startDaemon)
          .disabled(model.daemon == .starting)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 12)
    }
  }

  private var summary: String {
    SessionPresentation.headerSummary(model.sessions, daemon: model.daemon)
  }

  private var search: some View {
    HStack(spacing: 7) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 12.5))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      TextField("Search sessions", text: Binding(get: { model.query }, set: { query in
        guard query != model.query else { return }
        model.query = query
        model.pick = 0
      }))
      .textFieldStyle(.plain)
      .autocorrectionDisabled()
      .focused($searchFocused)
      .onChange(of: model.panelOpen, initial: true) { _, isOpen in searchFocused = isOpen }
      .onKeyPress(keys: [.upArrow, .downArrow]) { key in
        guard key.modifiers.isEmpty else { return .ignored }
        model.movePick(key.key == .upArrow ? -1 : 1)
        return .handled
      }
      .onKeyPress(.escape) {
        guard !model.query.isEmpty else { return .ignored }
        clearSearch()
        return .handled
      }
      .onSubmit(model.openPicked)
      if !model.query.isEmpty {
        PanelIconButton("Clear search", symbol: "xmark.circle.fill", tone: .plain, size: 24,
                        color: .secondary, action: clearSearch)
      }
    }
    .padding(.leading, 11)
    .padding(.trailing, 4)
    .frame(height: 32)
    .background(palette.fill, in: Capsule())
    .overlay {
      if searchFocused { Capsule().strokeBorder(palette.go.opacity(0.65), lineWidth: 2) }
    }
    .padding(.horizontal, 10)
    .padding(.bottom, 2)
  }

  private func clearSearch() {
    model.query = ""
    model.pick = 0
    searchFocused = true
  }

  private var appMenu: some View {
    Menu {
      Button(action: model.openSettings) { Label("Settings…", systemImage: "gearshape") }
        .keyboardShortcut(",", modifiers: .command)
      Button(action: model.showLogs) { Label("Show logs", systemImage: "doc.text") }
      if model.daemon == .ready {
        Divider()
        Button(action: model.restartDaemon) { Label("Restart daemon", systemImage: "arrow.clockwise") }
        Button(role: .destructive, action: model.stopDaemon) { Label("Stop daemon", systemImage: "stop.fill") }
      }
      Divider()
      Button(action: model.quit) { Label("Quit Felan", systemImage: "power") }
        .keyboardShortcut("q", modifiers: .command)
      let felan = model.tools.felanVersion ?? model.daemonInfo?.clientVersion ?? "Not found"
      let daemon = model.daemonInfo?.daemonVersion ?? "Not found"
      Text("Felan \(felan) · daemon \(daemon)")
    } label: {
      PanelIcon("ellipsis")
    }
    .menuStyle(.button)
    .buttonStyle(PanelMenuButtonStyle())
    .menuIndicator(.hidden)
    .menuOrder(.fixed)
    .fixedSize()
    .accessibilityLabel("More")
    .help("More")
  }
}

/// Content of the Settings window.
struct SettingsView: View {
  @Bindable var model: AppModel

  var body: some View { SettingsForm(model: model) }
}
