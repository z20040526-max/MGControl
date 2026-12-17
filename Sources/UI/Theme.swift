import SwiftUI

/// 视觉令牌：深空玻璃 + MG 荧光薄荷。
/// 原则：背景压到近黑，只让数据发光；所有层级靠 1px 描边和 4% 白填充区分。
enum Theme {
    // 品牌
    static let mint   = Color(hex: 0x00E5A0)
    static let aqua   = Color(hex: 0x2FE6D0)
    static let indigo = Color(hex: 0x5B6CFF)
    static let amber  = Color(hex: 0xFFB020)
    static let rose   = Color(hex: 0xFF5A72)

    // 底色
    static let baseTop    = Color(hex: 0x05070A)
    static let baseBottom = Color(hex: 0x0B1220)
    static let cardFill   = Color.white.opacity(0.045)
    static let cardStroke = Color.white.opacity(0.10)
    static let hint       = Color.white.opacity(0.45)

    static let pageGradient = LinearGradient(
        colors: [baseTop, baseBottom, Color(hex: 0x0A1A1F)],
        startPoint: .top, endPoint: .bottom)

    static let mintGradient = LinearGradient(
        colors: [mint, aqua], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let indigoGradient = LinearGradient(
        colors: [indigo, Color(hex: 0x9C6BFF)], startPoint: .topLeading, endPoint: .bottomTrailing)

    // 尺寸
    static let radius: CGFloat = 22
    static let radiusSmall: CGFloat = 16
    static let pad: CGFloat = 18

    static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// 全屏氛围：两团柔光 + 细网格，营造「夜里看车」的观感。
struct AmbientBackground: View {
    var body: some View {
        ZStack {
            Theme.pageGradient
            RadialGradient(colors: [Theme.mint.opacity(0.20), .clear],
                           center: .init(x: 0.12, y: 0.08),
                           startRadius: 4, endRadius: 320)
            RadialGradient(colors: [Theme.indigo.opacity(0.22), .clear],
                           center: .init(x: 0.92, y: 0.30),
                           startRadius: 4, endRadius: 360)
            RadialGradient(colors: [Theme.aqua.opacity(0.10), .clear],
                           center: .init(x: 0.5, y: 1.05),
                           startRadius: 4, endRadius: 300)
        }
        .ignoresSafeArea()
    }
}
