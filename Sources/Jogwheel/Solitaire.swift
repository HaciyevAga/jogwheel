import SwiftUI

nonisolated struct Card: Hashable, Sendable {
    /// Spades, hearts, clubs, diamonds.
    var suit: Int
    /// From 1, the ace, to 13, the king.
    var rank: Int
    var isRed: Bool { suit % 2 == 1 }

    static let deck = (0..<4).flatMap { suit in (1...13).map { Card(suit: suit, rank: $0) } }
    var sign: String { ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"][rank - 1] }
    var symbol: String { ["suit.spade.fill", "suit.heart.fill", "suit.club.fill", "suit.diamond.fill"][suit] }
    var name: String {
        "\([1: "Ace", 11: "Jack", 12: "Queen", 13: "King"][rank] ?? "\(rank)") of \(["spades", "hearts", "clubs", "diamonds"][suit])"
    }
}

/// Solitaire with seven columns, one card at a time from the stock. The wheel only visits places where the centre button does something.
nonisolated struct Solitaire: Sendable {
    enum Place: Hashable, Sendable {
        case stock, waste, foundation(Int)
        /// A column and the card in it, counted among those that lie open.
        case column(Int, Int)
    }
    struct Column: Sendable { var hidden: [Card] = [], open: [Card] = [] }

    private(set) var stock: [Card]
    private(set) var waste: [Card] = []
    /// The highest card on each suit's pile, or 0.
    private(set) var foundations = [0, 0, 0, 0]
    private(set) var columns: [Column] = []
    private(set) var cursor = Place.stock
    /// Where the cards in the hand came from.
    private(set) var held: Place?
    private(set) var isUnderWay = false

    var isWon: Bool { foundations.allSatisfy { $0 == 13 } }

    init(deck: [Card] = Card.deck.shuffled()) {
        var deck = deck
        for size in 1...7 {
            var column = Column(hidden: Array(deck.suffix(size)))
            deck.removeLast(size)
            column.open = [column.hidden.removeLast()]
            columns.append(column)
        }
        stock = deck
    }

    // MARK: Rules

    func cards(at place: Place) -> [Card] {
        switch place {
        case .stock, .foundation: []
        case .waste: waste.suffix(1)
        case .column(let i, let card): Array(columns[i].open.dropFirst(card))
        }
    }

    private func accepts(_ cards: [Card], column: Column) -> Bool {
        guard let first = cards.first else { return false }
        guard let last = column.open.last else { return first.rank == 13 }  // only a king starts an empty column
        return last.isRed != first.isRed && last.rank == first.rank + 1
    }

    /// Where the cards at a place may go. The suit's own pile comes first, so pressing the centre button twice sends a card there.
    func targets(from place: Place) -> [Place] {
        let cards = cards(at: place)
        guard let first = cards.first else { return [] }
        let home: [Place] = cards.count == 1 && foundations[first.suit] == first.rank - 1 ? [.foundation(first.suit)] : []
        return home + columns.indices.filter { i in
            if case .column(i, _) = place { return false }
            // Moving a king from one empty column to another changes nothing.
            if case .column(let from, 0) = place, columns[from].hidden.isEmpty, columns[i].open.isEmpty { return false }
            return accepts(cards, column: columns[i])
        }.map { .column($0, columns[$0].open.count) }
    }

    /// Every place the wheel visits: with cards in the hand those they may go to, and where they came from.
    var places: [Place] {
        if let held { return targets(from: held) + [held] }
        return [.stock] + (waste.isEmpty ? [] : [.waste]) + columns.indices.flatMap { i in columns[i].open.indices.map { .column(i, $0) } }
    }

    // MARK: The wheel and buttons

    /// Goes round, from the last place to the first.
    mutating func turn(_ steps: Int) -> Bool {
        let places = places, before = cursor
        guard !isWon, let i = places.firstIndex(of: cursor) else { cursor = places[0]; return cursor != before }
        cursor = places[((i + steps) % places.count + places.count) % places.count]
        return cursor != before
    }

    /// To the front card of the next pile.
    mutating func jump(_ by: Int) -> Bool {
        guard held == nil else { return turn(by) }
        func pile(_ place: Place) -> Int { switch place { case .stock: 0; case .waste: 1; case .foundation: -1; case .column(let i, _): i + 2 } }
        let fronts = Dictionary(grouping: places, by: pile).mapValues { $0.last! }.sorted { $0.key < $1.key }
        let i = fronts.firstIndex { $0.key == pile(cursor) } ?? 0, before = cursor
        cursor = fronts[((i + by) % fronts.count + fronts.count) % fronts.count].value
        return cursor != before
    }

    /// The centre button: turns over a card of the stock, picks cards up or puts them down. Says whether that was possible.
    mutating func press() -> Bool {
        if let from = held {
            let to = cursor
            held = nil
            if to != from { move(from, to) }
            return true
        }
        if cursor == .stock {
            guard !(stock.isEmpty && waste.isEmpty) else { return false }
            if stock.isEmpty { (stock, waste) = (waste.reversed(), []) } else { waste.append(stock.removeLast()) }
            isUnderWay = true
            return true
        }
        guard let first = targets(from: cursor).first else { return false }
        held = cursor
        cursor = first
        return true
    }

    mutating func putBack() -> Bool {
        guard let from = held else { return false }
        (held, cursor) = (nil, from)
        return true
    }

    private mutating func move(_ from: Place, _ to: Place) {
        let cards = cards(at: from)
        switch from {
        case .waste: waste.removeLast()
        case .column(let i, let card):
            columns[i].open.removeSubrange(card...)
            if columns[i].open.isEmpty, let next = columns[i].hidden.popLast() { columns[i].open = [next] }
        case .stock, .foundation: return
        }
        switch to {
        case .foundation(let suit): foundations[suit] += 1
        case .column(let i, _): columns[i].open += cards
        case .stock, .waste: break
        }
        isUnderWay = !isWon
        // Stay where the cards came from, because the next one there is what changed.
        switch from {
        case .column(let i, _) where !columns[i].open.isEmpty: cursor = .column(i, columns[i].open.count - 1)
        case .waste where !waste.isEmpty: cursor = .waste
        default: cursor = .stock
        }
    }
}

/// Green felt, with cards drawn here.
struct SolitaireView: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let card = CGSize(width: 28, height: 37), top = 5.0, columns = 48.0
    /// From one column to the next, and what is left at the sides.
    private var step: Double { 31.6 * model.layout.size.width / ScreenLayout.classic.size.width }
    private var left: Double { (model.layout.size.width - 6 * step - Self.card.width) / 2 }

    private struct Spot: Identifiable { var id: Card, x: Double, y: Double, isOpen: Bool, isLit = false, isHeld = false }

    /// Where every visible card lies, from back to front.
    private func spots(_ game: Solitaire) -> [Spot] {
        func x(_ column: Int) -> Double { left + Double(column) * step }
        let inHand = game.held.map(game.cards) ?? []
        var spots = game.stock.suffix(1).map { Spot(id: $0, x: x(0), y: Self.top, isOpen: false) }
        spots += game.waste.suffix(2).map { Spot(id: $0, x: x(1), y: Self.top, isOpen: true) }
        for (suit, rank) in game.foundations.enumerated() where rank > 0 {
            spots += (max(1, rank - 1)...rank).map { Spot(id: Card(suit: suit, rank: $0), x: x(3 + suit), y: Self.top, isOpen: true) }
        }
        var ends: [Double] = []
        for (i, column) in game.columns.enumerated() {
            // Long columns move closer together, so that they still fit.
            let space = model.layout.height - Self.columns - Self.card.height - 3, gap = min(11, (space - Double(column.hidden.count) * 3) / Double(max(1, column.open.count - 1)))
            var y = Self.columns
            for card in column.hidden { spots.append(Spot(id: card, x: x(i), y: y, isOpen: false)); y += 3 }
            for (j, card) in column.open.enumerated() {
                let isLit = if case .column(i, let from) = game.cursor, game.held == nil { j >= from } else { false }
                spots.append(Spot(id: card, x: x(i), y: y, isOpen: true, isLit: isLit))
                y += gap
            }
            ends.append(y)
        }
        if game.held == nil, game.cursor == .waste, let i = spots.firstIndex(where: { $0.id == game.waste.last }) { spots[i].isLit = true }
        // What is in the hand hovers over the place it would go to.
        for (j, card) in inHand.enumerated() {
            guard let i = spots.firstIndex(where: { $0.id == card }) else { continue }
            var spot = spots.remove(at: i)
            (spot.isHeld, spot.isLit) = (true, true)
            if game.cursor != game.held {
                switch game.cursor {
                case .foundation(let suit): (spot.x, spot.y) = (x(3 + suit), Self.top)
                case .column(let to, _): (spot.x, spot.y) = (x(to), min(ends[to], model.layout.height - Self.card.height - 2 - Double(inHand.count - 1) * 8) + Double(j) * 8)
                default: break
                }
            }
            spot.x += 2; spot.y -= 2
            spots.append(spot)
        }
        return spots
    }

    var body: some View {
        let game = model.extras.games.solitaire
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: ScreenColor.felt, startPoint: .top, endPoint: .bottom)
            ForEach([0, 1, 3, 4, 5, 6], id: \.self) { i in
                RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.35), lineWidth: 0.75).frame(width: Self.card.width, height: Self.card.height)
                    .overlay {
                        if i == 0 { Image(systemName: "arrow.counterclockwise") } else if i > 2 { Image(systemName: Card(suit: i - 3, rank: 1).symbol) }
                    }
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.35))
                    .offset(x: left + Double(i) * step, y: Self.top)
            }
            ForEach(spots(game)) { spot in
                CardView(card: spot.id, isOpen: spot.isOpen, isLit: spot.isLit).frame(width: Self.card.width, height: Self.card.height)
                    .shadow(color: .black.opacity(spot.isHeld ? 0.5 : 0), radius: 2.5, x: 1, y: 2)
                    .offset(x: spot.x, y: spot.y)
            }
            if game.cursor == .stock, !game.isWon {
                RoundedRectangle(cornerRadius: 3).strokeBorder(ScreenColor.pick, lineWidth: 2).frame(width: Self.card.width, height: Self.card.height).offset(x: left, y: Self.top)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: game.cursor)
        .overlay {
            if game.isWon { GameMessage(model: model, title: "You won!", text: "Press the centre button for a new game.") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words(game))
    }

    private func words(_ game: Solitaire) -> String {
        let hand = game.held.map { game.cards(at: $0).map(\.name).joined(separator: ", ") }
        let place = switch game.cursor {
        case .stock: "Stock, \(game.stock.count) cards"
        case .waste: game.waste.last?.name ?? ""
        case .foundation(let suit): "the pile of \(["spades", "hearts", "clubs", "diamonds"][suit])"
        case .column(let i, let card): "column \(i + 1)" + (game.columns[i].open.indices.contains(card) ? ", \(game.columns[i].open[card].name)" : game.columns[i].open.last.map { ", on the \($0.name)" } ?? ", empty")
        }
        return hand.map { "Holding \($0), over \(place)" } ?? place
    }
}

