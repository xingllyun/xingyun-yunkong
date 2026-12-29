# 星云云控 v{version}

> 更新时间：{date}  
> 对应标签：`v{version}`

## 本次变更

- {change 1}
- {change 2}
- {change 3}

## 附件说明

| 附件 | 说明 |
| --- | --- |
| `XingYunYunKong-v{version}-unsigned.ipa` | 星云云控 App 未签名 IPA，**需自行使用合规证书签名后安装** |
| `CloudInject-v{version}.dylib` | 注入模块（arm64，iOS 15.0+，强加载 `LC_LOAD_DYLIB`） |
| `xingyun-backend-v{version}.zip` | PHP 8.2 + MySQL 8 后台源码（含 `schema.sql`、`README-DEPLOY.md`、`bin/create-admin.php`、可视化安装向导） |
| `xingyun-docs-v{version}.zip` | 部署文档、测试计划、免责声明与开源许可清单 |
| `XingYunYunKong-v{version}-checksums.txt` | 上述全部附件的 SHA256 校验值 |
| 额外安全 APP（如有） | 见 `release-assets/safe-apps/` |
| 额外安卓 APP（如有） | 见 `release-assets/android/*.apk` |

## 未签名 IPA 安装说明

1. 使用你自己的 Apple 开发者证书 / 企业证书（`.p12` + `.mobileprovision`）对 `XingYunYunKong-v{version}-unsigned.ipa` 签名；可使用本 App 自带的“云注入签名”功能（需先在 macOS 上执行 `ios/scripts/prepare-zsign.sh` 集成 ZSign），或使用其他合规签名工具。
2. 签名后通过系统或第三方工具安装到设备。
3. 本项目不提供任何证书、描述文件或共享账号，也不提供已签名的 IPA。

## 后台部署

- 部署文档：见 `xingyun-docs-v{version}.zip` 中的 `DEPLOY.md`，或仓库 `docs/DEPLOY.md`、`backend/README-DEPLOY.md`。
- 可视化安装入口：`https://ios.iocc.uno/install`（安装完成后自动锁定）。
- 后台管理入口：`https://ios.iocc.uno/ioccoi`；API：`https://ios.iocc.uno/api`。

## 附件 SHA256

```
{sha256 list}
```

## 免责声明

本软件仅用于学习、研究与自用应用管理。请确保对所管理的应用、证书与分发行为拥有合法权利并遵守当地法律法规及 Apple 相关协议；因使用本软件产生的任何纠纷与损失由使用者自行承担。

© 2026 星云云络（IOCC）科技 版权所有 · 星云云控
