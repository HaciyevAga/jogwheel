import SwiftUI

/// Settings > Volume Limit. As on the iPod, the wheel moves the volume, so you hear how loud it is, and the centre button makes that the limit.
/// The original can protect the limit with a combination. Without that there is nothing to choose first, so this opens right away.
extension PlayerModel {
    var volumeLimitRow: Row {
        Row(title: "Volume Limit", detail: files.volumeLimit < 100 ? "\(files.volumeLimit)%" : "Off", opens: true) { [self] in open(.volumeLimit) }
    }

    /// Says whether anything moved.
    func turnVolumeLimit(_ steps: Int) -> Bool {
        let before = files.volumeTrial
        files.volumeTrial = max(0, min(100, (before ?? 0) + steps * 3))
        return files.volumeTrial != before
    }
}

struct VolumeLimitView: View {
    let model: PlayerModel

    var body: some View {
        let volume = model.files.volumeTrial ?? 0, limit = model.files.volumeLimit
        VStack(spacing: 14) {
            NowPlayingView(model: model).volumeBar(volume, limit: limit)
            model.label(volume == limit && limit < 100 ? "Your own files get no louder than this. For no limit, set it to the end of the bar."
                : "Turn the wheel to the loudest volume you want, then press the centre button.", 11)
                .foregroundStyle(ScreenColor.quietText).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
    }
}
