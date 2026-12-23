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

@Suite struct ReboundTests {
    @Test func theBallWaitsOnThePaddle() {
        let game = Rebound()
        game.turn(3); game.step(1)
        #expect(game.state == .ready && game.paddle == Rebound.size.width / 2 + 27 && game.ball.x == game.paddle)
        game.turn(99); #expect(game.paddle == Double(Rebound.size.width - Rebound.paddleSize.width / 2))
        game.press(); game.step(0.05)
        #expect(game.state == .playing && game.ball.y < Rebound.paddleY - 5 && game.way.dx < 0)  // away from the wall
        game.press(); let still = game.ball
        game.step(0.05); game.turn(-5); #expect(game.state == .paused && game.ball == still)
    }
    @Test func bricksBreakAndTheBallTurnsBack() {
        let game = Rebound()
        game.press()
        for _ in 0..<200 where game.bricks.count == 45 { game.step(0.02) }
        #expect(game.bricks.count == 44 && game.score == 10 && game.way.dy > 0)  // the lowest row is worth the least
    }
    /// Follows the ball for a long time: it must stay inside, keep its pace, and get through every wall.
    @Test func aPerfectPlayerNeverLosesTheBall() {
        forgetting("reboundBest") {
            let game = Rebound()
            var dice = Dice(seed: 3), frames = 0
            while game.level < 3, frames < 60_000 {
                frames += 1
                if game.state == .ready { game.press() }
                // Aims for a random part of the paddle, or the ball could go round in circles.
                let aim = game.ball.x + Double.random(in: -15...15, using: &dice)
                if game.way.dy > 0, abs(aim - game.paddle) > 5 { game.turn(aim > game.paddle ? 1 : -1) }
                game.step(1 / 60)
                #expect(game.ball.x >= 0 && game.ball.x <= Rebound.size.width && game.ball.y >= 0 && abs(hypot(game.way.dx, game.way.dy) - 1) < 1e-6)
                if game.lives < 3 { break }
            }
            #expect(game.level == 3 && game.lives == 3 && game.score == 2 * 9 * 150)
        }
    }
    @Test func threeMissesEndTheGameAndTheBestScoreStays() {
        forgetting("reboundBest") {
            let game = Rebound()
            for _ in 0..<3 {
                game.press()
                for _ in 0..<2000 where game.state == .playing { game.turn(game.ball.x > 113 ? -5 : 5); game.step(0.02) }
            }
            #expect(game.state == .over && game.lives == 0 && game.score > 0 && Rebound().best == game.score)
            game.press(); #expect(game.state == .ready && game.lives == 3 && game.score == 0 && game.bricks.count == 45)
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct SongQuizTests {
    func song(_ title: String, _ artist: String, _ album: String) -> Track { Track(path: "/gone/\(title)", modified: 0, title: title, artist: artist, album: album, number: 0, duration: 200) }
    var library: [Track] { (0..<24).map { song("Song \($0)", "Artist \($0 % 6)", "Album \($0 % 8)") } + [song("Song 1", "Artist 5", "Album 7"), song("Loose", "Unknown artist", "Unknown album")] }

    @Test func everyQuestionHasOneRightAnswer() throws {
        var dice = Dice(seed: 5)
        for _ in 0..<300 {
            for kind in SongQuiz.Kind.allCases {
                guard let question = SongQuiz.make(kind, from: library, using: &dice) else { continue }  // the loose song has no artist
                #expect(Set(question.answers).count == 4 && !question.answers.contains { $0.hasPrefix("Unknown") })
                let right = question.answers.map { answer in
                    switch kind {
                    case .listen: question.clip?.title == answer
                    case .artist: library.contains { question.text == "Who made “\($0.title)”?" && $0.artist == answer }
                    case .album: library.contains { question.text == "Which album has “\($0.title)”?" && $0.album == answer }
                    case .song: library.contains { question.text == "Which song is by \($0.artist)?" && $0.title == answer }
                    }
                }
                #expect(right.indices.filter { right[$0] } == [question.right], "\(question)")
            }
        }
    }
    @Test func tooFewSongsAreExplained() {
        #expect(!SongQuiz.canAsk([]) && !SongQuiz.canAsk([song("a", "x", "1"), song("b", "x", "1"), song("c", "x", "1")]))
        let model = PlayerModel()
        model.open(.extra(.games)); model.move(to: 2); model.press(.select)
        #expect(model.path.screen == .extra(.quiz) && model.rows.isEmpty && model.note?.contains("at least four") == true)
    }
    @Test func nobodyThereEndsTheRound() async throws {
        let quiz = SongQuiz()
        quiz.pause = .zero
        quiz.songs = { library }
        quiz.start()
        for number in 1...2 { while quiz.number != number || quiz.picked != nil { try await Task.sleep(for: .milliseconds(1)) }; quiz.answer(-1) }
        while !quiz.isOver { try await Task.sleep(for: .milliseconds(1)) }
        #expect(quiz.points == 0 && quiz.question == nil)
    }
    @Test func aRoundHasTenQuestionsAndKeepsTheBestScore() async throws {
        func forget() { UserDefaults.standard.removeObject(forKey: "quizBest") }
        forget(); defer { forget() }
        let model = PlayerModel(), quiz = model.extras.games.quiz
        quiz.pause = .zero
        model.library.show(library)  // files that aren't there, so nothing plays
        model.open(.extra(.games)); model.move(to: 2); model.press(.select)
        for number in 1...10 {
            while quiz.number != number || quiz.picked != nil { try await Task.sleep(for: .milliseconds(1)) }
            let question = try #require(quiz.question)
            #expect(question.clip == nil && model.titles == question.answers && model.path.selected == 0)
            model.move(to: number <= 7 ? question.right : (question.right + 1) % 4)
            model.press(.select)
            #expect(model.rows[question.right].detail == "✓" && (number <= 7 || model.rows.contains { $0.detail == "✗" }))
            model.press(.select)  // a second press changes nothing
        }
        while !quiz.isOver { try await Task.sleep(for: .milliseconds(1)) }
        #expect(quiz.rightAnswers == 7 && quiz.points >= 7 * 50 && quiz.points <= 700 && quiz.best == quiz.points && SongQuiz().best == quiz.points)
        #expect(model.titles == ["Play Again", "Done"])
        try model.choose("Done"); #expect(model.path.screen == .extra(.games))
    }
}
