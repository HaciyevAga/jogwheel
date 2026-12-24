import SwiftUI

// The Tall's own screens, where the classic's layout doesn't fit. Measured from the pictures in the guide that Tall.swift links to, 240 x 376 pixels: pages 9, 33 to 36 and 39.

/// A large cover between two dark bars.
struct TallNowPlaying: View {
    /// The first line, which a menu leaves free.
    static let status = 14.0
    private static let top = 56.0, bottom = 39.0
    let model: PlayerModel

    var body: some View {
        if let now = model.nowPlaying {
            let cover = CoverView(image: model.artwork, note: 64)
            VStack(spacing: 0) {
                header(now).frame(height: Self.top, alignment: .top).frame(maxWidth: .infinity).background(vertical(ScreenColor.playingTop))
                if model.bar == .lyrics {
                    LyricsView(model: model).frame(maxHeight: .infinity)
                        .background { cover.overlay(.black.opacity(0.75)).accessibilityHidden(true) }.clipped()
                } else {
                    cover.frame(width: model.layout.size.width, height: model.layout.size.width).clipped().accessibilityHidden(true)
                    bar(now).frame(height: Self.bottom).frame(maxWidth: .infinity)
                        // The cover is reflected in the lower bar.
                        .background {
                            vertical(ScreenColor.playingBottom)
                                .overlay(alignment: .top) { cover.frame(width: model.layout.size.width, height: model.layout.size.width).scaleEffect(y: -1).opacity(0.25) }
                                .clipped().accessibilityHidden(true)
                        }
                }
            }
            .foregroundStyle(.white)
        }
    }

