# MGControl 云端打包手册（GitHub Actions · Xcode 26.3 实测版）

本文件按 2026-12-17 那次真实运行结果写成，日志来自 `actions/runner` 的 macos-15 镜像。

---

## 1. 云端环境的真实事实（本工程已实测）

| 项目 | 实测值 | 对应含义 |
| --- | --- | --- |
| runner | `macos-15` | 自带 `/Applications/Xcode_26.3.app` |
| Xcode | `26.3` | 由 `ls -d /Applications/Xcode*.app \| sort -V \| tail -1` 选中 |
| SDK | `iPhoneOS26.2.sdk` | `SDKROOT = iphoneOS26.2` |
| Swift 前端参数 | `-swift-version 5` | 来自 `SWIFT_VERSION: "5.0"`，合法值只有 4.0 / 4.2 / 5.0 / 6.0 |
| 编译目标 | `-target arm64-apple-ios15.0` | 来自 `IPHONEOS_DEPLOYMENT_TARGET: "15.0"` |
| Node 运行时 | 弃用警告出现在 `checkout@v4` / `upload-artifact@v4` | 动作本身可用，用 `FORCE_JAVASCRIPT_ACTIONS_TO_NODE24: true` 屏蔽 |

## 2. 云端打包必须遵守的六条规则

1. **`-derivedDataPath` 只配 `-scheme`**。写成 `-target` + `-derivedDataPath` 会直接
   `error: -derivedDataPath requires -scheme …` 退出码 **64**，一条 Swift 都不会编。
2. **scheme 必须显式存在**。`project.yml` 里声明 `schemes: MGControl`，`xcodegen generate`
   之后 `xcodebuild -list` 才认得 `MGControl`。仅靠 target 名碰巧同名并不可靠。
3. **`SWIFT_VERSION` 只接受 4.0 / 4.2 / 5.0 / 6.0**。写 `5.9` 会被判 unsupported。
4. **关签名要三件套全给**：`CODE_SIGNING_ALLOWED=NO`、`CODE_SIGNING_REQUIRED=NO`、
   `CODE_SIGN_IDENTITY=""`、`CODE_SIGN_ENTITLEMENTS=""`、`DEVELOPMENT_TEAM=""`。
5. **`sources` 里 Info.plist 只能被 `INFOPLIST_FILE` 引用一次**，否则报
   `Multiple commands produce …/Info.plist`。本工程已在 `sources` 的 `excludes` 里排掉。
6. **pipefail**。`xcodebuild … | tee build.log` 必须开 `set -o pipefail`，再用
   `${PIPESTATUS[0]}` 取真实退出码，否则 `tee` 的 0 会把失败吞掉。

## 3. Swift 语言层两个已知坑（本轮已修）

### 坑 1：`Data.withUnsafeMutableBytes` 里的重叠访问

```swift
// 错：闭包内既拿到 out 的可变指针，又读 out.count
out.withUnsafeMutableBytes { outBytes in
    CCCrypt(..., outBytes.baseAddress, out.count, &outLength)
}
// error: overlapping accesses to 'out', but modification requires exclusive access
```

```swift
// 对：容量在闭包外取常量，产物长度由闭包返回
let outCapacity = data.count + kCCBlockSizeAES128
var out = Data(count: outCapacity)
let (status, produced): (CCCryptorStatus, Int) = out.withUnsafeMutableBytes { outBytes in
    var length = 0
    let st = keyData.withUnsafeBytes { keyBytes in
        data.withUnsafeBytes { inBytes in
            CCCrypt(..., keyBytes.baseAddress, keyData.count, nil,
                    inBytes.baseAddress, data.count,
                    outBytes.baseAddress, outCapacity, &length)
        }
    }
    return (st, length)
}
```

原因：`Data` 是值类型，`withUnsafeMutableBytes` 对一个 `var` 建立独占访问；
闭包里再出现 `out.count` 属于第二次访问，编译器按 `-enforce-exclusivity=checked`（Release 默认开）报错。

### 坑 2：`Optional.map` 两层可选

```swift
// 错：String?? —— 内层 nil 不会被 ?? 兜住
let body = sessionKey.map { Crypto.encrypt(..., key: ...) } ?? plain
// 对：flatMap 展平，内层 nil 落到 ?? 的右侧
let body = sessionKey.flatMap { k in Crypto.encrypt(..., key: ...) } ?? plain
```

## 4. 一次完整发布

