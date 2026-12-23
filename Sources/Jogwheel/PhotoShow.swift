import SwiftUI

/// How one slide replaces the other.
nonisolated enum SlideTransition: String, CaseIterable, Sendable {
    case off, random, crossFade, slide, wipe, zoom

    var title: String { self == .crossFade ? "Cross Fade" : rawValue.capitalized }
    /// Random is a different one each time.
    var picked: SlideTransition { self == .random ? [.crossFade, .slide, .wipe, .zoom].randomElement()! : self }
}

/// What plays along with a slideshow.
nonisolated enum SlideMusic: Codable, Equatable, Sendable {
    /// Whatever plays already.
    case nowPlaying, off
    /// The name of a list of the user's own files.
    case files(String)
    case appleMusic(id: String, name: String), spotify(uri: String, name: String)

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .off: "Off"
        case .files(let name), .appleMusic(_, let name), .spotify(_, let name): name
        }
    }

    /// A row in the list of all playlists. Nil if it can't be played as a whole.
    init?(_ row: Row) {
        switch row.plays {
        case .files: self = .files(row.title)
        case .appleMusic(let id): self = .appleMusic(id: id, name: row.title)
        case .spotify(let uri): self = .spotify(uri: uri, name: row.title)
        case nil: return nil
        }
    }
}

/// A slideshow, and its settings.
@Observable final class PhotoShow {
    static let times = [2, 3, 5, 10, 20]
    var time = UserDefaults.standard.object(forKey: "slideTime") as? Int ?? 3 { didSet { UserDefaults.standard.set(time, forKey: "slideTime") } }
    var repeats = UserDefaults.standard.bool(forKey: "slideRepeat") { didSet { UserDefaults.standard.set(repeats, forKey: "slideRepeat") } }
    var shuffles = UserDefaults.standard.bool(forKey: "slideShuffle") { didSet { UserDefaults.standard.set(shuffles, forKey: "slideShuffle") } }
    var transition = SlideTransition(rawValue: UserDefaults.standard.string(forKey: "slideTransition") ?? "") ?? .crossFade {
        didSet { UserDefaults.standard.set(transition.rawValue, forKey: "slideTransition") }
    }
    var music = UserDefaults.standard.data(forKey: "slideMusic").flatMap { try? JSONDecoder().decode(SlideMusic.self, from: $0) } ?? .nowPlaying {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(music), forKey: "slideMusic") }
    }

    /// Running or paused.
    private(set) var isOn = false
    private(set) var isPlaying = false
    /// The slide before, which the new one covers.
    private(set) var before: FoundFile?
    /// How the slide on the screen arrives.
    private(set) var effect = SlideTransition.off
    /// Music that goes on when the slideshow does.
    @ObservationIgnored var musicWaits = false
    /// Tests have shorter ones.
    @ObservationIgnored var second = Duration.seconds(1)
    @ObservationIgnored var onMove: (Int) -> Void = { _ in }
    @ObservationIgnored var onEnd: () -> Void = {}
    @ObservationIgnored private let pictures: PhotoPictures
    @ObservationIgnored private var photos: [FoundFile] = []
    /// The photos in the order they are shown, and how far it is.
    @ObservationIgnored private var order: [Int] = []
    @ObservationIgnored private var place = 0
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(pictures: PhotoPictures) { self.pictures = pictures }

    /// Without a start, it begins with the first photo, or with any when shuffled.
    func start(_ photos: [FoundFile], at start: Int?) {
        guard let first = start ?? (shuffles ? photos.indices.randomElement() : 0), photos.indices.contains(first) else { return }
        self.photos = photos
        order = shuffles ? [first] + photos.indices.filter { $0 != first }.shuffled() : Array(photos.indices)
        place = shuffles ? 0 : first
        (isOn, isPlaying, before, effect, musicWaits) = (true, true, nil, .off, false)
        onMove(order[place])
        wait()
    }

    func stop() {
        timer?.cancel()
        (isOn, isPlaying, before, photos) = (false, false, nil, [])
    }

    func playPause() {
        isPlaying.toggle()
        wait()
    }

    /// Next and Previous. After the last photo it starts over or ends.
    func step(_ by: Int) {
        guard isOn else { return }
        before = photos[order[place]]
        place += by
        if place >= order.count {
            guard repeats else { return onEnd() }
            if shuffles { order.shuffle() }
            place = 0
        } else if place < 0 { place = repeats ? order.count - 1 : 0 }
        effect = transition.picked
        onMove(order[place])
        wait()
    }

    /// A video waits until the user plays it or goes on.
    private func wait() {
        timer?.cancel()
        guard isPlaying, !photos[order[place]].isVideo else { return }
        let next = photos[order[(place + 1) % order.count]], due = ContinuousClock.now + second * time
        timer = Task {
            // Read ahead, so that the next slide arrives whole.
            _ = await pictures.load(next)
            try? await Task.sleep(until: due)
            if !Task.isCancelled { step(1) }
        }
    }
}

extension PlayerModel {
    func startShow(of name: String?, at index: Int?) {
        guard let photos = media.photos.albums.first(where: { $0.name == name })?.photos, !photos.isEmpty else { return }
        media.show(nil)
        open(.media(.photo(name)))
        media.show.start(photos, at: index)
        switch media.show.music {
        case .nowPlaying: break
        case .off: _ = pauseMusic()
        // Not there any more: the slideshow goes on without it.
        case .files: if let list = playlistRows.first(where: { SlideMusic($0) == media.show.music })?.plays { play(list) }
        case .appleMusic(let id, _): play(.appleMusic(id))
        case .spotify(let uri, _): play(.spotify(uri))
        }
    }

    func pauseShow() {
        guard media.show.isPlaying else { return }
        media.show.playPause()
        media.show.musicWaits = pauseMusic()
    }

    func toggleShow() {
        if media.show.isPlaying { return pauseShow() }
        media.show.playPause()
        if media.show.musicWaits { media.show.musicWaits = false; resumeMusic() }
    }

    /// The services' playlists too. One that is closed or not connected has a row that opens or connects it.
    var slideMusicRows: [Row] {
        func row(_ music: SlideMusic, _ detail: String = "") -> Row { Row(title: music.title, detail: music == media.show.music ? "✓" : detail) { [media] in media.show.music = music } }
        return [row(.nowPlaying), row(.off)] + playlistRows.compactMap { list in SlideMusic(list).map { row($0, list.detail) } ?? (list.opens ? nil : list) }
    }
}

extension SlideTransition {
    /// Lays one slide over the other. Only the new one moves, and it is black around the photo, so it covers the old one.
    /// With Reduce Motion on in macOS, SwiftUI makes every one of these a cross fade.
    var arrival: AnyTransition {
        let arrival: AnyTransition = switch self {
        case .off, .random: .identity
        case .crossFade: .opacity
        case .slide: .move(edge: .trailing)
        case .wipe: .modifier(active: Uncovered(share: 0), identity: Uncovered(share: 1))
        case .zoom: .scale(scale: 0.2).combined(with: .opacity)
        }
        return .asymmetric(insertion: arrival, removal: .identity)
    }

    private struct Uncovered: ViewModifier {
        let share: Double
        func body(content: Content) -> some View { content.clipShape(Part(share: share)) }

        private struct Part: Shape {
            var share: Double
            var animatableData: Double { get { share } set { share = newValue } }
            nonisolated func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * share, height: rect.height)) }
        }
    }
}
