import AVFoundation
import ImageIO
import SwiftUI

/// A folder inside the picked one, or all photos together.
nonisolated struct PhotoAlbum: Hashable, Sendable {
    /// Nil for all photos.
    let name: String?
    let photos: [FoundFile]

    /// All photos, then the albums. Nothing if there are no photos.
    static func all(in files: [FoundFile]) -> [PhotoAlbum] {
        // An iPhone saves each Live Photo as a photo and a short video with the same name.
        func base(_ file: FoundFile) -> String { (file.path as NSString).deletingPathExtension }
        let stills = Set(files.lazy.filter { !$0.isVideo }.map(base)), photos = files.filter { !$0.isVideo || !stills.contains(base($0)) }
        guard !photos.isEmpty else { return [] }
        var names: [String] = [], albums: [String: [FoundFile]] = [:]
        for photo in photos {
            guard let name = photo.folders.first else { continue }
            if albums[name] == nil { names.append(name) }
            albums[name, default: []].append(photo)
        }
        return [PhotoAlbum(name: nil, photos: photos)] + names.map { PhotoAlbum(name: $0, photos: albums[$0]!) }
    }
}

/// Photos at the size they are shown, read once they are on the screen. Only the latest are kept, however many there are.
final class PhotoPictures {
    /// Reads one photo at a time.
    private actor Reader {
        func picture(_ photo: FoundFile, side: Int) async -> CGImage? {
            // Scrolled away while it waited.
            if Task.isCancelled { return nil }
            return photo.isVideo ? await PhotoPictures.still(photo, side: side) : PhotoPictures.photo(photo, side: side)
        }
    }

    /// Another size starts over.
    var side: Int { didSet { if side != oldValue { kept.removeAllObjects() } } }
    private let kept = NSCache<NSString, CGImage>()
    private let readers = (0..<4).map { _ in Reader() }
    private var turn = 0

    /// `side` is the longer one, in pixels.
    init(side: Int, keeping count: Int) {
        self.side = side
        kept.countLimit = count
    }

    func ready(_ photo: FoundFile) -> CGImage? { kept.object(forKey: photo.path as NSString) }

    func load(_ photo: FoundFile) async -> CGImage? {
        if let picture = ready(photo) { return picture }
        turn = (turn + 1) % readers.count
        guard let picture = await readers[turn].picture(photo, side: side) else { return nil }
        kept.setObject(picture, forKey: photo.path as NSString)
        return picture
    }

    /// macOS reads only as much of the file as this size needs. A photo of 48 megapixels takes 10 MB for a moment, not 200.
    nonisolated private static func photo(_ photo: FoundFile, side: Int) -> CGImage? {
        guard let file = CGImageSourceCreateWithURL(photo.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        func small(_ how: CFString) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(file, 0, [how: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailWithTransform: true,
                                                          kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        // The small picture that cameras put inside a photo is there at once. Many add black bars to make it 4:3, so its shape has to match.
        func shape(_ a: Int, _ b: Int) -> Double { Double(max(a, b)) / Double(max(1, min(a, b))) }
        if let quick = small(kCGImageSourceCreateThumbnailFromImageIfAbsent), max(quick.width, quick.height) >= side,
           let facts = CGImageSourceCopyPropertiesAtIndex(file, 0, nil) as? [CFString: Any], let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
           abs(shape(width, height) / shape(quick.width, quick.height) - 1) < 0.04 { return quick }
        return small(kCGImageSourceCreateThumbnailFromImageAlways)
    }

    nonisolated private static func still(_ video: FoundFile, side: Int) async -> CGImage? {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: video.url))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: side, height: side)
        return try? await maker.image(at: .zero).image
    }
}

/// A photo as soon as there is one: small at first if that is ready, then sharp.
private struct PhotoPicture: View {
    let photo: FoundFile, pictures: PhotoPictures
    var small: PhotoPictures?
    /// Photos that fly past while the wheel spins aren't worth reading.
    var delay = 80
    @State private var picture: CGImage?

    var body: some View {
        ZStack {
            if let picture = picture ?? pictures.ready(photo) ?? small?.ready(photo) { Image(decorative: picture, scale: 2).resizable() }
        }
        .task {
            if let ready = pictures.ready(photo) { picture = ready; return }
            try? await Task.sleep(for: .milliseconds(delay))
            if !Task.isCancelled { picture = await pictures.load(photo) }
        }
    }
}

