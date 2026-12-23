import Observation
import SwiftUI

/// Extras > Games (p. 43). The games are Jogwheel's own.
@Observable final class Games {
    /// The game that was left, to go on with later.
    // ponytail: gone when the app quits. Save it if people miss a game.
    var solitaire = Solitaire()
    let rebound = Rebound()
    let quiz = SongQuiz()
}

extension PlayerModel {
    func gameRows(for extra: Extra) -> [Row] {
        let games = extras.games
        switch extra {
        case .games:
            return [link("Solitaire", to: games.solitaire.isUnderWay ? .solitaireMenu : .solitaire), link("Rebound", to: .rebound), Row(title: "Song Quiz", opens: true) { [self] in openQuiz() }]
        case .solitaireMenu:
            return [link("Resume Game", to: .solitaire), Row(title: "New Game", opens: true) { [self] in games.solitaire = Solitaire(); open(.extra(.solitaire)) }]
        default: return []
        }
    }

    func reboundTakes(_ button: WheelButton) -> Bool {
        if button == .select { extras.games.rebound.press() }
        // Next and Previous would be easy to hit by accident while turning.
        return button != .menu && button != .playPause
    }

    func solitaireTakes(_ button: WheelButton) -> Bool {
        let games = extras.games
        switch button {
        case .select: if games.solitaire.isWon { games.solitaire = Solitaire() } else if !games.solitaire.press() { show("This card can't go anywhere yet.") }
        case .next: _ = games.solitaire.jump(1)
        case .previous: _ = games.solitaire.jump(-1)
        // Puts back what is in the hand. Otherwise it leaves the game.
        case .menu: return games.solitaire.putBack()
        case .playPause: return false
        }
        return true
    }
}