```bash
# 1. 本地打源码包（已含 .github/workflows/ios.yml 与 project.yml）
#    在 Windows 上：
#    [System.IO.Compression.ZipFile]::CreateFromDirectory($src, $zip, 'Optimal', $true)

# 2. 网页上传并推送
#    GitHub → 仓库 → Add file → Upload files → 拖入整个 MGControl 目录（含 .github）

# 3. 触发
#    Actions → build-ipa → Run workflow → branch: main → sign 不勾 → Run
```

云端执行的七步，日志里会依次出现：

```
① sw_vers / xcrun --show-sdk-version / xcodebuild -list     # 存活证明，会列出 MGControl scheme
② xcodegen generate                                          # 生成 MGControl.xcodeproj
③ xcodebuild -scheme MGControl … -derivedDataPath build/dd    # SwiftCompile → ** BUILD SUCCEEDED **
④ bash scripts/make-ipa.sh                                    # Payload/MGControl.app → MGControl-unsigned.ipa
⑤ actions/upload-artifact  build-log                          # 只在失败时才有内容
⑥ actions/upload-artifact  MGControl-unsigned-ipa             # 成功产物
⑦ grep error: build.log                                       # 失败时把错误行打到日志尾部
```

## 5. 退出码对照表

| 退出码 | 现象 | 原因 | 处理 |
| --- | --- | --- | --- |
| 64 | `-derivedDataPath requires -scheme` | 用了 `-target` | 改 `-scheme MGControl` |
| 65 | `** BUILD FAILED **` 且日志有 `error:` | Swift 编译错误 | 看 `error:` 那几行 |
| 66 | `xcodegen` 报 YAML 解析错 | `project.yml` 缩进 / 冒号 | 重新粘贴 `project.yml` |
| 1 | `make-ipa.sh` 找不到 `.app` | 编译产物路径变了 | 打印 `find build/dd -name "*.app"` |

## 6. 自签安装（Windows）

1. 下 artifact `MGControl-unsigned-ipa` → 解压得到 `MGControl-unsigned.ipa`。
2. 装 Sideloadly（sideloadly.io）+ iTunes 驱动。
3. Sideloadly 里拖入 ipa，填自己的 Apple ID，`Anisette` 默认，Start。
4. 手机 → 设置 → 通用 → VPN 与设备管理 → 信任该开发者证书。
5. 免费证书 7 天有效，到期用同一 ipa 重签即可；数据留在 App 沙盒里。

## 7. 可选：直接出已签名 ipa

仓库 Settings → Secrets and variables → Actions 加五项：

```
BUILD_CERTIFICATE_BASE64      # openssl base64 -A -in cert.p12
P12_PASSWORD
PROVISIONING_PROFILE_BASE64   # openssl base64 -A -in profile.mobileprovision
TEAM_ID
BUNDLE_ID
```

`project.yml` 里 `CODE_SIGN_STYLE: Manual`，触发时勾 `sign: true`，产物为 `MGControl-signed-ipa`。

## 8. 工程结构

```
MGControl/
├── project.yml                    # XcodeGen 描述文件（含 MGControl scheme）
├── BUILD.md                       # 本文件
├── .github/workflows/ios.yml      # 云端打包
├── scripts/make-ipa.sh            # 组装 Payload
└── Sources/
    ├── App/MGControlApp.swift     # @main + RootView 路由
    ├── Core/
    │   ├── AppConfig.swift        # 三套环境、appKey/appSecret/tenant
    │   ├── AppSession.swift       # 全局状态（@MainActor ObservableObject）
    │   ├── APIClient.swift        # ZOneClient（actor，URLSession + 签名注入）
    │   ├── Signer.swift           # HMAC-SHA256 签名（553/553 抓包验证）
    │   ├── Crypto.swift           # MD5 / SHA256 / HMAC / AES-128-ECB
    │   ├── Endpoints.swift        # 车控 9 个端点 + 结果轮询
    │   ├── Models.swift           # Vehicle / VehicleStatus / 车控信封
    │   ├── VehicleService.swift   # 下发 + 轮询 + 失败重试
    │   └── KeychainStore.swift    # token / vin / deviceId 持久化
    ├── BLE/BLEKeySession.swift    # 数字钥匙骨架（UUID 待填）
    ├── UI/
    │   ├── Theme.swift            # 配色、渐变、AmbientBackground
    │   ├── Components.swift       # GlassCard / ActionTile / Pill / ChargeRing
    │   ├── LoginView.swift        # 粘 x-token 进门
    │   ├── VehicleListView.swift  # 车库
    │   └── ControlView.swift      # 主控台
    └── Resources/Info.plist
```