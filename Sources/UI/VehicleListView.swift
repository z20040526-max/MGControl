import SwiftUI

struct VehicleListView: View {
    @EnvironmentObject var session: AppSession

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("我的车库")
                                .font(.system(size: 24, weight: .heavy))
                                .foregroundStyle(.white)
                            Text("\(session.vehicles.count) 台已绑定车辆")
                                .font(.system(size: 12)).foregroundStyle(Theme.hint)
                        }
                        Spacer()
                        Button {
                            Task { await session.signOut() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 12, weight: .bold))
                                Text("退出登录").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Theme.rose)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Theme.rose.opacity(0.12)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Theme.rose.opacity(0.28), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(session.busy)
                    }
                    .padding(.top, 20)

                    ForEach(session.vehicles) { v in
                        Button {
                            Task { await session.select(v) }
                        } label: {
                            GlassCard(padding: 16) {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle().fill(Theme.mint.opacity(0.12)).frame(width: 46, height: 46)
                                        Image(systemName: "car.side.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(Theme.mint)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(v.modelName ?? "MG")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(.white)
                                        Text([v.seriesName, v.plateNumber].compactMap { $0 }.joined(separator: " · "))
                                            .font(.system(size: 11)).foregroundStyle(Theme.hint)
                                        Text(v.vin)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(Color.white.opacity(0.3))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(Theme.hint)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if session.vehicles.isEmpty {
                        GlassCard {
                            VStack(spacing: 10) {
                                Image(systemName: "car.badge.gearshape")
                                    .font(.system(size: 30)).foregroundStyle(Theme.hint)
                                Text("还没有读到车辆").font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("确认 x-token 有效后下拉重试").font(.system(size: 11))
                                    .foregroundStyle(Theme.hint)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 20)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .refreshable { await session.loadVehicles() }
        }
        .preferredColorScheme(.dark)
    }
}
