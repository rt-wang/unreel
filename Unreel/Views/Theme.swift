import SwiftUI

/// Quiet editorial theme after sydopia.com: ink on bone paper by day,
/// cream on near-black by night, Helvetica for text, a wide wordmark and
/// lots of empty space. Colour comes from the app icons only.
enum Theme {
    /// Bone by day (the app icon's colour); by night the same warm hue,
    /// taken down to near-black.
    static let background = Color(light: "#F7F4EC", dark: "#161512")
    static let surface = Color(light: "#EEEAE0", dark: "#201F1B")
    /// Text and marks: near-black by day, cream by night.
    static let ink = Color(light: "#141411", dark: "#FFFFF9")
    static let muted = Color(light: "#141411", dark: "#FFFFF9").opacity(0.5)
    /// Only for toggles, where a state colour is needed.
    static let green = Color(hex: "#36A55A")

    /// The serif sentence, standing in for STK Saga.
    static func serif(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    /// Body text. Neue Haas Grotesk is the original Helvetica; iOS ships
    /// Helvetica Neue, the closest match.
    static func grotesk(_ size: CGFloat, medium: Bool = false) -> Font {
        .custom(medium ? "HelveticaNeue-Medium" : "HelveticaNeue", size: size)
    }
}

/// The page background: flat bone by day, warm near-black by night.
struct PaperBackground: View {
    var body: some View {
        Theme.background.ignoresSafeArea()
    }
}

extension Color {
    /// A colour that follows light and dark mode.
    init(light: String, dark: String) {
        let lightColor = UIColor(Color(hex: light))
        let darkColor = UIColor(Color(hex: dark))
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
    }
}

extension View {
    /// The wide uppercase wordmark style, standing in for Termina.
    func wordmark(size: CGFloat = 13) -> some View {
        font(.system(size: size, weight: .bold).width(.expanded))
            .tracking(size * 0.08)
            .textCase(.uppercase)
    }

    /// Small uppercase label for section headers.
    func eyebrow(size: CGFloat = 10) -> some View {
        font(.system(size: size, weight: .semibold).width(.expanded))
            .tracking(size * 0.25)
            .textCase(.uppercase)
    }

    /// Dark list styling shared by the settings screens.
    func themedList() -> some View {
        scrollContentBackground(.hidden)
            .background(PaperBackground())
            .tint(Theme.green)
            .font(Theme.grotesk(16))
    }
}

/// Section header in the eyebrow style.
struct EyebrowHeader: View {
    let title: String
    var symbol: String?

    var body: some View {
        Text(title)
            .eyebrow()
            .foregroundStyle(Theme.muted)
    }
}
