// ============================================================================
// Swift 6 运行时补充（iOS 18+ -> iOS 16.0+）
// ============================================================================
#include <dlfcn.h>
#include <stdint.h>
#include <string.h>
#include <stdbool.h>
#include <os/lock.h>

extern const void *ios16compat_error_metadata(void);
extern const char compat_error_self_witness[] __asm__("_$ss5ErrorWS");

extern void ios16compat_note(const char *text);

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

// ---- 类型名中的 ObjC 协议引用（类别 0x0C，Swift 5.9+）----
// iOS 16 运行时不认识该类别并返回空类型。引用记录里附带传统写法（So<长度><名字>_p），
// 展开成传统写法后再交给系统。其他相对引用随之重新计算，因此缓冲区须与应用映像相距 2GB 以内。
static char name_pool[96 * 1024];
static size_t name_used;
static struct { const char *src, *out; size_t len; } name_cache[512];
static unsigned name_count;
static os_unfair_lock name_lock = OS_UNFAIR_LOCK_INIT;

static const char *expand_name(const char *src, size_t *len) {
    const unsigned char *s = (const unsigned char *)src;
    size_t n = *len, i = 0;
    int found = 0;
    for (; i < n; i += (s[i] >= 1 && s[i] <= 0x17) ? 5 : (s[i] >= 0x18 && s[i] <= 0x1f) ? 9 : 1)
        if (s[i] == 0x0c) { found = 1; break; }
    if (!found) return src;

    os_unfair_lock_lock(&name_lock);
    for (unsigned k = 0; k < name_count; k++)
        if (name_cache[k].src == src) {
            *len = name_cache[k].len;
            const char *hit = name_cache[k].out;
            os_unfair_lock_unlock(&name_lock);
            return hit;
        }
    char *out = name_pool + name_used;
    size_t cap = sizeof name_pool - name_used, w = 0;
    for (i = 0; i < n;) {
        if (w + 256 > cap) goto fail;
        if (s[i] >= 1 && s[i] <= 0x17) {
            int32_t rel;
            memcpy(&rel, s + i + 1, 4);
            const char *target = src + i + 1 + rel;
            if (s[i] == 0x0c) {
                const int32_t *rec = (const int32_t *)target;
                const char *legacy = (const char *)&rec[1] + rec[1];
                size_t l = strlen(legacy);
                if (l > 2 && !memcmp(legacy + l - 2, "_p", 2)) l -= 2;
                if (l > 200) goto fail;
                memcpy(out + w, legacy, l);
                w += l;
            } else {
                intptr_t d = target - (out + w + 1);
                if (d != (int32_t)d) goto fail;
                rel = (int32_t)d;
                out[w] = (char)s[i];
                memcpy(out + w + 1, &rel, 4);
                w += 5;
            }
            i += 5;
        } else if (s[i] >= 0x18 && s[i] <= 0x1f) {
            memcpy(out + w, s + i, 9);
            w += 9;
            i += 9;
        } else {
            out[w++] = (char)s[i++];
        }
    }
    out[w] = 0;
    if (name_count < sizeof name_cache / sizeof *name_cache) {
        name_cache[name_count].src = src;
        name_cache[name_count].out = out;
        name_cache[name_count++].len = w;
    }
    name_used += (w + 8) & ~(size_t)7;
    os_unfair_lock_unlock(&name_lock);
    *len = w;
    return out;
fail:
    os_unfair_lock_unlock(&name_lock);
    return src;
}

__attribute__((used, visibility("default")))
const void *swift_getTypeByMangledNameInContext2(const char *name, size_t len, const void *context, const void *const *args) {
    static const void *(*real)(const char *, size_t, const void *, const void *const *);
    if (!real) real = swiftcore_sym("swift_getTypeByMangledNameInContext");
    name = expand_name(name, &len);
    return real(name, len, context, args);
}

__attribute__((used, visibility("default")))
const void *swift_getTypeByMangledNameInContextInMetadataState2(size_t state, const char *name, size_t len,
                                                               const void *context, const void *const *args) {
    static const void *(*real)(size_t, const char *, size_t, const void *, const void *const *);
    if (!real) real = swiftcore_sym("swift_getTypeByMangledNameInContextInMetadataState");
    name = expand_name(name, &len);
    return real(state, name, len, context, args);
}

