import SwiftUI

/// A site's own icon, or its first letter on a quiet colour until there is one.
struct SiteIcon: View {
    let url: URL?
    var size: CGFloat = 32

    private var host: String { url?.shownHost ?? "" }

    private var letter: String {
        String(host.first(where: { $0.isLetter || $0.isNumber }) ?? "•").uppercased()
    }

    private var hue: Double {
        let sum = host.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Double(sum) / 360
    }

    var body: some View {
        Group {
            if let image = SiteIcons.shared.images[host] {
                Image(uiImage: image).resizable().scaledToFit().background(Color.white)
            } else {
                Text(letter)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color(hue: hue, saturation: 0.4, brightness: 0.62))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A page in a list: icon, title, host.
struct PageRow: View {
    let title: String
    let url: URL
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SiteIcon(url: url)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.isEmpty ? url.absoluteString : title).lineLimit(1)
                    Text(url.shownHost ?? url.absoluteString)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
