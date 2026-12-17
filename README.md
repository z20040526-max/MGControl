# MG Control（MG Live 2.3.1 重制版）

轻量车控 App：登录、车辆状态、九宫格车控、数字钥匙。社区/商城/直播全部去掉。

## 已实证的协议

签名算法来自抓包 `proxy_2026-12-17.har`，63 条 `app-vc.z-onesoft.com` 请求全量比对通过：

```
nonce  = timestamp + 16 位随机字母数字
msg    = nonce \n timestamp \n METHOD \n PATH \n appKey
x-sign = Base64( HMAC-SHA256( appSecret, msg ) )

appKey    = f0935eb92fb343ce822b12f7d9f32d73
appSecret = 4ab61ec39f374823af1b7e8e4517f78d
tenant    = R_Tenant
```

网关：车控 `https://app-vc.z-onesoft.com/`，账号 `https://mp.ebanma.com/app-mp/`。

## 结构

```
Sources/App/MGControlApp.swift        入口 + 路由
Sources/Core/AppConfig.swift          环境 / appKey / appSecret / tenant
Sources/Core/Signer.swift             ZOneSigner（实证）+ LegacySigner（mp 备用）
Sources/Core/Crypto.swift             HMAC-SHA256 / MD5 / AES-128-ECB
Sources/Core/APIClient.swift          actor ZOneClient，逐请求现场签名
Sources/Core/VehicleService.swift     车辆 / 数字钥匙 / 车控三步
Sources/Core/AppSession.swift         会话与状态
Sources/BLE/BLEKeySession.swift       CoreBluetooth 数字钥匙通道
Sources/UI/                           Login / VehicleList / Control / Components
tools/mgctl.py                        命令行客户端（--live 才真发）
tools/frida_ble.js                    BLE UUID 与帧抓取
tools/frida_ssl.js                    抓包前 Pinning 旁路
```

## 构建

```bash
brew install xcodegen
cd MGControl && xcodegen generate && open MGControl.xcodeproj
```

Swift 部分在 Windows 上只做了语法自检，真机构建在 macOS + Xcode 完成。

## 用法

1. 原 App 抓一次包，取 `x-token`（Bearer JWT）、`Uuid`、VIN。
2. 填进 LoginView 三个输入框，签名全部本地生成。
3. 状态卡片和九宫格直接可用。
4. 数字钥匙：`AppSession.loadDigitalKey()` → 取 keyId → `calibration()` 拿 calibrationData。

## 车控链路（第二份抓包实证）

```
POST /cvcc/controlDetail/{lock|trunkLock|window|acSwitch|seek|...}
     {"clientId":VIN,"timestamp":ms,"application":{...},"needSendMsg":0}
  -> {"code":200,"data":{"eventId":ms}}          # eventId 就是 body 里的毫秒时间戳

GET  /cvcc/controlDetail/vcResult?clientId=VIN&eventId=ms      # ≈600ms 一轮
  -> data.status.controlResult.state：-1 准备执行；其余为终态（2 = 失败/请重试）
```

签名复验：`tools/verify_sign.py` 在第二份抓包上 `verified OK: 155  mismatch: 0`。

`application` 实拍载荷（第三份抓包，444 条）：

| 动作 | 路径 | application |
| --- | --- | --- |
| 锁车 / 解锁 | `lock` | `{"vehLockSwitchState":2}` / `1` |
| 尾门 | `trunkLock` | `{"trunkOpenStatus":1}` |
| 车窗降 / 升 | `window` | `{"vehWindowSwitchState":1}` / `2` |
| 空调开 | `acSwitch` | `{"rmtACSwitchState":2,"rmtACRunningTimeReq":10}` |
| 关空调 | `acSwitch` | `{"rmtACSwitchState":0}` |
| 寻车开 / 停 | `seek` | `{"flashLightAndWhistle":1或0,"duration":10}` |
| 座椅加热 | `seatHeating` | `{"seatHeatingLevel":3,"seatHeatingTypes":[1]}` |
| 方向盘加热 | `steeringWheel` | `{"steeringWheelHeatingStatus":3}` |
| 充电 | `/car/charge/chrgng` | `{"chargingSwitchState":1}`（待拍） |

第二种应答：`{"code":700602,"message":"执行中","data":null}` = 上一条还在队列里、本次受理但无 eventId，
按「已受理」处理并且跳过轮询。签名复验：`verified OK: 356  mismatch: 0`。