// ---- 任务组子任务的结果类型 ----
// DiscardingTaskGroup 的 addTask 由应用内联，创建子任务时不带结果类型；这里的任务组由普通任务组承载，
// iOS 16 要求组内子任务都有结果存储，缺失时按 Void 处理。
typedef struct { void *task, *context; } CompatAsyncTaskAndContext;
struct compat_task_option { size_t flags; const struct compat_task_option *parent; };

// 诊断：入口不在任何映像内时记录创建位置
#include <stdio.h>
static void check_entry(const char *what, void *entry, size_t flags, const struct compat_task_option *o, void *caller) {
    static int count;
    Dl_info a, c;
    const char *fn = entry ? (const char *)entry + *(const int32_t *)entry : 0;
    if (dladdr(entry, &a) && dladdr(fn, &a)) return;
    if (count++ > 8) return;
    char line[230];
    int ok = dladdr(caller, &c);
    snprintf(line, sizeof line, "%s bad entry=%p fn=%p flags=%zx opt=%zx/%zx from %s+0x%lx", what, entry, (void *)fn, flags,
             o ? o->flags : 0, o && o->parent ? o->parent->flags : 0,
             ok ? strrchr(c.dli_fname, '/') + 1 : "?", ok ? (unsigned long)((char *)caller - (char *)c.dli_fbase) : 0);
    ios16compat_note(line);
}

__attribute__((used, visibility("default")))
void swift_asyncLet_begin(void *alet, const struct compat_task_option *options, const void *result_type, void *entry,
                          void *closure, void *buffer) {
    static void (*real)(void *, const struct compat_task_option *, const void *, void *, void *, void *);
    if (!real) real = dlsym(dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_LAZY), "swift_asyncLet_begin");
    check_entry("asyncLet", entry, 0, options, __builtin_return_address(0));
    real(alet, options, result_type, entry, closure, buffer);
}

__attribute__((used, visibility("default")))
CompatAsyncTaskAndContext swift_task_create(size_t flags, const struct compat_task_option *options, const void *result_type,
                                            void *entry, void *closure) {
    static CompatAsyncTaskAndContext (*real)(size_t, const struct compat_task_option *, const void *, void *, void *);
    static const void *void_type;
    if (!real) {
        void_type = (const char *)swiftcore_sym("$sytN") + 8;   // 符号指向完整元数据，实际类型在 +8
        real = dlsym(dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_LAZY), "swift_task_create");
    }
    check_entry("task", entry, flags, options, __builtin_return_address(0));
    if (!result_type)
        for (const struct compat_task_option *o = options; o; o = o->parent)
            if ((o->flags & 0xff) == 1) {
                static int logged;
                if (!logged++) ios16compat_note("task group child without result type");
                result_type = void_type;
                break;
            }
    return real(flags, options, result_type, entry, closure);
}

// ---- 自定义串行执行器的隔离检查 ----
// iOS 18 在“当前执行器”不匹配时，会再让执行器自行确认（checkIsolated，通常检查所属的派发队列）。
// iOS 16 没有这一步，代码直接运行在队列上时会被误判。这里补上：在执行器对象里找到它的派发队列，
// 与当前线程所在队列比较；只有确实在该队列上才返回真。
#include <malloc/malloc.h>
#include <objc/runtime.h>
#include <dispatch/dispatch.h>

static int is_queue(const void *p) {
    static uintptr_t classes[2];
    if (!classes[0]) {
        classes[1] = (uintptr_t)objc_getClass("OS_dispatch_queue_concurrent");
        classes[0] = (uintptr_t)objc_getClass("OS_dispatch_queue_serial");
    }
    if (!p || ((uintptr_t)p & 7) || malloc_size(p) < 16) return 0;
    uintptr_t isa = *(const uintptr_t *)p & 0xffffffff8ull;
    return isa && (isa == classes[0] || isa == classes[1]);
}

