# iOS 工程说明

## 目录结构

```
ios/
  CloudInject/                 # 注入 dylib（Theos 工程，arm64，iOS 15+）
    Makefile
    CloudInject.m
    XYAnnouncementPresenter.h/.m
  XingYunYunKong/              # 星云云控 App（SwiftUI）
    XingYunYunKongApp.swift    # 入口、路由、登录态切换
    Core/                      # Models / APIClient / AppState / Keychain / Theme
    Injection/                 # MachO 解析与注入、IPA 解析、IPA 注入与校验
    Signing/                   # ZSign 桥接、证书解析/存储/OCSP、签名服务
    Features/                  # 全部页面（Auth/Home/AppConfig/Announcement/Upgrade/Stats/
                               # Signing/ManualMode/Account/Support/Changelog/Help/
                               # Feedback/SoftwareManagement/About/Sidebar/Common）
  Resources/
    Info.plist
    CloudInject.dylib.bin      # 占位文件；构建 dylib 后替换为真正的 Mach-O
  ThirdParty/                  # ZSign 源码 + OpenSSL 静态库（见 ThirdParty/README.md）
  Config/ThirdParty.xcconfig   # 默认不链接 OpenSSL；prepare-zsign.sh 会改写
  scripts/
    build-cloudinject.sh       # Theos 构建 dylib 并复制到 Resources
    prepare-zsign.sh           # 准备 ZSign + OpenSSL 并生成 xcconfig
  project.yml                  # XcodeGen 工程定义
```

## 系统要求与版本说明

- 目标系统：**iOS 16.0+，arm64**（`project.yml` 中 `deploymentTarget: 16.0`）。
  - 开发文档写的是 iOS 15.0+，但文档同时要求使用 `NavigationStack` 与 `NavigationSplitView`（iOS 16 API）。本工程按 iOS 16 部署目标实现，界面与交互按文档 1.1–1.16 完成；`CloudInject.dylib` 仍为 iOS 15.0+。
- Xcode 15+（macOS 14 推荐），Swift 5 语言模式。
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`（CI 使用官方 2.49.1 发布包）。
- [Theos](https://theos.dev)：仅构建 `CloudInject.dylib` 时需要，CI 中自动安装。
- GitHub Actions 云端构建使用 `macos-15-intel` + Xcode 16.4，`ldid`（Procursus 预编译）与 XcodeGen 均直接下载二进制，不依赖 Homebrew；`build-ios` run `52511227570` 已完整通过并产出 IPA / dylib / dSYM。

## 本地构建

```bash
# 1. 安装依赖
brew install xcodegen ldid

# 2. 构建注入 dylib（需要 Theos）
cd ios
./scripts/build-cloudinject.sh      # 生成 Resources/CloudInject.dylib.bin

# 3. 准备 ZSign + OpenSSL（可选；不做则本地签名不可用，其余功能正常）
./scripts/prepare-zsign.sh

# 4. 生成工程并打开
xcodegen generate
open XingYunYunKong.xcodeproj
```

命令行构建未签名 App：

```bash
xcodebuild -project XingYunYunKong.xcodeproj -scheme XingYunYunKong \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

打包未签名 IPA：

```bash
mkdir -p dist/Payload
cp -R build/Build/Products/Release-iphoneos/XingYunYunKong.app dist/Payload/
cd dist && zip -qry XingYunYunKong-unsigned.ipa Payload
```

## ZIPFoundation

通过 Swift Package Manager 引入（`project.yml` 中 `packages.ZIPFoundation`，版本 `>= 0.9.19`），Xcode 首次打开工程时自动解析；CI 中 `xcodebuild` 会自动拉取。用于 IPA 解压、重新打包与 `_CodeSignature`/`embedded.mobileprovision` 校验。

## 关键实现位置

| 功能 | 文件 |
| --- | --- |
| 强加载 `LC_LOAD_DYLIB` 注入、FAT 取 arm64、偏移修正 | `Injection/MachO.swift` |
| IPA 解压/打包、写 dylib 与 `config.json`、清理签名、校验 | `Injection/IPAInjector.swift` |
| 解析 Info.plist / 应用图标 | `Injection/IPAInspector.swift` |
| 证书 p12 / mobileprovision 解析 | `Signing/CertificateStore.swift` |
| 证书导入、默认证书、Keychain 密码、OCSP/CRL 在线校验 | `Signing/CertificateVault.swift` |
| 本地签名（ZSign）与远程签名 API | `Signing/SigningService.swift`、`Signing/ZSignBridge.mm` |
| 公告/升级/统计配置与本地同步 | `Core/AppState.swift`、`Core/APIClient.swift` |
| 页面 | `Features/**` |

## 已知限制

- iOS 代码已由 GitHub Actions 在 macOS + Xcode 16.4 上完成编译、ZSign/OpenSSL 链接与未签名 IPA 打包（run `52511227570`）；真机/模拟器上的注入、签名、弹窗链路仍需人工验证。
- 仓库内注入的 `CloudInject.dylib.bin` 为占位文件；CI 打包前会自动用 Theos 构建真实 dylib 替换，本地构建前需先运行 `scripts/build-cloudinject.sh`，否则注入会提示“未找到内置的 CloudInject.dylib 资源”。
- 本地签名需要自备有效的 `.p12`（含私钥）与匹配的 `.mobileprovision`；不包含任何证书。
- 描述文件是否包含当前设备 UDID 无法在 App 内直接读取，仅在证书管理页显示设备数量，需用户自行确认。
