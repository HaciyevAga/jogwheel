import SwiftUI

/// A short menu in front of the screen. While it is open, the wheel, the centre button and Menu belong to it.
struct Popup {
    var title: String?
    var rows: [Row]
    var selected = 0
}

extension PlayerModel {
    /// What VoiceOver says the wheel is on.
    var highlightedName: String { extras.coverTitle ?? popup.map { $0.rows[$0.selected].title } ?? (isTyping ? pickedLetter : highlighted?.title ?? "") }

    /// A click on a row of the list.
    func click(_ row: Int) {
        if !isLocked { search.isTyping = false; move(to: row) }
        press(.select)
    }

    /// Whether the popup took the button.
    func popupTakes(_ button: WheelButton) -> Bool {
        guard let popup else { return false }
        switch button {
        case .menu: self.popup = nil
        case .select: choose(popup.selected, in: popup)
        // Not the album behind the popup.
        case .playPause: playPause()
        case .next, .previous: return false
        }
        return true
    }

    /// Whether the wheel moved something in the popup, or nil without one.
    func popupTurns(_ steps: Int) -> Bool? {
        guard let popup else { return nil }
        let wanted = max(0, min(popup.rows.count - 1, popup.selected + steps))
        self.popup!.selected = wanted
        return wanted != popup.selected
    }

    func choose(_ row: Int, in popup: Popup) {
        backlight.light()
        self.popup = nil  // first, because the choice may open another
        popup.rows[row].action()
    }
}

struct PopupView: View {
    let model: PlayerModel, popup: Popup

    var body: some View {
        ZStack {
            // A click beside the popup closes it.
            Color.black.opacity(0.35).contentShape(.rect).onTapGesture { model.press(.menu) }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                if let title = popup.title {
                    model.label(title, 11).foregroundStyle(ScreenColor.quietText).lineLimit(2)
                        .padding(.horizontal, 7).padding(.vertical, 5)
                }
                ForEach(popup.rows.indices, id: \.self) { i in
                    let on = i == popup.selected
                    model.label(popup.rows[i].title).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 7)
                        .frame(height: model.layout.rowHeight(on: model.path.screen))
                        .foregroundStyle(on ? .white : .black)
                        .background { if on { RowHighlight() } }
                        .contentShape(.rect)
                        .onTapGesture { if model.isLocked { model.press(.select) } else { model.choose(i, in: popup) } }
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
            .background(ScreenColor.background)
            .clipShape(.rect(cornerRadius: 4))
            .padding(2.5)
            .background(LinearGradient(colors: ScreenColor.panel, startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 6))
            .shadow(color: .black.opacity(0.5), radius: 5, y: 3)
            .frame(width: 160)
        }
    }
}