// 每个队列持有自己的一份名称，指针相同即为同一队列
static int on_queue(const void *q) {
    const char *here = dispatch_queue_get_label(DISPATCH_CURRENT_QUEUE_LABEL);
    return here && here[0] && here == dispatch_queue_get_label((dispatch_queue_t)q);
}

__attribute__((used, visibility("default")))
bool swift_task_isCurrentExecutor(void *identity, uintptr_t implementation) {
    static bool (*real)(void *, uintptr_t);
    if (!real) real = dlsym(dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_LAZY), "swift_task_isCurrentExecutor");
    if (real(identity, implementation)) return true;
    if (!identity || !(implementation & ~(uintptr_t)7)) return false;   // 默认 actor：以系统结论为准
    if (is_queue(identity)) return on_queue(identity);
    size_t size = malloc_size(identity);
    if (size > 512) size = 512;
    for (size_t i = 2; i < size / 8; i++) {
        const void *field = ((void *const *)identity)[i];
        if (is_queue(field) && on_queue(field)) return true;
    }
    static int logged;
    if (logged++ < 8) {
        char line[160];
        snprintf(line, sizeof line, "executor check failed: %s on queue '%s'", object_getClassName((id)identity),
                 dispatch_queue_get_label(DISPATCH_CURRENT_QUEUE_LABEL));
        ios16compat_note(line);
    }
    return false;
}


// ---------------------------------------------------------------- libc++abi（iOS 17.4+）
// 新版 std::make_exception_ptr 先分配异常对象，再用 __cxa_init_primary_exception 填异常头。
// 64 位异常头 __cxa_exception 共 128 字节，紧挨在异常对象之前；各字段偏移如下。
#include <stdarg.h>
#include <stdint.h>
#include <dlfcn.h>
extern void ios16compat_note(const char *text);
// iOS 16 上这些函数在 libc++abi 里，libc++.1 不转出，链接时绑定会找不到：运行时按名字查找
static void *compat_cxxabi(const char *name) {
    void *f = dlsym(RTLD_DEFAULT, name);
    if (!f) {
        void *h = dlopen("/usr/lib/libc++abi.dylib", RTLD_LAZY | RTLD_NOLOAD);
        if (h) f = dlsym(h, name);
    }
    return f;
}
static void *compat_get_terminate(void) { void *(*f)(void) = compat_cxxabi("_ZSt13get_terminatev"); return f ? f() : 0; }
static void *compat_get_unexpected(void) { void *(*f)(void) = compat_cxxabi("_ZSt14get_unexpectedv"); return f ? f() : 0; }
__attribute__((visibility("hidden"))) void compat_exception_incref(void *thrown) {
    static void (*f)(void *);
    if (!f) f = compat_cxxabi("__cxa_increment_exception_refcount");
    if (f && thrown) f(thrown);
}
static void compat_exception_cleanup(int reason, void *unwind_header) {
    static void (*dec)(void *);
    if (reason != 1 /* _URC_FOREIGN_EXCEPTION_CAUGHT */) abort();
    if (!dec) dec = compat_cxxabi("__cxa_decrement_exception_refcount");
    if (dec) dec((char *)unwind_header + 32);
}
__attribute__((visibility("default")))
void *__cxa_init_primary_exception(void *object, void *type_info, void (*destructor)(void *)) {
    char *h = (char *)object - 128;
    *(size_t *)(h + 8) = 0;                              // referenceCount
    *(void **)(h + 16) = type_info;                      // exceptionType
    *(void **)(h + 24) = (void *)destructor;             // exceptionDestructor
    *(void **)(h + 32) = compat_get_unexpected();        // unexpectedHandler
    *(void **)(h + 40) = compat_get_terminate();         // terminateHandler
    *(uint64_t *)(h + 96) = 0x434C4E47432B2B00ULL;       // unwindHeader.exception_class = "CLNGC++\0"
    *(void **)(h + 104) = (void *)compat_exception_cleanup;
    return h;
}
// libc++ 断言失败时调用：记下原因后中止
__attribute__((visibility("default"), noreturn))
void compat_libcpp_verbose_abort(const char *format, ...) __asm__("__ZNSt3__122__libcpp_verbose_abortEPKcz");
void compat_libcpp_verbose_abort(const char *format, ...) {
    char text[400];
    va_list ap;
    va_start(ap, format);
    vsnprintf(text, sizeof text, format, ap);
    va_end(ap);
    ios16compat_note(text);
    abort();
}

