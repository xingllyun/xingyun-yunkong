# 测试计划与验收清单

对应开发文档第 9、10 节。标注说明：

- **自动**：已由 `backend/tests/run.php` 端到端测试覆盖（最近一次结果：通过 132 项，失败 0 项）。
- **手工**：需在真实设备 / 模拟器上验证功能与签名链路（iOS 代码已由 GitHub Actions 在 macOS + Xcode 16.4 上完成编译与打包，见第 11 节）。

## 0. 自动化测试运行方式

```bash
cd backend
composer install
# 准备可用的 MySQL 账号（需要建库/删库权限），然后：
TEST_DB_ROOT_USER=xy TEST_DB_ROOT_PASS=xxxx php tests/run.php
```

脚本行为：删除并重建测试库 → 启动/使用内置服务器 → 走完 7 步安装向导（含跳过邮件/易支付、锁定安装）→ 管理员 API 与后台 Web 页面 → 注入客户端接口 → 用户注册/登录/重置密码（读取 `storage/logs/mail.log` 中的验证码）→ 反馈（文字、图片、multipart、新回复红点、越权 401）→ 更新日志/使用说明（Markdown 与 HTML 过滤）→ 易支付下单、验签失败、成功回调、幂等、金额不符、同步返回页 → App 用户 Token 同步应用/公告/升级配置 → 用户禁用/恢复 → 系统设置 → 全部后台页面与 CSRF → 退出登录。

CI 中的 `backend-test.yml` 会执行 `php -l` 与上述测试。

---

## 9.1 注入（手工，依赖 macOS + 真机/模拟器 IPA 样本）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 正常 arm64 IPA | 注入成功，输出 `Documents/Exports/原文件名-injected-unsigned.ipa`；主程序含 `LC_LOAD_DYLIB @executable_path/Frameworks/CloudInject.dylib`；`Frameworks/CloudInject.dylib` 与 `config.json` 存在；`_CodeSignature` 与 `embedded.mobileprovision` 已删除 | 待手工验证 |
| 非 IPA / 损坏 ZIP | 提示“IPA 无效：无法打开 ZIP，文件可能已损坏” | 待手工验证 |
| 加密 IPA（cryptid = 1） | 拒绝并提示“该 IPA 已加密（cryptid = 1），请先脱壳后再注入” | 待手工验证 |
| FAT 包 | 取 arm64 切片注入，其他架构切片不参与；输出仍为可解析 Mach-O | 待手工验证 |
| 已注入 IPA | 检测到同路径 `LC_LOAD_DYLIB`，提示“已注入 CloudInject.dylib，无需重复注入” | 待手工验证 |
| 导出文件校验 | ZIP 可打开；Info.plist Bundle ID 一致；主程序含 load command；dylib 存在且为 Mach-O；config.json 可解析 | 待手工验证 |
| 强加载：删除 dylib 保留 load command | 安装启动报 `Library not loaded: @executable_path/Frameworks/CloudInject.dylib` 崩溃 | 待手工验证 |
| 强加载：同时删除 load command | App 正常启动，无公告（符合“提高改包门槛而非安全机制”的定位） | 待手工验证 |

