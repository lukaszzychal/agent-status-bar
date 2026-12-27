import SwiftUI
import AppKit

/// Who made the app and where to find more (shown in the popover's settings panel).
enum Author {
    static let name = "Łukasz Zychal"
    static var website: URL { URL(string: UILanguage.current == .pl ? "https://lukaszzychal.dev/pl/" : "https://lukaszzychal.dev/en/")! }
    static let linkedIn = URL(string: "https://www.linkedin.com/in/lukaszzychal/")!
    static let repository = URL(string: "https://github.com/lukaszzychal/agent-status-bar")!
    static let license = URL(string: "https://github.com/lukaszzychal/agent-status-bar/blob/main/LICENSE")!
}

struct AboutSection: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Agent Status \(version)").font(.caption.weight(.semibold))
            Text(tr("Autor: \(Author.name)", "Author: \(Author.name)")).font(.caption)
            HStack(spacing: 10) {
                AuthorLink(title: tr("Strona autora", "Website"), destination: Author.website)
                AuthorLink(title: "LinkedIn", destination: Author.linkedIn)
                AuthorLink(title: tr("Kod", "Code"), destination: Author.repository)
                AuthorLink(title: tr("Licencja GPL-3.0", "GPL-3.0 licence"), destination: Author.license)
            }
            .font(.caption)
        }
    }
}

/// The accent blue is hard to read on the popover's grey glass, so links use the text colour and an
/// underline instead; the pointing hand shows they can be clicked.
private struct AuthorLink: View {
    let title: String
    let destination: URL

    var body: some View {
        // A plain button, because Link always paints its label in the accent colour.
        Button { NSWorkspace.shared.open(destination) } label: {
            Text(title).underline().foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .help(destination.absoluteString)
        .accessibilityAddTraits(.isLink)
        .onHover { inside in (inside ? NSCursor.pointingHand : NSCursor.arrow).set() }
    }
}
