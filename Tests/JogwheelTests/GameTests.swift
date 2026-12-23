import Foundation
import Testing
@testable import Jogwheel

/// The same numbers every time.
nonisolated struct Dice: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return seed ^ (seed >> 33) }
}

@Suite struct SolitaireTests {
    func all(_ game: Solitaire) -> [Card] {
        game.stock + game.waste + game.columns.flatMap { $0.hidden + $0.open } + game.foundations.enumerated().flatMap { suit, rank in (1...13).prefix(rank).map { Card(suit: suit, rank: $0) } }
    }
    /// Deals so that these cards lie open at the front of the seven columns, and the rest is anywhere.
    func game(front: [Card]) -> Solitaire {
        var rest = Card.deck.filter { !front.contains($0) }, columns: [[Card]] = []
        for size in 1...7 { columns.append(Array(rest.suffix(size - 1)) + [front[size - 1]]); rest.removeLast(size - 1) }
        return Solitaire(deck: rest + columns.reversed().flatMap(\.self))
    }
    func card(_ suit: Int, _ rank: Int) -> Card { Card(suit: suit, rank: rank) }

    @Test func aDealIsWhole() {
        let game = Solitaire()
        #expect(game.columns.map { $0.hidden.count } == Array(0...6) && game.columns.allSatisfy { $0.open.count == 1 } && game.stock.count == 24)
        #expect(Set(all(game)) == Set(Card.deck) && !game.isUnderWay)
    }
    @Test func cardsGoOnTheOtherColorOneHigher() {
        // 7 of hearts, 8 of spades, 8 of diamonds, ace of clubs, then nothing that fits.
        var game = game(front: [card(1, 7), card(0, 8), card(3, 8), card(2, 1), card(0, 3), card(2, 3), card(0, 12)])
        #expect(game.targets(from: .column(0, 0)) == [.column(1, 1)])
        #expect(game.targets(from: .column(3, 0)) == [.foundation(2)])
        #expect(game.targets(from: .column(1, 0)).isEmpty)
        while game.cursor != .column(0, 0) { _ = game.turn(1) }
        #expect(game.press() && game.held == .column(0, 0) && game.cursor == .column(1, 1))
        #expect(game.turn(1) && game.cursor == .column(0, 0))  // back to where it came from
        #expect(game.putBack() && game.held == nil && !game.putBack())
        #expect(game.press() && game.press())
        #expect(game.columns[1].open == [card(0, 8), card(1, 7)] && game.columns[0].open.isEmpty && game.cursor == .stock && game.isUnderWay)
        // Both move together, and only a king may take the empty column.
        #expect(game.cards(at: .column(1, 0)).count == 2 && !game.targets(from: .column(3, 0)).contains(.column(0, 0)))
        while game.cursor != .column(3, 0) { _ = game.turn(1) }
        #expect(game.press() && game.press() && game.foundations == [0, 0, 1, 0] && game.columns[3].open.count == 1 && game.columns[3].hidden.count == 2)
    }
    @Test func theStockGoesRound() {
        var game = Solitaire()
        let first = game.stock.last
        for _ in 0..<24 { #expect(game.cursor == .stock && game.press()) }
        #expect(game.stock.isEmpty && game.waste.count == 24 && game.press() && game.waste.isEmpty && game.stock.last == first)
    }
    /// Plays at random. No card may ever get lost, and the wheel must always have somewhere to be.
    @Test func noCardIsEverLost() {
        var dice = Dice(seed: 7)
        for _ in 0..<20 {
            var game = Solitaire(deck: Card.deck.shuffled(using: &dice))
            for _ in 0..<600 where !game.isWon {
                switch Int.random(in: 0..<6, using: &dice) {
                case 0: _ = game.putBack()
                case 1: _ = game.jump(Bool.random(using: &dice) ? 1 : -1)
                case 2, 3: _ = game.turn(Int.random(in: -4...4, using: &dice))
                default: _ = game.press()
                }
                #expect(game.places.contains(game.cursor))
            }
            #expect(all(game).count == 52 && Set(all(game)) == Set(Card.deck))
        }
    }
    @Test func itCanBeWon() {
        // Ordered so that every card can go straight to its pile.
        var game = Solitaire(deck: (0..<52).map { Card(suit: $0 % 4, rank: 13 - $0 / 4) }), steps = 0
        while !game.isWon, steps < 5000 {
            steps += 1
            if let place = game.places.first(where: { if case .foundation = game.targets(from: $0).first { true } else { false } }) {
                while game.cursor != place { _ = game.turn(1) }
            } else { while game.cursor != .stock { _ = game.turn(1) } }
            _ = game.press()
            if game.held != nil { _ = game.press() }
        }
        #expect(game.isWon && !game.isUnderWay)
    }
    @Test func aGameCanBeLeftAndResumed() throws {
        let model = PlayerModel()
        model.open(.extra(.games)); try model.choose("Solitaire")
        #expect(model.path.screen == .extra(.solitaire))
        model.press(.select); model.press(.menu)
        #expect(model.path.screen == .extra(.games) && model.extras.games.solitaire.waste.count == 1)
        try model.choose("Solitaire"); #expect(model.titles == ["Resume Game", "New Game"])
        try model.choose("Resume Game"); #expect(model.extras.games.solitaire.waste.count == 1)
        model.press(.menu); try model.choose("New Game"); #expect(model.extras.games.solitaire.waste.isEmpty)
        #expect(!model.hold(.next) && model.hold(.menu) && model.path.screen == .main)
    }
}