## 9.2 签名（手工，macOS + Xcode + 自备证书）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 导入正确 p12 + mobileprovision | 显示证书名、Team ID、到期时间、描述文件名称/通配符/设备数；默认证书自动选中 | 待手工验证 |
| 错误 p12 密码 | 提示“证书密码错误” | 待手工验证 |
| 证书过期 / profile 过期 | 列表标红“已过期”；本地签名前校验失败 | 待手工验证 |
| Bundle ID 与 profile 不匹配 | 签名前提示“描述文件（pattern）与目标 Bundle ID（bundleId）不匹配” | 待手工验证 |
| Team ID 不一致 | 导入时拒绝并提示双方 Team ID | 待手工验证 |
| 通配符 profile（`com.example.*`） | `com.example.app` 匹配通过；`com.other.app` 拒绝 | 待手工验证 |
| 修改 Bundle ID / 显示名 / 版本 / Build | 输出 IPA 的 Info.plist 与签名结果为新值 | 待手工验证 |
| 本地 ZSign 签名成功 | 输出 `xxx-signed.ipa`；`_CodeSignature/CodeResources`、`embedded.mobileprovision` 存在；主程序有 `LC_CODE_SIGNATURE` | 待手工验证（需先执行 `scripts/prepare-zsign.sh`） |
| 输出 IPA 校验 | 不满足上述三项时提示“签名结果校验失败：…” | 待手工验证 |
| 远程签名 API | “测试连接”成功；上传 multipart（ipa/bundle_id/version/build）；JSON `download_url` 下载或二进制直存；结果校验通过 | 待手工验证 |
| 证书删除后 Keychain 清理 | 证书文件、元数据与 `xy.cert.password.<id>` 一并删除 | 待手工验证 |
| 无网络时 OCSP 降级 | 显示“有效（未完成在线校验：无法连接 Apple 官方服务器）”，仍允许本地签名 | 待手工验证 |

## 9.3 UI 与功能（手工）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 主页列表、导入、批量导入 | 导航栏汉堡/“云注入”/火焰/四宫格；卡片图标+名称+Bundle ID；右下角 `+` 与叠层 `+`；批量导入逐个提示进度与结果；空状态“导入 IPA 开始” | 待手工验证 |
| 主页交互 | 点击进应用配置；长按菜单（配置/签名/重命名/删除）；左滑删除；多选后底部“全选/删除所选/完成” | 待手工验证 |
| 侧边栏 10 项 | 账户信息、软件管理、手动模式辅助、云注入签名、支持作者、更新日志、使用说明、问题反馈、GitHub、关于软件；顶部头像/邮箱/服务器；底部版权 | 待手工验证 |
| 应用配置页 | 标题“应用名 - 应用配置”；远程公告（开关+齿轮）、应用升级（开关+齿轮）、应用统计（齿轮）；右上角 + 与齿轮；注入入口与最近注入文件 | 待手工验证 |
| 远程公告 6 种模式 | toast/system/beautified/ios/browser/html 在注入客户端按各自样式展示 | 待手工验证 |
| 智能提醒 | 内容哈希不变不重复弹；内容变化才弹 | 待手工验证（dylib 逻辑已实现） |
| 按钮 3 个、动作 4 种 | 文字留空不显示；none/close/open_url/copy 行为正确；无有效按钮时兜底关闭 | 待手工验证 |
| 应用升级强制/非强制 | 强制更新无取消按钮、点空白不关闭；版本/Build 更高才弹 | 待手工验证 |
| 应用统计 | 搜索名称/备注/包名；提示条；卡片今日使用人数；右下角粉色 `+`（刷新/同步/新建） | 待手工验证 |
| 登录/注册 | 60 秒倒计时；验证码 6 位数字限制；密码规则提示；登录失败统一“邮箱或密码错误” | 待手工验证（接口已自动化） |
| 支持作者 | 5/10/20/50/自定义；通道按后台配置；备注 ≤100 字；SFSafariViewController 打开收银台；轮询至感谢页 | 待手工验证（接口已自动化） |
| 更新日志/使用说明/问题反馈 | 列表、下拉刷新、详情 HTML 渲染；反馈类型/2000 字/最多 3 图/单号/列表状态与红点 | 待手工验证（接口已自动化） |
| 设备旋转、深浅色、iPhone/iPad | iPad 使用 `NavigationSplitView`；深浅色均正常；iPhone 侧边栏为 sheet | 待手工验证 |

