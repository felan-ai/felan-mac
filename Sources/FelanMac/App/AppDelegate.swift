import AppKit
import Observation
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, AppPresenting {
  private let model = AppModel()
  private var statusItem: NSStatusItem?
  private var status: StatusItemState?
  private var globalMouseMonitor: Any?
  private var localMouseMonitor: Any?
  private var settingsWindow: NSWindow?

  private lazy var panel: FloatingPanel = {
    let panel = FloatingPanel(rootView: PanelRootView(model: model), width: 376, cornerRadius: 26)
    panel.onDismiss = { [weak self] in self?.hidePanel() }
    panel.onSettings = { [weak self] in self?.showSettings() }
    panel.onSizeChange = { [weak self, weak panel] in self?.placeIfVisible(panel) }
    return panel
  }()

  func applicationWillFinishLaunching(_ notification: Notification) {
    Notifier.shared.onOpenSession = { [weak self] id in self?.model.openSession(id) }
    Notifier.shared.requestAuthorization()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem = item
    if let button = item.button {
      button.target = self
      button.action = #selector(togglePanel)
    }

    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(applicationActivated(_:)), name: NSWorkspace.didActivateApplicationNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenParametersChanged), name: NSApplication.didChangeScreenParametersNotification,
      object: NSApp
    )

    model.presenter = self
    trackModel()
    model.start()
  }

  func applicationWillTerminate(_ notification: Notification) {
    stopMouseMonitors()
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
  }

  func showPanel() {
    guard !model.panelOpen else { return }
    model.panelOpen = true
    // Build the content now so the panel opens at its full height.
    panel.contentView?.layoutSubtreeIfNeeded()
    place(panel)
    panel.makeKeyAndOrderFront(nil)
    statusItem?.button?.highlight(true)
    startMouseMonitors()
  }

  func hidePanel() {
    guard model.panelOpen else { return }
    stopMouseMonitors()
    panel.orderOut(nil)
    model.panelOpen = false
    statusItem?.button?.highlight(false)
  }

  func showSettings() {
    hidePanel()
    let window: NSWindow
    if let settingsWindow {
      window = settingsWindow
    } else {
      window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 540, height: 520),
        styleMask: [.titled, .closable], backing: .buffered, defer: false
      )
      window.title = "Felan Settings"
      window.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: SettingsView(model: model))
      host.sizingOptions = []
      window.contentView = host
      settingsWindow = window
    }
    if !window.isVisible { window.center() }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  func activate(bundleIdentifier: String) {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
    apps.first(where: { !$0.isTerminated })?.activate(options: [])
  }

  private func trackModel() {
    let state = withObservationTracking {
      StatusItemState(daemon: model.daemon, sessions: model.sessions, voice: model.voice, problem: problem)
    } onChange: { [weak self] in
      Task { @MainActor in self?.trackModel() }
    }

    if status != state {
      status = state
      applyStatusItem()
      if model.panelOpen { placeIfVisible(panel) }
    }
  }

  /// The menu bar icon is the only thing Felan shows on its own, so problems the panel holds surface there.
  private var problem: String? {
    switch model.voiceProblem {
    case .micBlocked: return "Felan can't hear you"
    case .dropped: return "Call dropped"
    case nil: break
    }
    return model.openFailure.map { "Couldn't open \($0.title)" }
  }

  private func applyStatusItem() {
    guard let status, let button = statusItem?.button else { return }
    button.image = status.image()
    button.toolTip = status.label
    button.setAccessibilityLabel(status.label)
  }

  private func place(_ panel: FloatingPanel) {
    let button = statusItem?.button
    let window = button?.window
    let anchor = button.flatMap { button in window?.convertToScreen(button.convert(button.bounds, to: nil)) }
    guard let screen = window?.screen ?? NSScreen.main else { return }
    panel.place(below: anchor, on: screen)
  }

  private func placeIfVisible(_ panel: FloatingPanel?) {
    if let panel, panel.isVisible { place(panel) }
  }

  private func startMouseMonitors() {
    let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
      MainActor.assumeIsolated { self?.hidePanel() }
    }
    localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
      guard let self, let window = event.window, window !== panel,
            window.parent !== panel, window !== statusItem?.button?.window else { return event }
      hidePanel()
      return event
    }
  }

  private func stopMouseMonitors() {
    if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
    if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
    globalMouseMonitor = nil
    localMouseMonitor = nil
  }

  @objc private func togglePanel() {
    if model.panelOpen { hidePanel() } else { showPanel() }
  }

  @objc private func applicationActivated(_ notification: Notification) {
    guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          app != .current else { return }
    hidePanel()
  }

  @objc private func screenParametersChanged() {
    if model.panelOpen { placeIfVisible(panel) }
  }
}
