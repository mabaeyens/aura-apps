import SwiftUI

/// The `aura://location/<ine>` links widgets and complications carry. A link can also ask for the place's
/// warning, so that tapping a warning sign ends at its message.
public enum AuraDeepLink {
    public static func url(ine: String, showingWarning: Bool = false) -> URL? {
        URL(string: "aura://location/\(ine)" + (showingWarning ? "?show=warning" : ""))
    }

    /// The link to the warning, only while the snapshot's place has an active one.
    public static func warningURL(for snapshot: WeatherSnapshot?, at date: Date) -> URL? {
        guard let snapshot, snapshot.activeAlert(at: date) != nil else { return nil }
        return url(ine: snapshot.ine, showingWarning: true)
    }

    public static func parse(_ url: URL) -> (ine: String, showsWarning: Bool)? {
        guard url.scheme == "aura", url.host == "location" else { return nil }
        let ine = url.lastPathComponent
        guard !ine.isEmpty, ine != "/" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return (ine, items.contains { $0.name == "show" && $0.value == "warning" })
    }
}

/// A closure kept in the environment. The app sets the same action each time it draws, only as a new closure,
/// so any two compare equal and the views reading it are not redrawn for nothing.
public struct AuraAction<Input>: Equatable, Sendable {
    private let action: @MainActor @Sendable (Input) -> Void

    public init(_ action: @escaping @MainActor @Sendable (Input) -> Void) { self.action = action }

    @MainActor public func callAsFunction(_ input: Input) { action(input) }

    public static func == (lhs: Self, rhs: Self) -> Bool { true }
}

public extension EnvironmentValues {
    /// What tapping the warning sign in the hero does. Nil where there is no warning card to go to.
    @Entry var auraShowWarning: AuraAction<Void>? = nil
}
