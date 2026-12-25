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
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/runtime18.c" -o "$BUILD/runtime18.o"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.0 -isysroot "$SDK" \
  -O2 -fPIC -c "$ROOT/Sources/CShim/diag18.c" -o "$BUILD/diag18.o"

echo "==> [2/5] 编译 Swift 兼容层 (arm64-apple-ios16.0, library-evolution)"
SWIFT_SRCS=(
  "$ROOT/Sources/SwiftCompat/CompatObjCClasses18.swift"
  "$ROOT/Sources/SwiftCompat/CompatObservation.swift"
  "$ROOT/Sources/SwiftCompat/CompatSymbols.swift"
  "$ROOT/Sources/SwiftCompat/CompatFoundationConcurrency.swift"
  "$ROOT/Sources/SwiftCompat/CompatNetwork.swift"
  "$ROOT/Sources/SwiftCompat/CompatUIKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUICore.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUIScrollGesture.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUIText.swift"
  "$ROOT/Sources/SwiftCompat/CompatTipKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatCloudKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatTranslation.swift"
  "$ROOT/Sources/SwiftCompat/CompatVision.swift"
  "$ROOT/Sources/SwiftCompat/CompatAppIntentsWidget.swift"
  "$ROOT/Sources/SwiftCompat/CompatMusicKit.swift"
  "$ROOT/Sources/SwiftCompat/CompatConcurrency18.swift"
  "$ROOT/Sources/SwiftCompat/CompatRangeSet.swift"
  "$ROOT/Sources/SwiftCompat/CompatMeshGradient.swift"
  "$ROOT/Sources/SwiftCompat/CompatURL16.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUI18Core.swift"
  "$ROOT/Sources/SwiftCompat/CompatSwiftUI18Scroll.swift"
  "$ROOT/Sources/SwiftCompat/CompatUIKit18.swift"
  "$ROOT/Sources/SwiftCompat/CompatTraitChanges17.swift"
  "$ROOT/Sources/SwiftCompat/CompatMisc18.swift"
  "$ROOT/Sources/SwiftCompat/CompatTabs18.swift"
  "$ROOT/Sources/SwiftCompat/CompatServices18.swift"
  "$ROOT/Sources/SwiftCompat/CompatSceneActivation.swift"
  "$ROOT/Sources/SwiftCompat/CompatWidgetCenter.swift"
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

# DeclaredAgeRange 替身模块：单独以系统同名模块编译，符号名与 iOS 26 系统框架一致
xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK" \
  -module-name DeclaredAgeRange \
  -parse-as-library \
  -enable-library-evolution \
  -O \
  -c "$ROOT/Sources/AgeRange/DeclaredAgeRange.swift" \
  -o "$BUILD/DeclaredAgeRange.o" \
  -whole-module-optimization

echo "==> [3/5] 自动匹配生成 Apple 符号别名表"
python3 "$ROOT/scripts/make_aliases.py" \
  "$ROOT/required_symbols.txt" \
  "$BUILD/runtime.o,$BUILD/core_shims.o,$BUILD/runtime18.o" \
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
  "$BUILD/runtime18.o" \
  "$BUILD/diag18.o" \
  "$BUILD/SwiftCompat.o" \
  "$BUILD/DeclaredAgeRange.o" \
  "$BUILD/fallback.o" \
  -Xlinker -install_name -Xlinker "@rpath/libiOS16Compat.dylib" \
  -Xlinker -weak_framework -Xlinker SwiftUI \
  -Xlinker -alias_list -Xlinker "$BUILD/aliases.txt" \
  -lc++ \
  -framework CoreFoundation \
  -framework Foundation \
  -framework UIKit \
  -framework SwiftUI \
  -framework Accelerate \
  -framework CryptoKit \
  -framework Network \
  -framework CFNetwork \
  -framework CoreTransferable \
  -framework CoreGraphics \
  -framework CloudKit \
  -framework NaturalLanguage \
  -framework Vision \
  -framework MusicKit \
  -framework WidgetKit \
  -framework AppIntents

echo "==> [5/5] 完整性自检 (校验全量目标符号 + 动态库依赖 + @frozen SDK 核查)"
otool -L "$BUILD/libiOS16Compat.dylib"

# 输出 SDK 中新增关键类型的 @frozen 声明，方便核验 ABI 布局
python3 - "$SDK" << 'PYFROZEN' || true
import pathlib, re, sys
sdk = pathlib.Path(sys.argv[1])
targets = ["_TextRendererViewModifier", "_IndefiniteSymbolEffectModifier", "LazyState", "MoveKeyframe", "PagingScrollTargetBehavior", "UIContentUnavailableConfiguration", "UITraitOverrides", "SymbolEffectConfiguration", "CKSyncEngine", "TipUIPopoverViewController", "TranslationSession", "LanguageAvailability", "translationTask", "AppIntentConfiguration", "ContainerBackgroundPlacement"]
for fw in ["SwiftUI", "SwiftUICore", "UIKit", "Symbols", "CloudKit", "TipKit", "Translation", "_Translation_SwiftUI", "WidgetKit", "AppIntents"]:
    for p in (sdk / "System/Library/Frameworks" / f"{fw}.framework").rglob("arm64-apple-ios.swiftinterface"):
        txt = p.read_text(encoding="utf-8", errors="ignore")
        for t in targets:
            for m in re.finditer(rf"(@frozen\s+)?(public\s+)?(struct|class|enum)\s+{t}\b[^\{{]*\{{", txt):
                block = txt[m.start():m.start()+320].replace("\n", " ")
                if "@frozen" in block or t in ("_TextRendererViewModifier", "_IndefiniteSymbolEffectModifier", "LazyState"):
                    print(f"[SDK-AUDIT {fw}] {block[:240]}")
PYFROZEN

# 供电脑端核对：SDK 中 iOS 17/18 新增的 ObjC 方法名
python3 "$ROOT/scripts/sdk_new_methods.py" "$SDK" >> "$BUILD/alias_report.txt" || true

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

echo "==> DeclaredAgeRange 替身导出核对"
nm -gU "$BUILD/libiOS16Compat.dylib" | awk '{print $3}' | sort > "$BUILD/exports_sorted.txt"
sort "$ROOT/scripts/agerange_symbols.txt" > "$BUILD/agerange_need.txt"
echo "需要 $(wc -l < "$BUILD/agerange_need.txt") 个，已导出 $(comm -12 "$BUILD/agerange_need.txt" "$BUILD/exports_sorted.txt" | wc -l) 个"
comm -23 "$BUILD/agerange_need.txt" "$BUILD/exports_sorted.txt" | sed 's/^/  未导出: /'
grep 'DeclaredAgeRange' "$BUILD/exports_sorted.txt" > "$BUILD/agerange_exports.txt" || true
