import SwiftUI

extension Color {
    static let enamel = Color(red: 0.118, green: 0.357, blue: 0.400)      // body
    static let enamelDeep = Color(red: 0.063, green: 0.227, blue: 0.263)  // edges, wheel marks
    static let porcelain = Color(red: 0.945, green: 0.957, blue: 0.941)   // wheel
    static let lamp = Color(red: 0.835, green: 0.902, blue: 0.875)        // lit screen
    static let ink = Color(red: 0.055, green: 0.165, blue: 0.188)         // text
    static let buoy = Color(red: 0.949, green: 0.718, blue: 0.020)        // the one bright mark
}

private func face(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .custom("Avenir Next", fixedSize: size).weight(weight) }

struct DeviceView: View {
    static let size = CGSize(width: 264, height: 452)
    let model: PlayerModel

    var body: some View {
        VStack(spacing: 24) {
            ScreenView(model: model)
                .frame(width: 228, height: 184)
                .clipShape(.rect(cornerRadius: 8))
                .padding(3)
                .background(Color.enamelDeep, in: .rect(cornerRadius: 11))
            WheelView(model: model).frame(width: 190, height: 190)
        }
        .padding(.top, 15)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color.enamel)
                .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.enamelDeep, lineWidth: 2) }
                .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).inset(by: 2).strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                .gesture(WindowDragGesture())
        }
    }
}

struct WheelView: View {
    let model: PlayerModel

    var body: some View {
        ZStack {
            Circle().fill(Color.porcelain)
            // The ring turns with your finger; the yellow mark shows how far.
            ZStack {
                ForEach(0..<24) { i in
                    Capsule().fill(i == 0 ? Color.buoy : Color.enamelDeep.opacity(0.28))
                        .frame(width: i == 0 ? 5 : 2, height: i == 0 ? 11 : 6)
                        .offset(y: i == 0 ? -86.5 : -88)
                        .rotationEffect(.degrees(Double(i) * 15))
                }
            }
            .rotationEffect(.degrees(Double(model.wheelTurns) * 15))
            Group {
                Text("Menu").font(face(14, .bold)).offset(y: -61)
                Image(systemName: "backward.end.fill").offset(x: -61)
                Image(systemName: "forward.end.fill").offset(x: 61)
                Image(systemName: "playpause.fill").offset(y: 61)
            }
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Color.enamelDeep)
            Circle().fill(Color.enamel).frame(width: 70, height: 70)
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

struct ScreenView: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.path.screen.title).font(face(12, .bold)).lineLimit(1)
                Spacer()
                if let now = model.nowPlaying {
                    Image(systemName: now.isPlaying ? "play.fill" : "pause.fill").font(.system(size: 9))
                        .accessibilityLabel(now.isPlaying ? "Playing" : "Paused")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            Rectangle().fill(Color.ink.opacity(0.25)).frame(height: 1)
            Group {
                if model.path.screen == .nowPlaying { NowPlayingView(model: model) } else { MenuView(model: model) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .id(model.path.stack)
            .transition(reduceMotion ? .identity : .push(from: model.goingBack ? .leading : .trailing))
            .clipped()
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.path.stack)
        .foregroundStyle(Color.ink)
        .background(Color.lamp)
        .overlay(alignment: .bottom) {
            if let message = model.message {
                Text(message).font(face(11)).foregroundStyle(Color.lamp).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(Color.ink)
            }
        }
    }
}

struct MenuView: View {
    static let fits = 6
    let model: PlayerModel