## 9.4 后台（自动 + 手工布局）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 管理员登录 | 成功进入仪表盘；错误提示统一；同 IP 15 分钟 5 次失败限流 | 自动 |
| App 用户 Token 管理应用/公告/升级 | 启用状态的用户 Token 可创建/更新/删除应用、读写公告与升级、读取统计列表；`GET /api/admin/apps` 仍仅管理员可访问（401） | 自动 |
| 公告/升级/统计 CRUD | 新建、编辑、启停、列表、删除；统计按天唯一设备 | 自动 |
| 用户管理 | 列表、搜索、禁用/恢复（禁用后旧 Token 失效） | 自动 |
| 邮件设置、测试发信 | 保存 SMTP/log 配置；测试发信写日志或发信 | 自动（log 驱动） |
| 更新日志/使用说明 CRUD | Markdown/HTML 保存；输出过滤脚本、事件属性 | 自动 |
| 问题反馈 | 列表、详情、回复、状态变更、新回复红点 | 自动 |
| 易支付配置、订单列表、回调验签 | 保存配置；订单筛选；回调签名/金额/幂等 | 自动 |
| 限流 | 验证码、登录、`/api/app/config`、反馈等返回 429 | 自动 |
| SQL 注入/XSS/CSRF | 参数化查询；HTML 白名单过滤；后台写操作缺 CSRF 被拒 | 自动 |
| 手机端后台布局 | 后台页面含 viewport 与响应式样式 | 手工目测 |

## 9.5 登录与邮箱（自动）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 发送验证码成功 | 返回成功，日志/邮件含 6 位验证码 | 自动 |
| 60 秒冷却 / 24h 10 次 / IP 每小时 20 次 | 返回 429 与友好提示 | 自动 |
| 错误验证码 / 过期 / 重复使用 | 拒绝并计数，最多 5 次尝试 | 自动 |
| 未注册邮箱登录、错误密码 | 统一提示“邮箱或密码错误” | 自动 |
| 注册成功自动登录 | 返回 token 与用户信息 | 自动 |
| Token 过期自动退出 | 401 触发 App 退出到登录页；后台可查看登录设备 | 自动（接口）/ 手工（App 表现） |
| 重置密码后旧 Token 失效 | 旧 Token 调用 `/api/auth/me` 返回 401 | 自动 |
| SMTP 未配置提示 | 发送接口返回明确错误或按 log 驱动记录 | 自动 |

## 9.6 易支付（自动）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 创建订单 | 返回 `order_no`（XY 前缀）、`amount`、`pay_url`；金额低于最低值被拒 | 自动 |
| 收银台链接 | `pay_url` 带正确 MD5 签名，可拼接网关打开 | 自动（签名校验） |
| 回调验签成功/失败 | 错误签名拒绝；正确签名通过 | 自动 |
| 重复回调幂等 | 已支付订单重复回调仍返回成功且不重复变更 | 自动 |
| 金额不匹配 | 拒绝且订单保持待支付 | 自动 |
| 订单状态轮询 | `GET /api/app/support/order/{order_no}` 返回最新状态 | 自动 |
| 订单列表 | 用户仅见自己的订单；后台可见全部 | 自动 |

## 9.7 可视化安装（自动）

| 用例 | 预期 | 状态 |
| --- | --- | --- |
| 环境检查 | 展示 PHP 版本、扩展、目录可写性；不满足时给出提示 | 自动（通过路径）/ 手工（失败路径） |
| 数据库连接测试 | 错误凭据返回失败；正确凭据通过 | 自动 |
| 导入 schema | 全部表创建成功，默认渠道与设置写入 | 自动 |
| 创建管理员 | 密码规则校验；创建后可登录 | 自动 |
| 生成 `.env` 与 `install.lock` | `.env` 权限 600、`INSTALLED=true`；锁文件存在 | 自动 |
| 安装后访问 `/install` | 自动跳转/提示已安装，拒绝重复安装 | 自动 |
| 无权限目录提示 | `.env`/`storage` 不可写时环境检查失败 | 手工 |
| 跳过 SMTP/易支付 | 仍可完成安装，后台稍后配置 | 自动 |

