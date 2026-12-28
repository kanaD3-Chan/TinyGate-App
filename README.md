# TinyGate App

TinyGate 网关的 Flutter 配网客户端（Android / iOS）：扫描网关 OLED 上的二维码，通过 BLE 写入 Wi-Fi 凭据，并在联网后继续绑定 BLE 传感器 / 控制器终端。

协议来源：[`TinyGate/contracts/provisioning.md`](../TinyGate/contracts/provisioning.md)

## 功能

- **扫描配网码**：`mobile_scanner` 扫描 `tg://prov?v=1&gw=<gateway_id>&t=<token>`，支持手电筒、非法二维码提示、相机权限引导；相机不可用或无法对准时可从**相册选择二维码图片**（走同一个 ML Kit 解码与 `_onDetect` 流程，等价于静态图/假相机）或手动输入 / 粘贴配网码。
- **BLE 自动连接**：根据令牌前缀匹配 `TinyGate-xxxx` 广播（例如 `fe0b-43` → `TinyGate-fe0b`），校验 GATT 服务 `6f1a0001-...` 与三个特征，订阅状态通知。Android 使用 legacy scan 以兼容 ESP32-C6 的 legacy 广播；扫描不传原生 `ScanFilter`（避免部分机型丢弃 scan response 或 128-bit 服务 UUID），统一在 Dart 侧过滤，并在等待页显示附近扫描到的设备数量/名称方便排查。
- **Wi-Fi 配网**：校验 SSID（1–32 字节）与密码（0 或 8–63 字节）后写入 `6f1a0002-...`，实时展示 `connecting / online / failed` 状态与网关 IP；成功后提示二维码已撤下。
- **BLE 终端便捷接入与控制**：BLE 连接网关后，点「扫描附近设备」向 `6f1a0004-...` 写入 `scan`，网关扫描附近的兼容传感器/控制器并通过状态通知返回名称、地址、地址类型、角色与 RSSI；App 列表展示结果，点选设备即可让网关连接并实时显示 `连接中 / 已连接 / 已断开 / 连接失败`。已连接的 TinyGate BLE 控制器会展示亮度滑块（`brightness <address> <0..100>`），网关写入 S3 亮度特征并等待 Indicate 回执后显示「已同步」。保留「手动输入蓝牙地址」作为兜底（`TerminalAddSheet`）。
- **Mi-Home 风格设备首页**：首页通过 mDNS（`_tinygate._tcp`）自动发现网关，也支持手动输入网关 IP；设备控制卡直接显示在「我的设备」，BLE 亮度滑块、快速开关、Zigbee 电源开关与传感器读数均可在首页操作。每台网关每 3 秒静默刷新，点网关卡可查看固件、启动计数和 Zigbee 状态；右上角「+」提供扫码配网、手动配网码、IP 直连和配网指引。
- **局域网 HTTP 控制**：`POST /api/v1/commands` 使用 UTF-8 JSON 字节长度设置明确的 `Content-Length`，并发送 `Connection: close`，避免不支持 chunked 请求体的嵌入式网关拒绝命令；BLE 亮度和 Zigbee 电源命令均使用此请求格式。
- **状态页视觉**：深空极光背景、磨砂玻璃卡片、自定义雷达动画、三步进度条、Plus Jakarta Sans + JetBrains Mono 字体（随包内置，无运行时字体下载），适配小屏 / 大屏 / 横屏、系统大字体与“减少动态效果”。

## 目录

```
lib/
  app.dart                       应用入口与系统栏样式
  models/
    provisioning_code.dart       二维码载荷解析、BLE 名匹配
    provisioning_protocol.dart   UUID、校验、指令构造、状态/扫描 JSON 解析
    terminal_binding.dart        终端类型 / 地址类型 / 绑定状态 / 扫描候选设备
    lan_gateway.dart             mDNS 服务记录 → 网关访问地址
    management_snapshot.dart     管理 API 的 info / devices DTO 解析
  services/
    ble_provisioning_service.dart BLE 会话状态机（扫描→连接→订阅→写入→回执）
    lan_discovery_service.dart    mDNS/NSD 发现已配网网关
    management_api.dart          局域网管理 HTTP 客户端
  screens/
    home_screen.dart             设备控制首页、网关发现、手动 IP、配网入口
    scanner_screen.dart          扫码页（相机 + 取景框遮罩 + 权限错误页）
    setup_screen.dart            配网工作台（连接状态、Wi-Fi、网关扫描终端列表与点选连接）
    management_screen.dart       网关状态与已接入设备管理页
  widgets/
    device_control_card.dart     首页与管理页共用的设备控制卡
    app_buttons.dart             玻璃风格按钮
    aurora_background.dart       极光背景
    glass_card.dart              磨砂玻璃卡片
  theme/app_theme.dart           语义色板与字体
android/ ios/                    平台工程与权限声明
test/                            协议解析与校验单元测试
```

## 运行与构建

需要 Flutter 3.50+（Dart 3.14+）。

```bash
flutter pub get
flutter test
flutter analyze
flutter run                 # 连接 Android 真机（需要 BLE 与相机）
flutter build apk --release # 输出 build/app/outputs/flutter-apk/app-release.apk
```

> BLE 与相机都需要真机验证；模拟器没有 BLE 外设能力。

## 平台权限

- **Android**：`BLUETOOTH_SCAN`（`neverForLocation`）、`BLUETOOTH_CONNECT`、旧版 `BLUETOOTH/BLUETOOTH_ADMIN/ACCESS_FINE_LOCATION`（≤ Android 11）、`CAMERA`。
- **iOS**：`NSCameraUsageDescription`、`NSBluetoothAlwaysUsageDescription`、`NSBluetoothPeripheralUsageDescription`。

