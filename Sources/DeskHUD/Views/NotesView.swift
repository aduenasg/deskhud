import SwiftUI

/// "Notes" widget: a quick scratchpad on the desktop. Click to type; it saves itself.
struct NotesView: View {
    @ObservedObject var store: NotesStore
    @FocusState private var editing: Bool

    static let size = NSSize(width: 300, height: 260)
    private let tint = Neon.yellow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(title: L("Notes", "Notas"), subtitle: subtitle, icon: "note.text", tint: tint) {
                if !store.text.isEmpty {
                    Button { store.text = "" } label: {
                        Image(systemName: "trash").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.label)
                            .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                    }
                    .buttonStyle(.plain)
                    .help(L("Clear the note", "Vaciar la nota"))
                }
            }

            ZStack(alignment: .topLeading) {
                if store.text.isEmpty {
                    Text(L("Write anything here…\nIt's saved automatically.", "Escribe lo que quieras…\nSe guarda solo."))
                        .font(Theme.mono(11)).foregroundStyle(Theme.faint)
                        .padding(.top, 2).padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $store.text)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.text)
                    .tint(tint)
                    .scrollContentBackground(.hidden)
                    .background(.clear)
                    .focused($editing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(editing ? tint.opacity(0.5) : Theme.panelBorder, lineWidth: 1))
        }
        .widgetChrome(Self.size)
    }

    private var subtitle: String {
        let n = store.text.split(whereSeparator: \.isWhitespace).count
        if store.text.isEmpty { return L("Your quick note", "Tu nota rápida") }
        return n == 1 ? L("1 word", "1 palabra") : L("\(n) words", "\(n) palabras")
    }
}
