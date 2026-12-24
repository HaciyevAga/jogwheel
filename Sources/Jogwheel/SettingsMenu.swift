import Foundation

/// The Tall's guide sorts the settings into menus of their own (p. 10, 11, 38 and 45 to 48).
nonisolated enum SettingsGroup: String, CaseIterable, Sendable {
    case general, playback, music
    var title: String { rawValue.capitalized }
}

/// The settings themselves are the same on every player. The classic lists them one after the other.
extension PlayerModel {
    func settingsRows(_ group: SettingsGroup? = nil) -> [Row] {
        let about = link("About", .about), players = [link("Player", .player, detail: player.title), link("Color", .color, detail: color.title)],
            services = [row(.appleMusic), row(.spotify), row(.source)],
            order = [Row(title: "Shuffle", detail: files.shuffle.title) { [self] in files.shuffle = files.shuffle.following },
                     Row(title: "Repeat", detail: files.repeatMode.title) { [self] in files.repeatMode = files.repeatMode.following }],
            menus = [link("Main Menu", .mainMenu), link("Music Menu", .browse(.musicMenu))],
            light = [link("Backlight", .media(.backlight), detail: Backlight.title(backlight.time)), link("Brightness", .media(.brightness))],
            soundCheck = toggle("Sound Check", files.soundCheck) { [self] in files.soundCheck.toggle() },
            clicker = toggle("Clicker", clicks) { [self] in clicks.toggle() },
            date = link("Date & Time", to: .dateAndTime),
            looks = [Row(title: "Font", detail: typeface.title) { [self] in typeface = typeface.other }, toggle("Keep on Top", keepOnTop) { [self] in keepOnTop.toggle() }],
            reset = link("Reset Settings", to: .reset)
        var folders = [Row(title: "Add Music…") { [self] in chooseFolder() }]
        if !library.folders.isEmpty {
            folders.append(Row(title: "Rescan Music", detail: library.isScanning ? "Scanning" : "") { [self] in library.rescan() })
            folders.append(Row(title: "Forget Music Folders") { [self] in files.stop(); library.removeAll(); show("Folders forgotten. Your files weren't touched.") })
        }
        if account.state == .connected {
            folders.append(Row(title: "Disconnect Spotify") { [self] in account.disconnect(); show("Spotify login deleted from this Mac.") })
        }
        let groups = SettingsGroup.allCases.map { link($0.title, .settingsGroup($0)) }
        let parts: [[Row]] = switch group {
        case .general: [menus, light, [clicker], looks]
        case .playback: [[volumeLimitRow, equalizerRow, soundCheck, bookSpeedRow]]
        case .music: [services, folders]
        case nil where player.isTall: [groups, order, players, [date, about, reset]]
        case nil: [[about], players, services, order, menus, [volumeLimitRow], light, [bookSpeedRow, equalizerRow, soundCheck, clicker, date], looks, folders, [reset]]
        }
        return parts.joined().map { row in
            // The list can get shorter under the selection.
            Row(title: row.title, detail: row.detail, opens: row.opens) { [self] in row.action(); path.move(by: 0, of: self.rows.count) }
        }
    }
}