## 依赖

- [`universal_ble`](https://pub.dev/packages/universal_ble)（BSD-3-Clause）：跨平台 BLE 扫描 / 连接 / GATT。
- [`mobile_scanner`](https://pub.dev/packages/mobile_scanner)（BSD-3-Clause）：二维码扫描与 `analyzeImage` 静态图解码。
- [`image_picker`](https://pub.dev/packages/image_picker)（BSD-3-Clause）：从相册选择二维码图片。
- [`permission_handler`](https://pub.dev/packages/permission_handler)（MIT）：Android ≤12 读取相册所需的存储权限请求。
- [`nsd`](https://pub.dev/packages/nsd)（MIT）：系统 DNS-SD / mDNS 发现 `_tinygate._tcp` 服务。

Android 权限还包含 `INTERNET`、`ACCESS_NETWORK_STATE`、`CHANGE_WIFI_MULTICAST_STATE`，并开启 `usesCleartextTraffic` 以访问局域网 `http://<ip>:8080`（无 TLS，仅同网段使用）。iOS 配置了 `NSLocalNetworkUsageDescription`、`NSBonjourServices`（`_tinygate._tcp`）与 `NSAllowsLocalNetworking`。

## 验证状态

- `flutter analyze`：无问题
- `flutter test`：17 项单元测试覆盖二维码解析、凭据字节校验、地址规范化 / 指令构造、状态/扫描/亮度通知 JSON 解析
- `flutter build apk --release`：通过（约 63.9 MB）
- **BLE 终端扫描、点选连接与亮度控制（网关侧 + 主机 BLE 冒烟）**：COM6 网关连接 S3 `TinyGate-LED-3ee4`：写入 `scan` 返回扫描到 1 个兼容控制器；点选指令 `controller 3C:DC:75:72:3E:E6 public` 收到 `connected` 与初始亮度 `reported 0`；写入 `brightness ... 50/0/100` 均收到 `applied`，S3 串口确认 PWM duty `2048/0/4096`；App 侧已通过 `flutter analyze` / `flutter test` / release APK 构建，待手机实机复测。
- **OS105（Android 7.1.1 / API 25）实机**：手动输入配网码 → 自动发现并连接 `TinyGate-fe0b` → 发现服务 / MTU 185 / 订阅通知 → 写入 Wi-Fi 凭据 → 收到 `online` 与 IP `192.168.5.227` → 下发 `sensor AA:BB:CC:DD:EE:FF public` → 网关日志出现 `terminal write` 且 App 显示“指令已下发”
- **PHK110（Android 16 / API 36）实机**：扫码识别二维码 → 自动连接 BLE 网关成功（修复原生扫描过滤后）
- **Smartisan OS（OS105）注意**：系统有独立的「手机管理 → 权限管理 → 拍照和录像」开关，默认可能把应用设为「禁止」，即使 Android 运行时相机权限已允许也会报 `Camera disabled by policy`；需将 TinyGate 改为「始终允许」。相机 5 秒内未启动时 App 会显示权限排查提示和手动输入入口。
- **相册静态图 / 假相机路径（OS105 实机）**：用当前网关二维码生成 PNG 放入相册，扫码页点「从相册选择二维码」→ ML Kit `analyzeImage` 识别出 `tg://prov?v=1&gw=tinygate-dev&t=fe0b-51` → 自动进入配网页并连接 `TinyGate-fe0b` 显示“BLE 已连接”。
- **局域网 mDNS 发现与管理（OS105 Android 7.1.1 实机）**：首页自动发现 `TinyGate-fe0b`（`192.168.5.227:8080`）；设备控制卡直接展示在首页，网关卡进入管理页查看 IP/端口/固件 `v0.1.0`/Zigbee 状态/启动计数。管理页与首页每 3 秒刷新。
- 网关侧对应日志：`Wi-Fi credentials received (ssid 11 bytes)`、`wifi:connected with Reacher_net`、`Provisioning complete`、`BLE provisioning: terminal write received` / `BLE terminal scan complete` / `BLE terminal connected`（主机冒烟脚本见 TinyGate `tools/ble_terminal_scan_test.py`）

## 2026-12-27 更新说明（方案 A 轻量化重构与局域网增强）

- **方案 A 轻量化架构（云端主控 + 按需局域网回退）**：
  - 首页顶部提供 `云端 | 局域网` 分段切换，默认进入云端控制台（Android 系统 WebView，零后台 mDNS/轮询开销），切至局域网模式时才按需启动 mDNS 发现与 3 秒轮询，切回云端即停止。
  - 新增 `lib/services/app_settings.dart`（`shared_preferences` 持久化云端地址，内置正式云端 `39.107.159.76:8000` 与暂存云预设）与 `lib/widgets/cloud_console_view.dart`。
  - 右上角 `+` 菜单统一收纳：扫码配网、手动配网码、局域网 IP 直连、云端地址设置。
- **局域网管理页增强**：
  - `GatewayInfo` 兼容解析 `/api/v1/info` 新增字段：云端 MQTT 连接状态、掉电保持状态、SoC 芯片温度、可用堆内存。
  - 网关管理页新增 **「开放 Zigbee 入网 (60s)」** 按钮（调用 `POST /api/v1/zigbee/permit_join`）。
- **精简构建**：支持 `flutter build apk --release --split-per-abi --target-platform android-arm64`，体积约 25.9 MB；`flutter analyze` 0 告警，单元测试 26/26 通过。
