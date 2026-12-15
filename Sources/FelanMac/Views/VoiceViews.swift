import FelanCore
import SwiftUI

struct VoiceDock: View {
  let model: AppModel

  private var palette = PanelPalette()

  var body: some View {
    Group {
      if model.voiceShown {
        VStack(spacing: 0) {
          VoiceLiveRow(model: model)
          if model.voiceProblem == nil {
            VoiceCaptions(voice: model.voice, maxHeight: 66)
              .frame(height: 66, alignment: .top)
              .padding(.top, 9)
              .padding(.horizontal, 4)
          }
        }
        .padding(10)
        .background(palette.fill, in: .rect(cornerRadius: 18))
      } else {
        Button(action: model.startCall) {
          HStack(spacing: 9) {
            Image(systemName: "waveform")
              .font(.system(size: 16))
              .accessibilityHidden(true)
            Text("Start call").fontWeight(.semibold)
            Spacer(minLength: 4)
            Text("or hold right ⌥ to talk")
              .font(.system(size: 12))
              .foregroundStyle(model.sessions.isEmpty ? Color.secondary : .white)
          }
          .foregroundStyle(model.sessions.isEmpty ? Color.primary : .white)
          .padding(.horizontal, 16)
          .frame(height: 42)
        }
        .buttonStyle(PanelControlStyle(tone: model.sessions.isEmpty ? .standard : .primary, radius: 21))
        .accessibilityLabel("Start call")
        .accessibilityHint("or hold right ⌥ to talk")
      }
    }
    .padding(10)
  }
}

struct VoiceLiveRow: View {
  let model: AppModel
  private var palette = PanelPalette()

  var body: some View {
    if let problem = model.voiceProblem {
      problemRow(problem)
    } else {
      HStack(spacing: 10) {
        if model.inVoice {
          VoiceWaveform(voice: model.voice)
            .foregroundStyle(model.voice.phase == .speaking ? Color.white : .primary)
            .frame(width: 36, height: 36)
            .background(model.voice.phase == .speaking ? PanelPalette.green : palette.raised, in: Circle())
        } else {
          FelanMarkView(height: 18)
            .frame(width: 36, height: 36)
            .background(palette.raised, in: Circle())
        }
        voiceText(title: voiceLabel, subtitle: voiceSubtitle)
        if model.inVoice && model.voice.mode == .call {
          PanelIconButton("End call", symbol: "phone.down.fill", tone: .end,
                          tooltip: "End call  double-tap right ⌥", action: model.endCall)
        }
      }
    }
  }

  private var voiceLabel: String {
    switch model.voice.phase {
    case .off: "Hold right ⌥ to reply"
    case .connecting: "Connecting"
    case .speaking: "Speaking"
    case .listening: model.voice.micMuted ? "Muted" : "Listening"
    }
  }

  private var voiceSubtitle: String {
    if model.voice.mode == .pushToTalk && model.voice.phase == .listening { return "Release right ⌥ to send" }
    return model.focusedSession?.title ?? "All sessions"
  }

  private func voiceText(title: String, subtitle: String, wraps: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: title)
        .fontWeight(.semibold)
        .frame(height: 17)
      Text(verbatim: subtitle)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(wraps ? nil : 1)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private func problemRow(_ problem: VoiceProblem) -> some View {
    let mic = problem == .micBlocked
    return VStack(spacing: 10) {
      HStack(spacing: 10) {
        Image(systemName: mic ? "mic.slash.fill" : "phone.down.fill")
          .font(.system(size: 16))
          .foregroundStyle(palette.warning)
          .frame(width: 36, height: 36)
          .background(palette.raised, in: Circle())
          .accessibilityHidden(true)
        voiceText(title: mic ? "Felan can't hear you" : "Call dropped", subtitle: mic
                  ? "Microphone access is off in System Settings."
                  : "The voice connection closed. Your sessions keep running.", wraps: true)
        PanelIconButton("Dismiss", symbol: "xmark", tone: .plain, action: model.dismissVoiceProblem)
      }
      PanelActionButton(mic ? "Open Settings" : "Call again", height: 36, action: model.fixVoiceProblem)
    }
  }
}

private struct VoiceWaveform: View {
  let voice: VoiceStatus
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if !reduceMotion && (voice.phase == .speaking || (voice.phase == .listening && !voice.micMuted)) {
      TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
        let t = context.date.timeIntervalSinceReferenceDate
        let loudness = voice.phase == .speaking ? 0.95 : voice.captions.last?.speaker == .user ? 0.85 : 0.25
        let level = loudness * (0.45 + 0.55 * abs(sin(t / 0.310) * sin(t / 0.127 + 1)))
        bars { index in
          let shape = 1 - abs(Double(index) - 2) / 5
          return max(0.18, min(1, level * shape * (1 + 0.45 * sin(t / 0.090 + Double(index) * 1.9))))
        }
      }
      .accessibilityHidden(true)
    } else {
      bars { _ in 0.18 }
        .accessibilityHidden(true)
    }
  }

  private func bars(_ scale: @escaping (Int) -> Double) -> some View {
    HStack(spacing: 2) {
      ForEach(0..<5) { index in
        Capsule()
          .frame(width: 2.5, height: 17 * scale(index))
      }
    }
    .frame(height: 17)
  }
}

struct VoiceCaptions: View {
  let voice: VoiceStatus
  let maxHeight: CGFloat
  private var palette = PanelPalette()

  var body: some View {
    ViewThatFits(in: .vertical) {
      lines.fixedSize(horizontal: false, vertical: true)
      ScrollViewReader { proxy in
        ScrollView {
          lines
        }
        .onChange(of: voice.captions, initial: true) { _, _ in
          proxy.scrollTo("caption-end", anchor: .bottom)
        }
        .defaultScrollAnchor(.bottom)
        .scrollIndicators(.hidden)
      }
    }
    .frame(maxHeight: maxHeight, alignment: .topLeading)
  }

  private var lines: some View {
    VStack(alignment: .leading, spacing: 6) {
      if voice.captions.isEmpty && voice.mode == .call {
        Text("Ask about any session, or tell one what to do.")
          .foregroundStyle(.secondary)
      }
      ForEach(voice.captions) { caption in
        switch caption.speaker {
        case .user:
          Text("\(Text("You").fontWeight(.semibold))  \(caption.text)")
            .foregroundStyle(.secondary)
        case .felan:
          Text(verbatim: caption.text)
        case .action:
          Label {
            Text(verbatim: caption.text)
              .foregroundStyle(.secondary)
          } icon: {
            Image(systemName: "arrow.turn.down.right")
              .foregroundStyle(palette.go)
              .accessibilityHidden(true)
          }
          .font(.system(size: 11))
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .bottom) { Color.clear.frame(height: 0).id("caption-end") }
  }
}
