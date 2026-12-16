import AVFoundation
import FelanCore
import SwiftUI

extension OpenerKind {
  var displayLabel: String {
    switch self {
    case .herdr: "herdr in WezTerm"
    case .wezterm: "WezTerm"
    case .terminal: "Terminal"
    case .iterm: "iTerm2"
    case .custom: "Custom command"
    }
  }

  var explanation: String {
    switch self {
    case .herdr:
      "If a herdr pane already has the session, Felan switches to it. Otherwise it opens a herdr tab in the session folder. WezTerm comes to the front because herdr runs in it."
    case .wezterm:
      "Opens a WezTerm window in the session folder."
    case .terminal:
      "Opens a Terminal window in the session folder. macOS asks once to let Felan control Terminal."
    case .iterm:
      "Opens an iTerm2 window in the session folder. macOS asks once to let Felan control iTerm2."
    case .custom:
      "Felan replaces {folder} with the session folder and {felan} with the command that opens the session, and quotes both."
    }
  }
}

struct SetupContent: View {
  let model: AppModel

  private var ready: Bool { model.micGranted && model.accessibilityGranted }

  var body: some View {
    VStack(spacing: 0) {
      PanelHeader(title: "Set up Felan", summary: ready
                  ? "Ready. Hold right ⌥ in any app to talk."
                  : "Sessions already work. Voice needs two permissions.") { EmptyView() }
      VStack(spacing: 0) {
        Step(complete: true, title: "Sessions open in \(model.opener == .herdr ? "herdr" : model.opener.displayLabel)",
             note: model.opener == .herdr ? "herdr is running in WezTerm." : "Change it any time in Settings.") {
          PanelActionButton("Change…", action: model.openSettings)
        }
        if let provider = model.voice.provider, !provider.isEmpty {
          Step(complete: true, title: "Voice login", note: provider) { EmptyView() }
        }
        Step(complete: model.micGranted, title: "Microphone", note: "Opens only while you talk or during a call.") {
          if !model.micGranted {
            PanelActionButton("Allow", action: model.requestMicrophone)
          }
        }
        Step(complete: model.accessibilityGranted, title: "Right ⌥ in every app", note: "macOS calls this Accessibility access.") {
          if !model.accessibilityGranted {
            PanelActionButton("Open Settings", action: model.openAccessibilitySettings)
          }
        }
      }
      .padding(.horizontal, 10)
      .padding(.bottom, 10)
      PanelActionButton(ready ? "Show my sessions" : "Skip voice for now", tone: ready ? .primary : .standard,
                        height: 36, action: model.finishSetup)
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .padding(.bottom, 12)
    }
  }

  private struct Step<Trailing: View>: View {
    let complete: Bool
    let title: String
    let note: String
    @ViewBuilder var trailing: Trailing
    private var palette = PanelPalette()

    var body: some View {
      HStack(spacing: 10) {
        Group {
          if complete {
            Image(systemName: "checkmark.circle.fill")
              .font(.system(size: 15))
              .foregroundStyle(palette.go)
              .accessibilityLabel("Done")
          } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
          }
        }
        .frame(width: 20)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: title).fontWeight(.medium)
            .frame(height: 18)
          Text(verbatim: note)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        trailing
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 9)
    }
  }
}

struct SettingsForm: View {
  let model: AppModel

  var body: some View {
    Form {
      Section {
        Picker("Open sessions in", selection: Binding(get: { model.opener }, set: model.setOpener)) {
          ForEach(model.installedOpeners, id: \.self) { opener in
            Text(verbatim: opener.displayLabel).tag(opener)
          }
        }
        .pickerStyle(.menu)

        if model.opener == .custom {
          VStack(alignment: .leading, spacing: 6) {
            Text("Command")
            TextField("Command", text: Binding(get: { model.customCommand }, set: model.setCustomCommand))
              .labelsHidden()
              .font(.system(size: 12, design: .monospaced))
              .autocorrectionDisabled()
          }
        }

        LabeledContent {
          Text(verbatim: felanLocation)
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.middle)
            .help(felanLocation)
        } label: {
          settingLabel("Felan", note: "Found through your login shell.")
        }
      } header: {
        Text("Sessions")
      } footer: {
        Text(verbatim: model.opener.explanation)
      }

      Section {
        if let choices = model.voice.choices, model.canChangeVoiceSettings {
          voicePickers(choices)
        }
        LabeledContent {
          Text("Right ⌥")
        } label: {
          settingLabel("Talk key", note: "Hold to talk. Double-tap to start or end a call.")
        }
        LabeledContent("Microphone", value: AVCaptureDevice.default(for: .audio)?.localizedName ?? "Not found")
        if let provider = model.voice.provider, !provider.isEmpty {
          LabeledContent("Voice login", value: provider)
        }
      } header: {
        Text("Voice")
      } footer: {
        if model.canChangeVoiceSettings {
          Text("Changes are saved to Felan. A new model, voice or language applies from the next call.")
        }
      }

      Section("General") {
        Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: model.setOpenAtLogin))
        Toggle("Notify me when a session needs me", isOn: Binding(get: { model.notifyWhenWaiting }, set: model.setNotifyWhenWaiting))
      }
      .toggleStyle(.switch)
    }
    .formStyle(.grouped)
    .tint(PanelPalette.green)
    .frame(width: 540)
  }

  private var felanLocation: String {
    guard let path = model.tools.felan else { return "Not found" }
    let abbreviated = (path as NSString).abbreviatingWithTildeInPath
    guard let version = model.tools.felanVersion else { return abbreviated }
    return "\(version) · \(abbreviated)"
  }

  @ViewBuilder
  private func voicePickers(_ choices: VoiceChoices) -> some View {
    let current = choices.models.first { $0.model == model.voice.model }
    if choices.models.count > 1 {
      Picker("Voice model", selection: Binding(get: { model.voice.model ?? "" }, set: { model.setVoiceSetting(.model($0)) })) {
        ForEach(choices.models) { option in
          Text(verbatim: option.available ? option.label : "\(option.label) (not signed in)").tag(option.model)
            .disabled(!option.available)
        }
      }
      .pickerStyle(.menu)
    }
    if let current, !current.voices.isEmpty {
      Picker("Voice", selection: Binding(get: { model.voice.voice ?? "" }, set: { model.setVoiceSetting(.voice($0.isEmpty ? nil : $0)) })) {
        Text("Provider default").tag("")
        ForEach(current.voices, id: \.self) { voice in
          Text(verbatim: voice).tag(voice)
        }
      }
      .pickerStyle(.menu)
    }
    Picker(selection: Binding(get: { model.voice.language ?? "" }, set: { model.setVoiceSetting(.language($0.isEmpty ? nil : $0)) })) {
      Text("Auto").tag("")
      ForEach(choices.languages) { language in
        Text(verbatim: language.label).tag(language.id)
      }
    } label: {
      settingLabel("Language", note: "Auto answers in the language you speak.")
    }
    .pickerStyle(.menu)
    Picker("Session updates", selection: Binding(get: { model.voice.updates }, set: { model.setVoiceSetting(.updates($0)) })) {
      Text("Speak right away").tag(VoiceUpdateDelivery.immediate)
      Text("Wait until I next speak").tag(VoiceUpdateDelivery.afterYouSpeak)
    }
    .pickerStyle(.menu)
  }

  private func settingLabel(_ title: LocalizedStringKey, note: LocalizedStringKey) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(title)
      Text(note)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
  }
}
