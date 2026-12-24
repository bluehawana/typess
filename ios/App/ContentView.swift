import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var engine: DictationEngine
    @AppStorage(Shared.Key.polishStyle, store: Shared.defaults) private var polishStyle = "proofread"
    @AppStorage(Shared.Key.language, store: Shared.defaults) private var language = "system"
    @State private var copied = false

    private let languages = [("System language", "system"), ("English", "en-US"), ("中文", "zh-CN"), ("Svenska", "sv-SE")]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    dictationCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if engine.standby {
                    Section("Keyboard session") {
                        Label("Ready. Go back to your app and tap the mic on the Typess keyboard.",
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("End Session", role: .destructive) { engine.endStandby() }
                    }
                }

                Section {
                    Picker("Polish", selection: $polishStyle) {
                        Text("Off").tag("off")
                        Text("Light").tag("light")
                        Text("Proofread").tag("proofread")
                    }
                    Picker("Language", selection: $language) {
                        ForEach(languages, id: \.1) { Text($0.0).tag($0.1) }
                    }
                } header: {
                    Text("Settings")
                } footer: {
                    Text(Polisher.isAvailable
                         ? "Proofread fixes grammar and sentence structure. Light only removes filler words and fixes punctuation."
                         : "Polishing needs Apple Intelligence, which is not available on this device right now. Typess will paste exactly what it hears.")
                }

                Section {
                    Label("Settings › General › Keyboard › Keyboards › Add New Keyboard › Typess", systemImage: "1.circle")
                    Label("Open Typess in that list and turn on Allow Full Access.", systemImage: "2.circle")
                    Label("In any app, switch to the Typess keyboard with the globe key and tap the mic.", systemImage: "3.circle")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                } header: {
                    Text("Use it in every app")
                } footer: {
                    Text("Full Access lets the keyboard hand your speech to this app. Nothing is sent over the network: speech recognition and polishing both run on this device.")
                }
            }
            .navigationTitle("Typess")
        }
    }

    private var dictationCard: some View {
        VStack(spacing: 14) {
            Button(action: engine.toggle) {
                ZStack {
                    Circle()
                        .fill(engine.phase == .listening ? Color.red : Color.accentColor)
                        .frame(width: 84, height: 84)
                        .scaleEffect(1 + CGFloat(engine.level) * 0.25)
                        .animation(.easeOut(duration: 0.12), value: engine.level)
                    if engine.phase == .transcribing || engine.phase == .polishing {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: engine.phase == .listening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(engine.phase == .transcribing || engine.phase == .polishing)
            .accessibilityLabel(engine.phase == .listening ? "Stop dictation" : "Start dictation")

            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !engine.lastText.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(engine.lastText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    Button(copied ? "Copied" : "Copy") {
                        UIPasteboard.general.string = engine.lastText
                        copied = true
                    }
                    .font(.footnote.weight(.semibold))
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .onChange(of: engine.lastText) { copied = false }
    }

    private var statusText: String {
        if let notice = engine.notice { return notice }
        switch engine.phase {
        case .idle: return engine.lastText.isEmpty ? "Tap and speak" : "Copied to the clipboard. Tap to dictate again."
        case .listening: return "Listening… tap to finish"
        case .transcribing: return "Transcribing…"
        case .polishing: return "Polishing…"
        }
    }
}
