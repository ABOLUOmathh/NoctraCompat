"""列出 SDK 头文件中标注为 iOS 17/18 新增的 ObjC 方法与属性：类 方法名 版本 所属头文件。"""
import pathlib
import re
import sys

NEW = re.compile(r"ios\s*\(\s*(1[78](?:\.\d+)?)|NS_AVAILABLE_IOS\s*\(\s*(1[78]_\d+)")
OPEN = re.compile(r"@(interface|protocol)\s+(\w+)")


def selector(s):
    s = re.sub(r"\b(API|NS|UIKIT|AV|CF|__)\w*\s*\([^;]*$", "", s)      # 去掉末尾的标注
    s = re.sub(r"\s+NS_\w+", "", s)
    body = re.sub(r"^[-+]\s*", "", s)
    while True:                                                          # 去掉（可嵌套的）类型括号
        t = re.sub(r"\([^()]*\)", " ", body)
        if t == body:
            break
        body = t
    parts = re.findall(r"(\w*)\s*:", body)
    return "".join(p + ":" for p in parts) if parts else (re.findall(r"\w+", body) or [""])[0]


out = set()
for h in pathlib.Path(sys.argv[1], "System/Library/Frameworks").glob("*.framework/Headers/*.h"):
    t = h.read_text(encoding="utf-8", errors="ignore")
    t = re.sub(r"/\*.*?\*/|//[^\n]*", " ", t, flags=re.S)
    t = re.sub(r"^\s*#[^\n]*", " ", t, flags=re.M)
    cls, whole = None, None
    for st in re.split(r";|(?=@end)|(?=@interface)|(?=@protocol)", t):
        m = OPEN.search(st)
        if m:
            v = NEW.search(st[:m.start()]) or None
            cls, whole = m.group(2), v and (v.group(1) or v.group(2))
            st = st[m.end():]
        if "@end" in st:
            cls = None
        if not cls:
            continue
        v = NEW.search(st)
        ver = (v.group(1) or v.group(2)) if v else whole
        if not ver:
            continue
        k = re.search(r"@property\s*(\([^)]*\))?(.*)", st, re.S)
        if k:
            attrs = k.group(1) or ""
            decl = re.split(r"\b(?:API|NS|UIKIT|AV|CF|MP|WK|PK)_\w+", k.group(2))[0]
            q = re.search(r"\(\s*\^\s*(?:\w+\s+)?(\w+)\s*\)", decl)
            names = [q.group(1)] if q else re.findall(r"(\w+)\s*$", decl.strip())
            for n in names:
                g = re.search(r"getter\s*=\s*(\w+)", attrs)
                out.add((cls, g.group(1) if g else n, ver, h.name))
                if "readonly" not in attrs:
                    out.add((cls, f"set{n[0].upper()}{n[1:]}:", ver, h.name))
            continue
        k = re.search(r"^\s*([-+]\s*\(.*)", st, re.S | re.M)
        if k and selector(k.group(1)):
            out.add((cls, selector(k.group(1)), ver, h.name))
for x in sorted(out):
    print("SDKNEW", *x)
