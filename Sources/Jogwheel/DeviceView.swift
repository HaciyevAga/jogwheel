import SwiftUI

// An iPod classic (6th generation, silver), drawn from scratch. The real body is 103.5 x 61.8 mm with a
// 2.5-inch 4:3 screen, a wheel 61% of the body's width, and equal margins beside and above the screen.

extension Color {
    // Sky blue, a little deeper than the original's so that white text keeps 3:1 contrast.
    static let highlightTop = Color(red: 0.25, green: 0.65, blue: 0.92)
    static let highlightBottom = Color(red: 0.04, green: 0.44, blue: 0.78)
}

private func face(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .custom("Helvetica Neue", fixedSize: size).weight(weight) }
private func vertical(_ top: Color, _ bottom: Color) -> LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom) }

struct DeviceView: View {
    static let size = CGSize(width: 275, height: 460)
    let model: PlayerModel

    var body: some View {
        ZStack(alignment: .top) {
            ScreenView(model: model)
                .frame(width: ScreenView.size.width, height: ScreenView.size.height)
                .clipShape(.rect(cornerRadius: 2))
                .padding(4)
                .background(Color(white: 0.13), in: .rect(cornerRadius: 5))
                .padding(.top, 20)
            WheelView(model: model).frame(width: WheelView.size, height: WheelView.size).padding(.top, 237)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background {
            let shell = RoundedRectangle(cornerRadius: 24, style: .continuous)
            shell.fill(vertical(Color(white: 0.92), Color(white: 0.78)).shadow(.inner(color: .black.opacity(0.4), radius: 11)))
                .overlay { shell.strokeBorder(Color(white: 0.5), lineWidth: 0.75) }
                .gesture(WindowDragGesture())
        }
    }
}

struct WheelView: View {
    static let size = 168.0
    let model: PlayerModel

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.955)).stroke(.black.opacity(0.12), lineWidth: 0.75)
            Group {
                Text("MENU").font(face(10, .medium)).kerning(0.5).offset(y: -70)
                Image(systemName: "backward.end.alt.fill").offset(x: -67)
                Image(systemName: "forward.end.alt.fill").offset(x: 67)
                Image(systemName: "playpause.fill").offset(y: 70)
            }
            .font(.system(size: 9, weight: .regular))
            .foregroundStyle(Color(white: 0.5))
            Circle().fill(vertical(Color(white: 0.82), Color(white: 0.86))).stroke(.black.opacity(0.16), lineWidth: 0.75)
                .frame(width: Self.size * WheelGeometry.hub, height: Self.size * WheelGeometry.hub)
            WheelInput(onTurn: model.turn, onPress: model.press)
        }
        .accessibilityRepresentation {
            VStack {
                Button("Select") { model.press(.select) }
                    .accessibilityValue(model.path.screen == .nowPlaying ? "" : model.rows.indices.contains(model.path.selected) ? model.rows[model.path.selected].title : "")
                    .accessibilityAdjustableAction { model.turn($0 == .increment ? 1 : -1) }
                Button("Menu") { model.press(.menu) }
                Button("Previous") { model.press(.previous) }
                Button(model.nowPlaying?.isPlaying == true ? "Pause" : "Play") { model.press(.playPause) }
                Button("Next") { model.press(.next) }
            }
        }
    }
}

/// The song's cover, or a grey note when it has none.
struct CoverView: View {
    let image: NSImage?

    var body: some View {
        if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
        else {
            vertical(Color(white: 0.96), Color(white: 0.80))
                .overlay { Image(systemName: "music.note").font(.system(size: 38, weight: .medium)).foregroundStyle(Color(white: 0.62)) }
        }
    }
}

struct ScreenView: View {
    static let size = CGSize(width: 226, height: 170)  // 4:3, like the 320 x 240 original
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text(model.path.screen.title).font(face(12, .bold)).lineLimit(1)
                    Spacer()
                    if let now = model.nowPlaying {
                        Image(systemName: now.isPlaying ? "play.fill" : "pause.fill").font(.system(size: 9))
                            .foregroundStyle(vertical(.highlightTop, .highlightBottom))
                            .accessibilityLabel(now.isPlaying ? "Playing" : "Paused")
                    }
                }
                .padding(.horizontal, 5)
                .frame(height: 19.5)
                .background(vertical(Color(white: 0.98), Color(white: 0.78)))
                .overlay(alignment: .bottom) { Color(white: 0.6).frame(height: 0.5) }
                Group {
                    if model.path.screen == .nowPlaying { NowPlayingView(model: model) } else { MenuView(model: model) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .id(model.path.stack)
                .transition(reduceMotion ? .identity : .push(from: model.goingBack ? .leading : .trailing))
                .clipped()
            }
            // The main menu gives half the screen to the current cover.
            if model.path.screen == .main {
                CoverView(image: model.artwork)
                    .frame(width: Self.size.width / 2, height: Self.size.height).clipped()
                    .overlay(alignment: .leading) { Color.black.opacity(0.25).frame(width: 0.5) }
                    .accessibilityHidden(true)
                    .transition(reduceMotion ? .identity : .move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.path.stack)
        .foregroundStyle(.black)
        .background(.white)
        .overlay(alignment: .bottom) {
            if let message = model.message {
                Text(message).font(face(11)).foregroundStyle(.white).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(.black.opacity(0.82))
            }
        }
    }
}

