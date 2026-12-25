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

echo "==> [1/5] 编译 C/ASM 底层兼容垫片 (arm64-apple-ios15.0)"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/runtime.c" -o "$BUILD/runtime.o"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/diag.c" -o "$BUILD/diag.o"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/core_shims.S" -o "$BUILD/core_shims.o"

echo "==> [2/5] 编译 Swift 兼容层 (arm64-apple-ios15.0, library-evolution)"
SWIFT_SRCS=(
  "$ROOT/Sources/SwiftCompat/CompatLog15.swift"
  "$ROOT/Sources/SwiftCompat/CompatObservation.swift"
  "$ROOT/Sources/SwiftCompat/CompatSymbols.swift"
  "$ROOT/Sources/SwiftCompat/CompatFoundationConcurrency.swift"
  "$ROOT/Sources/SwiftCompat/CompatFoundation15.swift"
  "$ROOT/Sources/SwiftCompat/CompatNetwork.swift"
  "$ROOT/Sources/SwiftCompat/CompatUIKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUICore.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUIScrollGesture.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUIText.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUI15.swift"
  "$ROOT/Sources/SwiftCompat/CompatMediaUI15.swift"
  "$ROOT/Sources/SwiftCompat/CompatStoreMusic15.swift"
  "$ROOT/Sources/SwiftCompat/CompatTipKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatCloudKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatVision.swift"
  "$ROOT/Sources/SwiftCompat/CompatRex139.swift"
  "$ROOT/Sources/SwiftCompat/CompatCoreDataStaged17.swift"
  "$ROOT/Sources/SwiftCompat/CompatStoreKit17.swift"
  "$ROOT/Sources/SwiftCompat/CompatSenPlayer15.swift"
)

xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios15.0 \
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

xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$BUILD/fallback.S" -o "$BUILD/fallback.o"

echo "==> [4/5] 链接最终 libiOS15Compat.dylib"
xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios15.0 \
  -sdk "$SDK" \
  -emit-library \
  -o "$BUILD/libiOS15Compat.dylib" \
  "$BUILD/runtime.o" \
  "$BUILD/diag.o" \
  "$BUILD/core_shims.o" \
  "$BUILD/SwiftCompat.o" \
  "$BUILD/fallback.o" \
  -Xlinker -install_name -Xlinker "@rpath/libiOS15Compat.dylib" \
  -Xlinker -alias_list -Xlinker "$BUILD/aliases.txt" \
  -framework CoreFoundation \
  -framework Foundation \
  -framework UIKit \
  -framework SwiftUI \
  -framework Accelerate \
  -framework CryptoKit \
  -framework Network \
  -framework CFNetwork \
  -framework CoreGraphics \
  -framework CloudKit \
  -framework QuartzCore \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework StoreKit \
  -framework MusicKit \
  -framework MediaPlayer \
  -framework Vision

python3 "$ROOT/scripts/retarget_conformances.py" "$BUILD/libiOS15Compat.dylib"
codesign --force --sign - "$BUILD/libiOS15Compat.dylib"

echo "==> [5/5] 完整性自检 (校验全量目标符号 + 动态库依赖)"
otool -L "$BUILD/libiOS15Compat.dylib"

python3 - "$ROOT/required_symbols.txt" "$BUILD/libiOS15Compat.dylib" << 'PY'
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
