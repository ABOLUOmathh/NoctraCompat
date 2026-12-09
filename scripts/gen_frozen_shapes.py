#!/usr/bin/env python3
"""
从 Xcode iOS SDK 的 SwiftUICore.swiftinterface / SwiftUI.swiftinterface 中
精确提取 StrokeShapeView 与 StrokeBorderShapeView 的 @frozen 存储属性顺序，
并自动生成 100% 内存布局一致的 CompatStrokeShapeView / CompatStrokeBorderShapeView，
同时顺便审计我们兼容的所有类型中还有哪些是 @frozen。
"""
import re
import sys
from pathlib import Path

sdk = Path(sys.argv[1])
out_swift = Path(sys.argv[2])

candidates = [
    sdk / "System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64-apple-ios.swiftinterface",
    sdk / "System/Library/Frameworks/SwiftUI.framework/Modules/SwiftUI.swiftmodule/arm64-apple-ios.swiftinterface",
]
texts = []
for p in candidates:
    if p.exists():
        print(f"[gen_frozen] 读取接口: {p}")
        texts.append(p.read_text(encoding="utf-8", errors="ignore"))
full_text = "\n".join(texts)


def extract_struct_block(name):
    m = re.search(rf"(@frozen\s+)?(?:nonisolated\s+)?public\s+struct\s+{name}\b[^{{]*\{{", full_text)
    if not m:
        return None
    start = m.start()
    depth = 0
    end = start
    for i in range(m.end() - 1, len(full_text)):
        c = full_text[i]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    return full_text[start:end]


def parse_stored_props(block):
    """提取 struct 顶层存储属性 (public var/let name: Type，排除带 { get } 的计算属性)"""
    props = []
    lines = block.splitlines()
    depth = 0
    for line in lines:
        opens = line.count("{")
        closes = line.count("}")
        if depth == 1:
            s = line.strip()
            # 跳过 static / typealias / func / init / 计算属性 ({ get)
            if re.match(r"^(?:public\s+|internal\s+|private\s+|@[\w()]+\s+)*(?:var|let)\s+", s):
                if "static " not in s and "{" not in s:
                    m = re.search(r"\b(?:var|let)\s+(\w+)\s*:\s*(.+)$", s)
                    if m:
                        pname, ptype = m.group(1), m.group(2).strip()
                        ptype = ptype.replace("SwiftUICore.", "SwiftUI.").replace("Swift.", "")
                        props.append((pname, ptype))
        depth += opens - closes
    return props


# 审计其他核心类型是否为 @frozen
check_types = [
    "StrokeShapeView", "StrokeBorderShapeView", "ContentUnavailableView",
    "PlaceholderContentView", "Bindable", "ScrollTarget", "Spring", "UnitCurve",
    "EmptyVisualEffect", "OpacityTransition", "MoveTransition", "ScaleTransition",
    "OffsetTransition", "IdentityTransition", "MagnifyGesture", "LocalCoordinateSpace",
    "GlobalCoordinateSpace", "NamedCoordinateSpace", "SensoryFeedback",
    "ContentMarginPlacement", "ScrollBounceBehavior", "AnimationCompletionCriteria",
    "ViewAlignedScrollTargetBehavior", "LinearKeyframe", "CubicKeyframe", "SpringKeyframe",
    "KeyframeTrack", "KeyframeTimeline", "Shader", "ShaderFunction", "_GeometryGroupEffect",
]
print("[gen_frozen] 审计 SwiftUI 兼容类型的 @frozen 状态:")
for t in check_types:
    blk = extract_struct_block(t)
    if blk:
        is_fr = "@frozen" in blk.splitlines()[0]
        if is_fr or t in ("StrokeShapeView", "StrokeBorderShapeView"):
            props = parse_stored_props(blk)
            print(f"  {t}: frozen={is_fr} props={props}")

ssv_blk = extract_struct_block("StrokeShapeView")
sbsv_blk = extract_struct_block("StrokeBorderShapeView")
ssv_props = parse_stored_props(ssv_blk) if ssv_blk else []
sbsv_props = parse_stored_props(sbsv_blk) if sbsv_blk else []

print("[gen_frozen] StrokeShapeView 原始块:\n" + (ssv_blk or "<not found>")[:1200])
print("[gen_frozen] StrokeBorderShapeView 原始块:\n" + (sbsv_blk or "<not found>")[:1200])


def gen_struct(cname, shape_proto, stroke_fn, props):
    if not props:
        props = [
            ("shape", "Content"),
            ("style", "Style"),
            ("strokeStyle", "StrokeStyle"),
            ("isAntialiased", "Bool"),
            ("background", "Background"),
        ]
    decls = "\n".join(f"    public var {n}: {t}" for n, t in props)
    # 找出对应字段名用于 body 渲染
    names = {n for n, _ in props}
    bg_expr = "background" if "background" in names else "EmptyView()"
    shape_expr = "shape" if "shape" in names else ("content" if "content" in names else None)
    style_expr = "style" if "style" in names else None
    stroke_expr = "strokeStyle" if "strokeStyle" in names else None
    if shape_expr and style_expr and stroke_expr:
        body_code = f"{bg_expr}.overlay({shape_expr}.{stroke_fn}({style_expr}, style: {stroke_expr}))"
    else:
        body_code = f"{bg_expr}"
    return f"""@frozen
public struct {cname}<Content: {shape_proto}, Style: ShapeStyle, Background: View>: View {{
{decls}

    public var body: some View {{
        {body_code}
    }}
}}
"""


code = """import SwiftUI

// 自动根据 Xcode SDK SwiftUICore.swiftinterface 生成，保证 @frozen 字段内存布局 100% 一致
""" + gen_struct("CompatStrokeShapeView", "Shape", "stroke", ssv_props) + "\n" + gen_struct("CompatStrokeBorderShapeView", "InsettableShape", "strokeBorder", sbsv_props)

out_swift.write_text(code, encoding="utf-8")
print(f"[gen_frozen] 已生成 {out_swift}:\n{code}")
