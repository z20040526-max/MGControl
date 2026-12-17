import SwiftUI

struct ControlView: View {
    @EnvironmentObject var session: AppSession
    let vehicle: Vehicle

    @State private var showPin = false
    @State private var pending: VehicleFunction?
    @State private var pin = ""
    @State private var lastAction: String?

    private let bigGrid = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    private let smallGrid = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12),
                             GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var soc: Double { session.status?.batterySoc ?? 0 }
    private var rangeText: String {
        guard let r = session.status?.remainingRange else { return "续航 --" }
        return String(format: "续航 %.0f km", r)
    }
    private var locked: Bool { session.status?.lockStatus == 1 }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    TopBar(title: vehicle.modelName ?? "我的 MG",
                           subtitle: vehicle.vin,
                           busy: session.busy,
                           onLogout: { Task { await session.signOut() } }) {
                        Task { await session.refreshStatus(vehicle) }
                    }
                    heroCard
                    statusPills
                    section("常用")
                    primaryControls
                    section("更多")
                    secondaryControls
                    if let err = session.lastError { errorBar(err) }
                    if let action = lastAction { lastCommandBar(action) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .refreshable { await session.refreshStatus(vehicle) }
        }
        .sheet(isPresented: $showPin) { pinSheet }
        .preferredColorScheme(.dark)
    }

    // MARK: 主视觉

    private var heroCard: some View {
        GlassCard {
            HStack(alignment: .center, spacing: 12) {
                ChargeRing(progress: soc / 100,
                           value: session.status?.batterySoc.map { String(format: "%.0f%%", $0) } ?? "--",
                           caption: rangeText)
                VStack(alignment: .leading, spacing: 2) {
                    Pill(text: locked ? "已上锁" : "未上锁",
                         icon: locked ? "lock.fill" : "lock.open.fill",
                         tint: locked ? Theme.mint : Theme.amber,
                         filled: locked)
                        .padding(.bottom, 8)
                    MetricRow(icon: "thermometer.medium", title: "车内温度",
                              value: session.status?.insideTemp.map { String(format: "%.1f℃", $0) } ?? "--",
                              tint: Theme.aqua)
                    Divider().overlay(Color.white.opacity(0.08))
                    MetricRow(icon: "bolt.car", title: "充电状态",
                              value: chargeText, tint: Theme.mint)
                    Divider().overlay(Color.white.opacity(0.08))
                    MetricRow(icon: "clock", title: "更新时间",
                              value: shortTime, tint: Theme.indigo)
                }
            }
        }
    }

    private var chargeText: String {
        switch session.status?.chargingStatus {
        case 1: return "充电中"
        case 2: return "已充满"
        case 0: return "未充电"
        default: return "--"
        }
    }

    private var shortTime: String {
        guard let t = session.status?.updateTime else { return "--" }
        return t.count >= 16 ? String(t.dropFirst(11).prefix(5)) : t
    }

    private var statusPills: some View {
        HStack(spacing: 8) {
            Pill(text: session.status?.doorsOpen == true ? "车门开" : "车门关",
                 icon: "door.left.hand.closed",
                 tint: session.status?.doorsOpen == true ? Theme.amber : Theme.hint)
            Pill(text: session.status?.trunkOpen == true ? "尾门开" : "尾门关",
                 icon: "car.side.rear.open",
                 tint: session.status?.trunkOpen == true ? Theme.amber : Theme.hint)
            Pill(text: session.status?.windowsOpen == true ? "车窗开" : "车窗关",
                 icon: "rectangle.split.3x1",
                 tint: session.status?.windowsOpen == true ? Theme.amber : Theme.hint)
            Spacer(minLength: 0)
        }
    }

    // MARK: 车控

    private var primaryControls: some View {
        LazyVGrid(columns: bigGrid, spacing: 12) {
            ActionTile(title: "解锁", icon: "lock.open.fill", tint: Theme.mint, wide: true) {
                run(.unlock)
            }
            ActionTile(title: "锁车", icon: "lock.fill", tint: Theme.aqua, wide: true) {
                run(.lock)
            }
            ActionTile(title: "寻车", icon: "light.beacon.max.fill", tint: Theme.indigo, wide: true) {
                run(.findCar)
            }
            ActionTile(title: "鸣笛", icon: "speaker.wave.2.fill", tint: Theme.rose, wide: true) {
                run(.horn)
            }
        }
    }

    private var secondaryControls: some View {
        LazyVGrid(columns: smallGrid, spacing: 12) {
            ActionTile(title: "尾门", icon: "car.side.rear.open", tint: Theme.aqua) { run(.trunk) }
            ActionTile(title: "降窗", icon: "arrow.down.to.line", tint: Theme.mint) { run(.windowsDown) }
            ActionTile(title: "升窗", icon: "arrow.up.to.line", tint: Theme.aqua) { run(.windowsUp) }
            ActionTile(title: "空调", icon: "wind", tint: Theme.indigo) { run(.climateOn) }
            ActionTile(title: "关空调", icon: "wind.snow", tint: Theme.indigo) { run(.climateOff) }
            ActionTile(title: "座椅加热", icon: "seat.left.filled", tint: Theme.amber) { run(.seatHeating) }
            ActionTile(title: "方向盘", icon: "steeringwheel", tint: Theme.rose) { run(.steeringWheel) }
            ActionTile(title: "充电", icon: "bolt.fill", tint: Theme.amber) { run(.chargeStart) }
        }
    }

    private func section(_ title: String) -> some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(Theme.hint)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
        .padding(.top, 4)
    }

    // MARK: 反馈

    private func errorBar(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.system(size: 12)).lineLimit(3)
            Spacer()
        }
        .foregroundStyle(Theme.rose)
        .padding(12)
        .background(Theme.rose.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func lastCommandBar(_ text: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.mint).frame(width: 6, height: 6)
                .shadow(color: Theme.mint, radius: 6)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.hint)
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    // MARK: PIN

    private func run(_ fn: VehicleFunction) {
        pending = fn
        pin = ""
        showPin = true
    }

    private var pinSheet: some View {
        VStack(spacing: 18) {
            Capsule().fill(Color.white.opacity(0.18)).frame(width: 38, height: 4).padding(.top, 10)
            Text("车控安全码").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            Text(pending.map { label($0) } ?? "")
                .font(.system(size: 12)).foregroundStyle(Theme.hint)

            SecureField("6 位 PIN", text: $pin)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(Theme.number(24, weight: .semibold))
                .padding(.vertical, 14)
                .background(Color.white.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.mint.opacity(0.35), lineWidth: 1))
                .padding(.horizontal, 8)

            PrimaryButton(title: "确认执行", icon: "checkmark", loading: session.busy) {
                let fn = pending
                showPin = false
                guard let fn else { return }
                Task {
                    await session.send(fn, pin: pin.isEmpty ? nil : pin)
                    lastAction = "\(label(fn)) · \(session.lastCommand?.messageText ?? "已下发")"
                }
            }

            Button("取消") { showPin = false }
                .font(.system(size: 14)).foregroundStyle(Theme.hint)
                .padding(.bottom, 18)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(Theme.baseBottom)
    }

    private func label(_ fn: VehicleFunction) -> String {
        switch fn {
        case .lock:          return "锁车"
        case .unlock:        return "解锁"
        case .trunk:         return "尾门"
        case .windowsDown:   return "降窗"
        case .windowsUp:     return "升窗"
        case .climateOn:     return "空调 10 分钟"
        case .climateOff:    return "关空调"
        case .findCar:       return "寻车"
        case .horn:          return "停止鸣笛"
        case .seatHeating:   return "座椅加热 3 档"
        case .steeringWheel: return "方向盘加热 3 档"
        case .chargeStart:   return "开始充电"
        case .chargeStop:    return "停止充电"
        }
    }
}
