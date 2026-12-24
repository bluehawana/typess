import SwiftUI

@main
struct TypessApp: App {
    @StateObject private var engine = DictationEngine()

    init() {
        #if DEBUG
        let file = UserDefaults.standard.string(forKey: "selftest")
        let text = UserDefaults.standard.string(forKey: "polishtest")
        if file != nil || text != nil {
            Task { await DictationEngine.selfTest(file: file, text: text) }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                // The keyboard opens typess://session to get the microphone ready.
                .onOpenURL { url in
                    if url.host == "session" { engine.beginStandby() }
                }
        }
    }
}