    private func header(_ now: NowPlaying) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if model.isLocked { Image(systemName: "lock.fill").accessibilityLabel("Hold is on") }
                if model.active == .files, model.files.song?.isBook != true {
                    if model.files.shuffle != .off { Image(systemName: "shuffle").accessibilityLabel("Shuffle: \(model.files.shuffle.title)") }
                    if model.files.repeatMode != .off { Image(systemName: model.files.repeatMode == .one ? "repeat.1" : "repeat").accessibilityLabel("Repeat: \(model.files.repeatMode.title)") }
                }
                Spacer()
                Image(systemName: now.isPlaying ? "play.fill" : "pause.fill").accessibilityLabel(now.isPlaying ? "Playing" : "Paused")
                BatteryIcon(battery: model.power.battery)
            }
            .font(.system(size: 8.5, weight: .bold))
            .overlay { TimelineView(.everyMinute) { time in model.label(model.extras.clocks.time(time.date), 9.5) } }
            .padding(.leading, 5).padding(.trailing, 2.5)
            .frame(height: Self.status)
            .foregroundStyle(ScreenColor.playingText)
            Group {
                model.label(now.artist, 10).foregroundStyle(ScreenColor.playingText)
                model.label(now.title)
                model.label(now.album, 10).foregroundStyle(ScreenColor.playingText)
            }
            .lineLimit(1).frame(height: (Self.top - Self.status) / 3).padding(.horizontal, 6)
        }
    }

    @ViewBuilder private func bar(_ now: NowPlaying) -> some View {
        switch model.bar {
        case .volume:
            let volume = model.volume ?? 0, limit = model.active == .files ? model.files.volumeLimit : 100
            HStack(spacing: 6) {
                Image(systemName: "speaker.fill")
                TallBar(share: Double(volume) / 100, limit: Double(limit) / 100)
                Image(systemName: "speaker.wave.3.fill")
            }
            .font(.system(size: 9)).padding(.horizontal, 12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Volume").accessibilityValue(limit < 100 ? "\(volume) percent, limited to \(limit)" : "\(volume) percent")
        case .shuffle: shuffle
        case .rating:
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { i in
                    Group { if i <= model.files.rating { Image(systemName: "star.fill").font(.system(size: 13)).foregroundStyle(ScreenColor.playingMark) } else { Circle().frame(width: 3.5, height: 3.5) } }.frame(width: 16)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rating").accessibilityValue("\(model.files.rating) of 5 stars")
        case .progress, .position, .lyrics:
            VStack(spacing: 0) {
                progress(now)
                if !now.sequence.isEmpty { model.label(now.sequence, 9.5).foregroundStyle(ScreenColor.playingText).lineLimit(1).frame(height: 13) }
            }
        }
    }

    private func progress(_ now: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let position = model.scrubTarget ?? now.position(at: time.date)
            HStack(spacing: 5) {
                model.label(clock(position), 9.5)
                if now.duration > 0 {
                    TallBar(share: position / now.duration, marker: model.bar == .position || model.scrubTarget != nil)
                    model.label("-" + clock(now.duration - position), 9.5)
                } else { Spacer() }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: 16).padding(.horizontal, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position").accessibilityValue("\(clock(position)) of \(clock(now.duration))")
        }
    }

    private var shuffle: some View {
        HStack(spacing: 6) {
            Image(systemName: "shuffle").font(.system(size: 10, weight: .bold)).accessibilityHidden(true)
            HStack(spacing: 0.5) {
                ForEach(ShuffleMode.allCases, id: \.self) { mode in
                    let picked = model.files.shuffle == mode
                    model.label(mode.title, 10).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 2).foregroundStyle(picked ? .white : ScreenColor.playingText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(vertical(picked ? ScreenColor.playingChosen : ScreenColor.playingChoice))
                }
            }
            .frame(height: 19).clipShape(.rect(cornerRadius: 2.5))
            .overlay { RoundedRectangle(cornerRadius: 2.5).strokeBorder(ScreenColor.playingText.opacity(0.6), lineWidth: 0.5) }
        }
        .padding(.leading, 10).padding(.trailing, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shuffle").accessibilityValue(model.files.shuffle.title)
    }
}

/// White, filled with blue. While the wheel moves through the song, only a diamond marks the place.
private struct TallBar: View {
    let share: Double
    var marker = false, limit = 1.0

    var body: some View {
        GeometryReader { g in
            let filled = g.size.width * max(0, min(1, share))
            ZStack(alignment: .leading) {
                vertical(ScreenColor.playingBar)
                if marker { Rectangle().fill(ScreenColor.playingMark).stroke(.white, lineWidth: 0.75).frame(width: 7, height: 7).rotationEffect(.degrees(45)).offset(x: filled - 3.5) }
                else { vertical(ScreenColor.playingFill).frame(width: filled) }
                if limit < 1 { Image(systemName: "arrowtriangle.down.fill").font(.system(size: 6)).frame(width: 8).offset(x: g.size.width * limit - 4, y: -6.5) }
            }
        }
        .frame(height: 6)
    }
}

/// Three covers below the main menu, or photos while Photos is highlighted. Settings > General > Main Menu switches it off.
struct PreviewPanel: View {
    let model: PlayerModel
    @State private var photos: [CGImage] = []

    /// Photos are only looked for once their menu opens, so before that there are none.
    private var wanted: [FoundFile] { model.path.selected < model.rows.count && model.rows[model.path.selected].title == MainItem.photos.title ? Array(model.media.photos.albums.first?.photos.prefix(3) ?? []) : [] }

    var body: some View {
        let pictures = wanted.isEmpty ? model.slideshow.row : photos, side = model.layout.size.width / 3
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                ZStack {
                    if pictures.indices.contains(i) { Image(decorative: pictures[i], scale: 2).resizable().aspectRatio(contentMode: .fill).id(ObjectIdentifier(pictures[i])).transition(.opacity) }
                    else { CoverView(image: model.slideshow.isEmpty ? model.artwork : nil, note: 22) }
                }
                .frame(width: side, height: ScreenLayout.panel).clipped()
            }
        }
        // The menu sits above the covers and casts a shadow on them.
        .overlay(alignment: .top) { vertical(.black.opacity(0.45), .clear).frame(height: 7) }
        .accessibilityHidden(true)
        .task(id: wanted) {
            photos = []
            for photo in wanted { if let picture = await model.media.thumbnails.load(photo), !Task.isCancelled { photos.append(picture) } }
        }
        .task(id: model.library.albums) {
            model.slideshow.use(model.library.albums)
            while !Task.isCancelled, !model.slideshow.isEmpty {
                // Behind other windows, or with the player hidden, there is no one to show it to.
                let isFull = model.slideshow.row.count == 3
                if isFull { try? await Task.sleep(for: .seconds(6)) }
                if Task.isCancelled { return }
                if isFull, !NSApp.windows.contains(where: { $0 is DevicePanel && $0.occlusionState.contains(.visible) }) { continue }
                await model.slideshow.nextInRow()
            }
        }
        .animation(.easeInOut(duration: 1.2), value: model.slideshow.row.map(ObjectIdentifier.init))
    }
}

/// The menu behind a held centre button. It drops from under the first line, as wide as the screen (p. 39).
struct TallPopup: View {
    let model: PlayerModel, popup: Popup

    var body: some View {
        VStack(spacing: 0) {
            if let title = popup.title {
                model.label(title, 11).foregroundStyle(ScreenColor.playingText).lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, 7).padding(.vertical, 5).frame(maxWidth: .infinity).background(ScreenColor.drop[1])
            }
            ForEach(popup.rows.indices, id: \.self) { i in
                let on = i == popup.selected
                model.label(popup.rows[i].title).lineLimit(1).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.horizontal, 5)
                    .frame(height: 21)
                    .background {
                        if on { RowHighlight() } else {
                            vertical(ScreenColor.drop).overlay(alignment: .top) { ScreenColor.dropLines[0].frame(height: 0.5) }.overlay(alignment: .bottom) { ScreenColor.dropLines[1].frame(height: 0.5) }
                        }
                    }
                    .contentShape(.rect)
                    .onTapGesture { if model.isLocked { model.press(.select) } else { model.choose(i, in: popup) } }
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .shadow(color: .black.opacity(0.7), radius: 5, y: 3)
        .frame(maxHeight: .infinity, alignment: .top)
        // A click beside the menu closes it.
        .background { Color.black.opacity(0.6).contentShape(.rect).onTapGesture { model.press(.menu) }.accessibilityHidden(true) }
        .padding(.top, model.isFullScreen ? TallNowPlaying.status : TitleBar.height)
        .clipped()
    }
}
