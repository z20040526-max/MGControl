import Foundation

@MainActor
final class AppSession: ObservableObject {
    /// Keychain 优先；用户点过退出就用 nil（哪怕出厂 token 还在），否则落 AppConfig 的出厂预置。
    @Published var bearer: String? = AppSession.initialBearer()
    @Published var vehicles: [Vehicle] = []
    @Published var currentVehicle: Vehicle?
    @Published var status: VehicleStatus?
    @Published var digitalKey: DigitalKey?
    @Published var lastCommand: VCResult?
    @Published var lastError: String?
    @Published var busy = false
    @Published var smsCountdown = 0
    @Published var accountLabel: String?
    /// 车控是否要 6 位安全码。这台车实测每次都弹，默认 true。
    @Published var pinRequired = true

    private var service = VehicleService(api: ZOneClient())
    private let account = AccountService()

    static func initialBearer() -> String? {
        if let t = KeychainStore.string(for: .token), !t.isEmpty { return t }
        if KeychainStore.string(for: .signedOut) == "1" { return nil }
        return AppConfig.bakedBearer
    }

    // MARK: - 启动

    func bootstrap() async {
        guard bearer != nil, vehicles.isEmpty else { return }
        reloadClient()
        await renewIfNeeded()
        await loadVehicles()
    }

    /// token 剩余寿命低于 1 小时就静默续期；续期走不通时保留旧 token 继续用。
    func renewIfNeeded() async {
        guard let b = bearer else { return }
        let naked = b.hasPrefix("Bearer ") ? String(b.dropFirst(7)) : b
        guard let exp = AccountService.expiry(naked) else { return }
        guard exp.timeIntervalSinceNow < 3600 else { return }
        do { apply(try await account.refresh(bearer: naked)) }
        catch { /* 保留旧 token */ }
    }

    // MARK: - 登录

    func requestSms(_ mobile: String) async {
        guard !mobile.isEmpty else { return }
        busy = true; lastError = nil
        do {
            _ = try await account.sendSms(mobile: mobile)
            startCountdown(60)
        } catch {
            lastError = error.localizedDescription
        }
        busy = false
    }

    func login(mobile: String, smsCode: String, password: String?) async {
        busy = true; lastError = nil
        do {
            let r: LoginResult
            if let pw = password, !pw.isEmpty {
                r = try await account.loginWithPassword(mobile: mobile, password: pw)
            } else {
                r = try await account.login(mobile: mobile, smsCode: smsCode)
            }
            apply(r)
            await loadVehicles()
        } catch {
            lastError = error.localizedDescription
        }
        busy = false
    }

    func loginWithPAT(_ pat: String) async {
        busy = true; lastError = nil
        do {
            apply(try await account.loginWithPAT(pat))
            await loadVehicles()
        } catch {
            lastError = error.localizedDescription
        }
        busy = false
    }

    /// 直贴 x-token 的备用入口
    func signIn(bearer: String, vin: String, deviceId: String) async {
        busy = true; lastError = nil
        self.bearer = bearer
        KeychainStore.set(bearer, for: .token)
        KeychainStore.remove(.signedOut)
        if !vin.isEmpty { KeychainStore.set(vin, for: .vin) }
        if !deviceId.isEmpty { KeychainStore.set(deviceId, for: .deviceId) }
        reloadClient()
        await loadVehicles()
        busy = false
    }

    /// 出厂预置那套值直接进车库（首次安装免手填）
    func useBakedAccount() async {
        busy = true; lastError = nil
        self.bearer = "Bearer " + AppConfig.bakedBearer
        KeychainStore.set(self.bearer!, for: .token)
        KeychainStore.set(AppConfig.bakedVin, for: .vin)
        KeychainStore.set(AppConfig.bakedDeviceId, for: .deviceId)
        KeychainStore.remove(.signedOut)
        reloadClient()
        await loadVehicles()
        busy = false
    }

    func signOut() async {
        busy = true
        await account.logout(bearer: bearer)
        KeychainStore.set("1", for: .signedOut)
        KeychainStore.remove(.token)
        KeychainStore.remove(.vin)
        KeychainStore.remove(.deviceId)
        KeychainStore.remove(.keyId)
        bearer = nil
        vehicles = []
        currentVehicle = nil
        status = nil
        digitalKey = nil
        lastCommand = nil
        lastError = nil
        accountLabel = nil
        busy = false
    }

    // MARK: - 车辆

    private func apply(_ r: LoginResult) {
        bearer = r.bearer
        KeychainStore.set(r.bearer, for: .token)
        KeychainStore.remove(.signedOut)
        if let u = r.userId, !u.isEmpty { KeychainStore.set(u, for: .userId) }
        if let d = r.deviceId, !d.isEmpty { KeychainStore.set(d, for: .deviceId) }
        if let p = r.pat, !p.isEmpty { KeychainStore.set(p, for: .pat) }
        accountLabel = r.userId.map { "uid \($0)" }
        reloadClient()
    }

    private func startCountdown(_ seconds: Int) {
        smsCountdown = seconds
        Task { @MainActor in
            while smsCountdown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if smsCountdown > 0 { smsCountdown -= 1 }
            }
        }
    }

    private func reloadClient() {
        service = VehicleService(api: ZOneClient(config: AppConfig()))
    }

    func loadVehicles() async {
        do {
            vehicles = try await service.vehicles()
            if let vin = KeychainStore.string(for: .vin) {
                currentVehicle = vehicles.first { $0.vin == vin }
            }
            if currentVehicle == nil { currentVehicle = vehicles.first }
            if let v = currentVehicle { await refreshStatus(v) }
        } catch { lastError = error.localizedDescription }
    }

    func select(_ vehicle: Vehicle) async {
        currentVehicle = vehicle
        KeychainStore.set(vehicle.vin, for: .vin)
        await refreshStatus(vehicle)
    }

    func refreshStatus(_ vehicle: Vehicle) async {
        do { status = try await service.status(vin: vehicle.vin) }
        catch { lastError = error.localizedDescription }
    }

    func send(_ fn: VehicleFunction, pin: String? = nil) async {
        guard let v = currentVehicle else { return }
        busy = true; defer { busy = false }

        // ① 有安全码就先送 /checkPINCode 校验，拿票据
        var ticket: String? = nil
        var verifyMessage: String? = nil
        if let pin, !pin.isEmpty {
            let out = await SecureCodeClient(pat: AppConfig().pat).verify(pin: pin, vin: v.vin)
            if out.ok {
                ticket = out.ticket
                pinRequired = true
            } else {
                verifyMessage = out.message
            }
        }

        // ② 下发车控：pin 与 ticket 一起带上，覆盖「验码+执行同发」的实现
        do {
            let result = try await service.perform(vin: v.vin, function: fn,
                                                   pin: pin, ticket: ticket)
            lastCommand = result
            if result.succeeded {
                lastError = nil
            } else {
                lastError = verifyMessage
                    ?? "\(result.messageText) · \(result.detailText)"
            }
            await refreshStatus(v)
        } catch { lastError = error.localizedDescription }
    }

    func loadDigitalKey() async {
        guard let v = currentVehicle else { return }
        do {
            digitalKey = try await service.nxKey(vin: v.vin, deviceId: AppConfig().deviceId)
            if let k = digitalKey { KeychainStore.set(k.keyId, for: .keyId) }
        } catch { lastError = error.localizedDescription }
    }
}
