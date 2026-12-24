import Foundation

/// Settings > Reset Settings (p. 9). What the user made or added stays: folders, playlists, ratings, places in audiobooks, the Spotify login, clocks, alarms, stopwatch logs, the combination.
nonisolated enum ResetSettings {
    /// Everything it clears. A new setting belongs here and in `resetSettings`; a test finds those that are missing.
    static let keys: Set = ["source", "player", "bodyColor", "keepOnTop", "clicks", "typeface", "mainMenu", "mainMenuOffered", "previewPanel", "musicMenu", "shuffle", "repeat", "equalizer", "volumeLimit", "soundCheck", "bookSpeed",
                            "brightness", "backlight", "fitToScreen", "slideTime", "slideRepeat", "slideShuffle", "slideTransition", "slideMusic", "hour24", "timeInTitle", "memoQualityHigh"]
    static let kept: Set = ["folders", "videosFolder", "photosFolder", "notesFolder", "ratings", "bookPlaces", "spotifyClientID", "spotifyConnected", "volume", "clocks", "alarms", "alarmsChecked", "stopwatch", "stopwatchSessions", "combination", "screenLocked", "reboundBest", "quizBest"]
}

extension PlayerModel {
    func resetSettings() {
        (choice, player, colors, keepOnTop, clicks, typeface, mainMenu, musicMenu, previewPanel) = (.auto, .classic, [:], true, true, .chicago, MainItem.standard, MainItem.standardOfMusic, true)
        (files.shuffle, files.repeatMode, files.equalizer, files.volumeLimit, files.soundCheck, files.bookSpeed) = (.off, .off, .off, 100, false, .normal)
        (backlight.brightness, backlight.time, media.video.fitsToScreen) = (100, 0, false)
        (media.show.time, media.show.repeats, media.show.shuffles, media.show.transition, media.show.music) = (3, false, false, .crossFade, .nowPlaying)
        (extras.clocks.hour24, extras.clocks.inTitle, extras.memos.isHighQuality) = (Clocks.macUses24Hours, false, true)
        // A saved default would count as the user's choice, and hide later changes to it.
        ResetSettings.keys.forEach(UserDefaults.standard.removeObject)
    }

    func resetRows() -> [Row] {
        [Row(title: "Cancel") { [self] in press(.menu) },
         Row(title: "Reset") { [self] in resetSettings(); back(to: .settings); show("All settings are back to how they were at first.") }]
    }
}