// ----------------------------------------------------------------------------
// iOS 17+ 的字符串常量（NSString * const）。Muse 直接读取这些全局变量（弱引用，iOS 16 上为空 → 读空指针闪退，
// 例：消息富文本用 UITextItemTagAttributeName）。iOS 16 的系统不认识这些键，给出真实字符串即可被安全忽略。
// ----------------------------------------------------------------------------
#include <CoreFoundation/CoreFoundation.h>
#define COMPAT_STR_CONST(name) __attribute__((visibility("default"))) const CFStringRef name = CFSTR(#name);
COMPAT_STR_CONST(UITextItemTagAttributeName)
COMPAT_STR_CONST(UITextContentTypeCreditCardSecurityCode)
COMPAT_STR_CONST(UITextContentTypeCreditCardExpiration)
COMPAT_STR_CONST(UITextContentTypeBirthdate)
COMPAT_STR_CONST(UITextContentTypeBirthdateDay)
COMPAT_STR_CONST(UITextContentTypeBirthdateMonth)
COMPAT_STR_CONST(UITextContentTypeBirthdateYear)
COMPAT_STR_CONST(UIAccessibilityPriorityLow)
COMPAT_STR_CONST(UIAccessibilitySpeechAttributeAnnouncementPriority)
COMPAT_STR_CONST(kCGImageSourceDecodeToHDR)
COMPAT_STR_CONST(kCGImageSourceDecodeRequest)
COMPAT_STR_CONST(kCGImageAuxiliaryDataInfoColorSpace)
COMPAT_STR_CONST(kCGImageAuxiliaryDataTypeISOGainMap)
COMPAT_STR_CONST(kCVImageBufferLogTransferFunctionKey)
COMPAT_STR_CONST(kIOSurfaceContentHeadroom)
COMPAT_STR_CONST(kVTCompressionPropertyKey_CalculateMeanSquaredError)
COMPAT_STR_CONST(kVTSampleAttachmentQualityMetricsKey_ChromaRedMeanSquaredError)
COMPAT_STR_CONST(kVTSampleAttachmentQualityMetricsKey_ChromaBlueMeanSquaredError)
COMPAT_STR_CONST(kVTSampleAttachmentQualityMetricsKey_LumaMeanSquaredError)
COMPAT_STR_CONST(CBConnectPeripheralOptionEnableAutoReconnect)

// ----------------------------------------------------------------------------
// -[WKWebView setInspectable:] / isInspectable 是 iOS 16.4 新增。Muse 的网页授权（连接日历、Gmail 等连接器）
// 用自己的 WKWebView 子类调用 setInspectable:YES，iOS 16.0–16.3 上 unrecognized selector 闪退。
// 系统没有时补空实现（16.3 及以下本来就不支持网页检查器）。WebKit 可能晚于本库加载，放到主队列执行。
// ----------------------------------------------------------------------------
static void compat_wk_set_inspectable(id self, SEL _cmd, BOOL v) { (void)self; (void)_cmd; (void)v; }
static BOOL compat_wk_is_inspectable(id self, SEL _cmd) { (void)self; (void)_cmd; return NO; }
static void compat_install_wk_inspectable(void *unused) {
    (void)unused;
    Class wk = objc_getClass("WKWebView");
    if (!wk) return;
    if (class_addMethod(wk, sel_registerName("setInspectable:"), (IMP)compat_wk_set_inspectable, "v@:c"))
        ios16compat_note("[iOS16Compat] 已补 -[WKWebView setInspectable:]（iOS 16.4 前没有）");
    class_addMethod(wk, sel_registerName("isInspectable"), (IMP)compat_wk_is_inspectable, "c@:");
}
__attribute__((constructor))
static void compat_schedule_wk_inspectable(void) {
    dispatch_async_f(dispatch_get_main_queue(), NULL, compat_install_wk_inspectable);
}

