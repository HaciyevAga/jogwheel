import Foundation

/// Settings > Reset Settings (p. 9). What the user made or added stays: music folders, playlists, ratings, the Spotify login, clocks, alarms, stopwatch logs, the combination.
nonisolated enum ResetSettings {
    /// Everything it clears. A new setting belongs here and in `resetSettings`; a test finds those that are missing.
    static let keys: Set = ["source", "bodyColor", "keepOnTop", "clicks", "typeface", "mainMenu", "shuffle", "repeat", "hour24", "timeInTitle", "memoQualityHigh"]
    static let kept: Set = ["folders", "spotifyClientID", "spotifyConnected", "volume", "clocks", "alarms", "alarmsChecked", "stopwatch", "stopwatchSessions", "combination", "screenLocked", "reboundBest", "quizBest"]
}

extension PlayerModel {
    func resetSettings() {
        (choice, color, keepOnTop, clicks, typeface, mainMenu) = (.auto, .silver, true, true, .chicago, MainItem.standard)
        (files.shuffle, files.repeatMode) = (.off, .off)
        (extras.clocks.hour24, extras.clocks.inTitle, extras.memos.isHighQuality) = (Clocks.macUses24Hours, false, true)
        // A saved default would count as the user's choice, and hide later changes to it.
        ResetSettings.keys.forEach(UserDefaults.standard.removeObject)
    }

    func resetRows() -> [Row] {
        [Row(title: "Cancel") { [self] in press(.menu) },
         Row(title: "Reset") { [self] in resetSettings(); back(to: .settings); show("All settings are back to how they were at first.") }]
    }
}
