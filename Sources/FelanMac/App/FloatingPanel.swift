import AppKit
import SwiftUI

@MainActor
final class FloatingPanel: NSPanel {
  var onDismiss: (() -> Void)?
  var onSettings: (() -> Void)?
  var onSizeChange: (() -> Void)?

  private let width: CGFloat
  private let fittingHeight: () -> CGFloat

  /// `cornerRadius` must match the rounded shape the SwiftUI content draws.
  init<Content: View>(rootView: Content, width: CGFloat, cornerRadius: CGFloat) {
    let host = FittingHostingView(rootView: rootView.frame(width: width))
    host.sizingOptions = [.intrinsicContentSize]
    host.safeAreaRegions = []
    // Without the mask the window keeps square, faintly drawn corners, and macOS outlines that
    // square in the window shadow.
    host.wantsLayer = true
    host.layer?.cornerRadius = cornerRadius
    host.layer?.cornerCurve = .continuous
    host.layer?.masksToBounds = true
    self.width = width
    self.fittingHeight = { host.intrinsicContentSize.height }

    super.init(
      contentRect: NSRect(x: 0, y: 0, width: width, height: 1),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )

    isReleasedWhenClosed = false
    isFloatingPanel = true
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .popUpMenu
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
    contentView = host
    host.onSizeChange = { [weak self] in self?.onSizeChange?() }
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    if isKeyWindow, modifiers == .command, event.charactersIgnoringModifiers == ",", let onSettings {
      onSettings()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func cancelOperation(_ sender: Any?) {
    if let onDismiss { onDismiss() } else { super.cancelOperation(sender) }
  }

  override func keyDown(with event: NSEvent) {
    if event.charactersIgnoringModifiers == "\u{1B}", let onDismiss {
      onDismiss()
    } else {
      super.keyDown(with: event)
    }
  }

  func place(below anchor: NSRect?, on screen: NSScreen) {
    let visible = screen.visibleFrame
    let top = min(anchor?.minY ?? visible.maxY, visible.maxY) - 6
    let maxHeight = max(1, visible.height - 50)
    let height = min(maxHeight, max(1, ceil(fittingHeight())))
    let itemRight = anchor?.maxX ?? screen.frame.maxX
    let left = max(screen.frame.minX + 8, min(itemRight - 32, screen.frame.maxX - width - 8))
    let frame = NSRect(x: left, y: top - height, width: width, height: height)
    guard self.frame != frame else { return }
    setFrame(frame, display: true)
    // The shadow follows the content's shape only when recomputed after the content changes size.
    invalidateShadow()
  }
}

private final class FittingHostingView<Content: View>: NSHostingView<Content> {
  var onSizeChange: (() -> Void)?
  private var updateQueued = false

  override func invalidateIntrinsicContentSize() {
    super.invalidateIntrinsicContentSize()
    guard !updateQueued, onSizeChange != nil else { return }
    updateQueued = true
    // Resizing the window during SwiftUI's layout can start another layout pass.
    Task { @MainActor [weak self] in
      guard let self else { return }
      updateQueued = false
      onSizeChange?()
    }
  }
}
