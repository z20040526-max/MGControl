import SwiftUI
import UIKit

struct LoginView: View {
    @EnvironmentObject var session: AppSession

    @State private var mode: Mode = .sms
    @State private var mobile = "1342688"
    @State private var smsCode = ""
    @State private var password = ""
    @State private var pat = ""
    @State private var bearer = ""
    @State private var vin = AppConfig.bakedVin
    @State private var deviceId = AppConfig.bakedDeviceId
    @FocusState private var focus: Field?

    enum Mode: String, CaseIterable, Identifiable {
        case sms = "短信登录"
        case password = "密码登录"
        case pat = "PAT 换 Token"
        case token = "直贴 Token"
        var id: String { rawValue }
    }

    enum Field { case mobile, code, password, pat, token, vin, device }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    logo
                    intro
                    modePicker
                    form
                    submitButton
                    if mode == .token { tokenExtra }
                    bakedEntry
                    if let err = session.lastError { errorText(err) }
                    footer
                }
                .padding(.horizontal, 22)
                .padding(.top, 64)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .onTapGesture { focus = nil }
    }

    // MARK: 头部

    private var logo: some View {
        ZStack {
            Circle().fill(Theme.mint.opacity(0.10)).frame(width: 116, height: 116).blur(radius: 12)
            Circle().strokeBorder(Theme.mintGradient, lineWidth: 1.4).frame(width: 92, height: 92)
            Image(systemName: "car.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.mintGradient)
                .shadow(color: Theme.mint.opacity(0.7), radius: 12)
        }
    }

    private var intro: some View {
        VStack(spacing: 6) {
            Text("MG CONTROL").font(.system(size: 24, weight: .heavy)).tracking(3)
                .foregroundStyle(.white)
            Text("登录后自动换 Z-One JWT，车控签名全在本地算")
                .font(.system(size: 12)).foregroundStyle(Theme.hint)
        }
    }

    // MARK: 模式切换

    private var modePicker: some View {
        HStack(spacing: 8) {
            ForEach(Mode.allCases) { m in
                Button {
                    mode = m
                    session.lastError = nil
                    focus = nil
                } label: {
                    Text(m.rawValue)
                        .font(.system(size: 12, weight: mode == m ? .bold : .medium))
                        .foregroundStyle(mode == m ? .black : Color.white.opacity(0.6))
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(mode == m ? AnyShapeStyle(Theme.mintGradient)
                                                : AnyShapeStyle(Color.white.opacity(0.06)))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 表单

    @ViewBuilder private var form: some View {
        GlassCard(padding: 14) {
            VStack(spacing: 12) {
                switch mode {
                case .sms:
                    input("手机号 / 账号", placeholder: "13800000000", text: $mobile, field: .mobile, mono: true)
                    HStack(spacing: 10) {
                        input("验证码", placeholder: "6 位数字", text: $smsCode, field: .code, mono: true)
                        Button {
                            Task { await session.requestSms(mobile) }
                        } label: {
                            Text(session.smsCountdown > 0 ? "\(session.smsCountdown)s" : "获取验证码")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(session.smsCountdown > 0 ? Theme.hint : Theme.mint)
                                .frame(width: 88, height: 34)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.mint.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .disabled(session.smsCountdown > 0 || session.busy)
                    }
                case .password:
                    input("手机号 / 账号", placeholder: "13800000000", text: $mobile, field: .mobile, mono: true)
                    secureInput("密码", placeholder: "登录密码", text: $password, field: .password)
                case .pat:
                    input("PAT", placeholder: "f0db75754ce242a998a0d1392786eee4-prod_SAIC",
                          text: $pat, field: .pat, mono: true)
                    Text("PAT = 斑马账号体系那个 32 位十六进制 token，服务端拿它换 JWT")
                        .font(.system(size: 10)).foregroundStyle(Theme.hint)
                case .token:
                    tokenEditor
                }
            }
        }
    }

    private var tokenEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("X-TOKEN").font(.system(size: 10, weight: .bold)).tracking(1.2)
                .foregroundStyle(Theme.hint)
            TextEditor(text: $bearer)
                .focused($focus, equals: .token)
                .frame(height: 84)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white)
                .onAppear { UITextView.appearance().backgroundColor = .clear }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .overlay(alignment: .topLeading) {
                    if bearer.isEmpty {
                        Text("Bearer eyJhbGciOiJIUzI1NiJ9...")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.22))
                            .padding(.top, 8).padding(.leading, 4)
                    }
                }
        }
    }

    private var tokenExtra: some View {
        GlassCard(padding: 14) {
            VStack(spacing: 12) {
                input("VIN", placeholder: "LSJEG4091TZ636559", text: $vin, field: .vin, mono: true)
                Divider().overlay(Color.white.opacity(0.07))
                input("设备 ID", placeholder: "F801D648-F166-4B18-82F9-35D95F618786",
                      text: $deviceId, field: .device, mono: true)
            }
        }
    }

    // MARK: 按钮

    private var canSubmit: Bool {
        switch mode {
        case .sms: return !mobile.isEmpty && smsCode.count >= 4
        case .password: return !mobile.isEmpty && password.count >= 4
        case .pat: return pat.count >= 8
        case .token: return bearer.count >= 16
        }
    }

    private var submitButton: some View {
        PrimaryButton(title: mode == .token ? "进入车库" : "登录并进入车库",
                      icon: "arrow.right",
                      loading: session.busy,
                      enabled: canSubmit && !session.busy) {
            Task {
                switch mode {
                case .sms:      await session.login(mobile: mobile, smsCode: smsCode, password: nil)
                case .password: await session.login(mobile: mobile, smsCode: "", password: password)
                case .pat:      await session.loginWithPAT(pat)
                case .token:    await session.signIn(bearer: bearer, vin: vin, deviceId: deviceId)
                }
            }
        }
    }

    private var bakedEntry: some View {
        Button {
            Task { await session.useBakedAccount() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold))
                Text("用内置账号直接进入（VIN \(AppConfig.bakedVin)）")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.aqua)
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.aqua.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.aqua.opacity(0.25), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(session.busy)
    }

    private func errorText(_ err: String) -> some View {
        Text(err).font(.system(size: 12))
            .foregroundStyle(Theme.rose)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
    }

    private var footer: some View {
        Text("签名 HMAC-SHA256 · app-vc.z-onesoft.com · 553/553 抓包校验通过")
            .font(.system(size: 10))
            .foregroundStyle(Theme.hint)
            .multilineTextAlignment(.center)
    }

    // MARK: 输入件

    private func input(_ title: String, placeholder: String, text: Binding<String>,
                       field: Field, mono: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold))
                .tracking(1.2).foregroundStyle(Theme.hint)
            TextField(placeholder, text: text)
                .focused($focus, equals: field)
                .font(.system(size: mono ? 13 : 14, design: mono ? .monospaced : .default))
                .foregroundStyle(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
    }

    private func secureInput(_ title: String, placeholder: String, text: Binding<String>,
                             field: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold))
                .tracking(1.2).foregroundStyle(Theme.hint)
            SecureField(placeholder, text: text)
                .focused($focus, equals: field)
                .font(.system(size: 14))
                .foregroundStyle(.white)
        }
    }
}