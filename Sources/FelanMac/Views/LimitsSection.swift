import FelanCore
import SwiftUI

struct LimitsSection: View {
  var model: AppModel
  var now: Date
  private var palette = PanelPalette()

  var body: some View {
    VStack(spacing: 0) {
      SectionHeading(title: "Limits") { EmptyView() }
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
        ForEach(model.subscriptions) { subscription in
          let selected = model.expandedLimit == subscription.provider
          LimitTile(limit: LimitPresentation(subscription, now: now), expanded: selected) {
            model.expandedLimit = selected ? nil : subscription.provider
          }
        }
      }
      if let subscription = model.subscriptions.first(where: { $0.provider == model.expandedLimit }) {
        let limit = LimitPresentation(subscription, now: now)
        if !limit.details.isEmpty {
          detail(limit.details)
            .padding(.top, 8)
        }
      }
    }
  }

  private func detail(_ lines: [LimitPresentation.Detail]) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
        HStack(spacing: 8) {
          Text(verbatim: line.label)
          Spacer(minLength: 0)
          if let reset = line.reset {
            Text("\(Text(verbatim: line.usage).fontWeight(.medium).foregroundStyle(.primary)) · \(reset)")
          } else {
            Text(verbatim: line.usage).fontWeight(.medium).foregroundStyle(.primary)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
    .font(.system(size: 11).monospacedDigit())
    .foregroundStyle(.secondary)
    .padding(.horizontal, 12)
    .padding(.top, 11)
    .padding(.bottom, 10)
    .background(palette.fill, in: .rect(cornerRadius: 14))
  }
}

private struct LimitTile: View {
  let limit: LimitPresentation
  let expanded: Bool
  let toggle: () -> Void
  private var palette = PanelPalette()

  var body: some View {
    if limit.details.isEmpty {
      tile.background(palette.fill, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    } else {
      Button(action: toggle) { tile }
        .buttonStyle(PanelControlStyle(tone: .subtle, radius: 14, selected: expanded))
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }
  }

  private var tile: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(verbatim: limit.label)
          .font(.system(size: 13, weight: .semibold))
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        if let text = limit.windowText {
          HStack(spacing: 4) {
            if limit.warns {
              Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .accessibilityHidden(true)
            }
            Text(verbatim: text)
              .font(.system(size: 11, weight: limit.warns ? .semibold : .regular).monospacedDigit())
              .lineLimit(1)
          }
          .foregroundStyle(limit.warns ? palette.warning : Color.secondary)
          .layoutPriority(1)
        }
      }
      .frame(height: 18)
      if let message = limit.message {
        Text(verbatim: message)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .padding(.top, 3)
      }
      if let progress = limit.progress {
        Capsule()
          .fill(palette.raised)
          .overlay(alignment: .leading) {
            GeometryReader { proxy in
              Capsule().fill(limit.warns ? palette.warning : Color.secondary)
                .frame(width: proxy.size.width * progress)
            }
          }
          .frame(height: 4)
          .padding(.top, 8)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, 9)
    .padding(.bottom, 11)
  }
}
