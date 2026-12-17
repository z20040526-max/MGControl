import SwiftUI
import UIKit

/// 玻璃卡片：填充 4.5% 白 + 1px 描边 + 顶部内高光。
struct GlassCard<Content: View>: View {
    var padding: CGFloat = Theme.pad
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.04)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 18, x: 0, y: 10)
    }
}

/// 小胶囊：状态/标签统一用它。
struct Pill: View {
    let text: String
    var icon: String? = nil
    var tint: Color = Theme.mint
    var filled: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(filled ? Color.black : tint)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background {
            if filled {
                Capsule().fill(tint)
            } else {
                Capsule().fill(tint.opacity(0.12))
                    .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 1))
            }
        }
    }
}

/// 续航/电量环：120° 开口的渐变弧，中心放主数字。
struct ChargeRing: View {
    var progress: Double        // 0...1
    var value: String           // "78%"
    var caption: String         // "续航 412 km"
    var tint: LinearGradient = Theme.mintGradient

    private let startAngle = Angle.degrees(150)
    private let sweep = 240.0

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: CGFloat(sweep / 360))
                .stroke(Color.white.opacity(0.08),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(150))

            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0.02), 1)) * CGFloat(sweep / 360))
                .stroke(tint, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(150))
                .shadow(color: Theme.mint.opacity(0.55), radius: 14)
                .animation(.easeOut(duration: 0.7), value: progress)

            VStack(spacing: 6) {
                Text(value)
                    .font(Theme.number(46))
                    .foregroundStyle(.white)
                Text(caption)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.hint)
            }
        }
        .frame(width: 196, height: 196)
    }
}

/// 大瓷贴：图标带发光底盘，按下缩到 0.96 并给触感。
struct ActionTile: View {
    let title: String
    let icon: String
    var tint: Color = Theme.mint
    var wide: Bool = false
    var action: () -> Void

    @State private var pressed = false

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        } label: {
            VStack(alignment: .leading, spacing: wide ? 14 : 10) {
                ZStack {
                    Circle().fill(tint.opacity(0.16)).frame(width: 42, height: 42)
                    Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1).frame(width: 42, height: 42)
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                        .shadow(color: tint.opacity(0.6), radius: 8)
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: wide ? 14 : 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: wide ? 108 : 92)
            .padding(14)
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
            .background(Color.white.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                    .strokeBorder(Color.white.opacity(pressed ? 0.22 : 0.09), lineWidth: 1)
            )
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: pressed)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
    }
}

/// 指标行：左边标签，右边数值，中间细分割线。
struct MetricRow: View {
    let icon: String
    let title: String
    let value: String
    var tint: Color = Theme.hint

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.hint)
            Spacer()
            Text(value).font(Theme.number(14, weight: .semibold)).foregroundStyle(.white)
        }
        .padding(.vertical, 7)
    }
}

/// 主按钮：渐变填充 + 轻投影。
struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var loading: Bool = false
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if loading {
                    ProgressView().tint(.black)
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .bold))
                }
                Text(title).font(.system(size: 16, weight: .bold))
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .foregroundStyle(.black)
            .background(Theme.mintGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Theme.mint.opacity(0.35), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
        .disabled(!enabled)
    }
}

/// 顶部栏：车名 + VIN + 同步按钮。
struct TopBar: View {
    let title: String
    let subtitle: String
    var busy: Bool
    var onLogout: (() -> Void)? = nil
    var onSync: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.hint)
            }
            Spacer()
            if let onLogout {
                Button(action: onLogout) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.rose)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.rose.opacity(0.12)))
                        .overlay(Circle().strokeBorder(Theme.rose.opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
            }
            Button(action: onSync) {
                Image(systemName: busy ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.mint.opacity(0.12)))
                    .overlay(Circle().strokeBorder(Theme.mint.opacity(0.3), lineWidth: 1))
                    .rotationEffect(.degrees(busy ? 360 : 0))
                    .animation(busy ? .linear(duration: 1).repeatForever(autoreverses: false) : .default,
                               value: busy)
            }
            .buttonStyle(.plain)
        }
    }
}
