import SwiftUI
import AuraKit

/// "Paste key": the system paste button, so reading the clipboard needs no permission prompt and only
/// happens on the user's tap. A clipboard that is shaped like an AEMET key is saved (and sent to the Watch);
/// anything else is ignored and reported through `onResult`.
struct KeyPasteButton: View {
    @EnvironmentObject private var store: LocationStore
    /// Called on the main actor with true when a key was saved, false when the clipboard wasn't a key.
    var onResult: (Bool) -> Void = { _ in }

    var body: some View {
        PasteButton(payloadType: String.self) { strings in
            Task { @MainActor in
                guard let text = strings.first, AuraKeychain.looksLikeKey(text),
                      AuraKeychain.setAPIKey(text) else { onResult(false); return }
                store.refreshKeyState()
                WatchSync.shared.sendAPIKey(AuraKeychain.apiKey() ?? "")
                onResult(true)
            }
        }
        .labelStyle(.titleAndIcon)
    }
}
