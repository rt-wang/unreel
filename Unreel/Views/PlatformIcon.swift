import SwiftUI

/// A home-screen style icon for a platform. Instagram and YouTube get a
/// drawn likeness of their app icon; anything else added to Rules.json
/// falls back to its SF Symbol on its accent gradient.
struct PlatformIcon: View {
    let platform: Platform
    var size: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
    }

    var body: some View {
        Group {
            switch platform.id {
            case "instagram": instagram
            case "youtube": youtube
            default: fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        // A hairline edge so a white icon still reads on bone, and a soft
        // two-layer shadow so it sits on the page rather than in it.
        .overlay(shape.strokeBorder(Theme.ink.opacity(0.08), lineWidth: max(0.5, size / 150)))
        .shadow(color: .black.opacity(0.06), radius: size / 76, y: size / 152)
        .shadow(color: .black.opacity(0.10), radius: size / 7, y: size / 14)
    }

    private var instagram: some View {
        let line = size * 0.075
        return ZStack {
            // The warm-to-violet glow, lit from the bottom left.
            Color(hex: "#7B2FBF")
            RadialGradient(
                colors: [Color(hex: "#FED576"), Color(hex: "#F47133"), Color(hex: "#BC3081"), .clear],
                center: UnitPoint(x: 0.25, y: 1.05),
                startRadius: 0, endRadius: size * 1.15
            )
            RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                .strokeBorder(.white, lineWidth: line)
                .frame(width: size * 0.62, height: size * 0.62)
            Circle()
                .strokeBorder(.white, lineWidth: line)
                .frame(width: size * 0.3, height: size * 0.3)
            Circle()
                .fill(.white)
                .frame(width: size * 0.075, height: size * 0.075)
                .offset(x: size * 0.16, y: -size * 0.16)
        }
    }

    private var youtube: some View {
        ZStack {
            Color.white
            RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                .fill(Color(hex: "#FF0033"))
                .frame(width: size * 0.66, height: size * 0.46)
            PlayTriangle()
                .fill(.white)
                .frame(width: size * 0.17, height: size * 0.19)
                .offset(x: size * 0.015)
        }
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(colors: platform.accent.map { Color(hex: $0) },
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: platform.symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

private struct PlayTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