// ----------------------------------------------------------------------------
// -[AVVideoComposition isValidForTracks:assetDuration:timeRange:validationDelegate:] 在 iOS 16.3 上不存在
// （Muse 发送视频前用它校验视频合成；安全网兜底会返回 NO=“无效”，导致视频处理失败）。
// 系统没有时补上：转给 iOS 5 起就有的 isValidForAsset:timeRange:validationDelegate:（asset 传 nil，按说明会跳过与素材相关的检查）。
// ----------------------------------------------------------------------------
#include <objc/message.h>
#include <CoreMedia/CMTime.h>
#include <CoreMedia/CMTimeRange.h>
static BOOL compat_vc_valid_for_tracks(id self, SEL _cmd, id tracks, CMTime duration, CMTimeRange range, id delegate) {
    (void)_cmd; (void)tracks; (void)duration;
    SEL old = sel_registerName("isValidForAsset:timeRange:validationDelegate:");
    if (!class_respondsToSelector(object_getClass(self), old)) return YES;
    return ((BOOL (*)(id, SEL, id, CMTimeRange, id))objc_msgSend)(self, old, nil, range, delegate);
}
static void compat_install_vc_valid(void *unused) {
    (void)unused;
    Class vc = objc_getClass("AVVideoComposition");
    if (!vc) return;
    if (class_addMethod(vc, sel_registerName("isValidForTracks:assetDuration:timeRange:validationDelegate:"),
                        (IMP)compat_vc_valid_for_tracks, "c@:@{?=qiIq}{?={?=qiIq}{?=qiIq}}@"))
        ios16compat_note("[iOS16Compat] 已补 -[AVVideoComposition isValidForTracks:…]（转 isValidForAsset:）");
}
__attribute__((constructor))
static void compat_schedule_vc_valid(void) {
    dispatch_async_f(dispatch_get_main_queue(), NULL, compat_install_vc_valid);
}

// ----------------------------------------------------------------------------
// “管理”等按钮打开 app-settings:（本应用设置页）。巨魔安装的应用在系统设置里没有自己的页面，
// iOS 16 会落到设置首页。改为打开“隐私与安全性”，至少能直接管理日历/照片/麦克风等权限。
// 实测 App-prefs:Privacy 在 iOS 16.3.1 上从应用内可打开。
// ----------------------------------------------------------------------------
static IMP compat_orig_openurl;
static void compat_openurl(id self, SEL _cmd, id url, id options, id completion) {
    id s = url ? ((id (*)(id, SEL))objc_msgSend)(url, sel_registerName("absoluteString")) : nil;
    const char *c = s ? ((const char *(*)(id, SEL))objc_msgSend)(s, sel_registerName("UTF8String")) : NULL;
    if (c && strcmp(c, "app-settings:") == 0) {
        id ns = ((id (*)(id, SEL, const char *))objc_msgSend)((id)objc_getClass("NSString"), sel_registerName("stringWithUTF8String:"), "App-prefs:Privacy");
        id nu = ((id (*)(id, SEL, id))objc_msgSend)((id)objc_getClass("NSURL"), sel_registerName("URLWithString:"), ns);
        if (nu) { url = nu; ios16compat_note("[iOS16Compat] app-settings: 改为打开 隐私与安全性"); }
    }
    ((void (*)(id, SEL, id, id, id))compat_orig_openurl)(self, _cmd, url, options, completion);
}
static void compat_install_openurl(void *unused) {
    (void)unused;
    Class app = objc_getClass("UIApplication");
    Method m = app ? class_getInstanceMethod(app, sel_registerName("openURL:options:completionHandler:")) : NULL;
    if (!m || compat_orig_openurl) return;
    compat_orig_openurl = method_setImplementation(m, (IMP)compat_openurl);
}
__attribute__((constructor))
static void compat_schedule_openurl(void) {
    dispatch_async_f(dispatch_get_main_queue(), NULL, compat_install_openurl);
}
