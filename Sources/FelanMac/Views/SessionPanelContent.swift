import FelanCore
import SwiftUI

struct NewSessionMenu: View {
  var model: AppModel
  var prominent: Bool

  private var folders: [String] {
    var seen = Set<String>()
    return model.sessions.sorted { $0.lastActivity > $1.lastActivity }.map(\.cwd)
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  var body: some View {
    Menu {
      Text("New session in")
      ForEach(folders, id: \.self) { folder in
        Button {
          model.newSession(in: folder)
        } label: {
          Label { Text(verbatim: (folder as NSString).abbreviatingWithTildeInPath) } icon: { Image(systemName: "folder") }
        }
      }
      Divider()
      Button("Choose folder…", action: model.chooseFolderForNewSession)
    } label: {
      if prominent {
        Text("New session").fontWeight(.semibold)
      } else {
        PanelIcon("square.and.pencil")
      }
    }
    .menuStyle(.button)
    .buttonStyle(PanelMenuButtonStyle(prominent: prominent))
    .menuIndicator(.hidden)
    .menuOrder(.fixed)
    .fixedSize(horizontal: !prominent, vertical: true)
    .accessibilityLabel("New session")
    .help("New session")
  }
}

struct SessionPanelContent: View {
  var model: AppModel
  var now: Date
  let clearSearch: () -> Void

  var body: some View {
    let rows = SessionPresentation.results(model.sessions, query: model.query, showOlder: model.showOlder, now: now)
    let hasQuery = !SessionPresentation.searchQuery(model.query).isEmpty
    let pickedID = hasQuery && rows.indices.contains(model.pick) ? rows[model.pick].id : nil
    ScrollViewReader { proxy in
      ViewThatFits(in: .vertical) {
        content(rows: rows, pickedID: pickedID)
          .fixedSize(horizontal: false, vertical: true)
        ScrollView {
          content(rows: rows, pickedID: pickedID)
        }
        .scrollIndicators(.hidden)
      }
      .onChange(of: pickedID) { _, id in
        if let id { proxy.scrollTo(id) }
      }
    }
  }

  private func content(rows: [SessionSummary], pickedID: String?) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if let failure = model.openFailure {
        OpenFailureNotice(failure: failure, model: model)
          .padding(.top, 8)
      }
      if model.sessions.isEmpty {
        emptySessions
      } else {
        sessionList(rows: rows, pickedID: pickedID)
      }
      if !model.subscriptions.isEmpty {
        LimitsSection(model: model, now: now)
      }
    }
    .padding(.horizontal, 10)
    .padding(.bottom, 10)
  }

  private var emptySessions: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("No sessions yet").fontWeight(.semibold)
      Text("Start one here, or run `felan` in a terminal and it shows up in this list.")
        .foregroundStyle(.secondary)
        .padding(.top, 3)
        .padding(.bottom, 14)
        .fixedSize(horizontal: false, vertical: true)
      NewSessionMenu(model: model, prominent: true)
    }
    .padding(.horizontal, 8)
    .padding(.top, 6)
    .padding(.bottom, 8)
  }

  private func sessionList(rows: [SessionSummary], pickedID: String?) -> some View {
    let query = SessionPresentation.searchQuery(model.query)
    let older = model.sessions.count { SessionPresentation.isOlder($0, now: now) }
    return VStack(alignment: .leading, spacing: 0) {
      SectionHeading(title: query.isEmpty ? "Recent" : rows.isEmpty ? "" : "\(rows.count) of \(model.sessions.count) sessions") {
        if query.isEmpty && older > 0 {
          Button(model.showOlder ? "Recent only" : "Show \(older) older") {
            model.showOlder.toggle()
            model.pick = 0
          }
          .buttonStyle(PanelLinkStyle())
        }
      }
      if rows.isEmpty, !query.isEmpty {
        Text("No session matches \"\(query)\".")
          .foregroundStyle(.secondary)
          .padding(.horizontal, 8)
          .padding(.bottom, 8)
        Button("Clear search", action: clearSearch)
          .buttonStyle(PanelLinkStyle())
          .padding(.leading, 2)
      } else {
        ForEach(rows) { session in
          SessionRow(session: session, now: now, selected: pickedID == session.id) {
            model.openSession(session.id)
          }
          .id(session.id)
        }
      }
    }
  }
}

