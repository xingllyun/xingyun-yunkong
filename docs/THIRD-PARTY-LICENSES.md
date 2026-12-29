# 第三方开源依赖与许可清单

星云云控使用了以下开源软件。各项目的完整许可文本以对应仓库中的 `LICENSE` 文件为准；分发本软件或其衍生作品时，请保留下列版权与许可声明。

| 组件 | 用途 | 许可证 | 项目地址 | 分发方式 |
| --- | --- | --- | --- | --- |
| **ZSign**（`zhlynn/zsign`） | iOS 应用签名引擎（本地重签，不启用其 dylib 注入参数） | MIT License | https://github.com/zhlynn/zsign | 源码置于 `ios/ThirdParty/zsign/src`，随 App 静态编译 |
| **OpenSSL** | ZSign 的密码学依赖（RSA/ECDSA、PKCS#12、CMS、OCSP 等） | Apache License 2.0 | https://github.com/openssl/openssl | 静态库 `libssl.a` / `libcrypto.a`（iOS arm64），不随仓库提交，由脚本准备 |
| **ZIPFoundation**（`weichsel/ZIPFoundation`） | IPA 解压、重新打包、校验 | MIT License | https://github.com/weichsel/ZIPFoundation | Swift Package Manager 依赖 |
| **PHPMailer** | 后台 SMTP 邮件发送（邮箱验证码、测试发信） | LGPL-2.1（部分文档为 LGPL-2.1-or-later） | https://github.com/PHPMailer/PHPMailer | Composer 依赖（`vendor/phpmailer/phpmailer`），以独立库形式动态加载 |
| Apple 系统框架 | SwiftUI、UIKit、WebKit、Security、SafariServices、PhotosUI、CryptoKit 等 | Apple SDK 许可 | — | 系统框架，不随本仓库分发 |

## 许可义务提示

- **MIT（ZSign、ZIPFoundation）**：保留原版权声明与许可声明即可商用/修改/再分发；本软件不提供任何担保。
- **Apache 2.0（OpenSSL）**：保留版权与许可声明，附上 NOTICE（如原项目提供）；修改文件需注明。
- **LGPL-2.1（PHPMailer）**：后台通过 Composer 以独立文件形式使用，未修改 PHPMailer 源码；如修改 PHPMailer，需按 LGPL 公开修改后的 PHPMailer 源码。
- 本软件未包含任何 Apple 证书、描述文件或签名私钥；相关文件均由使用者自行提供并仅保存在本机。

## 免责声明

本软件（星云云控，含 iOS App、注入模块 CloudInject.dylib、自动签名模块与 PHP 后台）仅用于学习、研究与自用应用管理。

使用者应确保：

1. 对所导入、注入、签名、分发或安装的应用拥有合法权利或授权；
2. 所使用的证书、描述文件来源合法，且未违反 Apple 开发者协议；
3. 使用行为符合所在地区法律法规，不用于侵犯知识产权、传播恶意软件、绕过付费或其他违法用途。

因使用本软件产生的任何版权、签名、分发、账号或法律纠纷与损失，均由使用者自行承担，开发者不承担任何责任。本软件按“现状”提供，不附带任何明示或暗示的担保。
