import AVFoundation
import AppKit

final class VideoModel: ObservableObject {
    let player = AVPlayer()
    @Published var time = 0.0
    @Published var length = 0.0
    @Published var playing = false
    @Published var muted = UserDefaults.standard.bool(forKey: "videoMuted") {
        didSet { player.isMuted = muted; UserDefaults.standard.set(muted, forKey: "videoMuted") }
    }
    private var id: String?, fps = 30.0

    init() {
        player.actionAtItemEnd = .none
        player.isMuted = muted
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] t in
            guard let self, self.id != nil else { return }
            self.time = t.seconds
            if let d = self.player.currentItem?.duration.seconds, d.isFinite, d != self.length { self.length = d }
        }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            guard let self, n.object as? AVPlayerItem === self.player.currentItem else { return }
            self.player.seek(to: .zero)     // loops, so there is time to decide
        }
    }
    func show(_ it: Item) {
        if id == it.id { return }
        id = it.id; time = 0; length = 0
        let a = AVURLAsset(url: it.url)
        player.replaceCurrentItem(with: AVPlayerItem(asset: a))
        fps = Double(a.tracks(withMediaType: .video).first?.nominalFrameRate ?? 30)
        player.play(); playing = true
    }
    func stop() { guard id != nil else { return }; id = nil; player.pause(); player.replaceCurrentItem(with: nil); playing = false }
    func pause() { player.pause(); playing = false }
    func toggle() { if playing { pause() } else { player.play(); playing = true } }
    func seek(_ t: Double) { time = t; player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    func skip(_ d: Double) { guard id != nil else { return }; seek(min(max(0, time + d), max(0, length - 0.05))) }
    func frame(_ d: Int) { guard id != nil else { return }; pause(); player.currentItem?.step(byCount: d) }
}
