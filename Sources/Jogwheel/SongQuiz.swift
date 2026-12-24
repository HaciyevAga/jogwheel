import AVFoundation
import Observation
import SwiftUI

/// Ten questions about the songs in the user's own library. The faster the answer, the more points.
@Observable final class SongQuiz {
    nonisolated struct Question: Equatable, Sendable {
        var text: String, answers: [String], right: Int
        /// A song to listen to while answering.
        var clip: Track?
    }
    nonisolated enum Kind: CaseIterable, Sendable { case listen, artist, album, song }

    static let count = 10, seconds = 10.0

    private(set) var question: Question?
    private(set) var number = 0
    private(set) var rightAnswers = 0
    private(set) var points = 0
    private(set) var best = UserDefaults.standard.integer(forKey: "quizBest")
    /// The answer given, or -1 when the time ran out.
    private(set) var picked: Int?
    private(set) var deadline = Date.distantFuture
    var isOver: Bool { number == Self.count && question == nil }

    @ObservationIgnored var songs: () -> [Track] = { [] }
    @ObservationIgnored var volume: () -> Double = { 0.7 }
    /// Puts the wheel back on the first answer.
    @ObservationIgnored var onQuestion: () -> Void = {}
    /// Shorter in tests.
    @ObservationIgnored var pause = Duration.seconds(1.6)
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var asked: Set<String> = []
    /// Questions in a row that nobody answered.
    @ObservationIgnored private var unanswered = 0

    /// Whether these songs are enough for any question.
    nonisolated static func canAsk(_ songs: [Track]) -> Bool { Kind.allCases.contains { var dice = SystemRandomNumberGenerator(); return make($0, from: songs, using: &dice) != nil } }

    /// Four different answers, one of them right, or nil if the songs aren't different enough for this kind.
    nonisolated static func make(_ kind: Kind, from songs: [Track], using dice: inout some RandomNumberGenerator) -> Question? {
        guard let song = songs.randomElement(using: &dice) else { return nil }
        /// Three wrong answers that couldn't be right too. Tries at random first, because going through a whole library takes a while.
        func others(_ name: (Track) -> String, not taken: Set<String>) -> [String]? {
            var found: [String] = [], seen = Set(taken.map { $0.lowercased() })
            func look(_ track: Track) { let one = name(track); if !one.isEmpty, seen.insert(one.lowercased()).inserted { found.append(one) } }
            for _ in 0..<40 where found.count < 3 { look(songs.randomElement(using: &dice)!) }
            for track in songs where found.count < 3 { look(track) }
            return found.count < 3 ? nil : Array(found.prefix(3))
        }
        func question(_ text: String, _ right: String, _ name: (Track) -> String, not taken: Set<String> = [], clip: Track? = nil) -> Question? {
            guard !right.isEmpty, let wrong = others(name, not: taken.union([right])) else { return nil }
            let answers = ([right] + wrong).shuffled(using: &dice)
            return Question(text: text, answers: answers, right: answers.firstIndex(of: right)!, clip: clip)
        }
        // Files without tags all share these.
        func artist(_ track: Track) -> String { track.artist == "Unknown artist" ? "" : track.artist }
        func album(_ track: Track) -> String { track.album == "Unknown album" ? "" : track.album }
        func same(_ name: (Track) -> String, as track: Track) -> [Track] { songs.filter { name($0) == name(track) } }
        switch kind {
        case .listen: return question("Which song is this?", song.title, \.title, clip: song)
        case .artist: return question("Who made “\(song.title)”?", artist(song), artist, not: Set(songs.lazy.filter { $0.title == song.title }.map(\.artist)))
        case .album: return question("Which album has “\(song.title)”?", album(song), album, not: Set(songs.lazy.filter { $0.title == song.title }.map(\.album)))
        case .song:
            guard !artist(song).isEmpty else { return nil }
            return question("Which song is by \(song.artist)?", song.title, \.title, not: Set(same(artist, as: song).map(\.title)))
        }
    }

    func start() {
        stop()
        (number, rightAnswers, points, asked, unanswered) = (0, 0, 0, [], 0)
        ask()
    }
    func stop() {
        clock?.cancel()
        player?.stop()
        (player, question, picked) = (nil, nil, nil)
    }

    private func ask() {
        let songs = songs()
        var dice = SystemRandomNumberGenerator(), next: Question?
        // A few tries, so that nothing is asked twice in a round unless the library is tiny.
        for _ in 0..<30 {
            guard let made = Self.make(Kind.allCases.randomElement()!, from: songs, using: &dice) else { continue }
            if let clip = made.clip, !play(clip) { continue }  // its drive may be gone
            next = made
            if asked.insert(made.clip?.path ?? made.text).inserted { break }
        }
        if next?.clip == nil { player?.stop(); player = nil }
        guard let next else { return finish() }
        number += 1
        (question, picked, deadline) = (next, nil, .now + Self.seconds)
        onQuestion()
        clock = Task { try? await Task.sleep(for: .seconds(Self.seconds)); if !Task.isCancelled { answer(-1) } }
    }

