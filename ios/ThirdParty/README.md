# 第三方依赖：ZSign 与 OpenSSL

星云云控的本地签名由 **ZSign** 完成，ZSign 依赖 **OpenSSL**。两者均不随仓库提交，需要通过脚本准备到本目录：

```
ios/ThirdParty/
  zsign/
    src/            # ZSign 源码（MIT License）
  openssl/
    include/        # OpenSSL 头文件
    lib/            # libssl.a / libcrypto.a（iOS arm64）
```

## 为什么默认不集成也能编译

`XingYunYunKong/Signing/ZSignBridge.mm` 使用条件编译：

```objc
#if __has_include("bundle.h") && __has_include("openssl.h")
// 真实 ZSign 调用
#else
// 返回“未集成 ZSign 签名引擎”的明确错误
#endif
```

- 未准备 `ThirdParty/zsign/src` 与 `ThirdParty/openssl` 时：App 正常编译，注入、公告/升级/统计配置、远程签名、证书管理均可使用，仅“本地签名”返回提示。
- 准备完成后：`xcodegen generate` 会把 `ThirdParty/zsign/src` 下的 `.cpp/.c` 加入 App target（排除 CLI 入口 `zsign.cpp` 与 Windows 专用 `third-party/minizip/iowin32.c`），`Config/ThirdParty.xcconfig` 会追加 `-lssl -lcrypto`，ZSignBridge 自动切换为真实签名实现。

## 一键准备（macOS + Xcode）

```bash
cd ios
./scripts/prepare-zsign.sh
xcodegen generate
open XingYunYunKong.xcodeproj
```

脚本会：

1. 浅克隆 `https://github.com/zhlynn/zsign.git`（`src/` 与 `LICENSE`）到 `ThirdParty/zsign/`。
2. 下载 OpenSSL 3.0.x 源码，以 `ios64-cross`（arm64、iOS 15+）静态编译，安装 `include/openssl` 与 `libssl.a`、`libcrypto.a` 到 `ThirdParty/openssl/`。
3. 改写 `Config/ThirdParty.xcconfig`，加入库搜索路径与 `-lssl -lcrypto`。

> 脚本不会调用 ZSign 命令行二进制，也不会启用 ZSign 的 dylib 注入参数；`ZSignBridge.mm` 只调用 `ZSignAsset::Init` 与 `ZBundle::SignFolder`（`bDylibFiles`/`bRemoveDylibNames` 均为空），避免与自研强加固注入（`LC_LOAD_DYLIB`）冲突。

## 手动集成

如果已有编译好的 ZSign 静态库或 XCFramework，可自行调整：

1. 将 ZSign `src/` 放到 `ThirdParty/zsign/src`（保留目录结构，`src/common`、`src/third-party` 不可缺）。
2. 将 OpenSSL 的 `include/openssl` 与 `libssl.a`、`libcrypto.a` 放到 `ThirdParty/openssl/include` 与 `ThirdParty/openssl/lib`。
3. 在 `Config/ThirdParty.xcconfig` 写入：

   ```
   LIBRARY_SEARCH_PATHS = $(inherited) "$(SRCROOT)/ThirdParty/openssl/lib"
   OTHER_LDFLAGS = $(inherited) -lssl -lcrypto
   ```

4. 重新运行 `xcodegen generate`。

## 许可证

- ZSign：MIT License（以 `ThirdParty/zsign/LICENSE` 为准，`zhlynn/zsign` 仓库为 MIT）。
- OpenSSL：Apache License 2.0（OpenSSL 3.x）。

## 常见问题

- **编译 ZSign 时提示找不到 `<openssl/...>`**：确认 `ThirdParty/openssl/include/openssl` 存在，且已重新生成工程。
- **链接时报 `ld: library not found for -lcrypto`**：确认 `ThirdParty/openssl/lib` 下有 arm64 的 `libcrypto.a`，且 `Config/ThirdParty.xcconfig` 已生成。
- **本地签名提示“证书或描述文件解析失败”**：检查 p12 密码与描述文件是否匹配；ZSign 不支持仅含公钥的 p12。
- **CI 中 ZSign 准备失败**：`build-ios.yml` 对准备步骤设置了 `continue-on-error`，此时产物仍会构建，但本地签名引擎为未集成模式；可在 Actions 日志中查看失败原因。