    var body: some View {
        let rows = model.rows, selected = model.path.selected
        let first = MenuPath.firstVisible(selected: selected, count: rows.count, fits: Self.fits)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(first..<min(first + Self.fits, rows.count), id: \.self) { i in
                let row = rows[i], on = i == selected
                HStack(spacing: 6) {
                    Text(row.title).font(face(13, .semibold)).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 4)
                    if !row.detail.isEmpty { Text(row.detail).font(face(11)).lineLimit(1).opacity(0.75) }
                    if row.opens { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).opacity(0.75) }
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .foregroundStyle(on ? Color.lamp : Color.ink)
                .background(on ? Color.ink : .clear)
                .contentShape(.rect)
                .onTapGesture { model.move(to: i); model.press(.select) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            if let note = model.note, rows.count < Self.fits {
                Text(note).font(face(12)).opacity(0.8).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.top, 8)
            }
        }
        .overlay(alignment: .topTrailing) {
            if rows.count > Self.fits {
                let track = Double(Self.fits) * 26, bar = max(14, track * Double(Self.fits) / Double(rows.count))
                Capsule().fill(Color.ink.opacity(0.45)).frame(width: 3, height: bar)
                    .offset(x: -2, y: (track - bar) * Double(first) / Double(rows.count - Self.fits))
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
                    Group {
                        if let art = model.artwork { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
                        else { FlagCover(text: now.title + now.artist) }
                    }
                    .frame(width: 92, height: 92).clipped().accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(now.title).font(face(14, .bold)).lineLimit(3)
                        Text(now.artist).font(face(12)).lineLimit(2)
                        Text(now.album).font(face(11)).lineLimit(1).opacity(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 12)
                Spacer(minLength: 6)
                if model.isScrubbing || model.volume == nil || model.scrubTarget != nil { progress(now) }
                else if let volume = model.volume { VStack(spacing: 7) { progress(now); volumeBar(volume) } }
            }
            .padding(.horizontal, 10).padding(.bottom, 9)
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
                    bar(position / now.duration, thick: model.isScrubbing || model.scrubTarget != nil)
                    Text("-" + clock(now.duration - position)).frame(minWidth: 34, alignment: .trailing)
                } else { Spacer() }
            }
            .font(face(11, .semibold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue("\(clock(position)) of \(clock(now.duration))")
        }
    }

    private func bar(_ share: Double, thick: Bool) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ink.opacity(0.18))
                Capsule().fill(Color.ink).frame(width: max(0, g.size.width * min(1, share)))
                Circle().fill(Color.buoy).stroke(Color.ink, lineWidth: 1.5).frame(width: thick ? 13 : 9, height: thick ? 13 : 9)
                    .offset(x: max(0, g.size.width * min(1, share) - (thick ? 6.5 : 4.5)))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: thick ? 7 : 4)
    }

    private func volumeBar(_ volume: Int) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).frame(minWidth: 30, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.ink.opacity(0.18))
                    Capsule().fill(Color.ink.opacity(0.6)).frame(width: g.size.width * Double(volume) / 100)
                }
            }
            .frame(height: 3)
            Text("\(volume)").font(face(11, .semibold)).frame(minWidth: 34, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume").accessibilityValue("\(volume) percent")
    }
}

/// Cover for songs without artwork: a signal flag chosen by the song's name.
struct FlagCover: View {
    let text: String

    var body: some View {
        // Swift's own hash changes on every launch.
        let hash = text.unicodeScalars.reduce(UInt32(5381)) { $0 &* 33 ^ $1.value }
        let colors: [(Color, Color)] = [(.buoy, .enamel), (.porcelain, Color(red: 0.76, green: 0.21, blue: 0.18)), (.porcelain, .enamel), (.buoy, .ink)]
        let (back, front) = colors[Int(hash % 4)]
        Canvas { c, size in
            let w = size.width, h = size.height
            func fill(_ rect: CGRect) { c.fill(Path(rect), with: .color(front)) }
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(back))
            switch hash / 4 % 5 {
            case 0: fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h))
            case 1: fill(CGRect(x: 0, y: h * 0.36, width: w, height: h * 0.28)); fill(CGRect(x: w * 0.36, y: 0, width: w * 0.28, height: h))
            case 2: fill(CGRect(x: w * 0.27, y: h * 0.27, width: w * 0.46, height: h * 0.46))
            case 3: fill(CGRect(x: 0, y: 0, width: w / 2, height: h / 2)); fill(CGRect(x: w / 2, y: h / 2, width: w / 2, height: h / 2))
            default: c.fill(Path { $0.move(to: .init(x: w / 2, y: 0)); $0.addLine(to: .init(x: w, y: h / 2)); $0.addLine(to: .init(x: w / 2, y: h)); $0.addLine(to: .init(x: 0, y: h / 2)) }, with: .color(front))
            }
        }
    }
}