    /// Plays from somewhere in the middle.
    private func play(_ song: Track) -> Bool {
        player?.stop()
        player = try? AVAudioPlayer(contentsOf: URL(filePath: song.path))
        guard let player else { return false }
        player.volume = Float(volume())
        player.currentTime = max(0, min(player.duration - Self.seconds - 2, player.duration * .random(in: 0.15...0.6)))
        return player.play()
    }

    func answer(_ i: Int, at time: Date = .now) {
        guard let question, picked == nil else { return }
        clock?.cancel()
        picked = i
        unanswered = i < 0 ? unanswered + 1 : 0
        if i == question.right {
            rightAnswers += 1
            points += 50 + Int(max(0, min(Self.seconds, deadline.timeIntervalSince(time))) * 5)
        }
        clock = Task {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            // Whoever has walked away or hidden the player doesn't want to hear the rest.
            if number < Self.count, unanswered < 2 { ask() } else { finish() }
        }
    }

    private func finish() {
        number = Self.count
        stop()
        if points > best { best = points; UserDefaults.standard.set(best, forKey: "quizBest") }
        onQuestion()
    }
}

/// The question and the time left, above the four answers.
struct SongQuizView: View {
    let model: PlayerModel

    var body: some View {
        let quiz = model.extras.games.quiz
        VStack(spacing: 0) {
            Group {
                if let question = quiz.question {
                    VStack(spacing: 6) {
                        HStack { model.label("\(quiz.number) of \(SongQuiz.count)", 11); Spacer(); model.label("\(quiz.points)", 11) }.foregroundStyle(ScreenColor.quietText)
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            if question.clip != nil { Image(systemName: "speaker.wave.2.fill").font(.system(size: 13)).foregroundStyle(model.player.screen.highlight[2]) }
                            model.label(question.text).lineLimit(model.layout.isTall ? 4 : 2).multilineTextAlignment(.center)
                        }
                        Spacer(minLength: 0)
                        TimelineView(.animation(minimumInterval: 0.05, paused: quiz.picked != nil)) { now in
                            GeometryReader { space in
                                ZStack(alignment: .leading) {
                                    glass(ScreenColor.bar).border(ScreenColor.barLine, width: 0.5)
                                    glass(model.player.screen.barFill).frame(width: space.size.width * max(0, min(1, quiz.deadline.timeIntervalSince(now.date) / SongQuiz.seconds)))
                                }
                            }
                        }
                        .frame(height: 7).accessibilityHidden(true)
                    }
                } else if quiz.isOver {
                    VStack(spacing: 5) {
                        model.label("\(quiz.rightAnswers) of \(SongQuiz.count) right", 16)
                        model.label("\(quiz.points) points, best \(quiz.best)", 11).foregroundStyle(ScreenColor.quietText)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 6)
            .frame(height: model.layout.isTall ? 110 : 76)
            .accessibilityElement(children: .combine)
            MenuView(model: model)
        }
        // A screen that is still sliding away must not stop the next round.
        .onDisappear { if model.path.screen != .extra(.quiz) { quiz.stop() } }
        .onChange(of: model.extras.isCovering || model.backlight.isOff) { _, isAway in if isAway { quiz.stop(); if model.path.screen == .extra(.quiz) { model.back(to: .extra(.games)) } } }
    }
}

extension PlayerModel {
    func openQuiz() {
        let quiz = extras.games.quiz
        quiz.songs = { [library] in library.songs }
        quiz.volume = { [files] in Double(files.volume ?? 70) / 100 }
        quiz.onQuestion = { [weak self] in if self?.path.screen == .extra(.quiz) { self?.move(to: 0) } }
        open(.extra(.quiz))
        guard SongQuiz.canAsk(library.songs) else { return quiz.stop() }
        pausePlaying()  // or it would give answers away
        quiz.start()
    }

    func quizRows() -> [Row] {
        let quiz = extras.games.quiz
        guard let question = quiz.question else {
            return quiz.isOver ? [Row(title: "Play Again") { quiz.start() }, Row(title: "Done") { [self] in press(.menu) }] : []
        }
        return question.answers.enumerated().map { i, answer in
            Row(title: answer, detail: quiz.picked == nil ? "" : i == question.right ? "✓" : i == quiz.picked ? "✗" : "") { quiz.answer(i) }
        }
    }
}