struct PhotoGrid: View {
    nonisolated static let columns = 5, lines = 4
    let model: PlayerModel, album: PhotoAlbum

    var body: some View {
        let photos = album.photos, selected = model.path.selected, first = model.path.top(of: photos.count), fits = model.path.fits, columns = model.layout.columns(model.path.screen), lines = fits / columns
        let shown = Array(photos[min(first, photos.count)..<min(first + fits, photos.count)])
        let width = (model.layout.size.width - 8) / Double(columns), height = model.layout.height / Double(lines)
        ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.element) { i, photo in
                let on = first + i == selected
                Rectangle().fill(ScreenColor.noPhoto)
                    .overlay { PhotoPicture(photo: photo, pictures: model.media.thumbnails).aspectRatio(contentMode: .fill) }
                    .overlay(alignment: .bottomLeading) { if photo.isVideo { Image(systemName: "video.fill").font(.system(size: 8)).foregroundStyle(.white).shadow(radius: 1).padding(3) } }
                    .clipped()
                    .overlay { if on { Rectangle().inset(by: -0.5).stroke(ScreenColor.highlight[1], lineWidth: 3) } }
                    .padding(1.5)
                    .frame(width: width, height: height)
                    .contentShape(.rect)
                    .onTapGesture { if !model.isLocked { model.move(to: first + i) }; model.press(.select) }
                    .accessibilityElement().accessibilityLabel(photo.name).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .offset(x: Double(i % columns) * width, y: Double(i / columns) * height)
                    .zIndex(on ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .trailing) { if photos.count > fits { ScrollStrip(first: first / columns, fits: lines, count: (photos.count + columns - 1) / columns) } }
        .task(id: first) {
            // The next lines in both directions, once the wheel rests.
            try? await Task.sleep(for: .milliseconds(200))
            for i in Array(first + fits..<first + 2 * fits) + Array(first - fits..<first).reversed() where photos.indices.contains(i) {
                if Task.isCancelled { return }
                _ = await model.media.thumbnails.load(photos[i])
            }
        }
    }
}

/// Where a list that isn't made of rows is.
struct ScrollStrip: View {
    let first: Int, fits: Int, count: Int
    @Environment(\.layout) private var layout

    var body: some View {
        GeometryReader { g in
            let bar = max(14, g.size.height * Double(fits) / Double(count))
            ZStack(alignment: .top) {
                ScreenColor.scrollTrack
                Capsule().fill(LinearGradient(colors: layout.highlight, startPoint: .top, endPoint: .bottom)).frame(width: 6, height: bar)
                    .offset(y: (g.size.height - bar) * Double(first) / Double(max(1, count - fits)))
            }
        }
        .frame(width: 8)
        .accessibilityHidden(true)
    }
}

struct PhotoView: View {
    let model: PlayerModel, album: PhotoAlbum

    var body: some View {
        let show = model.media.show
        ZStack {
            Color.black
            if let before = show.before { slide(before).id(before).transition(.identity).accessibilityHidden(true) }
            if let photo = model.photo { slide(photo).id(photo).transition(show.effect.arrival) }
        }
        .animation(show.isOn && show.effect != .off ? .easeInOut(duration: 0.6) : nil, value: model.photo)
        .clipped()
        .overlay(alignment: .topTrailing) {
            if show.isOn, !show.isPlaying { Image(systemName: "pause.fill").font(.system(size: 11)).foregroundStyle(.white).shadow(color: .black, radius: 2).padding(6).accessibilityLabel("Paused") }
        }
        .overlay(alignment: .bottom) { MediaBarView(model: model) }
        .task(id: model.path.selected) {
            // The neighbours, so that the next one is there at once.
            try? await Task.sleep(for: .milliseconds(150))
            for i in [model.path.selected + 1, model.path.selected - 1] where album.photos.indices.contains(i) && !Task.isCancelled { _ = await model.media.large.load(album.photos[i]) }
        }
    }

    private func slide(_ photo: FoundFile) -> some View {
        PhotoPicture(photo: photo, pictures: model.media.large, small: model.media.thumbnails, delay: 30).aspectRatio(contentMode: .fit)
            .overlay { if photo.isVideo { PlaySign() } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .accessibilityElement().accessibilityLabel(photo.name)
    }

    /// On videos: Play starts them.
    private struct PlaySign: View {
        var body: some View {
            Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white).offset(x: 1.5)
                .frame(width: 42, height: 42).background(.black.opacity(0.55), in: .circle)
        }
    }
}
