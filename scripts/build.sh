#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
rm -rf "$BUILD"
mkdir -p "$BUILD"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "==> 使用 Xcode SDK: $SDK"
xcodebuild -version || true
xcrun swiftc --version

echo "==> [1/5] 编译 C/ASM 底层兼容垫片 (arm64-apple-ios16.0)"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/runtime.c" -o "$BUILD/runtime.o"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/core_shims.S" -o "$BUILD/core_shims.o"

echo "==> [2/5] 根据 SDK 生成 @frozen 布局并编译 Swift 兼容层 (arm64-apple-ios16.0, library-evolution)"
python3 "$ROOT/scripts/gen_frozen_shapes.py" "$SDK" "$BUILD/CompatFrozenShapes.swift"

SWIFT_SRCS=(
  "$ROOT/Sources/SwiftCompat/CompatObservation.swift"
  "$ROOT/Sources/SwiftCompat/CompatSymbols.swift"
  "$ROOT/Sources/SwiftCompat/CompatFoundationConcurrency.swift"
  "$ROOT/Sources/SwiftCompat/CompatNetwork.swift"
  "$ROOT/Sources/SwiftCompat/CompatUIKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUICore.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUIScrollGesture.swift"
  "$BUILD/CompatFrozenShapes.swift"
)

xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK" \
  -module-name NoctraCompat \
  -parse-as-library \
  -enable-library-evolution \
  -O \
  -c \
  "${SWIFT_SRCS[@]}" \
  -o "$BUILD/SwiftCompat.o" \
  -whole-module-optimization

echo "==> [3/5] 自动匹配生成 Apple 符号别名表"
python3 "$ROOT/scripts/make_aliases.py" \
  "$ROOT/required_symbols.txt" \
  "$BUILD/runtime.o,$BUILD/core_shims.o" \
  "$BUILD/SwiftCompat.o" \
  "$BUILD/aliases.txt" \
  "$BUILD/fallback.S" \
  "$BUILD/alias_report.txt"

xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$BUILD/fallback.S" -o "$BUILD/fallback.o"

echo "==> [4/5] 链接最终 libiOS16Compat.dylib"
# 注意: -Wl,-alias_list 将 NoctraCompat 中的真实 Swift 符号以 Apple 原生符号名导出
# 同时注意让 URL.init(string:encodingInvalidCharacters:) 优先使用 Swift 实现（core_shims.S 中已标记 .weak_definition）
xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK" \
  -emit-library \
  -o "$BUILD/libiOS16Compat.dylib" \
  "$BUILD/runtime.o" \
  "$BUILD/core_shims.o" \
  "$BUILD/SwiftCompat.o" \
  "$BUILD/fallback.o" \
  -Xlinker -install_name -Xlinker "@rpath/libiOS16Compat.dylib" \
  -Xlinker -alias_list -Xlinker "$BUILD/aliases.txt" \
  -framework Foundation \
  -framework UIKit \
  -framework SwiftUI \
  -framework Accelerate \
  -framework CryptoKit \
  -framework Network \
  -framework CFNetwork \
  -framework CoreTransferable \
  -framework CoreGraphics

echo "==> [5/5] 完整性自检 (校验 277/277 符号 + 动态库依赖)"
otool -L "$BUILD/libiOS16Compat.dylib"

python3 - "$ROOT/required_symbols.txt" "$BUILD/libiOS16Compat.dylib" << 'PY'
import subprocess, sys
req = [l.strip() for l in open(sys.argv[1]) if l.strip()]
res = subprocess.run(["nm", "-gU", sys.argv[2]], capture_output=True, text=True, check=True)
exp = {line.strip().split()[-1] for line in res.stdout.splitlines() if len(line.strip().split()) >= 3}
miss = [s for s in req if s not in exp]
print(f"导出符号总数: {len(exp)} | 目标覆盖: {len(req) - len(miss)} / {len(req)}")
if miss:
    print("错误: 仍有目标符号未导出:")
    for m in miss:
        print("  -", m)
    sys.exit(1)
print("全部目标符号 100% 导出验证通过!")
PY
