// ============================================================================
// Swift 6 运行时补充（iOS 18+ -> iOS 16.0+）
// ============================================================================
#include <dlfcn.h>
#include <stdint.h>
#include <string.h>

extern const void *ios16compat_error_metadata(void);
extern const char compat_error_self_witness[] __asm__("_$ss5ErrorWS");

static void *swiftcore_sym(const char *name) {
    static void *h;
    if (!h) h = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_NOLOAD);
    return dlsym(h, name);
}

typedef struct { const void *value; size_t state; } CompatMetadataResponse;

// iOS 16 的 AsyncSequence / AsyncIteratorProtocol 没有 Failure 关联类型。应用按该类型查询时，
// 描述符是弱导入的空指针；统一回答 any Error，其他查询原样转给系统。
__attribute__((used, visibility("default")))
CompatMetadataResponse swift_getAssociatedTypeWitness(size_t request, void *wtable, const void *conforming,
                                                      const void *req_base, const void *assoc_type) {
    static CompatMetadataResponse (*real)(size_t, void *, const void *, const void *, const void *);
    if (!assoc_type) return (CompatMetadataResponse){ios16compat_error_metadata(), 0};
    if (!real) real = swiftcore_sym("swift_getAssociatedTypeWitness");
    return real(request, wtable, conforming, req_base, assoc_type);
}

__attribute__((used, visibility("default")))
const void *swift_getAssociatedConformanceWitness(void *wtable, const void *conforming, const void *assoc_type,
                                                  const void *req_base, const void *assoc_conformance) {
    static const void *(*real)(void *, const void *, const void *, const void *, const void *);
    if (!assoc_conformance) return compat_error_self_witness;
    if (!real) real = swiftcore_sym("swift_getAssociatedConformanceWitness");
    return real(wtable, conforming, assoc_type, req_base, assoc_conformance);
}

// 带类型的 throws：仅供调试器使用的回调
__attribute__((used, visibility("default")))
void swift_willThrowTypedImpl(void *value, const void *type, void **witness) {}

// 函数类型的扩展标记（带类型的 throws、sending 等）在 iOS 16 上不存在，去掉后按普通函数类型处理
__attribute__((used, visibility("default")))
const void *swift_getExtendedFunctionTypeMetadata(size_t flags, size_t diff_kind, const void *const *params,
                                                  const uint32_t *param_flags, const void *result,
                                                  const void *global_actor, uint32_t ext_flags, const void *thrown) {
    flags &= ~((size_t)0x80000000u);
    if (global_actor) {
        const void *(*f)(size_t, size_t, const void *const *, const uint32_t *, const void *, const void *) =
            swiftcore_sym("swift_getFunctionTypeMetadataGlobalActor");
        return f(flags, diff_kind, params, param_flags, result, global_actor);
    }
    const void *(*f)(size_t, const void *const *, const uint32_t *, const void *) =
        swiftcore_sym("swift_getFunctionTypeMetadata");
    return f(flags, params, param_flags, result);
}

// 编译期生成的静态数组使用的存储类。iOS 16 没有该类，用结构相同的空数组存储类填充。
extern char compat_static_array_block[] __asm__("_compat_static_array_block");
__attribute__((constructor(101)))
static void compat_fill_static_array_class(void) {
    const char *src = swiftcore_sym("$ss19__EmptyArrayStorageCN");
    if (!src) return;
    uint32_t size = *(const uint32_t *)(src + 56), point = *(const uint32_t *)(src + 60);
    if (point == 16 && size <= 512) memcpy(compat_static_array_block, src - point, size);
}

// ---- 应用自定义颜色样式：从协议实现记录中找 resolve(in:) 与 Resolved 类型 ----
// iOS 16 的 ShapeStyle 没有这两项要求，对应的要求描述符为空；实现指针最低位为 1 的是关联类型。
static const char *rel_direct(const int32_t *p) { return *p ? (const char *)p + *p : 0; }

static const char *style_witness(const void *wtable, int want_type) {
    const int32_t *c = *(const int32_t *const *)wtable;
    if (!c) return 0;
    uint32_t flags = (uint32_t)c[3];
    const int32_t *p = c + 4;
    if (flags & (1u << 6)) p += 1;                 // 追溯一致性的上下文
    p += ((flags >> 8) & 0xff) * 3;                // 条件要求
    p += ((flags >> 24) & 0xff) * 0;               // 条件包展开（iOS 16 之后才有，应用中未使用）
    if (!(flags & (1u << 16))) return 0;           // 无弹性协议实现
    uint32_t n = (uint32_t)*p++;
    for (uint32_t i = 0; i < n; i++, p += 2) {
        int32_t r = p[0];
        const void *req = 0;
        if (r) {
            const char *t = (const char *)p + (r & ~1);
            req = (r & 1) ? *(const void *const *)t : (const void *)t;
        }
        if (req) continue;
        const char *impl = rel_direct(&p[1]);
        if (!impl) continue;
        int is_type = (int)((uintptr_t)impl & 1);
        if (is_type == want_type) {
            impl -= is_type;
            // 关联一致性的实现也带类型标记，以 0xff 07 开头
            if (is_type && (unsigned char)impl[0] == 0xff) continue;
            return impl;
        }
    }
    return 0;
}

__attribute__((used)) const void *ios16compat_style_resolver(const void *wtable) { return style_witness(wtable, 0); }

__attribute__((used)) const void *ios16compat_style_resolved_type(const void *wtable, const void *type) {
    static const void *(*by_name)(const char *, size_t, const void *, const void *const *);
    const unsigned char *s = (const unsigned char *)style_witness(wtable, 1), *e = s;
    if (!s) return 0;
    while (*e) e += (*e >= 1 && *e <= 0x17) ? 5 : (*e >= 0x18 && *e <= 0x1f) ? 9 : 1;
    if (!by_name) by_name = swiftcore_sym("swift_getTypeByMangledNameInContext");
    uint64_t kind = *(const uint64_t *)type;
    const void *ctx = 0;
    const void *const *args = 0;
    if (kind == 0x200 || kind == 0x201) {          // 结构体 / 枚举
        ctx = ((const void *const *)type)[1];
        args = (const void *const *)type + 2;
    }
    return by_name((const char *)s, (size_t)(e - s), ctx, args);
}
