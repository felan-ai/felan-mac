import SwiftUI

struct PanelPalette: DynamicProperty {
  @Environment(\.colorScheme) private var scheme

  private var dark: Bool { scheme == .dark }
  private var neutral: Color { dark ? .white : .black }
  var fill: Color { neutral.opacity(dark ? 0.075 : 0.048) }
  var raised: Color { neutral.opacity(dark ? 0.13 : 0.085) }
  var pressed: Color { neutral.opacity(dark ? 0.20 : 0.14) }
  var go: Color {
    dark ? Color(red: 0.4672, green: 0.8128, blue: 0.6515) : Color(red: 0.13, green: 0.37, blue: 0.258)
  }
  var warning: Color {
    dark ? Color(red: 1, green: 179 / 255, blue: 64 / 255) : Color(red: 134 / 255, green: 66 / 255, blue: 0)
  }
  static let green = Color(red: 0.1836, green: 0.4964, blue: 0.3504)
  static let greenPressed = Color(red: 0.162, green: 0.438, blue: 0.3092)
  static let end = Color(red: 217 / 255, green: 48 / 255, blue: 37 / 255)
  static let endPressed = Color(red: 189 / 255, green: 39 / 255, blue: 29 / 255)
}

enum PanelControlTone {
  case plain, subtle, standard, primary, end
}

struct PanelControlStyle: ButtonStyle {
  var tone: PanelControlTone
  var radius: CGFloat
  var selected = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .modifier(PanelControlChrome(tone: tone, radius: radius, selected: selected, pressed: configuration.isPressed))
  }
}

struct PanelMenuButtonStyle: ButtonStyle {
  var prominent = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .fontWeight(prominent ? .semibold : .regular)
      .foregroundStyle(prominent ? Color.white : .primary)
      .frame(maxWidth: prominent ? .infinity : 30)
      .frame(height: prominent ? 36 : 30)
      .modifier(PanelControlChrome(tone: prominent ? .primary : .subtle,
                                   radius: prominent ? 18 : 15, pressed: configuration.isPressed))
  }
}

struct PanelControlChrome: ViewModifier {
  var tone: PanelControlTone
  var radius: CGFloat
  var selected = false
  var pressed = false
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hovered = false
  private var palette = PanelPalette()

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius)
    content
      .foregroundStyle(foreground)
      .background(background, in: shape)
      .contentShape(shape)
      .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
      .onHover { hovered = $0 }
  }

  private var foreground: HierarchicalShapeStyle {
    enabled ? .primary : .secondary
  }

  private var background: Color {
    if !enabled { return palette.raised }
    switch tone {
    case .plain: return pressed ? palette.pressed : hovered ? palette.raised : .clear
    case .subtle: return pressed ? palette.pressed : hovered || selected ? palette.raised : palette.fill
    case .standard: return hovered || pressed ? palette.pressed : palette.raised
    case .primary: return hovered || pressed ? PanelPalette.greenPressed : PanelPalette.green
    case .end: return hovered || pressed ? PanelPalette.endPressed : PanelPalette.end
    }
  }
}

struct PanelActionButton: View {
  let title: LocalizedStringKey
  var tone: PanelControlTone = .standard
  var height: CGFloat = 28
  let action: () -> Void
  @Environment(\.isEnabled) private var enabled

  init(_ title: LocalizedStringKey, tone: PanelControlTone = .standard, height: CGFloat = 28, action: @escaping () -> Void) {
    self.title = title
    self.tone = tone
    self.height = height
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(title)
        .fontWeight(tone == .primary ? .semibold : .medium)
        .foregroundStyle(enabled ? (tone == .primary ? Color.white : .primary) : .secondary)
        .lineLimit(1)
        .padding(.horizontal, 13)
        .frame(maxWidth: height == 36 ? .infinity : nil)
        .frame(height: height)
    }
    .buttonStyle(PanelControlStyle(tone: tone, radius: height / 2))
  }
}

struct PanelIcon: View {
  let symbol: String
  var size: CGFloat

  init(_ symbol: String, size: CGFloat = 30) {
    self.symbol = symbol
    self.size = size
  }

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: 14))
      .frame(width: size, height: size)
  }
}

struct PanelIconButton: View {
  let title: String
  let symbol: String
  var tone: PanelControlTone = .subtle
  var size: CGFloat = 30
  var color: Color? = nil
  var tooltip: String? = nil
  let action: () -> Void

  init(_ title: String, symbol: String, tone: PanelControlTone = .subtle, size: CGFloat = 30,
       color: Color? = nil, tooltip: String? = nil, action: @escaping () -> Void) {
    self.title = title
    self.symbol = symbol
    self.tone = tone
    self.size = size
    self.color = color
    self.tooltip = tooltip
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      PanelIcon(symbol, size: size)
        .foregroundStyle(color ?? (tone == .end ? .white : .primary))
    }
    .buttonStyle(PanelControlStyle(tone: tone, radius: size / 2))
    .accessibilityLabel(Text(verbatim: title))
    .help(tooltip ?? title)
  }
}

struct PanelHeader<Actions: View>: View {
  var title: String
  var summary: String?
  var dimMark = false
  @ViewBuilder var actions: Actions

  var body: some View {
    HStack(spacing: 10) {
      FelanMarkView(height: 22)
        .opacity(dimMark ? 0.5 : 1)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: title)
          .font(.system(size: 13, weight: .semibold))
          .frame(height: 17)
          .accessibilityAddTraits(.isHeader)
        if let summary {
          Text(verbatim: summary)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(height: 14)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      actions
    }
    .padding(.leading, 16)
    .padding(.trailing, 12)
    .padding(.top, 13)
    .padding(.bottom, 11)
  }
}

struct PanelLinkStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 11, weight: .medium))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 6)
      .frame(minHeight: 24)
      .modifier(PanelControlChrome(tone: .plain, radius: 8, pressed: configuration.isPressed))
  }
}