struct MenuView: View {
    static let fits = 7, rowHeight = 21.5
    let model: PlayerModel

    var body: some View {
        let rows = model.rows, selected = model.path.selected
        let first = MenuPath.firstVisible(selected: selected, count: rows.count, fits: Self.fits)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(first..<min(first + Self.fits, rows.count), id: \.self) { i in
                let row = rows[i], on = i == selected
                HStack(spacing: 0) {
                    Text(row.title).font(face(12.5, .bold)).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 5)
                    if !row.detail.isEmpty { Text(row.detail).font(face(11)).lineLimit(1).frame(minWidth: 26, alignment: .trailing).opacity(on ? 1 : 0.6) }
                    // Hidden rather than removed, so the text beside it stays put.
                    if row.opens { Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)).padding(.leading, 4).opacity(on ? 1 : 0) }
                }
                .padding(.horizontal, 5)
                .frame(height: Self.rowHeight)
                .foregroundStyle(on ? .white : .black)
                .background { if on { vertical(.highlightTop, .highlightBottom) } }
                .contentShape(.rect)
                .onTapGesture { model.move(to: i); model.press(.select) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            if let note = model.note, rows.count < Self.fits {
                Text(note).font(face(11.5)).opacity(0.7).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 5).padding(.top, 7)
            }
        }
        // Leave the scroll bar its own strip, so it never covers a row.
        .padding(.trailing, rows.count > Self.fits ? 8 : 0)
        .overlay(alignment: .topTrailing) {
            if rows.count > Self.fits {
                let track = Double(Self.fits) * Self.rowHeight, bar = max(14, track * Double(Self.fits) / Double(rows.count))
                ZStack(alignment: .top) {
                    Color(white: 0.9)
                    Capsule().fill(vertical(.highlightTop, .highlightBottom)).frame(width: 6, height: bar)
                        .offset(y: (track - bar) * Double(first) / Double(rows.count - Self.fits))
                }
                .frame(width: 8, height: track)
            }
        }
    }
}

struct NowPlayingView: View {
    let model: PlayerModel

    var body: some View {
        if let now = model.nowPlaying {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 11) {
                    let cover = CoverView(image: model.artwork).frame(width: 84, height: 84).clipped()
                    cover
                        .overlay(alignment: .bottom) {
                            // Reflection on the glossy "floor" under the cover.
                            cover.scaleEffect(y: -1).offset(y: 84)
                                .mask(alignment: .bottom) { vertical(.black.opacity(0.35), .clear).frame(height: 14).offset(y: 14) }
                        }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(now.title).font(face(14, .bold)).lineLimit(3)
                        Text(now.artist).font(face(12)).lineLimit(2)
                        Text(now.album).font(face(11)).lineLimit(1).opacity(0.65)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 9)
                Spacer(minLength: 6)
                if model.isScrubbing || model.volume == nil || model.scrubTarget != nil { progress(now) }
                else if let volume = model.volume { VStack(spacing: 7) { progress(now); volumeBar(volume) } }
            }
            .padding(.horizontal, 9).padding(.bottom, 8)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                Text("Nothing playing").font(face(15, .bold))
                Text(model.emptyReason).font(face(12)).opacity(0.8).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func progress(_ now: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let position = model.scrubTarget ?? now.position(at: time.date)
            HStack(spacing: 7) {
                Text(clock(position)).frame(minWidth: 30, alignment: .leading)
                if now.duration > 0 {
                    bar(position / now.duration, marker: model.isScrubbing || model.scrubTarget != nil)
                    Text("-" + clock(now.duration - position)).frame(minWidth: 34, alignment: .trailing)
                } else { Spacer() }
            }
            .font(face(11, .semibold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue("\(clock(position)) of \(clock(now.duration))")
        }
    }

    private func bar(_ share: Double, marker: Bool = false) -> some View {
        GeometryReader { g in
            let filled = g.size.width * max(0, min(1, share))
            ZStack(alignment: .leading) {
                Rectangle().fill(vertical(Color(white: 0.80), Color(white: 0.95)))
                Rectangle().fill(vertical(.highlightTop, .highlightBottom)).frame(width: filled)
                Rectangle().strokeBorder(Color(white: 0.55), lineWidth: 0.5)
                // The diamond means the wheel is moving through the song.
                if marker {
                    Rectangle().fill(.white).stroke(Color.highlightBottom, lineWidth: 1.5).frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45)).offset(x: filled - 4)
                }
            }
        }
        .frame(height: 8)
    }

    private func volumeBar(_ volume: Int) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).frame(minWidth: 30, alignment: .leading)
            bar(Double(volume) / 100)
            Text("\(volume)").font(face(11, .semibold)).frame(minWidth: 34, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume").accessibilityValue("\(volume) percent")
    }
}
