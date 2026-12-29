# 星云云控（XingYunYunKong）

> 星云云控 —— iOS 云注入、远程公告、应用升级、自动签名管理工具  
> 主页标题：云注入　品牌色：`#008577`　版权：© 2026 星云云络（IOCC）科技 版权所有 · 星云云控
>
> GitHub：[xingllyun/xingyun-yunkong](https://github.com/xingllyun/xingyun-yunkong)　最新发布：[v1.0.0](https://github.com/xingllyun/xingyun-yunkong/releases/tag/v1.0.0)

星云云控由 **iOS App（SwiftUI）**、**注入模块 CloudInject.dylib（Theos）** 与 **PHP 8.2 + MySQL 8 后台** 组成，用于管理自用 iOS 应用的远程公告、应用升级、应用统计与自动签名。

## 功能

### iOS App（SwiftUI，iOS 16.0+，arm64）

- **主页**：`云注入` 标题、汉堡侧边栏、火焰（云注入签名）、四宫格（软件管理）；应用卡片列表（图标 / 应用名 / Bundle ID）；点击进入应用配置；长按菜单（配置、签名、重命名、删除）；左滑删除；右下角 `+`（导入 IPA / 新建应用）与叠层 `+`（批量导入 / 多选）；空状态“导入 IPA 开始”。
- **侧边栏**：账户信息、软件管理、手动模式辅助、云注入签名、支持作者、更新日志、使用说明、问题反馈、GitHub、关于软件；顶部账户头像/邮箱/服务器地址，底部版权。
- **应用配置**：远程公告（开关 + 齿轮）、应用升级（开关 + 齿轮）、应用统计（齿轮）、注入并导出未签名 IPA、手动模式辅助。
- **远程公告**：标题/内容/提示文案、智能提醒、6 种显示模式（toast / system / beautified / ios / browser / html）、点击空白处取消、主题色、确定/取消/额外三个按钮（文字 + 动作 none/close/open_url/copy + URL）、默认示例文案。
- **应用升级**：标题、内容、下载链接、版本号/Build、强制更新、取消/额外按钮、启用开关。
- **应用统计**：搜索名称/备注/包名、延迟提示条、卡片今日使用人数、右下角粉色 `+`（刷新/同步/新建）。
- **云注入签名**：证书管理（`.p12` + 密码 + `.mobileprovision` 导入、列表、默认证书、删除、本地 + OCSP/CRL 有效性检查）；自动签名（选择刚注入或任意 IPA、选择证书、可选修改 Bundle ID/显示名/版本/Build、输出 `xxx-signed.ipa` 并可分享）；远程签名 API（地址、Key、超时、测试连接、开关）；签名记录（重新导出、删除）。
- **手动模式辅助**：应用信息、导出 `config.json`、复制 Bundle ID/配置路径/加载命令、5 步手动流程、自动注入失败检查清单、重试自动注入。
- **登录 / 注册**：邮箱 + 密码登录、邮箱验证码注册（6 位 / 5 分钟 / 60 秒倒计时）、邮箱验证码重置密码；Token 存 Keychain，过期自动退出；错误统一提示“邮箱或密码错误”。
- **支持作者**：5 / 10 / 20 / 50 / 自定义金额，支付通道按后台配置，备注 ≤100 字，`SFSafariViewController` 打开易支付收银台，轮询订单状态，感谢页，我的支持记录。
- **内容与反馈**：更新日志（列表 + 详情 HTML 渲染 + 下拉刷新）、使用说明（分类 + 搜索 + 详情）、问题反馈（类型/2000 字/联系方式/最多 3 张图压缩上传/单号/我的反馈状态与红点/详情与管理员回复）。
- **其他**：账户信息（服务器地址、API 地址、连通性测试、切换自建服务器、修改密码、退出登录）、软件管理（统计概览 + 快速开关）、关于软件（版本、更新说明、免责声明、开源许可）。
- iPhone 与 iPad（`NavigationSplitView`），浅色/深色模式，系统原生控件。

### 注入模块（`ios/CloudInject`，arm64，iOS 15.0+）

- `__attribute__((constructor))` 延迟约 0.8s 主线程执行，`@try` 保护，失败静默。
- 读取宿主 App 内 `config.json`（默认 `{"apiBaseUrl":"https://ios.iocc.uno/api","channel":"default","requestTimeout":4}`）。
- `GET {apiBaseUrl}/app/config?bundle_id=&version=&build=&channel=&device_id=&timestamp=`；`device_id` 存 Keychain；5 分钟内不重复请求；超时 4s；失败静默。
- 公告 6 种模式、智能提醒（内容 hash 变化才弹）、`cancelable=false` 禁止点空白关闭、无有效按钮兜底关闭、HTML 白名单过滤、iPad popover anchor、toast 自定义轻提示。
- 应用升级按版本号/Build 比较，`force_update` 时无取消按钮且点空白不关闭。
- 强加载：注入写 `LC_LOAD_DYLIB`（`@executable_path/Frameworks/CloudInject.dylib`），不写弱加载。

### 注入器（`ios/XingYunYunKong/Injection`）

- 解析 IPA 与 Mach-O：仅 arm64；FAT 取 arm64 切片；`LC_ENCRYPTION_INFO_64` `cryptid==1` 拒绝；已注入拒绝。
- 写入 `LC_LOAD_DYLIB`（timestamp=2、version `0x10000`、cmdsize=24+路径长度+1 按 8 字节对齐、`ncmds+1`、`sizeofcmds+cmdsize`；空隙不足时扩展并修正所有文件偏移）。
- 复制内置 `CloudInject.dylib.bin` 为 `Frameworks/CloudInject.dylib`，写 `config.json`，删除 `_CodeSignature/` 与 `embedded.mobileprovision`，以 `Payload/` 为根重新打包，校验后输出 `Documents/Exports/原文件名-injected-unsigned.ipa`。

### 自动签名

- **本地**：ZSign 静态编译进 App（不调用命令行、不启用其 dylib 注入参数）+ ZIPFoundation；证书导入后文件存 Application Support（文件保护），密码存 Keychain；本地检查 + Apple OCSP/CRL 在线校验；签名前校验加密/arm64/profile 匹配/证书状态；输出后校验 `_CodeSignature/CodeResources`、`embedded.mobileprovision`、`LC_CODE_SIGNATURE`。
- **远程**：`POST {baseUrl}/sign`，`Authorization: Bearer <apiKey>`，multipart `ipa`、`bundle_id`、`version`、`build`、`cert_id`；返回 `{code:0,data:{download_url,expires_at}}` 或 IPA 二进制；API Key 存 Keychain，日志脱敏，删除证书同步清理 Keychain。

### 后台（`backend/`，PHP 8.2+ + MySQL 8）

- **Web 可视化安装向导 `/install`**：7 步（环境检查 → 数据库配置/测试连接/自动建库 → 创建管理员 → 站点与 API → 邮件可跳过 → 易支付可跳过 → 完成写 `storage/install.lock` 并锁定安装入口），CSRF + 限流，数据库密码只写 `.env`（权限 600）。
- **后台页面 `/ioccoi`**：仪表盘、应用、应用统计、公告、升级、渠道、用户、邮件、更新日志、使用说明、反馈（详情/回复/状态）、易支付订单与设置、系统设置、操作日志；单管理员。
- **API `/api`**：App 用户认证（发送验证码/注册/登录/退出/me/重置密码）、App 内容（更新日志、使用说明、反馈、支持作者）、注入客户端（`/app/config`、`/app/event`）、易支付回调（`/pay/epay/notify`、`/pay/epay/return`）、管理员接口。
- **安全**：验证码只存 HMAC 哈希、登录统一错误、限流（验证码/登录/`/api/app/config`/反馈等）、HTML 白名单过滤、CSRF、日志脱敏、反馈图片按魔数校验并随机命名、管理员会话 HttpOnly + Secure + SameSite=Lax。
- **CLI**：`bin/create-admin.php` 创建/重置管理员，`bin/cleanup.php` 定时清理。

### GitHub Actions

- `build-ios.yml`：`macos-15-intel`（Xcode 16.4），安装 Theos 并用 Theos 构建 `CloudInject.dylib`（arm64），准备 ZSign/OpenSSL 静态库，复制 `CloudInject.dylib.bin`，XcodeGen 2.49.1 + `xcodebuild` 构建未签名 App，打包 `XingYunYunKong-unsigned.ipa`，上传 IPA / dylib / dSYM artifact。ldid 与 XcodeGen 使用预编译二进制，不依赖 Homebrew，避免 Intel runner 上 `brew` 长时间卡住。
- `release.yml`：tag `v*`，构建并打包 `XingYunYunKong-v{version}-unsigned.ipa`、`CloudInject-v{version}.dylib`、`xingyun-backend-v{version}.zip`、`xingyun-docs-v{version}.zip`、SHA256、额外安全 APP / 安卓 APP 附件、`README-RELEASE.md`，创建 Release。
- `backend-test.yml`：PHP 8.2 + MySQL 8，`php -l` 与 `backend/tests/run.php` 端到端测试。

## 仓库结构

```
xingyun-yunkong/
├── ios/
│   ├── CloudInject/               # 注入 dylib（Theos）
│   ├── XingYunYunKong/            # App 源码（SwiftUI）
│   ├── Resources/                 # Info.plist、CloudInject.dylib.bin、config.json 模板
│   ├── ThirdParty/                # ZSign + OpenSSL（脚本准备）
│   ├── Config/ThirdParty.xcconfig
│   ├── scripts/                   # build-cloudinject.sh、prepare-zsign.sh
│   ├── project.yml                # XcodeGen 工程定义
│   └── README.md
├── backend/                       # PHP 8.2 + MySQL 8 后台
│   ├── app/ public/ views/ bin/ tests/ storage/
│   ├── schema.sql  composer.json  .env.example
│   └── README-DEPLOY.md
├── docs/
│   ├── DEPLOY.md                  # 部署文档
│   ├── TESTING.md                 # 测试计划与验收清单
│   ├── THIRD-PARTY-LICENSES.md    # 免责声明与开源许可清单
│   └── README-RELEASE.template.md # Release 说明模板
├── release-assets/
│   ├── safe-apps/                 # 额外安全 APP（按版本）
│   ├── android/                   # 额外安卓 APK（按版本）
│   └── README.md
└── .github/workflows/             # build-ios.yml / release.yml / backend-test.yml
```

## 截图

> 截图待补充（在 macOS 上运行 App 后放入 `docs/screenshots/`，并在此处引用）。

| 主页 | 侧边栏 | 应用配置 | 远程公告 |
| --- | --- | --- | --- |
| `docs/screenshots/home.png` | `docs/screenshots/sidebar.png` | `docs/screenshots/app-config.png` | `docs/screenshots/announcement.png` |

## 构建方式

### iOS App

```bash
cd ios
brew install xcodegen ldid            # 需要 macOS + Xcode 15+
./scripts/build-cloudinject.sh        # 需要 Theos，生成 Resources/CloudInject.dylib.bin
./scripts/prepare-zsign.sh            # 可选：集成 ZSign + OpenSSL，开启本地签名
xcodegen generate
open XingYunYunKong.xcodeproj
```

未签名 IPA 命令行构建见 `ios/README.md`；CI 中使用 `build-ios.yml` 自动完成。

**GitHub 云端构建已验证**：`build-ios` 在 `macos-15-intel` + Xcode 16.4 上一次通过（run `52511227570`），产物 `XingYunYunKong-unsigned.ipa`（2.6 MB，内含 arm64 主程序、`CloudInject.dylib.bin` 106 KB、`config.json`）、`CloudInject.dylib` 与 dSYM；日志确认 `ZSign prepared: success`，OpenSSL 已静态链接进主程序。`backend-test` 在 PHP 8.2 + MySQL 8 下 132 项测试通过。

> 说明：开发文档目标为 iOS 15.0+，但指定使用 `NavigationStack` / `NavigationSplitView`（iOS 16 API），App 部署目标按 iOS 16.0 配置；`CloudInject.dylib` 保持 iOS 15.0+。

### 后台

```bash
cd backend
composer install
# 部署到 Nginx + PHP-FPM + MySQL 8 后访问 https://你的域名/install
```

完整步骤见 [docs/DEPLOY.md](docs/DEPLOY.md) 与 [backend/README-DEPLOY.md](backend/README-DEPLOY.md)。

### 测试

```bash
cd backend
TEST_DB_ROOT_USER=xy TEST_DB_ROOT_PASS=xxxx php tests/run.php
```

最近一次结果：**通过 132 项，失败 0 项**（覆盖安装向导、鉴权、App 用户 Token 同步应用/公告/升级、限流、XSS 过滤、反馈图片、易支付签名/回调/幂等、后台全部页面与 CSRF）。iOS 侧需在 macOS 上手工验证，清单见 [docs/TESTING.md](docs/TESTING.md)。

## Release 附件说明

每次 `v*` 标签发布包含：

1. `XingYunYunKong-v{version}-unsigned.ipa`：星云云控未签名 IPA，**需自行使用合规证书签名后安装**
2. `CloudInject-v{version}.dylib`：注入 dylib
3. `xingyun-backend-v{version}.zip`：后台源码（含 `.env.example`、`schema.sql`、`README-DEPLOY.md`、`bin/create-admin.php`、安装向导、`composer.json`；不含真实 `.env`、日志、证书）
4. `xingyun-docs-v{version}.zip`：`docs/` 文档
5. `XingYunYunKong-v{version}-checksums.txt`：全部附件 SHA256
6. `release-assets/safe-apps/*`、`release-assets/android/*.apk`：额外安全 APP / 安卓 APP（如有）
7. `README-RELEASE.md`：本次发布说明

## 文档

- [部署文档](docs/DEPLOY.md)
- [测试计划与验收清单](docs/TESTING.md)
- [免责声明与开源许可清单](docs/THIRD-PARTY-LICENSES.md)
- [iOS 工程说明](ios/README.md)
- [ZSign 集成说明](ios/ThirdParty/README.md)

## 第三方开源依赖

- **ZSign**（MIT）—— iOS 签名引擎
- **OpenSSL**（Apache-2.0）—— ZSign 密码学依赖
- **ZIPFoundation**（MIT）—— IPA 解压/打包
- **PHPMailer**（LGPL-2.1）—— 后台 SMTP 邮件

完整许可与义务见 [docs/THIRD-PARTY-LICENSES.md](docs/THIRD-PARTY-LICENSES.md)。

## 免责声明

本软件仅用于学习、研究与自用应用管理。使用者应确保对所管理的应用、证书与分发行为拥有合法权利，并遵守所在地区法律法规及 Apple 相关协议。因使用本软件产生的任何纠纷与损失，由使用者自行承担。

## 版权

© 2026 星云云络（IOCC）科技 版权所有 · 星云云控
