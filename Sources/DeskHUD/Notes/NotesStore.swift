import Foundation

/// A quick note kept on the desktop. Saved as you type.
@MainActor
final class NotesStore: ObservableObject {
    @Published var text: String {
        didSet { save() }
    }
    private static let key = "DeskHUD.notes.text"
    private var saveWork: DispatchWorkItem?

    init() {
        text = UserDefaults.standard.string(forKey: Self.key) ?? ""
    }

    /// Debounced so it doesn't write on every keystroke.
    private func save() {
        saveWork?.cancel()
        let t = text
        let work = DispatchWorkItem { UserDefaults.standard.set(t, forKey: Self.key) }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Preview only (`--snapshot`).
    func loadSample(_ s: String) { text = s }
}