---

## 10. 验收标准对照

| 验收项 | 对应实现 | 验证方式 |
| --- | --- | --- |
| 主页/侧边栏/应用配置/远程公告/应用升级/应用统计与截图结构一致，iOS 原生控件 | `ios/XingYunYunKong/Features/**`（SwiftUI List/Form/Toggle/Picker/contextMenu/swipeActions） | 手工（Xcode 运行） |
| 导入 IPA、配置公告/升级/统计、注入强加载 dylib、导出未签名 IPA | `Injection/*`、`Core/AppState.swift`、`AppConfigView` | 手工（需 dylib 构建产物） |
| 导入自备证书、本地重签、修改 Bundle ID/显示名/版本/Build | `Signing/*` | 手工（需 prepare-zsign.sh） |
| 证书本地检查 + Apple OCSP/CRL 尝试 | `CertificateVault.validity`（`SecPolicyCreateRevocation`） | 手工 |
| 远程签名 API 配置/测试/上传/下载 | `SigningView`、`SigningService.signRemote/testRemote` | 手工 |
| 邮箱注册、验证码、登录、退出、登录态保持 | `LoginView`、`AuthController`、Keychain | 自动（接口）+ 手工（App） |
| 支持作者：下单、跳转、回调、订单查询 | `SupportView`、`AppContentController`、`Epay` | 自动（接口）+ 手工（App） |
| 更新日志、使用说明、问题反馈 | `ChangelogView`、`HelpView`、`FeedbackView`、后台管理 | 自动（接口）+ 手工（App） |
| 后台 `/ioccoi`、API `/api` | `AdminWebController`、`routes.php` | 自动 |
| Web 可视化安装、安装后上锁 | `InstallController`、`/install` | 自动 |
| GitHub Actions 自动构建；Release 含未签名 IPA、dylib、后台 zip、文档 zip、SHA256、额外附件 | `.github/workflows/*.yml` | 通过（`build-ios` run 52511227570，`backend-test` run 52494238355） |
| 仅包含既定功能 | 未实现远程注册机、绑定检测、启动图、清羽弹窗、进入密码、分享、互换算量、开发者入驻、应用商店 | 代码审查 |

## 11. 已知未完成 / 需人工确认项

1. **iOS 编译**：已通过 GitHub Actions 云端构建验证（`build-ios` run 52511227570，macos-15-intel + Xcode 16.4，`** BUILD SUCCEEDED **`，`ZSign prepared: success`）；Swift 类型检查、ZSign C++ 源码与 OpenSSL 静态库链接均通过。本地 Xcode 15/16 首次打开工程仍建议编译一次确认。
2. **CloudInject.dylib.bin**：仓库内为占位文件；`build-ios.yml` 会先用 Theos 构建真实 arm64 dylib 并替换后再打包，下载的 IPA 内已是真实 Mach-O（106 KB）。本地构建前需运行 `ios/scripts/build-cloudinject.sh`；`IPAInjector` 会校验 Mach-O 魔数，占位文件会触发“未找到内置的 CloudInject.dylib 资源”。
3. **ZSign / OpenSSL**：`prepare-zsign.sh` 在 CI 中成功下载 ZSign 源码、静态编译 OpenSSL 3.0.15 并生成 `Config/ThirdParty.xcconfig`，OpenSSL 已静态链接进主程序；本地构建前同样需运行该脚本，否则 ZSignBridge 降级为“未集成”模式（其余功能不受影响）。
4. **iOS 部署目标**：文档要求 iOS 15.0+，但指定使用 `NavigationStack`/`NavigationSplitView`（iOS 16 API），工程按 iOS 16.0 配置；`CloudInject.dylib` 仍为 iOS 15.0+。
5. **真机注入/签名/安装链路**：需要样本 IPA、自备证书与真机，属于人工测试范围（见 9.1、9.2）。
