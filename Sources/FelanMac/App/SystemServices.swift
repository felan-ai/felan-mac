import AppKit
@preconcurrency import ApplicationServices
import AVFoundation
import FelanCore
import OSLog
import ServiceManagement
import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Notifier()
  var onOpenSession: ((String) -> Void)?

  // UserNotifications requires an app bundle when running on macOS.
  private lazy var center = Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
  private nonisolated static let logger = Logger(subsystem: "ai.felan.mac", category: "notifications")

  private override init() { super.init() }

  func requestAuthorization() {
    center?.delegate = self
    center?.requestAuthorization(options: [.alert, .sound]) { _, error in
      if let error {
        let error = error as NSError
        Self.logger.error("Notification authorization failed: \(error.domain, privacy: .public) \(error.code, privacy: .public) \(error.localizedDescription, privacy: .public)")
      }
    }
  }

  func notifyWaiting(session: SessionSummary) {
    let content = UNMutableNotificationContent()
    content.title = session.title
    content.body = session.question?.text ?? "Needs you"
    content.sound = .default
    center?.add(UNNotificationRequest(identifier: session.id, content: content, trigger: nil)) { error in
      if let error { Self.logger.error("Notification delivery failed: \(error.localizedDescription, privacy: .private)") }
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    let id = response.notification.request.identifier
    await MainActor.run { onOpenSession?(id) }
  }
}

@MainActor
enum Permissions {
  enum PrivacyPane: String {
    case microphone = "Privacy_Microphone"
    case accessibility = "Privacy_Accessibility"
  }

  static func microphoneGranted() -> Bool {
    AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
  }

  static func requestMicrophone() async -> Bool {
    await AVCaptureDevice.requestAccess(for: .audio)
  }

  static func accessibilityGranted() -> Bool {
    AXIsProcessTrusted()
  }

  static func promptAccessibility() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
  }

  static func openPrivacySettings(_ pane: PrivacyPane) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)") {
      NSWorkspace.shared.open(url)
    }
  }
}

@MainActor
enum LoginItem {
  static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

  static func set(_ on: Bool) throws {
    let service = SMAppService.mainApp
    switch (on, service.status) {
    case (true, .enabled), (true, .requiresApproval), (false, .notRegistered): break
    case (true, _): try service.register()
    case (false, _): try service.unregister()
    }
  }
}
