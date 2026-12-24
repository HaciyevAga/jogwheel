import SwiftUI

extension Track {
    /// Names this file in what Jogwheel remembers about it: its name and the two folders around it, usually artist and album.
    /// That stays the same when the whole music folder moves or its drive gets another name.
    nonisolated var key: String { path.split(separator: "/").suffix(3).joined(separator: "/") }
}

// Star ratings. Jogwheel can't change the user's files, so it keeps them itself.
extension LocalPlayer {
    /// Stars for the current song, 0 for none.
    var rating: Int {
        get { song.flatMap { ratings[$0.key] } ?? 0 }
        set { if let song { ratings[song.key] = newValue == 0 ? nil : min(5, newValue) } }
    }
}

/// Between the album and "3 of 12", once a song is rated.
struct RatingStars: View {
    let rating: Int

    var body: some View {
        HStack(spacing: 2.5) { ForEach(0..<rating, id: \.self) { _ in Image(systemName: "star.fill") } }
            .font(.system(size: 8.5)).frame(height: 13)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rating").accessibilityValue("\(rating) of 5 stars")
    }
}

/// What the wheel changes: five bullets, of which the first turn into stars.
struct RatingBar: View {
    @Environment(\.screenStyle) private var style
    let rating: Int

    var body: some View {
        HStack(spacing: 12) {
            ForEach(1...5, id: \.self) { i in
                if i <= rating { Image(systemName: "star.fill").font(.system(size: 15)).foregroundStyle(glass(style.barFill)) }
                else { Circle().fill(ScreenColor.barLine).frame(width: 5, height: 5) }
            }
            .frame(width: 17)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating").accessibilityValue("\(rating) of 5 stars")
    }
}
