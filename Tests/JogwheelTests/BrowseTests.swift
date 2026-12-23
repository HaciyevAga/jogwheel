import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

/// A song that only exists in the list.
func track(_ title: String, by artist: String = "Mara", on album: String = "Low Tide", _ number: Int = 1) -> Track {
    Track(path: "/\(album)/\(title).mp3", modified: 0, title: title, artist: artist, album: album, number: number, duration: 1)
}

@Suite struct NameOrderTests {
    @Test func numbersAndSymbolsComeAfterZ() {
        let names = ["(Intro)", "zebra", "99 Red", "Əl", "abba", "7 Days", "", "Öz", "Привет"]
        #expect(byName(names, \.self).suffix(4).sorted() == ["", "(Intro)", "7 Days", "99 Red"])
        #expect(Array(byName(["10 a", "2 b", "b", "A"], \.self)) == ["A", "b", "2 b", "10 a"])
    }
    @Test func everyListFollowsIt() {
        let model = PlayerModel()
        model.library.show([track("1999", by: "2Pac", on: "300"), track("Zoo", by: "Zara", on: "Zed"), track("Ant", by: "Abba", on: "Arrival")])
        #expect(model.library.songs.map(\.title) == ["Ant", "Zoo", "1999"])
        #expect(model.library.artists == ["Abba", "Zara", "2Pac"])
        #expect(model.library.albums.map(\.name) == ["Arrival", "Zed", "300"])
    }
}