private struct CardView: View {
    let card: Card, isOpen: Bool, isLit: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        ZStack(alignment: .topLeading) {
            if isOpen {
                shape.fill(LinearGradient(colors: ScreenColor.cardFront, startPoint: .top, endPoint: .bottom))
                HStack(spacing: 1) { Text(card.sign).font(.custom("Helvetica Neue", fixedSize: 10).weight(.bold)).kerning(-0.5); Image(systemName: card.symbol).font(.system(size: 7)) }
                    .padding(.leading, 2.5).frame(height: 11)
                Image(systemName: card.symbol).font(.system(size: 15)).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 10)
            } else {
                shape.fill(LinearGradient(colors: ScreenColor.cardBack, startPoint: .topLeading, endPoint: .bottomTrailing))
                // A small wheel, as on the player.
                Circle().strokeBorder(.white.opacity(0.55), lineWidth: 4).frame(width: 17).frame(maxWidth: .infinity, maxHeight: .infinity)
                shape.inset(by: 2).strokeBorder(.white.opacity(0.45), lineWidth: 0.5)
            }
        }
        .foregroundStyle(card.isRed ? ScreenColor.redSuit : ScreenColor.icon)
        .overlay { shape.strokeBorder(isLit ? ScreenColor.pick : Color.black.opacity(0.45), lineWidth: isLit ? 2 : 0.5) }
    }
}

/// What a game says when it is over or waiting.
struct GameMessage: View {
    let model: PlayerModel, title: String, text: String

    var body: some View {
        VStack(spacing: 4) {
            model.label(title, 16)
            model.label(text, 11).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.black.opacity(0.72), in: .rect(cornerRadius: 8))
        .padding(12)
    }
}
