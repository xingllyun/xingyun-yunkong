#!/usr/bin/env bash
# 准备 ZSign 签名引擎：
#   1. 克隆 ZSign 源码到 ThirdParty/zsign/src（MIT License）
#   2. 为 iOS arm64 构建 OpenSSL 静态库（libssl.a / libcrypto.a）到 ThirdParty/openssl
#   3. 生成 Config/ThirdParty.xcconfig，把 OpenSSL 静态库链接进 App
#
# 需要 macOS + Xcode（xcode-select 可用）。未执行本脚本时，ZSignBridge 以“未集成”模式编译，
# 本地签名会返回明确错误，其余功能（注入、公告/升级/统计配置、远程签名）不受影响。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TP="$ROOT/ThirdParty"
ZSIGN_DIR="$TP/zsign"
OPENSSL_DIR="$TP/openssl"
OPENSSL_VERSION="${OPENSSL_VERSION:-3.0.15}"
ZSIGN_REPO="${ZSIGN_REPO:-https://github.com/zhlynn/zsign.git}"

if ! command -v xcrun >/dev/null 2>&1; then
  echo "需要 macOS + Xcode 环境（未找到 xcrun）" >&2
  exit 1
fi

mkdir -p "$ZSIGN_DIR" "$OPENSSL_DIR/include" "$OPENSSL_DIR/lib" "$ROOT/Config"

# 1. ZSign 源码
if [ ! -f "$ZSIGN_DIR/src/bundle.h" ]; then
  echo "==> 克隆 ZSign：$ZSIGN_REPO"
  TMP="$(mktemp -d)"
  git clone --depth 1 "$ZSIGN_REPO" "$TMP/zsign"
  rm -rf "$ZSIGN_DIR/src"
  cp -R "$TMP/zsign/src" "$ZSIGN_DIR/src"
  cp "$TMP/zsign/LICENSE" "$ZSIGN_DIR/LICENSE"
  rm -rf "$TMP"
fi

# 2. OpenSSL（iOS arm64，静态库）
if [ ! -f "$OPENSSL_DIR/lib/libcrypto.a" ] || [ ! -f "$OPENSSL_DIR/lib/libssl.a" ]; then
  echo "==> 构建 OpenSSL ${OPENSSL_VERSION}（ios64-cross, arm64）"
  WORK="$(mktemp -d)"
  cd "$WORK"
  curl -fsSL "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz" -o openssl.tar.gz
  tar -xzf openssl.tar.gz
  cd "openssl-$OPENSSL_VERSION"
  export CROSS_TOP="$(xcode-select -p)/Platforms/iPhoneOS.platform/Developer"
  export CROSS_SDK="iPhoneOS.sdk"
  export CC="$(xcrun --find clang) -arch arm64 -miphoneos-version-min=15.0"
  ./Configure ios64-cross no-shared no-dso no-tests no-ui-console no-engine
  make -j"$(sysctl -n hw.ncpu)" build_libs
  rm -rf "$OPENSSL_DIR/include/openssl"
  cp -R include/openssl "$OPENSSL_DIR/include/"
  cp libcrypto.a libssl.a "$OPENSSL_DIR/lib/"
  cd "$ROOT"
  rm -rf "$WORK"
fi

# 3. 生成链接配置
cat > "$ROOT/Config/ThirdParty.xcconfig" <<'EOF'
// 由 scripts/prepare-zsign.sh 生成：链接 ZSign 所需的 OpenSSL 静态库
LIBRARY_SEARCH_PATHS = $(inherited) "$(SRCROOT)/ThirdParty/openssl/lib"
OTHER_LDFLAGS = $(inherited) -lssl -lcrypto
EOF

echo "ZSign 与 OpenSSL 准备完成："
echo "  ZSign 源码：$ZSIGN_DIR/src"
echo "  OpenSSL：  $OPENSSL_DIR/lib"
echo "请重新执行 xcodegen generate 后再构建，使 ZSign 源文件加入工程。"