struct SectionHeading<Trailing: View>: View {
  let title: String
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack {
      Text(verbatim: title)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      trailing
    }
    .frame(height: 24)
    .padding(.leading, 6)
    .padding(.top, 6)
  }
}

private struct SessionRow: View {
  let session: SessionSummary
  let now: Date
  let selected: Bool
  let action: () -> Void
  private var palette = PanelPalette()

  var body: some View {
    let subtitle = SessionPresentation.rowSubtitle(session)
    Button(action: action) {
      HStack(alignment: .top, spacing: 9) {
        glyph
          .frame(width: 18, height: 18)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 9) {
            Text(verbatim: session.title)
              .fontWeight(.medium)
              .lineLimit(1)
              .frame(maxWidth: .infinity, alignment: .leading)
            TimelineView(.periodic(from: .now, by: 1)) { context in
              Text(verbatim: SessionPresentation.rowStatus(session, now: max(now, context.date)))
            }
              .font(.system(size: 11).monospacedDigit())
              .foregroundStyle(statusColor)
              .fixedSize(horizontal: true, vertical: false)
          }
          .frame(height: 18)
          if !subtitle.isEmpty {
            Text(verbatim: subtitle)
              .font(.system(size: 11))
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .frame(height: 14)
          }
        }
      }
      .padding(.horizontal, 8)
      .padding(.top, 6)
      .padding(.bottom, 7)
    }
    .buttonStyle(SessionRowStyle(selected: selected))
    .accessibilityAddTraits(selected ? .isSelected : [])
    .help(subtitle.isEmpty ? session.title : "\(session.title)\n\(subtitle)")
  }

  private var statusColor: Color {
    switch session.run {
    case .running: palette.go
    case .waiting: palette.warning
    default: .secondary
    }
  }

  @ViewBuilder private var glyph: some View {
    switch session.run {
    case .running:
      FelanMarkView(height: 13).foregroundStyle(palette.go)
    case .waiting:
      Image(systemName: "questionmark.circle.fill").font(.system(size: 14)).foregroundStyle(palette.warning)
    default:
      Image(systemName: "checkmark").font(.system(size: 12)).foregroundStyle(.tertiary)
    }
  }
}

private struct SessionRowStyle: ButtonStyle {
  let selected: Bool
  @State private var hovered = false
  private var palette = PanelPalette()

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 12)
    configuration.label
      .background(configuration.isPressed || selected ? palette.raised : hovered ? palette.fill : .clear, in: shape)
      .contentShape(shape)
      .onHover { hovered = $0 }
  }
}

private struct OpenFailureNotice: View {
  let failure: OpenFailure
  let model: AppModel
  private var palette = PanelPalette()

  var body: some View {
    HStack(alignment: .top, spacing: 9) {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(palette.warning)
        .frame(width: 16)
        .padding(.top, 3)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text("Couldn't open \(failure.title)")
          .fontWeight(.semibold)
        Text("The \(failure.tool) command failed with exit code \(failure.exitCode).")
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          .padding(.top, 1)
          .padding(.bottom, 9)
        HStack(spacing: 6) {
          PanelActionButton("Try again", action: model.retryFailedOpen)
          PanelActionButton("Settings…", action: model.openSettings)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      PanelIconButton("Dismiss", symbol: "xmark", tone: .plain, size: 26, action: model.dismissFailure)
        .padding(.top, -3)
    }
    .padding(.leading, 12)
    .padding(.trailing, 6)
    .padding(.top, 10)
    .padding(.bottom, 11)
    .background(palette.fill, in: .rect(cornerRadius: 14))
  }
}
