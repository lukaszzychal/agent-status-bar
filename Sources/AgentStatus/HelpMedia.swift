import SwiftUI
import AVKit

/// Screenshots and the short video for the help window. They live in the app bundle
/// (Contents/Resources/Help, copied by scripts/build-app.sh) in Polish and English,
/// e.g. board-pl.webp. Missing files (e.g. under `swift run`) leave just the text.
enum HelpMedia {
    static func url(_ name: String, _ ext: String) -> URL? {
        let lang = UILanguage.current == .pl ? "pl" : "en"
        return Bundle.main.url(forResource: "\(name)-\(lang)", withExtension: ext, subdirectory: "Help")
    }

    /// The screenshots are taken on a Retina screen: two pixels per point.
    static func retinaImage(_ url: URL) -> NSImage? {
        guard let image = NSImage(contentsOf: url), let rep = image.representations.first else { return nil }
        image.size = NSSize(width: CGFloat(rep.pixelsWide) / 2, height: CGFloat(rep.pixelsHigh) / 2)
        return image
    }
}

/// A screenshot at its natural aspect ratio, never wider than the window.
struct HelpImage: View {
    let name: String
    var maxWidth: CGFloat = .infinity
    /// Off for shots with their own outline and transparent corners (the popover).
    var framed = true

    var body: some View {
        if let url = HelpMedia.url(name, "webp"), let image = HelpMedia.retinaImage(url) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: min(maxWidth, image.size.width))
                .clipShape(RoundedRectangle(cornerRadius: framed ? 8 : 0))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(framed ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear)))
                .accessibilityHidden(true)   // the text next to it says the same
        }
    }
}

/// A muted video that plays in a loop, without controls: a demonstration, not a film.
struct HelpVideo: View {
    let name: String
    var maxWidth: CGFloat = .infinity

    var body: some View {
        if let url = HelpMedia.url(name, "mp4") {
            LoopingPlayer(url: url)
                .aspectRatio(videoAspect(url), contentMode: .fit)
                .frame(maxWidth: maxWidth)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                .accessibilityHidden(true)
        }
    }

    private func videoAspect(_ url: URL) -> CGFloat {
        let size = AVURLAsset(url: url).tracks(withMediaType: .video).first?.naturalSize ?? CGSize(width: 16, height: 9)
        return size.height > 0 ? size.width / size.height : 16 / 9
    }
}

private struct LoopingPlayer: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var looper: AVPlayerLooper?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PassiveVideoView {
        let player = AVQueuePlayer()
        player.isMuted = true
        context.coordinator.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        let view = PassiveVideoView()
        view.player = player
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        player.play()
        return view
    }

    func updateNSView(_ view: PassiveVideoView, context: Context) {}

    static func dismantleNSView(_ view: PassiveVideoView, coordinator: Coordinator) {
        view.player?.pause()
        coordinator.looper = nil
    }
}

/// Takes no mouse input, so scrolling over the video scrolls the help page instead of stopping.
final class PassiveVideoView: AVPlayerView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
