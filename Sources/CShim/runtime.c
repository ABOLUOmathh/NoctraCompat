// libiOS16Compat runtime part (C).
// - diagnostic trap for iOS 17+ APIs that are not implemented yet
// - small real implementations that are easier in C
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <fcntl.h>
#include <unistd.h>
#include <dlfcn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <os/log.h>
#include <objc/runtime.h>
#include <objc/message.h>
#include <dispatch/dispatch.h>

// Modern CrashReporter annotation: shows up as "Application Specific Information"
// (field "asi") in the .ips crash log, so we can see exactly which API was hit.
struct crashreporter_annotations_t {
    uint64_t version;
    uint64_t message;
    uint64_t signature_string;
    uint64_t backtrace;
    uint64_t message2;
    uint64_t thread;
    uint64_t dialog_mode;
    uint64_t abort_cause;
};
__attribute__((used, section("__DATA,__crash_info")))
struct crashreporter_annotations_t gCRAnnotations = {5, 0, 0, 0, 0, 0, 0, 0};

static char g_msg[1024];

static void compat_log_file(const char *line) {
    const char *home = getenv("HOME");
    if (!home) return;
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/iOS16Compat.log", home);
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) {
        snprintf(path, sizeof path, "%s/tmp/iOS16Compat.log", home);
        fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    }
    if (fd >= 0) {
        write(fd, line, strlen(line));
        write(fd, "\n", 1);
        close(fd);
    }
}

// Called (via tail branch) from every generated trap stub. x0 = symbol name.
// lr still points into the caller, so we can report the call site.
__attribute__((noreturn, noinline, used))
void ios16compat_missing(const char *name) {
    void *caller = __builtin_return_address(0);
    Dl_info info;
    const char *img = "?";
    uintptr_t off = 0;
    if (dladdr(caller, &info) && info.dli_fname) {
        img = strrchr(info.dli_fname, '/') ? strrchr(info.dli_fname, '/') + 1 : info.dli_fname;
        off = (uintptr_t)caller - (uintptr_t)info.dli_fbase;
    }
    snprintf(g_msg, sizeof g_msg,
             "[iOS16Compat] iOS17+ API not implemented yet: %s (called from %s+0x%lx)",
             name, img, (unsigned long)off);
    gCRAnnotations.message = (uint64_t)(uintptr_t)g_msg;
    os_log_fault(OS_LOG_DEFAULT, "%{public}s", g_msg);
    compat_log_file(g_msg);
    abort();
}

// 只记录、不中止
void ios16compat_note(const char *text) {
    char line[256];
    snprintf(line, sizeof line, "[iOS16Compat] note: %s", text);
    compat_log_file(line);
}

__attribute__((constructor))
static void compat_init(void) {
    os_log(OS_LOG_DEFAULT, "[iOS16Compat] loaded");
}

// 为 SwiftUI._GeometryGroupEffect : SwiftUI.ViewModifier 动态初始化真实协议见证表
// Swift 编译器对外部 resilient 协议 ViewModifier 仅发出 Mc（conformance descriptor），
// 在 dylib 构造函数中调用 swift_getWitnessTable 实例化的真实见证表拷贝到静态 WP 槽中。
extern const void *swift_getWitnessTable(const void *conformance, const void *type, const void *const *instantiationArgs);
extern const char _compat_gge_mc __asm__("_$s12NoctraCompat0B20_GeometryGroupEffectV7SwiftUI12ViewModifierAAMc");
extern const char _compat_gge_meta __asm__("_$s12NoctraCompat0B20_GeometryGroupEffectVN");
extern const char _compat_dblanim_mc __asm__("_$s12NoctraCompat10DblAnimBoxV7SwiftUI10AnimatableAAMc");
extern const char _compat_dblanim_meta __asm__("_$s12NoctraCompat10DblAnimBoxVN");
extern const char _compat_cgfloat_anim_mc __asm__("_$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc");
extern const char _compat_double_anim_mc __asm__("_$sSd7SwiftUI10AnimatableAAMc");

extern void *g_cgfloat_animatable_wt[16];
extern void *g_double_animatable_wt[16];

// 容器泛型元数据（在 dylib 构造时通过 iOS 16 libswiftCore 的 Ma 访问器初始化）
// 注意: _$syXlN 是 FullMetadata，真正的 Metadata 指针在 _$syXlN + 8！
typedef struct { const void *metadata; size_t state; } SwiftMetadataResponse;
extern const char _compat_anyobject_fullmeta[] __asm__("_$syXlN");
extern SwiftMetadataResponse _compat_array_ma(size_t req, const void *elem) __asm__("_$sSaMa");
extern SwiftMetadataResponse _compat_carray_ma(size_t req, const void *elem) __asm__("_$ss15ContiguousArrayVMa");
extern SwiftMetadataResponse _compat_arraybuf_ma(size_t req, const void *elem) __asm__("_$ss12_ArrayBufferVMa");

const void *g_anyobject_meta = NULL;
const void *g_array_anyobject_meta = NULL;
const void *g_carray_anyobject_meta = NULL;
const void *g_arraybuf_anyobject_meta = NULL;

extern const void *ios16compat_cuc_witness_table(void);
extern void ios16compat_prewarm_dblanim_wt(void);
extern const void *ios16compat_prewarm_never_intent_result_wt(void);
extern const char _compat_never_intent_result_mc __asm__("_$ss5NeverO10AppIntents12IntentResultACMc");
extern void *g_never_intent_result_wt[16];

__attribute__((used, aligned(8)))
void *_compat_gge_wp_storage[16] __asm__("_$s7SwiftUI20_GeometryGroupEffectVAA12ViewModifierAAWP");

// Charts.SectorMark : Charts.ChartContent —— 应用直接引用 WP。兼容库的 CompatSectorMark 对外部协议只有 Mc，
// 构造时实例化真实见证表，按 iOS 16 Charts 协议描述符里的要求数（+1 个描述符槽）拷贝到这里。
extern const char _compat_sector_mc __asm__("_$s12NoctraCompat0B10SectorMarkV6Charts12ChartContentAAMc");
extern SwiftMetadataResponse _compat_sector_ma(size_t req) __asm__("_$s12NoctraCompat0B10SectorMarkVMa");
extern const char _compat_chartcontent_mp __asm__("_$s6Charts12ChartContentMp");
__attribute__((used, aligned(8)))
void *_compat_sector_wp_storage[16] __asm__("_$s6Charts10SectorMarkVAA12ChartContentAAWP");

// SwiftUI.TabBarOnlyTabViewStyle : SwiftUI.TabViewStyle —— 同上，见证表由 Swift 侧导出函数取得。
extern const void *ios16compat_tabbaronly_witness_table(void);
extern const char _compat_tabviewstyle_mp __asm__("_$s7SwiftUI12TabViewStyleMp");
__attribute__((used, aligned(8)))
void *_compat_tabbaronly_wp_storage[16] __asm__("_$s7SwiftUI010TabBarOnlyC9ViewStyleVAA0cfG0AAWP");

// 按协议描述符里的要求数（+1 个描述符槽）拷贝见证表，最多 16 个字。
static void compat_copy_wt(void **dst, const void *wt, const void *proto_desc) {
    if (!wt || !proto_desc) return;
    uint32_t n = *(const uint32_t *)((const char *)proto_desc + 16) + 1;
    if (n > 16) n = 16;
    memcpy(dst, wt, n * sizeof(void *));
}

__attribute__((used, aligned(8)))
void *_compat_cuc_wp_storage[16] __asm__("_$s5UIKit33UIContentUnavailableConfigurationVAA0bD0AAWP");

// ============================================================================
// iOS 17+ UIKit ObjC Selector 运行时动态补齐 (class_addMethod 仅在系统缺失时注入)
// ============================================================================
static long compat_ret_long_1(id self, SEL _cmd) { return 1; } // UISceneCaptureStateInactive / UIImageDynamicRangeStandard
static long compat_ret_long_0(id self, SEL _cmd) { return 0; }
static long compat_ret_long_minus1(id self, SEL _cmd) { (void)self; (void)_cmd; return -1; }
static signed char compat_ret_no(id self, SEL _cmd) { return 0; }
static signed char compat_ret_yes(id self, SEL _cmd) { return 1; }
static double compat_ret_double_0(id self, SEL _cmd) { return 0.0; }
static void compat_noop_double(id self, SEL _cmd, double v) {}
static void compat_noop_0(id self, SEL _cmd) {}
static void compat_noop_1(id self, SEL _cmd, id a) {}
static void compat_noop_bool(id self, SEL _cmd, signed char b) {}
static void compat_noop_long(id self, SEL _cmd, long v) {}
extern id objc_autorelease(id obj);
static id compat_ret_nil(id self, SEL _cmd) { return nil; }
static id compat_tc_with_dynamic_range(id self, SEL _cmd, long range) {
    // +[UITraitCollection traitCollectionWithImageDynamicRange:] -> 返回 autoreleased 空 UITraitCollection
    id obj = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("new"));
    return objc_autorelease(obj);
}

struct compat_block_literal {
    void *isa;
    int flags;
    int reserved;
    void (*invoke)(void *, ...);
    void *descriptor;
};

extern void *ios16compat_mutable_traits_create(const void *base);
extern void *ios16compat_mutable_traits_finish(void *traits, const void *base);

static id compat_tc_with_traits(id self, SEL _cmd, void *mutations) {
    (void)self;
    (void)_cmd;
    void *traits = ios16compat_mutable_traits_create(NULL);
    if (mutations) {
        struct compat_block_literal *blk = (struct compat_block_literal *)mutations;
        if (blk->invoke) {
            ((void (*)(void *, id))blk->invoke)(mutations, (id)traits);
        }
    }
    id tc = (id)ios16compat_mutable_traits_finish(traits, NULL);
    return objc_autorelease(tc);
}

static id compat_tc_by_modifying_traits(id self, SEL _cmd, void *mutations) {
    (void)_cmd;
    void *traits = ios16compat_mutable_traits_create((const void *)self);
    if (mutations) {
        struct compat_block_literal *blk = (struct compat_block_literal *)mutations;
        if (blk->invoke) {
            ((void (*)(void *, id))blk->invoke)(mutations, (id)traits);
        }
    }
    id tc = (id)ios16compat_mutable_traits_finish(traits, (const void *)self);
    return objc_autorelease(tc);
}

typedef struct {
    int64_t value;
    int32_t timescale;
    uint32_t flags;
    int64_t epoch;
} compat_cmtime_t;

static id compat_ret_self(id self, SEL _cmd) { return self; }
// AVCaptureEventInteraction（iOS 17.2+，相机页让音量键/操作按钮当快门）在 iOS 16 是替身空类：
// 初始化只返回自身、不接管按键（iOS 16 本来就没有这个功能），作为 UIInteraction 加到视图上时什么也不做
static id compat_ret_self_1(id self, SEL _cmd, id a) { (void)a; return self; }
static id compat_ret_self_2(id self, SEL _cmd, id a, id b) { (void)a; (void)b; return self; }
static void *compat_ret_null_ptr(id self, SEL _cmd) { return NULL; }
static void compat_noop_cmtime(id self, SEL _cmd, compat_cmtime_t t) { (void)t; }

static void compat_sbdl_flush_with_removal(id self, SEL _cmd, signed char removeImage, void *completionHandler) {
    if (removeImage) {
        ((void (*)(id, SEL))objc_msgSend)(self, sel_registerName("flushAndRemoveImage"));
    } else {
        ((void (*)(id, SEL))objc_msgSend)(self, sel_registerName("flush"));
    }
    if (completionHandler) {
        struct compat_block_literal *blk = (struct compat_block_literal *)completionHandler;
        if (blk->invoke) {
            ((void (*)(void *))blk->invoke)(completionHandler);
        }
    }
}

static void compat_sbdl_load_perf_metrics(id self, SEL _cmd, void *completionHandler) {
    if (completionHandler) {
        struct compat_block_literal *blk = (struct compat_block_literal *)completionHandler;
        if (blk->invoke) {
            ((void (*)(void *, id))blk->invoke)(completionHandler, nil);
        }
    }
}

static id compat_edr_hlg_ambient(id self, SEL _cmd, id ambientData) {
    (void)ambientData;
    return ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("HLGMetadata"));
}

extern void ios16compat_present_translation_settings_alert(void);

static IMP g_orig_app_open_url_opts = NULL;
static IMP g_orig_app_open_url = NULL;
static IMP g_orig_vn_perform_requests = NULL;

extern id objc_retain(id obj);
extern void objc_release(id obj);

static IMP g_orig_avrp_set_tint = NULL;
static IMP g_orig_avrp_did_move_win = NULL;
static IMP g_orig_avrp_layout = NULL;
static IMP g_orig_avrp_did_add_subview = NULL;

static IMP g_orig_mpv_set_tint = NULL;
static IMP g_orig_mpv_did_move_win = NULL;
static IMP g_orig_mpv_layout = NULL;
static IMP g_orig_mpv_did_add_subview = NULL;
static _Thread_local int g_in_mpv_silence = 0;

static IMP compat_swizzle_class_only(Class cls, SEL sel, IMP newImp, const char *fallbackTypes) {
    if (!cls || !sel || !newImp) return NULL;
    Method m = class_getInstanceMethod(cls, sel);
    const char *types = m ? method_getTypeEncoding(m) : fallbackTypes;
    IMP orig = m ? method_getImplementation(m) : NULL;
    if (class_addMethod(cls, sel, newImp, types)) {
        return orig;
    }
    if (m) {
        return method_setImplementation(m, newImp);
    }
    return orig;
}

static int compat_color_is_clear(id color) {
    if (!color) return 0;
    double r = 0.0, g = 0.0, b = 0.0, a = 1.0;
    SEL rgbaSel = sel_registerName("getRed:green:blue:alpha:");
    if (((signed char (*)(id, SEL, double *, double *, double *, double *))objc_msgSend)(color, rgbaSel, &r, &g, &b, &a)) {
        return a <= 0.01;
    }
    double w = 0.0, wa = 1.0;
    SEL waSel = sel_registerName("getWhite:alpha:");
    if (((signed char (*)(id, SEL, double *, double *))objc_msgSend)(color, waSel, &w, &wa)) {
        return wa <= 0.01;
    }
    return 0;
}

static void compat_hide_non_control_sublayers(id layer, id ownerControl, Class ctrlCls, int depth) {
    if (!layer || depth > 6) return;
    id sublayers = ((id (*)(id, SEL))objc_msgSend)(layer, sel_registerName("sublayers"));
    if (!sublayers) return;
    id snapshot = ((id (*)(id, SEL))objc_msgSend)(sublayers, sel_registerName("copy"));
    if (!snapshot) return;
    unsigned long cnt = ((unsigned long (*)(id, SEL))objc_msgSend)(snapshot, sel_registerName("count"));
    SEL delegateSel = sel_registerName("delegate");
    SEL isKindSel = sel_registerName("isKindOfClass:");
    SEL setHiddenSel = sel_registerName("setHidden:");
    SEL setOpacitySel = sel_registerName("setOpacity:");
    for (unsigned long i = 0; i < cnt; i++) {
        id sublayer = ((id (*)(id, SEL, unsigned long))objc_msgSend)(snapshot, sel_registerName("objectAtIndex:"), i);
        if (!sublayer) continue;
        id del = ((id (*)(id, SEL))objc_msgSend)(sublayer, delegateSel);
        int isOwnerControl = (ownerControl && del == ownerControl);
        int isControlDelegate = (!isOwnerControl && del && ctrlCls &&
                                 ((signed char (*)(id, SEL, Class))objc_msgSend)(del, isKindSel, ctrlCls));
        if (!isOwnerControl && !isControlDelegate) {
            ((void (*)(id, SEL, signed char))objc_msgSend)(sublayer, setHiddenSel, 1);
            ((void (*)(id, SEL, float))objc_msgSend)(sublayer, setOpacitySel, 0.0f);
        }
        compat_hide_non_control_sublayers(sublayer, ownerControl, ctrlCls, depth + 1);
    }
    objc_release(snapshot);
}

static void compat_silence_clear_route_picker_views(id view, Class ctrlCls, id clearColor, int depth) {
    if (!view || depth > 4) return;
    id subviews = ((id (*)(id, SEL))objc_msgSend)(view, sel_registerName("subviews"));
    if (!subviews) return;
    id snapshot = ((id (*)(id, SEL))objc_msgSend)(subviews, sel_registerName("copy"));
    if (!snapshot) return;
    unsigned long cnt = ((unsigned long (*)(id, SEL))objc_msgSend)(snapshot, sel_registerName("count"));
    SEL isKindSel = sel_registerName("isKindOfClass:");
    SEL setHiddenSel = sel_registerName("setHidden:");
    SEL setAlphaSel = sel_registerName("setAlpha:");
    SEL setUserIntSel = sel_registerName("setUserInteractionEnabled:");
    SEL setImgStateSel = sel_registerName("setImage:forState:");
    SEL setTintSel = sel_registerName("setTintColor:");
    SEL imageViewSel = sel_registerName("imageView");
    SEL titleLabelSel = sel_registerName("titleLabel");
    SEL layerSel = sel_registerName("layer");
    SEL respSel = sel_registerName("respondsToSelector:");
    static const unsigned long states[4] = { 0UL, 1UL, 2UL, 4UL };
    for (unsigned long i = 0; i < cnt; i++) {
        id sub = ((id (*)(id, SEL, unsigned long))objc_msgSend)(snapshot, sel_registerName("objectAtIndex:"), i);
        if (!sub) continue;
        int isCtrl = (ctrlCls && ((signed char (*)(id, SEL, Class))objc_msgSend)(sub, isKindSel, ctrlCls));
        if (isCtrl) {
            ((void (*)(id, SEL, signed char))objc_msgSend)(sub, setHiddenSel, 0);
            ((void (*)(id, SEL, double))objc_msgSend)(sub, setAlphaSel, 1.0);
            ((void (*)(id, SEL, signed char))objc_msgSend)(sub, setUserIntSel, 1);
            if (((signed char (*)(id, SEL, SEL))objc_msgSend)(sub, respSel, setImgStateSel)) {
                for (int s = 0; s < 4; s++) {
                    ((void (*)(id, SEL, id, unsigned long))objc_msgSend)(sub, setImgStateSel, nil, states[s]);
                }
            }
            if (clearColor && ((signed char (*)(id, SEL, SEL))objc_msgSend)(sub, respSel, setTintSel)) {
                ((void (*)(id, SEL, id))objc_msgSend)(sub, setTintSel, clearColor);
            }
            if (((signed char (*)(id, SEL, SEL))objc_msgSend)(sub, respSel, imageViewSel)) {
                id iv = ((id (*)(id, SEL))objc_msgSend)(sub, imageViewSel);
                if (iv) {
                    ((void (*)(id, SEL, signed char))objc_msgSend)(iv, setHiddenSel, 1);
                    ((void (*)(id, SEL, double))objc_msgSend)(iv, setAlphaSel, 0.0);
                }
            }
            if (((signed char (*)(id, SEL, SEL))objc_msgSend)(sub, respSel, titleLabelSel)) {
                id tl = ((id (*)(id, SEL))objc_msgSend)(sub, titleLabelSel);
                if (tl) {
                    ((void (*)(id, SEL, signed char))objc_msgSend)(tl, setHiddenSel, 1);
                    ((void (*)(id, SEL, double))objc_msgSend)(tl, setAlphaSel, 0.0);
                }
            }
            id subLayer = ((id (*)(id, SEL))objc_msgSend)(sub, layerSel);
            compat_hide_non_control_sublayers(subLayer, sub, ctrlCls, 0);
            compat_silence_clear_route_picker_views(sub, ctrlCls, clearColor, depth + 1);
        } else {
            ((void (*)(id, SEL, signed char))objc_msgSend)(sub, setHiddenSel, 1);
            ((void (*)(id, SEL, double))objc_msgSend)(sub, setAlphaSel, 0.0);
            id subLayer = ((id (*)(id, SEL))objc_msgSend)(sub, layerSel);
            compat_hide_non_control_sublayers(subLayer, nil, ctrlCls, 0);
            compat_silence_clear_route_picker_views(sub, ctrlCls, clearColor, depth + 1);
        }
    }
    objc_release(snapshot);
}

static void compat_silence_clear_route_picker(id picker) {
    if (!picker) return;
    id tint = ((id (*)(id, SEL))objc_msgSend)(picker, sel_registerName("tintColor"));
    if (!compat_color_is_clear(tint)) return;
    ((void (*)(id, SEL, signed char))objc_msgSend)(picker, sel_registerName("setClipsToBounds:"), 1);
    Class ctrlCls = objc_getClass("UIControl");
    Class colorCls = objc_getClass("UIColor");
    id clearColor = colorCls ? ((id (*)(id, SEL))objc_msgSend)((id)colorCls, sel_registerName("clearColor")) : nil;
    compat_silence_clear_route_picker_views(picker, ctrlCls, clearColor, 0);
    id pickerLayer = ((id (*)(id, SEL))objc_msgSend)(picker, sel_registerName("layer"));
    compat_hide_non_control_sublayers(pickerLayer, nil, ctrlCls, 0);
}

static void compat_avrp_async_cleanup(void *ctx) {
    if (!ctx) return;
    id picker = (id)ctx;
    compat_silence_clear_route_picker(picker);
    objc_release(picker);
}

static void compat_avrp_set_tint_color(id self, SEL _cmd, id color) {
    if (g_orig_avrp_set_tint) {
        ((void (*)(id, SEL, id))g_orig_avrp_set_tint)(self, _cmd, color);
    }
    compat_silence_clear_route_picker(self);
}

static void compat_avrp_did_move_to_window(id self, SEL _cmd) {
    if (g_orig_avrp_did_move_win) {
        ((void (*)(id, SEL))g_orig_avrp_did_move_win)(self, _cmd);
    }
    compat_silence_clear_route_picker(self);
    id win = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("window"));
    if (win) {
        id tint = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("tintColor"));
        if (compat_color_is_clear(tint)) {
            objc_retain(self);
            dispatch_async_f(dispatch_get_main_queue(), (void *)self, compat_avrp_async_cleanup);
        }
    }
}

static void compat_avrp_layout_subviews(id self, SEL _cmd) {
    if (g_orig_avrp_layout) {
        ((void (*)(id, SEL))g_orig_avrp_layout)(self, _cmd);
    }
    compat_silence_clear_route_picker(self);
}

static void compat_avrp_did_add_subview(id self, SEL _cmd, id subview) {
    if (g_orig_avrp_did_add_subview) {
        ((void (*)(id, SEL, id))g_orig_avrp_did_add_subview)(self, _cmd, subview);
    }
    compat_silence_clear_route_picker(self);
}

static void compat_silence_clear_volume_view(id vv, int allowMutateShowsRoute) {
    if (!vv || g_in_mpv_silence) return;
    id tint = ((id (*)(id, SEL))objc_msgSend)(vv, sel_registerName("tintColor"));
    if (!compat_color_is_clear(tint)) return;

    g_in_mpv_silence = 1;
    if (allowMutateShowsRoute) {
        SEL respSel = sel_registerName("respondsToSelector:");
        SEL showsSel = sel_registerName("showsRouteButton");
        SEL setShowsSel = sel_registerName("setShowsRouteButton:");
        if (((signed char (*)(id, SEL, SEL))objc_msgSend)(vv, respSel, showsSel) &&
            ((signed char (*)(id, SEL))objc_msgSend)(vv, showsSel)) {
            if (((signed char (*)(id, SEL, SEL))objc_msgSend)(vv, respSel, setShowsSel)) {
                ((void (*)(id, SEL, signed char))objc_msgSend)(vv, setShowsSel, 0);
            }
        }
    }

    id subviews = ((id (*)(id, SEL))objc_msgSend)(vv, sel_registerName("subviews"));
    if (subviews) {
        id snapshot = ((id (*)(id, SEL))objc_msgSend)(subviews, sel_registerName("copy"));
        if (snapshot) {
            unsigned long cnt = ((unsigned long (*)(id, SEL))objc_msgSend)(snapshot, sel_registerName("count"));
            Class sliderCls = objc_getClass("UISlider");
            SEL isKindSel = sel_registerName("isKindOfClass:");
            SEL isHiddenSel = sel_registerName("isHidden");
            SEL alphaSel = sel_registerName("alpha");
            SEL setHiddenSel = sel_registerName("setHidden:");
            SEL setAlphaSel = sel_registerName("setAlpha:");
            SEL setUserIntSel = sel_registerName("setUserInteractionEnabled:");
            SEL layerSel = sel_registerName("layer");
            SEL setOpacitySel = sel_registerName("setOpacity:");

            for (unsigned long i = 0; i < cnt; i++) {
                id sub = ((id (*)(id, SEL, unsigned long))objc_msgSend)(snapshot, sel_registerName("objectAtIndex:"), i);
                if (!sub) continue;
                if (sliderCls && ((signed char (*)(id, SEL, Class))objc_msgSend)(sub, isKindSel, sliderCls)) {
                    continue;
                }
                signed char hidden = ((signed char (*)(id, SEL))objc_msgSend)(sub, isHiddenSel);
                double alpha = ((double (*)(id, SEL))objc_msgSend)(sub, alphaSel);
                if (!hidden || alpha > 0.001) {
                    ((void (*)(id, SEL, signed char))objc_msgSend)(sub, setHiddenSel, 1);
                    ((void (*)(id, SEL, double))objc_msgSend)(sub, setAlphaSel, 0.0);
                    ((void (*)(id, SEL, signed char))objc_msgSend)(sub, setUserIntSel, 0);
                    id subLayer = ((id (*)(id, SEL))objc_msgSend)(sub, layerSel);
                    if (subLayer) {
                        ((void (*)(id, SEL, signed char))objc_msgSend)(subLayer, setHiddenSel, 1);
                        ((void (*)(id, SEL, float))objc_msgSend)(subLayer, setOpacitySel, 0.0f);
                    }
                }
            }
            objc_release(snapshot);
        }
    }
    g_in_mpv_silence = 0;
}

static void compat_mpv_async_cleanup(void *ctx) {
    if (!ctx) return;
    id vv = (id)ctx;
    compat_silence_clear_volume_view(vv, 1);
    objc_release(vv);
}

static void compat_mpv_set_tint_color(id self, SEL _cmd, id color) {
    if (g_orig_mpv_set_tint) {
        ((void (*)(id, SEL, id))g_orig_mpv_set_tint)(self, _cmd, color);
    }
    compat_silence_clear_volume_view(self, 1);
}

static void compat_mpv_did_move_to_window(id self, SEL _cmd) {
    if (g_orig_mpv_did_move_win) {
        ((void (*)(id, SEL))g_orig_mpv_did_move_win)(self, _cmd);
    }
    compat_silence_clear_volume_view(self, 1);
    id win = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("window"));
    if (win) {
        id tint = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("tintColor"));
        if (compat_color_is_clear(tint)) {
            objc_retain(self);
            dispatch_async_f(dispatch_get_main_queue(), (void *)self, compat_mpv_async_cleanup);
        }
    }
}

static void compat_mpv_layout_subviews(id self, SEL _cmd) {
    if (g_orig_mpv_layout) {
        ((void (*)(id, SEL))g_orig_mpv_layout)(self, _cmd);
    }
    compat_silence_clear_volume_view(self, 0);
}

static void compat_mpv_did_add_subview(id self, SEL _cmd, id subview) {
    if (g_orig_mpv_did_add_subview) {
        ((void (*)(id, SEL, id))g_orig_mpv_did_add_subview)(self, _cmd, subview);
    }
    compat_silence_clear_volume_view(self, 0);
}

static signed char compat_vn_perform_requests(id self, SEL _cmd, id requests, id *error) {
    Class maskReqCls = objc_getClass("VNGenerateForegroundInstanceMaskRequest");
    if (maskReqCls && requests) {
        unsigned long cnt = ((unsigned long (*)(id, SEL))objc_msgSend)(requests, sel_registerName("count"));
        int hasMask = 0;
        for (unsigned long i = 0; i < cnt; i++) {
            id req = ((id (*)(id, SEL, unsigned long))objc_msgSend)(requests, sel_registerName("objectAtIndex:"), i);
            if (((signed char (*)(id, SEL, Class))objc_msgSend)(req, sel_registerName("isKindOfClass:"), maskReqCls)) {
                hasMask = 1;
                break;
            }
        }
        if (hasMask) {
            Class mutArrCls = objc_getClass("NSMutableArray");
            id filtered = ((id (*)(id, SEL, unsigned long))objc_msgSend)((id)mutArrCls, sel_registerName("arrayWithCapacity:"), cnt);
            for (unsigned long i = 0; i < cnt; i++) {
                id req = ((id (*)(id, SEL, unsigned long))objc_msgSend)(requests, sel_registerName("objectAtIndex:"), i);
                if (!((signed char (*)(id, SEL, Class))objc_msgSend)(req, sel_registerName("isKindOfClass:"), maskReqCls)) {
                    ((void (*)(id, SEL, id))objc_msgSend)(filtered, sel_registerName("addObject:"), req);
                }
            }
            unsigned long rem = ((unsigned long (*)(id, SEL))objc_msgSend)(filtered, sel_registerName("count"));
            if (rem == 0) {
                if (error) {
                    Class errCls = objc_getClass("NSError");
                    if (errCls) {
                        *error = ((id (*)(id, SEL, id, long, id))objc_msgSend)(
                            (id)errCls,
                            sel_registerName("errorWithDomain:code:userInfo:"),
                            (id)CFSTR("VNErrorDomain"),
                            9L,
                            nil
                        );
                    }
                }
                return 0;
            }
            if (g_orig_vn_perform_requests) {
                return ((signed char (*)(id, SEL, id, id *))g_orig_vn_perform_requests)(self, _cmd, filtered, error);
            }
            return 0;
        }
    }
    if (g_orig_vn_perform_requests) {
        return ((signed char (*)(id, SEL, id, id *))g_orig_vn_perform_requests)(self, _cmd, requests, error);
    }
    return 0;
}

static int compat_is_translate_prefs_url(id url) {
    if (!url) return 0;
    id absStr = ((id (*)(id, SEL))objc_msgSend)(url, sel_registerName("absoluteString"));
    if (!absStr) return 0;
    const char *cstr = ((const char *(*)(id, SEL))objc_msgSend)(absStr, sel_registerName("UTF8String"));
    if (!cstr) return 0;
    if (strncasecmp(cstr, "app-prefs:root=translate", 24) == 0 ||
        strncasecmp(cstr, "prefs:root=translate", 20) == 0) {
        return 1;
    }
    return 0;
}

static void compat_app_open_url_opts(id self, SEL _cmd, id url, id options, void *completionHandler) {
    if (compat_is_translate_prefs_url(url)) {
        ios16compat_present_translation_settings_alert();
        if (completionHandler) {
            struct compat_block_literal *blk = (struct compat_block_literal *)completionHandler;
            if (blk->invoke) {
                ((void (*)(void *, signed char))blk->invoke)(completionHandler, 1);
            }
        }
        return;
    }
    if (g_orig_app_open_url_opts) {
        ((void (*)(id, SEL, id, id, void *))g_orig_app_open_url_opts)(self, _cmd, url, options, completionHandler);
    }
}

static signed char compat_app_open_url(id self, SEL _cmd, id url) {
    if (compat_is_translate_prefs_url(url)) {
        ios16compat_present_translation_settings_alert();
        return 1;
    }
    if (g_orig_app_open_url) {
        return ((signed char (*)(id, SEL, id))g_orig_app_open_url)(self, _cmd, url);
    }
    return 0;
}

// ---- iOS 17/18 新增方法的等效实现 ----
#define MSGC(R, ...) ((R(*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

// 返回自定义界面属性中发生变化的部分；iOS 16 没有自定义界面属性，结果恒为空
static id compat_tc_changed_traits(id self, SEL _cmd, id other) {
    return MSGC(id)((id)objc_getClass("NSSet"), sel_registerName("set"));
}
static id compat_tc_replacing(id self, SEL _cmd, id value, id trait) { return self; }

static id compat_attachment_string(id self, SEL _cmd, id attachment, id attributes) {
    id s = MSGC(id, id)((id)objc_getClass("NSAttributedString"), sel_registerName("attributedStringWithAttachment:"), attachment);
    if (!attributes) return s;
    typedef struct { unsigned long at, len; } range_t;
    id m = objc_autorelease(MSGC(id)(s, sel_registerName("mutableCopy")));
    range_t r = {0, MSGC(unsigned long)(m, sel_registerName("length"))};
    MSGC(void, id, range_t)(m, sel_registerName("addAttributes:range:"), attributes, r);
    return m;
}

static id compat_impact_for_view(id self, SEL _cmd, long style, id view) {
    return objc_autorelease(MSGC(id, long)(MSGC(id)(self, sel_registerName("alloc")), sel_registerName("initWithStyle:"), style));
}
static id compat_feedback_for_view(id self, SEL _cmd, id view) {
    return objc_autorelease(MSGC(id)(MSGC(id)(self, sel_registerName("alloc")), sel_registerName("init")));
}

// 按“感知时长 + 回弹”换算弹簧参数（质量为 1）
static void compat_spring_params(double duration, double bounce, double *stiffness, double *damping) {
    double w = 2 * 3.14159265358979323846 / (duration > 0.001 ? duration : 0.001);
    if (bounce > 1) bounce = 1;
    if (bounce < -0.99) bounce = -0.99;
    *stiffness = w * w;
    *damping = 2 * w * (bounce >= 0 ? 1 - bounce : 1 / (1 + bounce));
}
typedef struct { double dx, dy; } compat_vector;
static id compat_spring_timing_init_v(id self, SEL _cmd, double duration, double bounce, compat_vector velocity) {
    double k, c;
    compat_spring_params(duration, bounce, &k, &c);
    return MSGC(id, double, double, double, compat_vector)(self, sel_registerName("initWithMass:stiffness:damping:initialVelocity:"), 1.0, k, c, velocity);
}
static id compat_spring_timing_init(id self, SEL _cmd, double duration, double bounce) {
    return compat_spring_timing_init_v(self, _cmd, duration, bounce, (compat_vector){0, 0});
}
static id compat_ca_spring_init(id self, SEL _cmd, double duration, double bounce) {
    double k, c;
    compat_spring_params(duration, bounce, &k, &c);
    self = MSGC(id)(self, sel_registerName("init"));
    MSGC(void, double)(self, sel_registerName("setMass:"), 1.0);
    MSGC(void, double)(self, sel_registerName("setStiffness:"), k);
    MSGC(void, double)(self, sel_registerName("setDamping:"), c);
    MSGC(void, double)(self, sel_registerName("setDuration:"), MSGC(double)(self, sel_registerName("settlingDuration")));
    return self;
}

static signed char compat_tab_bar_hidden(id self, SEL _cmd) {
    return MSGC(signed char)(MSGC(id)(self, sel_registerName("tabBar")), sel_registerName("isHidden"));
}
static void compat_set_tab_bar_hidden_animated(id self, SEL _cmd, signed char hidden, signed char animated) {
    MSGC(void, signed char)(MSGC(id)(self, sel_registerName("tabBar")), sel_registerName("setHidden:"), hidden);
}
static void compat_set_tab_bar_hidden(id self, SEL _cmd, signed char hidden) { compat_set_tab_bar_hidden_animated(self, _cmd, hidden, 0); }

// 自定义协议回调可直接转给旧接口；https 回调在 iOS 16 上没有对应能力，网页仍会打开但不会自动返回
static id compat_web_auth_init(id self, SEL _cmd, id url, id callback, id completion) {
    id scheme = callback ? MSGC(id)(callback, sel_registerName("compatScheme")) : (id)0;
    if (callback && !scheme) ios16compat_note("web sign-in uses an https callback, unsupported on this system");
    return MSGC(id, id, id, id)(self, sel_registerName("initWithURL:callbackURLScheme:completionHandler:"), url, scheme, completion);
}

static id compat_web_store_for_identifier(id self, SEL _cmd, id identifier) {
    return MSGC(id)(self, sel_registerName("nonPersistentDataStore"));
}

static id compat_remove_web_store(id self, SEL _cmd, id identifier, void *completion) {
    struct compat_block_literal *blk = (struct compat_block_literal *)completion;
    if (blk && blk->invoke) ((void (*)(void *, id))blk->invoke)(blk, (id)0);
    return (id)0;
}

// 滚动视图（iOS 17.4）
static signed char compat_scroll_animating(id self, SEL _cmd) {
    SEL s = sel_registerName("_isAnimatingScroll");
    return class_respondsToSelector(object_getClass(self), s) ? MSGC(signed char)(self, s) : 0;
}
static void compat_scroll_stop(id self, SEL _cmd) {
    compat_vector at = MSGC(compat_vector)(self, sel_registerName("contentOffset"));
    MSGC(void, compat_vector, signed char)(self, sel_registerName("setContentOffset:animated:"), at, 0);
}

// 相机画面角度（iOS 17）换算为旧的方向：0 横屏右、90 竖屏、180 横屏左、270 倒置
static signed char compat_angle_supported(id self, SEL _cmd, double angle) {
    return (angle == 0 || angle == 90 || angle == 180 || angle == 270)
        && MSGC(signed char)(self, sel_registerName("isVideoOrientationSupported"));
}
static double compat_angle_get(id self, SEL _cmd) {
    switch (MSGC(long)(self, sel_registerName("videoOrientation"))) {
        case 1: return 90;
        case 2: return 270;
        case 4: return 180;
        default: return 0;
    }
}
static void compat_angle_set(id self, SEL _cmd, double angle) {
    if (!compat_angle_supported(self, _cmd, angle)) return;
    long o = angle == 90 ? 1 : angle == 270 ? 2 : angle == 180 ? 4 : 3;
    MSGC(void, long)(self, sel_registerName("setVideoOrientation:"), o);
}

// 日历、提醒事项授权（iOS 17 拆分为多种，旧系统只有一种）
static void compat_request_events(id self, SEL _cmd, id completion) {
    MSGC(void, unsigned long, id)(self, sel_registerName("requestAccessToEntityType:completion:"), 0, completion);
}
static void compat_request_reminders(id self, SEL _cmd, id completion) {
    MSGC(void, unsigned long, id)(self, sel_registerName("requestAccessToEntityType:completion:"), 1, completion);
}

static signed char compat_zoom_animating(id self, SEL _cmd) {
    return MSGC(signed char)(self, sel_registerName("isZoomBouncing"));
}
static void compat_perform_primary(id self, SEL _cmd) {
    MSGC(void, unsigned long)(self, sel_registerName("sendActionsForControlEvents:"), 1UL << 13);
}
static id compat_pencil_init(id self, SEL _cmd, id delegate) {
    self = MSGC(id)(self, sel_registerName("init"));
    MSGC(void, id)(self, sel_registerName("setDelegate:"), delegate);
    return self;
}
static long compat_js_int64(id self, SEL _cmd) {
    double v = MSGC(double)(self, sel_registerName("toDouble"));
    return v != v || v >= 9.2e18 || v <= -9.2e18 ? 0 : (long)v;
}
typedef struct { double a, b, c, d, tx, ty; } compat_transform;
static compat_transform compat_identity(id self, SEL _cmd) { return (compat_transform){1, 0, 0, 1, 0, 0}; }

// iOS 17 UITraitCollection 按特征类取值：-valueForCGFloatTrait: / -valueForNSIntegerTrait: / -objectForTrait:
// 系统特征按类名对应到 iOS 16 已有属性；App 自定义特征取其 +defaultValue
static const char *compat_trait_prop(Class trait) {
    static const char *map[][2] = {
        {"UITraitDisplayScale", "displayScale"}, {"UITraitUserInterfaceStyle", "userInterfaceStyle"},
        {"UITraitHorizontalSizeClass", "horizontalSizeClass"}, {"UITraitVerticalSizeClass", "verticalSizeClass"},
        {"UITraitUserInterfaceIdiom", "userInterfaceIdiom"}, {"UITraitLayoutDirection", "layoutDirection"},
        {"UITraitDisplayGamut", "displayGamut"}, {"UITraitAccessibilityContrast", "accessibilityContrast"},
        {"UITraitUserInterfaceLevel", "userInterfaceLevel"}, {"UITraitLegibilityWeight", "legibilityWeight"},
        {"UITraitActiveAppearance", "activeAppearance"}, {"UITraitPreferredContentSizeCategory", "preferredContentSizeCategory"},
        {"UITraitToolbarItemPresentationSize", "toolbarItemPresentationSize"}, {"UITraitImageDynamicRange", "imageDynamicRange"},
        {"UITraitTypesettingLanguage", "typesettingLanguage"}, {"UITraitSceneCaptureState", "sceneCaptureState"},
    };
    const char *n = trait ? class_getName(trait) : NULL;
    if (!n) return NULL;
    for (size_t i = 0; i < sizeof map / sizeof map[0]; i++)
        if (strcmp(n, map[i][0]) == 0) return map[i][1];
    return NULL;
}
static int compat_trait_can(id obj, const char *sel) {
    return obj && sel && class_respondsToSelector(object_getClass(obj), sel_registerName(sel));
}
static double compat_tc_cgfloat(id self, SEL _cmd, Class trait) {
    const char *p = compat_trait_prop(trait);
    if (compat_trait_can(self, p)) return ((double (*)(id, SEL))objc_msgSend)(self, sel_registerName(p));
    if (compat_trait_can((id)trait, "defaultValue")) return ((double (*)(id, SEL))objc_msgSend)((id)trait, sel_registerName("defaultValue"));
    return 0;
}
static long compat_tc_integer(id self, SEL _cmd, Class trait) {
    const char *p = compat_trait_prop(trait);
    if (compat_trait_can(self, p)) return ((long (*)(id, SEL))objc_msgSend)(self, sel_registerName(p));
    if (compat_trait_can((id)trait, "defaultValue")) return ((long (*)(id, SEL))objc_msgSend)((id)trait, sel_registerName("defaultValue"));
    return 0;
}
static id compat_tc_object(id self, SEL _cmd, Class trait) {
    const char *p = compat_trait_prop(trait);
    if (compat_trait_can(self, p) && strcmp(p, "preferredContentSizeCategory") == 0)
        return ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName(p));
    if (compat_trait_can((id)trait, "defaultValue")) return ((id (*)(id, SEL))objc_msgSend)((id)trait, sel_registerName("defaultValue"));
    return nil;
}

static void compat_install_ios17_methods(void) {
    Class c;
// 系统已有（含父类、私有实现）时不覆盖
#define ADD(name, imp, types) do { SEL s_ = sel_registerName(name); \
        if (!class_respondsToSelector(c, s_)) class_addMethod(c, s_, (IMP)(imp), types); } while (0)
    // iOS 16.6+：通行密钥凭证的 attachment（0 = 本机 platform，1 = 外接安全钥匙 crossPlatform）
    if ((c = objc_getClass("ASAuthorizationPlatformPublicKeyCredentialAssertion"))) ADD("attachment", compat_ret_long_0, "q@:");
    if ((c = objc_getClass("ASAuthorizationPlatformPublicKeyCredentialRegistration"))) ADD("attachment", compat_ret_long_0, "q@:");
    if ((c = objc_getClass("ASAuthorizationSecurityKeyPublicKeyCredentialAssertion"))) ADD("attachment", compat_ret_long_1, "q@:");
    if ((c = objc_getClass("ASAuthorizationSecurityKeyPublicKeyCredentialRegistration"))) ADD("attachment", compat_ret_long_1, "q@:");
    if ((c = objc_getClass("UITraitCollection"))) {
        ADD("changedTraitsFromTraitCollection:", compat_tc_changed_traits, "@@:@");
        ADD("traitCollectionByReplacingObject:forTrait:", compat_tc_replacing, "@@:@@");
        ADD("valueForCGFloatTrait:", compat_tc_cgfloat, "d@:#");
        ADD("valueForNSIntegerTrait:", compat_tc_integer, "q@:#");
        ADD("objectForTrait:", compat_tc_object, "@@:#");
    }
    if ((c = objc_getClass("NSAttributedString"))) {
        c = object_getClass((id)c);
        ADD("attributedStringWithAttachment:attributes:", compat_attachment_string, "@@:@@");
    }
    if ((c = objc_getClass("UIImpactFeedbackGenerator"))) {
        c = object_getClass((id)c);
        ADD("feedbackGeneratorWithStyle:forView:", compat_impact_for_view, "@@:q@");
    }
    if ((c = objc_getClass("UIFeedbackGenerator"))) {
        c = object_getClass((id)c);
        ADD("feedbackGeneratorForView:", compat_feedback_for_view, "@@:@");
    }
    if ((c = objc_getClass("UISpringTimingParameters"))) {
        ADD("initWithDuration:bounce:", compat_spring_timing_init, "@@:dd");
        ADD("initWithDuration:bounce:initialVelocity:", compat_spring_timing_init_v, "@@:dd{CGVector=dd}");
        ADD("initWithPerceptualDuration:bounce:", compat_spring_timing_init, "@@:dd");
    }
    if ((c = objc_getClass("CASpringAnimation"))) ADD("initWithPerceptualDuration:bounce:", compat_ca_spring_init, "@@:dd");
    if ((c = objc_getClass("UITabBarController"))) {
        ADD("isTabBarHidden", compat_tab_bar_hidden, "c@:");
        ADD("setTabBarHidden:", compat_set_tab_bar_hidden, "v@:c");
        ADD("setTabBarHidden:animated:", compat_set_tab_bar_hidden_animated, "v@:cc");
    }
    if ((c = objc_getClass("UINavigationController"))) ADD("interactiveContentPopGestureRecognizer", compat_ret_nil, "@@:");
    if ((c = objc_getClass("ASWebAuthenticationSession"))) ADD("initWithURL:callback:completionHandler:", compat_web_auth_init, "@@:@@@?");
    if ((c = objc_getClass("WKWebsiteDataStore"))) {
        c = object_getClass((id)c);
        ADD("dataStoreForIdentifier:", compat_web_store_for_identifier, "@@:@");
        ADD("removeDataStoreForIdentifier:completionHandler:", compat_remove_web_store, "v@:@@?");
    }
    if ((c = objc_getClass("UIScrollView"))) {
        ADD("isScrollAnimating", compat_scroll_animating, "c@:");
        ADD("stopScrollingAndZooming", compat_scroll_stop, "v@:");
        ADD("isZoomAnimating", compat_zoom_animating, "c@:");
        ADD("bouncesHorizontally", compat_ret_yes, "c@:");
        ADD("setBouncesHorizontally:", compat_noop_bool, "v@:c");
        ADD("bouncesVertically", compat_ret_yes, "c@:");
        ADD("setBouncesVertically:", compat_noop_bool, "v@:c");
        ADD("transfersHorizontalScrollingToParent", compat_ret_yes, "c@:");
        ADD("setTransfersHorizontalScrollingToParent:", compat_noop_bool, "v@:c");
        ADD("transfersVerticalScrollingToParent", compat_ret_yes, "c@:");
        ADD("setTransfersVerticalScrollingToParent:", compat_noop_bool, "v@:c");
    }
    if ((c = objc_getClass("AVCaptureConnection"))) {
        ADD("isVideoRotationAngleSupported:", compat_angle_supported, "c@:d");
        ADD("videoRotationAngle", compat_angle_get, "d@:");
        ADD("setVideoRotationAngle:", compat_angle_set, "v@:d");
    }
    if ((c = objc_getClass("AVCapturePhotoOutput"))) {
        ADD("isResponsiveCaptureSupported", compat_ret_no, "c@:");
        ADD("isResponsiveCaptureEnabled", compat_ret_no, "c@:");
        ADD("setResponsiveCaptureEnabled:", compat_noop_bool, "v@:c");
        ADD("isZeroShutterLagSupported", compat_ret_no, "c@:");
        ADD("setZeroShutterLagEnabled:", compat_noop_bool, "v@:c");
        ADD("isFastCapturePrioritizationSupported", compat_ret_no, "c@:");
        ADD("setFastCapturePrioritizationEnabled:", compat_noop_bool, "v@:c");
    }
    if ((c = objc_getClass("EKEventStore"))) {
        ADD("requestFullAccessToEventsWithCompletion:", compat_request_events, "v@:@?");
        ADD("requestWriteOnlyAccessToEventsWithCompletion:", compat_request_events, "v@:@?");
        ADD("requestFullAccessToRemindersWithCompletion:", compat_request_reminders, "v@:@?");
    }
    if ((c = objc_getClass("NSObject"))) {
        ADD("setAccessibilityFrameBlock:", compat_noop_1, "v@:@?");
        ADD("setAccessibilityHeaderElementsBlock:", compat_noop_1, "v@:@?");
    }
    // 仅需安全默认值的新增方法
    if ((c = objc_getClass("UIControl"))) {
        ADD("performPrimaryAction", compat_perform_primary, "v@:");
    }
    if ((c = objc_getClass("UITextView"))) {
        ADD("borderStyle", compat_ret_long_0, "q@:");
        ADD("setBorderStyle:", compat_noop_long, "v@:q");
    }
    if ((c = objc_getClass("UIMenuElement"))) {
        ADD("selectedImage", compat_ret_nil, "@@:");
        ADD("setSelectedImage:", compat_noop_1, "v@:@");
    }
    if ((c = objc_getClass("UIPageControl"))) {
        ADD("progress", compat_ret_nil, "@@:");
        ADD("setProgress:", compat_noop_1, "v@:@");
    }
    if ((c = objc_getClass("UIPencilInteraction"))) {
        ADD("initWithDelegate:", compat_pencil_init, "@@:@");
    }
    if ((c = objc_getClass("UITabBarController"))) {
        ADD("mode", compat_ret_long_0, "q@:");
        ADD("setMode:", compat_noop_long, "v@:q");
    }
    if ((c = objc_getClass("UIImageConfiguration"))) {
        ADD("locale", compat_ret_nil, "@@:");
    }
    if ((c = objc_getClass("UITextSelectionRect"))) {
        ADD("transform", compat_identity, "{CGAffineTransform=dddddd}@:");
    }
    if ((c = objc_getClass("UIAccessibilityCustomAction"))) {
        ADD("category", compat_ret_nil, "@@:");
        ADD("setCategory:", compat_noop_1, "v@:@");
    }
    if ((c = objc_getClass("AVAudioSession"))) {
        ADD("renderingMode", compat_ret_long_0, "q@:");
    }
    if ((c = objc_getClass("AVAudioFile"))) {
        ADD("close", compat_noop_0, "v@:");
    }
    if ((c = objc_getClass("AVContentKey"))) {
        ADD("revoke", compat_noop_0, "v@:");
    }
    if ((c = objc_getClass("PHPickerConfiguration"))) {
        ADD("mode", compat_ret_long_0, "q@:");
        ADD("setMode:", compat_noop_long, "v@:q");
    }
    if ((c = objc_getClass("MKMapItem"))) {
        ADD("identifier", compat_ret_nil, "@@:");
    }
    if ((c = objc_getClass("WKWebsiteDataStore"))) {
        ADD("identifier", compat_ret_nil, "@@:");
    }
    if ((c = objc_getClass("WKNavigationAction"))) {
        ADD("modifierFlags", compat_ret_long_0, "q@:");
    }
    if ((c = objc_getClass("MXCrashDiagnostic"))) {
        ADD("exceptionReason", compat_ret_nil, "@@:");
    }
    if ((c = objc_getClass("MXDiagnostic"))) {
        ADD("signpostData", compat_ret_nil, "@@:");
    }
    if ((c = objc_getClass("MXMetaData"))) {
        ADD("isTestFlightApp", compat_ret_no, "c@:");
        ADD("lowPowerModeEnabled", compat_ret_no, "c@:");
    }
    if ((c = objc_getClass("PHPickerConfiguration"))) {
        ADD("disabledCapabilities", compat_ret_long_0, "Q@:");
        ADD("setDisabledCapabilities:", compat_noop_long, "v@:Q");
        ADD("edgesWithoutContentMargins", compat_ret_long_0, "Q@:");
        ADD("setEdgesWithoutContentMargins:", compat_noop_long, "v@:Q");
    }
    if ((c = objc_getClass("NSObject"))) ADD("setAccessibilityCustomContentBlock:", compat_noop_1, "v@:@?");
    if ((c = objc_getClass("UIListContentImageProperties"))) {
        ADD("strokeColor", compat_ret_nil, "@@:");
        ADD("setStrokeColor:", compat_noop_1, "v@:@");
        ADD("strokeWidth", compat_ret_double_0, "d@:");
        ADD("setStrokeWidth:", compat_noop_double, "v@:d");
    }
    if ((c = objc_getClass("Compat_AVCaptureEventInteraction"))) {
        Protocol *ip = objc_getProtocol("UIInteraction");
        if (ip) class_addProtocol(c, ip);
        ADD("initWithEventHandler:", compat_ret_self_1, "@@:@?");
        ADD("initWithPrimaryEventHandler:secondaryEventHandler:", compat_ret_self_2, "@@:@?@?");
        ADD("isEnabled", compat_ret_no, "c@:");
        ADD("setEnabled:", compat_noop_bool, "v@:c");
        ADD("view", compat_ret_nil, "@@:");
        ADD("willMoveToView:", compat_noop_1, "v@:@");
        ADD("didMoveToView:", compat_noop_1, "v@:@");
    }
    if ((c = objc_getClass("JSValue"))) ADD("toInt64", compat_js_int64, "q@:");
#undef ADD
}

static void compat_install_objc_selectors(void) {
    compat_install_ios17_methods();
    Class tcCls = objc_getClass("UITraitCollection");
    if (tcCls) {
        class_addMethod(tcCls, sel_registerName("sceneCaptureState"), (IMP)compat_ret_long_1, "q@:");
        class_addMethod(tcCls, sel_registerName("imageDynamicRange"), (IMP)compat_ret_long_1, "q@:");
        class_addMethod(object_getClass((id)tcCls), sel_registerName("traitCollectionWithImageDynamicRange:"), (IMP)compat_tc_with_dynamic_range, "@@:q");
        class_addMethod(object_getClass((id)tcCls), sel_registerName("traitCollectionWithTraits:"), (IMP)compat_tc_with_traits, "@@:@?");
        class_addMethod(tcCls, sel_registerName("traitCollectionByModifyingTraits:"), (IMP)compat_tc_by_modifying_traits, "@@:@?");
    }
    Class imgCls = objc_getClass("UIImage");
    if (imgCls) {
        class_addMethod(imgCls, sel_registerName("isHighDynamicRange"), (IMP)compat_ret_no, "c@:");
    }
    Class imgViewCls = objc_getClass("UIImageView");
    if (imgViewCls) {
        class_addMethod(imgViewCls, sel_registerName("preferredImageDynamicRange"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(imgViewCls, sel_registerName("setPreferredImageDynamicRange:"), (IMP)compat_noop_long, "v@:q");
        class_addMethod(imgViewCls, sel_registerName("effectiveImageDynamicRange"), (IMP)compat_ret_long_1, "q@:");
    }
    Class vcCls = objc_getClass("UIViewController");
    if (vcCls) {
        class_addMethod(vcCls, sel_registerName("viewIsAppearing:"), (IMP)compat_noop_bool, "v@:c");
        class_addMethod(vcCls, sel_registerName("updateTraitsIfNeeded"), (IMP)compat_noop_0, "v@:");
        class_addMethod(vcCls, sel_registerName("unregisterForTraitChanges:"), (IMP)compat_noop_1, "v@:@");
        class_addMethod(vcCls, sel_registerName("setNeedsUpdateContentUnavailableConfiguration"), (IMP)compat_noop_0, "v@:");
        class_addMethod(vcCls, sel_registerName("updateContentUnavailableConfigurationUsingState:"), (IMP)compat_noop_1, "v@:@");
        class_addMethod(vcCls, sel_registerName("preferredTransition"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(vcCls, sel_registerName("setPreferredTransition:"), (IMP)compat_noop_1, "v@:@");
    }
    Class viewCls = objc_getClass("UIView");
    if (viewCls) {
        class_addMethod(viewCls, sel_registerName("updateTraitsIfNeeded"), (IMP)compat_noop_0, "v@:");
        class_addMethod(viewCls, sel_registerName("unregisterForTraitChanges:"), (IMP)compat_noop_1, "v@:@");
    }
    Class presCls = objc_getClass("UIPresentationController");
    if (presCls) {
        class_addMethod(presCls, sel_registerName("updateTraitsIfNeeded"), (IMP)compat_noop_0, "v@:");
        class_addMethod(presCls, sel_registerName("unregisterForTraitChanges:"), (IMP)compat_noop_1, "v@:@");
    }
    Class layerCls = objc_getClass("CALayer");
    if (layerCls) {
        class_addMethod(layerCls, sel_registerName("preferredDynamicRange"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(layerCls, sel_registerName("setPreferredDynamicRange:"), (IMP)compat_noop_1, "v@:@");
    }
    Class klgCls = objc_getClass("UIKeyboardLayoutGuide");
    if (klgCls) {
        class_addMethod(klgCls, sel_registerName("usesBottomSafeArea"), (IMP)compat_ret_yes, "c@:");
        class_addMethod(klgCls, sel_registerName("setUsesBottomSafeArea:"), (IMP)compat_noop_bool, "v@:c");
        class_addMethod(klgCls, sel_registerName("keyboardDismissPadding"), (IMP)compat_ret_double_0, "d@:");
        class_addMethod(klgCls, sel_registerName("setKeyboardDismissPadding:"), (IMP)compat_noop_double, "v@:d");
    }
    Class svCls = objc_getClass("UIScrollView");
    if (svCls) {
        class_addMethod(svCls, sel_registerName("topEdgeEffect"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(svCls, sel_registerName("bottomEdgeEffect"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(svCls, sel_registerName("leftEdgeEffect"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(svCls, sel_registerName("rightEdgeEffect"), (IMP)compat_ret_nil, "@@:");
    }
    Class sbdlCls = objc_getClass("AVSampleBufferDisplayLayer");
    if (!sbdlCls) {
        dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY);
        sbdlCls = objc_getClass("AVSampleBufferDisplayLayer");
    }
    if (sbdlCls) {
        class_addMethod(sbdlCls, sel_registerName("sampleBufferRenderer"), (IMP)compat_ret_self, "@@:");
        class_addMethod(sbdlCls, sel_registerName("copyDisplayedPixelBuffer"), (IMP)compat_ret_null_ptr, "^v@:");
        class_addMethod(sbdlCls, sel_registerName("flushWithRemovalOfDisplayedImage:completionHandler:"), (IMP)compat_sbdl_flush_with_removal, "v@:c@?");
        class_addMethod(sbdlCls, sel_registerName("expectMinimumUpcomingSampleBufferPresentationTime:"), (IMP)compat_noop_cmtime, "v@:{?=qiIq}");
        class_addMethod(sbdlCls, sel_registerName("resetUpcomingSampleBufferPresentationTimeExpectations"), (IMP)compat_noop_0, "v@:");
        class_addMethod(sbdlCls, sel_registerName("loadVideoPerformanceMetricsWithCompletionHandler:"), (IMP)compat_sbdl_load_perf_metrics, "v@:@?");
        class_addMethod(sbdlCls, sel_registerName("isReadyForDisplay"), (IMP)compat_ret_yes, "c@:");
    }
    Class sbarCls = objc_getClass("AVSampleBufferAudioRenderer");
    if (sbarCls) {
        class_addMethod(sbarCls, sel_registerName("expectMinimumUpcomingSampleBufferPresentationTime:"), (IMP)compat_noop_cmtime, "v@:{?=qiIq}");
        class_addMethod(sbarCls, sel_registerName("resetUpcomingSampleBufferPresentationTimeExpectations"), (IMP)compat_noop_0, "v@:");
    }
    Class edrCls = objc_getClass("CAEDRMetadata");
    if (edrCls) {
        class_addMethod(object_getClass((id)edrCls), sel_registerName("HLGMetadataWithAmbientViewingEnvironment:"), (IMP)compat_edr_hlg_ambient, "@@:@");
    }
    // 文本输入控件的 iOS 17/18 设置项：系统没有对应功能，读取返回默认值，设置不生效
    const char *textClasses[] = {"UITextView", "UITextField"};
    for (int i = 0; i < 2; i++) {
        Class c = objc_getClass(textClasses[i]);
        if (!c) continue;
        class_addMethod(c, sel_registerName("writingToolsBehavior"), (IMP)compat_ret_long_minus1, "q@:");
        class_addMethod(c, sel_registerName("setWritingToolsBehavior:"), (IMP)compat_noop_long, "v@:q");
        class_addMethod(c, sel_registerName("allowedWritingToolsResultOptions"), (IMP)compat_ret_long_0, "Q@:");
        class_addMethod(c, sel_registerName("setAllowedWritingToolsResultOptions:"), (IMP)compat_noop_long, "v@:Q");
        class_addMethod(c, sel_registerName("isWritingToolsActive"), (IMP)compat_ret_no, "c@:");
        class_addMethod(c, sel_registerName("inlinePredictionType"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(c, sel_registerName("setInlinePredictionType:"), (IMP)compat_noop_long, "v@:q");
        class_addMethod(c, sel_registerName("mathExpressionCompletionType"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(c, sel_registerName("setMathExpressionCompletionType:"), (IMP)compat_noop_long, "v@:q");
        class_addMethod(c, sel_registerName("supportsAdaptiveImageGlyph"), (IMP)compat_ret_no, "c@:");
        class_addMethod(c, sel_registerName("setSupportsAdaptiveImageGlyph:"), (IMP)compat_noop_bool, "v@:c");
    }
    Class wsCls = objc_getClass("UIWindowScene");
    if (wsCls) {
        class_addMethod(wsCls, sel_registerName("isInteractivelyResizing"), (IMP)compat_ret_no, "c@:");
    }
    Class appCls = objc_getClass("UIApplication");
    if (appCls) {
        Method m1 = class_getInstanceMethod(appCls, sel_registerName("openURL:options:completionHandler:"));
        if (m1 && !g_orig_app_open_url_opts) {
            g_orig_app_open_url_opts = method_setImplementation(m1, (IMP)compat_app_open_url_opts);
        }
        Method m2 = class_getInstanceMethod(appCls, sel_registerName("openURL:"));
        if (m2 && !g_orig_app_open_url) {
            g_orig_app_open_url = method_setImplementation(m2, (IMP)compat_app_open_url);
        }
    }
    Class vnCls = objc_getClass("VNImageRequestHandler");
    if (vnCls) {
        Method mvn = class_getInstanceMethod(vnCls, sel_registerName("performRequests:error:"));
        if (mvn && !g_orig_vn_perform_requests) {
            g_orig_vn_perform_requests = method_setImplementation(mvn, (IMP)compat_vn_perform_requests);
        }
    }
    Class avrpCls = objc_getClass("AVRoutePickerView");
    if (avrpCls) {
        if (!g_orig_avrp_set_tint) {
            g_orig_avrp_set_tint = compat_swizzle_class_only(
                avrpCls, sel_registerName("setTintColor:"), (IMP)compat_avrp_set_tint_color, "v@:@"
            );
        }
        if (!g_orig_avrp_did_move_win) {
            g_orig_avrp_did_move_win = compat_swizzle_class_only(
                avrpCls, sel_registerName("didMoveToWindow"), (IMP)compat_avrp_did_move_to_window, "v@:"
            );
        }
        if (!g_orig_avrp_layout) {
            g_orig_avrp_layout = compat_swizzle_class_only(
                avrpCls, sel_registerName("layoutSubviews"), (IMP)compat_avrp_layout_subviews, "v@:"
            );
        }
        if (!g_orig_avrp_did_add_subview) {
            g_orig_avrp_did_add_subview = compat_swizzle_class_only(
                avrpCls, sel_registerName("didAddSubview:"), (IMP)compat_avrp_did_add_subview, "v@:@"
            );
        }
    }
    Class mpvCls = objc_getClass("MPVolumeView");
    if (mpvCls) {
        if (!g_orig_mpv_set_tint) {
            g_orig_mpv_set_tint = compat_swizzle_class_only(
                mpvCls, sel_registerName("setTintColor:"), (IMP)compat_mpv_set_tint_color, "v@:@"
            );
        }
        if (!g_orig_mpv_did_move_win) {
            g_orig_mpv_did_move_win = compat_swizzle_class_only(
                mpvCls, sel_registerName("didMoveToWindow"), (IMP)compat_mpv_did_move_to_window, "v@:"
            );
        }
        if (!g_orig_mpv_layout) {
            g_orig_mpv_layout = compat_swizzle_class_only(
                mpvCls, sel_registerName("layoutSubviews"), (IMP)compat_mpv_layout_subviews, "v@:"
            );
        }
        if (!g_orig_mpv_did_add_subview) {
            g_orig_mpv_did_add_subview = compat_swizzle_class_only(
                mpvCls, sel_registerName("didAddSubview:"), (IMP)compat_mpv_did_add_subview, "v@:@"
            );
        }
    }
}

// iOS 16.0 (20A362) 缺失的 CoreMedia 常量（头文件标 ios(16.0)，实际 16.1 起导出）
// 编译期初始化为原生字符串值，确保任意时机读取均有效；
// 运行在 iOS 16.1+ 时在构造函数内自动更新为 CoreMedia 原生指针。
__attribute__((used, visibility("default")))
CFStringRef kCMSampleAttachmentKey_HDR10PlusPerFrameData = CFSTR("HDR10PlusPerFrameData");

// AVFoundation 的 AVURLAssetOverrideMIMETypeKey (iOS 17+)。
// iOS 16 上用作用相同的旧键名，使指定的 MIME 类型仍然生效。
__attribute__((used, visibility("default")))
CFStringRef AVURLAssetOverrideMIMETypeKey = CFSTR("AVURLAssetOutOfBandMIMETypeKey");

__attribute__((constructor))
static void compat_init_swift_metadata(void) {
    compat_install_objc_selectors();

    void *cm_handle = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_LAZY | RTLD_NOLOAD);
    if (!cm_handle) {
        cm_handle = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_LAZY);
    }
    if (cm_handle) {
        CFStringRef *native_hdr10plus = (CFStringRef *)dlsym(cm_handle, "kCMSampleAttachmentKey_HDR10PlusPerFrameData");
        if (native_hdr10plus && *native_hdr10plus) {
            kCMSampleAttachmentKey_HDR10PlusPerFrameData = *native_hdr10plus;
        }
    }
    const void *anyobj_meta = (const void *)(_compat_anyobject_fullmeta + 8);
    g_anyobject_meta = anyobj_meta;
    g_array_anyobject_meta = _compat_array_ma(0, anyobj_meta).metadata;
    g_carray_anyobject_meta = _compat_carray_ma(0, anyobj_meta).metadata;
    g_arraybuf_anyobject_meta = _compat_arraybuf_ma(0, anyobj_meta).metadata;

    const void *wt = swift_getWitnessTable(&_compat_gge_mc, &_compat_gge_meta, NULL);
    if (wt) {
        memcpy(_compat_gge_wp_storage, wt, sizeof(_compat_gge_wp_storage));
    }
    {
        const void *smd = _compat_sector_ma(0).metadata;
        const void *swt = smd ? swift_getWitnessTable(&_compat_sector_mc, smd, NULL) : NULL;
        compat_copy_wt(_compat_sector_wp_storage, swt, &_compat_chartcontent_mp);
    }
    compat_copy_wt(_compat_tabbaronly_wp_storage, ios16compat_tabbaronly_witness_table(), &_compat_tabviewstyle_mp);
    const void *cuc_wt = ios16compat_cuc_witness_table();
    if (cuc_wt) {
        memcpy(_compat_cuc_wp_storage, cuc_wt, sizeof(_compat_cuc_wp_storage));
    }
    ios16compat_prewarm_dblanim_wt();
    const void *awt = swift_getWitnessTable(&_compat_dblanim_mc, &_compat_dblanim_meta, NULL);
    if (awt) {
        memcpy(g_cgfloat_animatable_wt, awt, sizeof(g_cgfloat_animatable_wt));
        g_cgfloat_animatable_wt[0] = (void *)&_compat_cgfloat_anim_mc;
        memcpy(g_double_animatable_wt, awt, sizeof(g_double_animatable_wt));
        g_double_animatable_wt[0] = (void *)&_compat_double_anim_mc;
    }
    const void *nir_wt = ios16compat_prewarm_never_intent_result_wt();
    if (nir_wt) {
        memcpy(g_never_intent_result_wt, nir_wt, sizeof(g_never_intent_result_wt));
        g_never_intent_result_wt[0] = (void *)&_compat_never_intent_result_mc;
    }
}

// ---------------------------------------------------------------- libc++
// iOS 17+ libc++ std::__1::to_chars(char* first, char* last, double value)
typedef struct {
    char *ptr;
    int ec; // std::errc (0 = success, 84 = EOVERFLOW / value_too_large on Darwin)
} compat_to_chars_result_t;

compat_to_chars_result_t compat_to_chars_double(char *first, char *last, double value)
    __asm__("__ZNSt3__18to_charsEPcS0_d");
compat_to_chars_result_t compat_to_chars_double(char *first, char *last, double value) {
    char buf[64];
    int n = snprintf(buf, sizeof(buf), "%.17g", value);
    if (n < 0 || !first || !last || first > last || (size_t)n > (size_t)(last - first)) {
        return (compat_to_chars_result_t){ last, 84 };
    }
    memcpy(first, buf, (size_t)n);
    return (compat_to_chars_result_t){ first + n, 0 };
}

// ---------------------------------------------------------------- Accelerate
// iOS 16.4 added the "new LAPACK" ILP64 entry points. Forward to the classic
// 32-bit-int interface which exists on every iOS 16 release.
extern void cblas_sgemm(int Order, int TransA, int TransB, int M, int N, int K,
                        float alpha, const float *A, int lda, const float *B, int ldb,
                        float beta, float *C, int ldc);

void compat_cblas_sgemm_ilp64(int Order, int TransA, int TransB, long M, long N, long K,
                              float alpha, const float *A, long lda, const float *B, long ldb,
                              float beta, float *C, long ldc) __asm__("_cblas_sgemm$NEWLAPACK$ILP64");
void compat_cblas_sgemm_ilp64(int Order, int TransA, int TransB, long M, long N, long K,
                              float alpha, const float *A, long lda, const float *B, long ldb,
                              float beta, float *C, long ldc) {
    cblas_sgemm(Order, TransA, TransB, (int)M, (int)N, (int)K, alpha, A, (int)lda, B, (int)ldb, beta, C, (int)ldc);
}

// ----------------------------------------------------------------------------
// 未实现选择器安全网：App 最低按 iOS 18 编译，会不加判断地调用 iOS 16.4–18 才有的系统方法。
// 系统类（镜像位于 /System 或 /usr）收到它没有实现、也不会自行转发的选择器时，
// 不再抛 “unrecognized selector” 闪退，而是转给一个空对象：调用无效果，返回 0 / nil / 0.0。
// 每个“类 + 选择器”首次发生时记一行日志，便于之后补上真正的实现。
// ----------------------------------------------------------------------------
static Class g_sink_cls;
static id g_sink;
static IMP g_orig_fwd_inst, g_orig_fwd_cls, g_nsobject_fwd_inv_inst, g_nsobject_fwd_inv_cls;
static volatile int g_sink_logged;

__attribute__((naked)) static void compat_sink_zero(void) {
    __asm__ volatile("mov x0, #0\n mov x1, #0\n movi d0, #0\n movi d1, #0\n movi d2, #0\n movi d3, #0\n ret");
}

static BOOL compat_sink_resolve(id self, SEL _cmd, SEL sel) {
    class_addMethod(g_sink_cls, sel, (IMP)compat_sink_zero, "v@:");
    return YES;
}

static int compat_class_is_system(Class c) {
    const char *img = class_getImageName(c);
    return img && (strncmp(img, "/System/", 8) == 0 || strncmp(img, "/usr/", 5) == 0);
}

static id compat_sink_for(id self, SEL sel, int isClass) {
    Class cls = isClass ? (Class)self : object_getClass(self);
    if (!cls || !compat_class_is_system(isClass ? (Class)self : cls)) return nil;
    if (class_respondsToSelector(isClass ? object_getClass(self) : cls, sel)) return nil;
    // 类自己重写了 forwardInvocation:（如 UIAppearance 代理），说明它会处理，不接管
    Class metaOrCls = isClass ? object_getClass(self) : cls;
    IMP fi = class_getMethodImplementation(metaOrCls, sel_registerName("forwardInvocation:"));
    if (fi != (isClass ? g_nsobject_fwd_inv_cls : g_nsobject_fwd_inv_inst)) return nil;
    if (g_sink_logged < 300) {
        __sync_fetch_and_add(&g_sink_logged, 1);
        char line[400];
        snprintf(line, sizeof line, "[iOS16Compat] 缺失方法已忽略: %c[%s %s]", isClass ? '+' : '-',
                 class_getName(isClass ? (Class)self : cls), sel_getName(sel));
        ios16compat_note(line);
    }
    return g_sink;
}

static id compat_fwd_inst(id self, SEL _cmd, SEL sel) {
    id t = ((id (*)(id, SEL, SEL))g_orig_fwd_inst)(self, _cmd, sel);
    return t ? t : compat_sink_for(self, sel, 0);
}

static id compat_fwd_cls(id self, SEL _cmd, SEL sel) {
    id t = ((id (*)(id, SEL, SEL))g_orig_fwd_cls)(self, _cmd, sel);
    return t ? t : compat_sink_for(self, sel, 1);
}

__attribute__((constructor))
static void compat_install_selector_safety_net(void) {
    Class ns = objc_getClass("NSObject");
    if (!ns) return;
    g_sink_cls = objc_allocateClassPair(ns, "iOS16CompatNilSink", 0);
    if (!g_sink_cls) return;
    class_addMethod(object_getClass((id)g_sink_cls), sel_registerName("resolveInstanceMethod:"), (IMP)compat_sink_resolve, "c@::");
    objc_registerClassPair(g_sink_cls);
    g_sink = ((id (*)(id, SEL))objc_msgSend)(((id (*)(id, SEL))objc_msgSend)((id)g_sink_cls, sel_registerName("alloc")), sel_registerName("init"));
    SEL fwd = sel_registerName("forwardingTargetForSelector:");
    SEL inv = sel_registerName("forwardInvocation:");
    g_nsobject_fwd_inv_inst = class_getMethodImplementation(ns, inv);
    g_nsobject_fwd_inv_cls = class_getMethodImplementation(object_getClass((id)ns), inv);
    Method mi = class_getInstanceMethod(ns, fwd);
    Method mc = class_getClassMethod(ns, fwd);
    if (mi) g_orig_fwd_inst = method_setImplementation(mi, (IMP)compat_fwd_inst);
    if (mc) g_orig_fwd_cls = method_setImplementation(mc, (IMP)compat_fwd_cls);
}

// ----------------------------------------------------------------------------
// 子控制器覆盖特征的“只有环境变化”节流（iOS 16.0–16.3 布局死循环）
// iOS 16 的 SwiftUI 把 SwiftUI 环境藏在 UITraitCollection 里传给子控制器。某些页面里环境每次更新都被视为新值，
// 于是：布局 → 给子控制器设覆盖特征（可见特征完全相同，只有隐藏的环境不同）→ UIKit 视为特征变化、整条视图链标记重新布局
// → 子控制器里的 SwiftUI 从特征取到“新”环境又重算 → 下一帧再来，主线程 100%（“自定义”页卡死）。
// 处理：新旧特征描述（去掉地址后）完全相同时视为“只有环境变化”；同一子控制器 1 秒内超过 10 次时，每 0.5 秒最多放行一次。
// 可见特征（深浅色、字号、尺寸类别等）的真实变化不受影响，环境变化最多延迟 0.5 秒送达。
// ----------------------------------------------------------------------------
static IMP g_orig_set_override_traits;
static volatile int g_trait_throttle_logged;
// 每个子控制器一个槽位；被节流的最后一次特征会在 0.5 秒后补发，保证子控制器最终拿到最新环境
typedef struct {
    void *child; double windowStart; int count; double lastPass;
    int scheduled; id pendingParent; id pendingChild; id pendingTraits;
} compat_trait_slot;
static compat_trait_slot g_trait_slots[32];
static SEL g_sel_set_override_traits;

static double compat_now_seconds(void) { return CFAbsoluteTimeGetCurrent(); }

// 调试开关：Documents/compat_off_traitloose.flag 存在时，“只有环境变化”的特征从第一次起就节流，每秒最多放行一次
static int compat_trait_strict(void) {
    static int cached = -1;
    if (cached < 0) {
        char path[1024];
        snprintf(path, sizeof path, "%s/Documents/compat_off_traitloose.flag", getenv("HOME") ?: "");
        cached = access(path, F_OK) == 0;
    }
    return cached;
}

static const char *compat_trait_body(id tc, char *buf, size_t len) {
    if (!tc) return NULL;
    id d = ((id (*)(id, SEL))objc_msgSend)(tc, sel_registerName("description"));
    const char *c = d ? ((const char *(*)(id, SEL))objc_msgSend)(d, sel_registerName("UTF8String")) : NULL;
    if (!c) return NULL;
    const char *semi = strchr(c, ';');
    snprintf(buf, len, "%s", semi ? semi : c);
    return buf;
}

static void compat_trait_slot_clear_pending(compat_trait_slot *slot) {
    if (slot->pendingTraits) CFRelease((CFTypeRef)slot->pendingTraits);
    if (slot->pendingParent) CFRelease((CFTypeRef)slot->pendingParent);
    if (slot->pendingChild) CFRelease((CFTypeRef)slot->pendingChild);
    slot->pendingTraits = slot->pendingParent = slot->pendingChild = nil;
}

static void compat_trait_flush(void *ctx) {
    compat_trait_slot *slot = (compat_trait_slot *)ctx;
    slot->scheduled = 0;
    id parent = slot->pendingParent, child = slot->pendingChild, traits = slot->pendingTraits;
    if (!parent || !child || !traits) { compat_trait_slot_clear_pending(slot); return; }
    // 只在子控制器仍属于同一父控制器时补发
    id currentParent = ((id (*)(id, SEL))objc_msgSend)(child, sel_registerName("parentViewController"));
    if (currentParent == parent) {
        slot->lastPass = compat_now_seconds();
        ((void (*)(id, SEL, id, id))g_orig_set_override_traits)(parent, g_sel_set_override_traits, traits, child);
    }
    compat_trait_slot_clear_pending(slot);
}

static void compat_set_override_traits(id self, SEL _cmd, id traits, id child) {
    id old = child ? ((id (*)(id, SEL, id))objc_msgSend)(self, sel_registerName("overrideTraitCollectionForChildViewController:"), child) : nil;
    compat_trait_slot *slot = NULL;
    if (child) for (int i = 0; i < 32; i++) if (g_trait_slots[i].child == (void *)child) { slot = &g_trait_slots[i]; break; }
    if (traits && old && !((BOOL (*)(id, SEL, id))objc_msgSend)(traits, sel_registerName("isEqual:"), old)) {
        char a[1024], b[1024];
        const char *na = compat_trait_body(traits, a, sizeof a), *nb = compat_trait_body(old, b, sizeof b);
        if (na && nb && strcmp(na, nb) == 0) {
            double now = compat_now_seconds();
            if (!slot) {
                // 找空闲槽位；有待补发的槽位不复用，全部占用时不节流
                compat_trait_slot *oldest = NULL;
                for (int i = 0; i < 32; i++) {
                    if (g_trait_slots[i].scheduled) continue;
                    if (!oldest || g_trait_slots[i].windowStart < oldest->windowStart) oldest = &g_trait_slots[i];
                }
                if (oldest) { slot = oldest; compat_trait_slot_clear_pending(slot); memset(slot, 0, sizeof *slot); slot->child = (void *)child; slot->windowStart = now; }
            }
            if (slot) {
                if (now - slot->windowStart > 1.0) { slot->windowStart = now; slot->count = 0; }
                slot->count++;
                int strict = compat_trait_strict();
                if (slot->count > (strict ? 0 : 10) && now - slot->lastPass < (strict ? 1.0 : 0.5)) {
                    // 记下最新一次，稍后补发
                    CFRetain((CFTypeRef)traits);
                    if (slot->pendingTraits) CFRelease((CFTypeRef)slot->pendingTraits);
                    slot->pendingTraits = traits;
                    if (slot->pendingParent != self) { CFRetain((CFTypeRef)self); if (slot->pendingParent) CFRelease((CFTypeRef)slot->pendingParent); slot->pendingParent = self; }
                    if (!slot->pendingChild) { CFRetain((CFTypeRef)child); slot->pendingChild = child; }
                    if (!slot->scheduled) {
                        slot->scheduled = 1;
                        double wait = (strict ? 1.0 : 0.5) - (now - slot->lastPass);
                        if (wait < 0.05) wait = 0.05;
                        dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), slot, compat_trait_flush);
                    }
                    if (g_trait_throttle_logged < 20) {
                        g_trait_throttle_logged++;
                        char line[300];
                        snprintf(line, sizeof line, "[iOS16Compat] 子控制器特征只有环境变化且过于频繁，已节流: %s -> %s",
                                 object_getClassName(self), object_getClassName(child));
                        ios16compat_note(line);
                    }
                    return;
                }
                slot->lastPass = now;
            }
        }
    }
    // 放行的调用已带最新值，丢弃待补发的旧值
    if (slot && slot->pendingTraits) compat_trait_slot_clear_pending(slot);
    ((void (*)(id, SEL, id, id))g_orig_set_override_traits)(self, _cmd, traits, child);
}

__attribute__((constructor))
static void compat_install_override_trait_throttle(void) {
    Class vc = objc_getClass("UIViewController");
    Method m = vc ? class_getInstanceMethod(vc, sel_registerName("setOverrideTraitCollection:forChildViewController:")) : NULL;
    g_sel_set_override_traits = sel_registerName("setOverrideTraitCollection:forChildViewController:");
    if (m) g_orig_set_override_traits = method_setImplementation(m, (IMP)compat_set_override_traits);
}

// ---------------------------------------------------------------------------
// 祖先视图 transform 变化后刷新 SwiftUI 宿主视图的全局坐标
//
// iOS 16 的 _UIHostingView 只在自己的 frame 真正改变时重新计算“在窗口中的位置”，
// 祖先视图改 transform 时不会更新（iOS 18 会）。ChatGPT 侧栏打开时用
// transform = 平移(310, 0) 推开主面板；在侧栏打开状态下新建的页面（资料库、定时任务等）
// 记住的是平移后的位置，侧栏收起后 SwiftUI 仍按旧坐标做点击判定 → 页面上所有按钮都点不动。
// 处理：大视图的平移量变化后，在下一轮主线程把其子树里的宿主视图 frame 挪 0.5pt 再挪回
// （同一轮内完成，不会显示出来），让 SwiftUI 重新计算坐标。
// 开关：Documents/compat_off_geonudge.flag 存在时关闭。
// ---------------------------------------------------------------------------
typedef struct { double a, b, c, d, tx, ty; } compat_affine_t;
typedef struct { double x, y, w, h; } compat_rect_t;

static IMP g_orig_uiview_set_transform;
static int g_geo_nudge_state = -1;  // -1 未判断 / 0 关闭 / 1 开启
static int g_geo_nudge_logged;
#define COMPAT_GEO_PENDING_MAX 8
static id g_geo_pending[COMPAT_GEO_PENDING_MAX];

static int compat_is_hosting_view(id view) {
    for (Class c = object_getClass(view); c; c = class_getSuperclass(c)) {
        const char *n = class_getName(c);
        if (strncmp(n, "_TtGC7SwiftUI14_UIHostingView", 29) == 0) return 1;
        if (strcmp(n, "UIView") == 0) return 0;
    }
    return 0;
}

static void compat_geo_nudge_walk(id view, int depth, int *count) {
    if (!view || depth > 64 || *count >= 256) return;
    static SEL sFrame, sSetFrame, sSubviews, sCount, sAtIndex, sTransform;
    if (!sFrame) {
        sFrame = sel_registerName("frame"); sSetFrame = sel_registerName("setFrame:");
        sSubviews = sel_registerName("subviews"); sCount = sel_registerName("count");
        sAtIndex = sel_registerName("objectAtIndex:"); sTransform = sel_registerName("transform");
    }
    if (compat_is_hosting_view(view)) {
        compat_affine_t t = ((compat_affine_t (*)(id, SEL))objc_msgSend)(view, sTransform);
        if (t.a == 1 && t.b == 0 && t.c == 0 && t.d == 1 && t.tx == 0 && t.ty == 0) {
            compat_rect_t f = ((compat_rect_t (*)(id, SEL))objc_msgSend)(view, sFrame);
            compat_rect_t g = f;
            g.x += 0.5;
            ((void (*)(id, SEL, compat_rect_t))objc_msgSend)(view, sSetFrame, g);
            ((void (*)(id, SEL, compat_rect_t))objc_msgSend)(view, sSetFrame, f);
            (*count)++;
        }
    }
    id subs = ((id (*)(id, SEL))objc_msgSend)(view, sSubviews);
    unsigned long n = subs ? ((unsigned long (*)(id, SEL))objc_msgSend)(subs, sCount) : 0;
    for (unsigned long i = 0; i < n; i++)
        compat_geo_nudge_walk(((id (*)(id, SEL, unsigned long))objc_msgSend)(subs, sAtIndex, i), depth + 1, count);
}

// 新页面的宿主视图往往在侧栏收起动画开始后才建好/布局，只刷一次会漏：
// 立即刷一次，再在 0.4 秒、1.0 秒（动画结束后）各补一次。
typedef struct { id view; int pass; } compat_geo_job_t;

static void compat_geo_flush(void *ctx) {
    compat_geo_job_t *job = (compat_geo_job_t *)ctx;
    id view = job->view;
    if (job->pass == 0)
        for (int i = 0; i < COMPAT_GEO_PENDING_MAX; i++)
            if (g_geo_pending[i] == view) g_geo_pending[i] = NULL;
    int count = 0;
    if (((id (*)(id, SEL))objc_msgSend)(view, sel_registerName("window")))
        compat_geo_nudge_walk(view, 0, &count);
    if (count && g_geo_nudge_logged < 10) {
        g_geo_nudge_logged++;
        char line[220];
        snprintf(line, sizeof line, "[iOS16Compat] 祖先平移变化后刷新 SwiftUI 坐标(第 %d 次): %s 下 %d 个宿主视图", job->pass + 1, object_getClassName(view), count);
        ios16compat_note(line);
    }
    if (job->pass < 2) {
        double delay = job->pass == 0 ? 0.4 : 0.6;
        job->pass++;
        dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), job, compat_geo_flush);
        return;
    }
    CFRelease((CFTypeRef)view);
    free(job);
}

static void compat_sidemenu_on_transform(id self, double old_tx, double new_tx);  // 见下文“打开侧边栏时收起键盘”

static void compat_uiview_set_transform(id self, SEL _cmd, compat_affine_t t) {
    static SEL sTransform, sWindow, sBounds;
    if (!sTransform) { sTransform = sel_registerName("transform"); sWindow = sel_registerName("window"); sBounds = sel_registerName("bounds"); }
    compat_affine_t old = ((compat_affine_t (*)(id, SEL))objc_msgSend)(self, sTransform);
    ((void (*)(id, SEL, compat_affine_t))g_orig_uiview_set_transform)(self, _cmd, t);
    double dx = old.tx - t.tx, dy = old.ty - t.ty;
    if (dx < 1 && dx > -1 && dy < 1 && dy > -1) return;
    compat_sidemenu_on_transform(self, old.tx, t.tx);
    if (g_geo_nudge_state < 0) {
        char path[1024];
        snprintf(path, sizeof path, "%s/Documents/compat_off_geonudge.flag", getenv("HOME") ?: "");
        g_geo_nudge_state = access(path, F_OK) == 0 ? 0 : 1;
    }
    if (!g_geo_nudge_state) return;
    id win = ((id (*)(id, SEL))objc_msgSend)(self, sWindow);
    if (!win) return;
    compat_rect_t b = ((compat_rect_t (*)(id, SEL))objc_msgSend)(self, sBounds);
    compat_rect_t wb = ((compat_rect_t (*)(id, SEL))objc_msgSend)(win, sBounds);
    if (b.w * b.h < 0.4 * wb.w * wb.h) return;  // 只处理面板级的大视图
    int slot = -1;
    for (int i = 0; i < COMPAT_GEO_PENDING_MAX; i++) {
        if (g_geo_pending[i] == self) return;  // 已排队
        if (!g_geo_pending[i] && slot < 0) slot = i;
    }
    if (slot < 0) return;
    g_geo_pending[slot] = self;
    compat_geo_job_t *job = (compat_geo_job_t *)calloc(1, sizeof *job);
    if (!job) { g_geo_pending[slot] = NULL; return; }
    job->view = self;
    CFRetain((CFTypeRef)self);
    dispatch_async_f(dispatch_get_main_queue(), job, compat_geo_flush);
}

__attribute__((constructor))
static void compat_install_geo_nudge(void) {
    Class v = objc_getClass("UIView");
    Method m = v ? class_getInstanceMethod(v, sel_registerName("setTransform:")) : NULL;
    if (m) g_orig_uiview_set_transform = method_setImplementation(m, (IMP)compat_uiview_set_transform);
}

// 点击兜底（实现见 CompatTapFallback.swift）：iOS 16 SwiftUI 嵌套横向滚动条里按钮的点击位置算错时，
// 用 UIKit 层的触点 + 无障碍激活补上；文稿目录有 compat_off_tapfallback.flag 时不安装
extern void ios16compat_install_tap_fallback(void);

__attribute__((constructor))
static void compat_install_tap_fallback(void) {
    ios16compat_install_tap_fallback();
}

// ---------------------------------------------------------------------------
// 关闭页面撞上正在进行的转场时延后执行
//
// iOS 16 上 UIKit 遇到“正在弹出/关闭中”时直接忽略 dismissViewControllerAnimated（只打一行警告）。
// ChatGPT 用通行密钥登录：系统密钥界面收起的同时，SwiftUI 关闭登录页全屏覆盖 → 这次关闭被忽略，
// SwiftUI 状态却已记为“已关闭”，于是登录页残留、点“关闭”也无效（状态没有变化）。
// 处理：调用时如果自己或弹出链上有控制器正在弹出/关闭，就每 0.25 秒重试，最多 3 秒；
// 重试时原先要关的页面已经不在了，只回调 completion，不再调用（避免误把自己关掉）。
// 开关：Documents/compat_off_dismissdefer.flag 存在时关闭。
// ---------------------------------------------------------------------------
#include <Block.h>
static IMP g_orig_vc_dismiss;
static SEL g_sel_vc_dismiss;
typedef struct { id vc; void *completion; int animated; int hadPresented; int tries; } compat_dismiss_ctx;

static int compat_vc_transitioning(id vc) {
    SEL sp = sel_registerName("presentedViewController"), bp = sel_registerName("isBeingPresented"), bd = sel_registerName("isBeingDismissed");
    for (id v = vc; v; v = ((id (*)(id, SEL))objc_msgSend)(v, sp)) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(v, bp) || ((BOOL (*)(id, SEL))objc_msgSend)(v, bd)) return 1;
    }
    return 0;
}

static void compat_dismiss_finish(compat_dismiss_ctx *c, int call) {
    if (call) ((void (*)(id, SEL, BOOL, id))g_orig_vc_dismiss)(c->vc, g_sel_vc_dismiss, (BOOL)c->animated, (id)c->completion);
    else if (c->completion) ((void (^)(void))c->completion)();
    if (c->completion) Block_release(c->completion);
    CFRelease((CFTypeRef)c->vc);
    free(c);
}

static void compat_dismiss_retry(void *ctx) {
    compat_dismiss_ctx *c = (compat_dismiss_ctx *)ctx;
    id presented = ((id (*)(id, SEL))objc_msgSend)(c->vc, sel_registerName("presentedViewController"));
    if (c->hadPresented && !presented) {
        // 要关的上层页面已经没了。iOS 16 的 SwiftUI 关闭“全屏覆盖页 + 其上的弹出页”时，会先关上层弹出页，
        // 紧接着（上层还在关闭动画中）再对覆盖页调一次 dismiss 想关掉它自己；这第二次被延后到这里时
        // 上层已消失，若直接丢弃，覆盖页就残留（登录成功后停在只有 ChatGPT 标志的登录页）。
        // 这里对仍在显示、且没有在关闭的 SwiftUI 弹出页执行关闭自己。开关 compat_off_dismisschain.flag。
        id presenting = ((id (*)(id, SEL))objc_msgSend)(c->vc, sel_registerName("presentingViewController"));
        char path[1024];
        snprintf(path, sizeof path, "%s/Documents/compat_off_dismisschain.flag", getenv("HOME") ?: "");
        if (presenting && strstr(object_getClassName(c->vc), "PresentationHostingController")
            && !compat_vc_transitioning(presenting) && access(path, F_OK) != 0) {
            char line[256];
            snprintf(line, sizeof line, "[iOS16Compat] 延后的关闭：上层已关，改为关闭弹出页自身（等待 %d 次）: %s", c->tries, object_getClassName(c->vc));
            ios16compat_note(line);
            ((void (*)(id, SEL, BOOL, id))g_orig_vc_dismiss)(presenting, g_sel_vc_dismiss, (BOOL)c->animated, (id)c->completion);
            if (c->completion) Block_release(c->completion);
            CFRelease((CFTypeRef)c->vc);
            free(c);
            return;
        }
        compat_dismiss_finish(c, 0);
        return;
    }
    if (compat_vc_transitioning(c->vc) && ++c->tries < 12) {
        dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), c, compat_dismiss_retry);
        return;
    }
    char line[256];
    snprintf(line, sizeof line, "[iOS16Compat] 延后的页面关闭已执行（等待 %d 次）: %s", c->tries, object_getClassName(c->vc));
    ios16compat_note(line);
    compat_dismiss_finish(c, 1);
}

typedef struct { id target; int round; } compat_dismiss_watch_ctx;
static void compat_dismiss_watch(id target, int round);
static void compat_dismiss_check(void *ctx) {
    compat_dismiss_watch_ctx *w = (compat_dismiss_watch_ctx *)ctx;
    id t = w->target; int round = w->round; free(w);
    id presenting = ((id (*)(id, SEL))objc_msgSend)(t, sel_registerName("presentingViewController"));
    id still = presenting ? ((id (*)(id, SEL))objc_msgSend)(presenting, sel_registerName("presentedViewController")) : nil;
    if (still == t && !compat_vc_transitioning(presenting)) {
        char line[256];
        snprintf(line, sizeof line, "[iOS16Compat] 页面关闭被忽略，已重新关闭（第 %d 次）: %s", round + 1, object_getClassName(t));
        ios16compat_note(line);
        ((void (*)(id, SEL, BOOL, id))g_orig_vc_dismiss)(presenting, g_sel_vc_dismiss, YES, nil);
        if (round + 1 < 2) compat_dismiss_watch(t, round + 1);
    }
    CFRelease((CFTypeRef)t);
}
static void compat_dismiss_watch(id target, int round) {
    compat_dismiss_watch_ctx *w = calloc(1, sizeof *w);
    if (!w) return;
    CFRetain((CFTypeRef)target);
    w->target = target; w->round = round;
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), w, compat_dismiss_check);
}

static void compat_vc_dismiss(id self, SEL _cmd, BOOL animated, id completion) {
    if (compat_vc_transitioning(self)) {
        compat_dismiss_ctx *c = calloc(1, sizeof *c);
        if (c) {
            CFRetain((CFTypeRef)self);
            c->vc = self; c->animated = animated; c->completion = completion ? Block_copy((void *)completion) : NULL;
            c->hadPresented = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("presentedViewController")) != nil;
            char line[200];
            snprintf(line, sizeof line, "[iOS16Compat] 关闭撞上转场，延后: 调用者 %.80s 有上层=%d", object_getClassName(self), c->hadPresented);
            ios16compat_note(line);
            dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), c, compat_dismiss_retry);
            return;
        }
    }
    // 记下这次要关的页面；0.8 秒后它仍在、且没有在关闭，说明 UIKit 把这次关闭忽略了（iOS 16 上密钥/网页登录界面
    // 收起的同时关闭登录页就会这样，登录已成功但登录页残留）：再关一次，最多 2 次。
    id target = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("presentedViewController"));
    if (!target && ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("presentingViewController"))) target = self;
    ((void (*)(id, SEL, BOOL, id))g_orig_vc_dismiss)(self, _cmd, animated, completion);
    if (target) {
        if (strstr(object_getClassName(target), "PresentationHostingController")) {
            char line[200];
            snprintf(line, sizeof line, "[iOS16Compat] 关闭 SwiftUI 弹出页: 调用者 %.80s", object_getClassName(self));
            ios16compat_note(line);
        }
        compat_dismiss_watch(target, 0);
    }
}

__attribute__((constructor))
static void compat_install_dismiss_defer(void) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/compat_off_dismissdefer.flag", getenv("HOME") ?: "");
    if (access(path, F_OK) == 0) return;
    Class vc = objc_getClass("UIViewController");
    g_sel_vc_dismiss = sel_registerName("dismissViewControllerAnimated:completion:");
    Method m = vc ? class_getInstanceMethod(vc, g_sel_vc_dismiss) : NULL;
    if (m) g_orig_vc_dismiss = method_setImplementation(m, (IMP)compat_vc_dismiss);
}

// ----------------------------------------------------------------------------
// 输入卡片高度（ChatGPT 消息输入框）
// iOS 16 的 SwiftUI 布局时会用逐级增大的建议高度（95/143/191…）询问输入框的
// UIViewRepresentable.sizeThatFits，ChatGPT 的实现对“比内容大的建议高度”原样返回（撑满），
// 结果卡片被撑到 191pt、按钮行（＋ / 模型与推理强度 / 听写 / 语音）压在卡片底边被裁掉、落在键盘后面。
// iOS 17 不会这样询问。这里把该类型见证表里的 sizeThatFits 换成包装：建议高度大于内容高度且被撑满时，
// 返回内容高度（即不指定高度时它自己报告的高度）。
// 开关：Documents/compat_off_composerfit.flag 存在时关闭。
// 返回值 Optional<CGSize> 按 Swift 约定放在 x0(宽) x1(高) x2(0=有值)；参数 x0..x3 为建议宽高与“未指定”标记，
// x4 uiView、x5 context、x6 Self 元数据、x7 见证表，self 在 x20。
// ----------------------------------------------------------------------------
// 寄存器保存区：x0..x7 与 x20（self），以及原函数返回的 x0..x2
typedef struct { uint64_t r[9]; } compat_stf_args;
typedef struct { uint64_t x0, x1, x2; } compat_stf_out;
__attribute__((visibility("hidden"))) void *g_orig_composer_stf;
static int g_composer_fit_notes;

// 按保存的寄存器调用原函数（Swift 约定：self 放回 x20）
__attribute__((naked, used, visibility("hidden")))
void compat_call_stf(void *fn, const compat_stf_args *a, compat_stf_out *o) {
    __asm__ volatile(
        "stp x29, x30, [sp, #-32]!\n"
        "mov x29, sp\n"
        "stp x20, x19, [sp, #16]\n"
        "mov x19, x2\n"
        "mov x16, x0\n"
        "mov x17, x1\n"
        "ldr x20, [x17, #64]\n"
        "ldp x0, x1, [x17, #0]\n"
        "ldp x2, x3, [x17, #16]\n"
        "ldp x4, x5, [x17, #32]\n"
        "ldp x6, x7, [x17, #48]\n"
        "blr x16\n"
        "stp x0, x1, [x19]\n"
        "str x2, [x19, #16]\n"
        "ldp x20, x19, [sp, #16]\n"
        "ldp x29, x30, [sp], #32\n"
        "ret\n");
}

static double compat_bits_to_d(uint64_t b) { double d; memcpy(&d, &b, sizeof d); return d; }

__attribute__((used, visibility("hidden")))
void compat_composer_stf_c(const compat_stf_args *a, compat_stf_out *o) {
    compat_call_stf(g_orig_composer_stf, a, o);
    if ((o->x2 & 0xff) || (a->r[3] & 1)) return;              // 返回为空，或建议高度未指定
    double ph = compat_bits_to_d(a->r[2]), rh = compat_bits_to_d(o->x1);
    if (!(ph > 0) || ph > 1e7 || rh != ph) return;              // 只处理“有限建议高度且被原样撑满”
    compat_stf_args b = *a;
    b.r[2] = 0; b.r[3] = 1;                                      // 不指定高度，取内容高度
    compat_stf_out n;
    compat_call_stf(g_orig_composer_stf, &b, &n);
    if (n.x2 & 0xff) return;
    double nh = compat_bits_to_d(n.x1);
    if (!(nh > 0) || nh >= rh - 0.5) return;
    o->x1 = n.x1;
    if (g_composer_fit_notes < 3) {
        g_composer_fit_notes++;
        char line[160];
        snprintf(line, sizeof line, "[iOS16Compat] 输入框高度按内容返回：建议 %.0f → %.0f", ph, nh);
        ios16compat_note(line);
    }
}

// 见证表里填入的入口：保存 x0..x7、x20，交给上面的 C 逻辑，再把结果放回 x0..x2
__attribute__((naked, used, visibility("hidden")))
void compat_composer_stf(void) {
    __asm__ volatile(
        "stp x29, x30, [sp, #-112]!\n"
        "mov x29, sp\n"
        "stp x0, x1, [sp, #16]\n"
        "stp x2, x3, [sp, #32]\n"
        "stp x4, x5, [sp, #48]\n"
        "stp x6, x7, [sp, #64]\n"
        "str x20, [sp, #80]\n"
        "add x0, sp, #16\n"
        "add x1, sp, #88\n"
        "bl _compat_composer_stf_c\n"
        "ldp x0, x1, [sp, #88]\n"
        "ldr x2, [sp, #104]\n"
        "ldp x29, x30, [sp], #112\n"
        "ret\n");
}

static void compat_install_composer_fit(void *unused) {
    (void)unused;
    typedef void *(*get_type_fn)(const char *, size_t, const void *, const void *);
    typedef void *(*conforms_fn)(const void *, const void *);
    get_type_fn getType = (get_type_fn)dlsym(RTLD_DEFAULT, "swift_getTypeByMangledNameInEnvironment");
    conforms_fn conforms = (conforms_fn)dlsym(RTLD_DEFAULT, "swift_conformsToProtocol");
    const uint8_t *proto = (const uint8_t *)dlsym(RTLD_DEFAULT, "$s7SwiftUI19UIViewRepresentableMp");
    const uint8_t *req = (const uint8_t *)dlsym(RTLD_DEFAULT,
        "$s7SwiftUI19UIViewRepresentableP12sizeThatFits_6uiView7contextSo6CGSizeVSgAA08ProposedI4SizeV_0C4TypeQzAA0cD7ContextVyxGtFTq");
    if (!getType || !conforms || !proto || !req) { ios16compat_note("[iOS16Compat] 输入框高度修正：缺少运行时符号，未启用"); return; }
    static const char name[] = "19ChatGPTMessageInput35MessageInputUITextViewRepresentableVy19ChatGPTMessageInput21MessageInputViewModelCG";
    void *md = getType(name, sizeof name - 1, NULL, NULL);
    if (!md) { ios16compat_note("[iOS16Compat] 输入框高度修正：找不到输入框类型，未启用"); return; }
    void **wt = (void **)conforms(md, proto);
    if (!wt) { ios16compat_note("[iOS16Compat] 输入框高度修正：找不到协议见证表，未启用"); return; }
    uint32_t numSig = *(const uint32_t *)(proto + 12), numReq = *(const uint32_t *)(proto + 16);
    const uint8_t *reqBase = proto + 24 + 12 * (size_t)numSig;
    if (req < reqBase || (size_t)(req - reqBase) % 8 != 0 || (size_t)(req - reqBase) / 8 >= numReq) {
        ios16compat_note("[iOS16Compat] 输入框高度修正：协议布局不符，未启用"); return;
    }
    size_t slot = (size_t)(req - reqBase) / 8 + 1;
    void *old = wt[slot];
    Dl_info info;
    if (!dladdr(old, &info) || !info.dli_fname || !strstr(info.dli_fname, "ChatGPT.framework/ChatGPT")) {
        ios16compat_note("[iOS16Compat] 输入框高度修正：见证表项不在 ChatGPT 框架内，未启用"); return;
    }
    g_orig_composer_stf = wt[slot];
    wt[slot] = (void *)compat_composer_stf;
    char line[128];
    snprintf(line, sizeof line, "[iOS16Compat] 输入框高度修正已启用（见证表第 %zu 项）", slot);
    ios16compat_note(line);
}

__attribute__((constructor))
static void compat_schedule_composer_fit(void) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/compat_off_composerfit.flag", getenv("HOME") ?: "");
    if (access(path, F_OK) == 0) return;
    if (!strstr(getprogname() ?: "", "ChatGPT")) return;
    dispatch_async_f(dispatch_get_main_queue(), NULL, compat_install_composer_fit);
}

// ----------------------------------------------------------------------------
// 打开侧边栏时收起键盘（ChatGPT）
// iOS 17 上打开侧边栏会让输入框失去焦点（SwiftUI 焦点作用到表示视图），iOS 16 上键盘留在原处。
// ModernSideMenuSurfaceContainerView 其实是聊天主界面的容器：打开侧边栏时整体右移（tx 0 → 侧边栏宽度，实测 310），
// 关闭时移回 0；它几乎从不隐藏（实测只在关闭时偶尔“隐藏又立即显示”），所以按隐藏状态判断不可靠
// （旧做法：启动后第一次打开侧边栏键盘不收起）。
// 现做法：在全局 setTransform: 钩子里，看到这个容器从接近 0 平移到 ≥100 点（正在打开）就对窗口 endEditing。
// 关闭动画开头也会先设一次“打开位置”，此时侧边栏里若有键盘（搜索框）一并收起，符合预期。
// 开关：Documents/compat_off_sidemenukb.flag 存在时关闭。
// ----------------------------------------------------------------------------
static Class g_sidemenu_cls;   // 为空表示未启用
static int g_sidemenu_notes;

static void compat_sidemenu_on_transform(id self, double old_tx, double new_tx) {
    if (!g_sidemenu_cls) return;
    if (!(old_tx < 1 && old_tx > -1) || new_tx < 100) return;
    if (object_getClass(self) != g_sidemenu_cls &&
        !((BOOL (*)(id, SEL, Class))objc_msgSend)(self, sel_registerName("isKindOfClass:"), g_sidemenu_cls)) return;
    id win = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("window"));
    if (!win) return;
    ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(win, sel_registerName("endEditing:"), YES);
    if (g_sidemenu_notes < 3) { g_sidemenu_notes++; ios16compat_note("[iOS16Compat] 侧边栏打开，已收起键盘"); }
}

static void compat_install_sidemenu_kb(void *unused) {
    (void)unused;
    Class cls = objc_getClass("_TtC26ChatGPTConversationSidebarP33_FC3936E2D11059B6407035966D31C62134ModernSideMenuSurfaceContainerView");
    if (!cls) { ios16compat_note("[iOS16Compat] 侧边栏收键盘：找不到容器类，未启用"); return; }
    if (!g_orig_uiview_set_transform) { ios16compat_note("[iOS16Compat] 侧边栏收键盘：平移钩子未安装，未启用"); return; }
    g_sidemenu_cls = cls;
    ios16compat_note("[iOS16Compat] 侧边栏收键盘已启用（按主界面平移判断）");
}

__attribute__((constructor))
static void compat_schedule_sidemenu_kb(void) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/compat_off_sidemenukb.flag", getenv("HOME") ?: "");
    if (access(path, F_OK) == 0) return;
    if (!strstr(getprogname() ?: "", "ChatGPT")) return;
    dispatch_async_f(dispatch_get_main_queue(), NULL, compat_install_sidemenu_kb);
}

// MARK: 聊天消息列表布局失效防递归
// 别人在 iOS 16.6.1 上的闪退：ChatCompositionalLayout 重写的 invalidateLayoutWithContext: 回调到 MessagesViewController，
// 那里懒创建 UICollectionViewDiffableDataSource；iOS 16 的 setDataSource: 会同步再次让布局失效，又进到同一个重写，
// 数据源还没建好又建一次，无限递归直到栈溢出。这里在同一线程里已经处在这个重写中时，嵌套的那次只调父类实现
// （UICollectionViewCompositionalLayout 自己的失效逻辑照常执行），外层创建完数据源后流程照旧。
// 开关：Documents/compat_off_layoutreentry.flag 存在时关闭。
static IMP g_orig_chat_layout_invalidate = NULL;
static Class g_chat_layout_cls = NULL;
static _Thread_local int g_chat_layout_depth = 0;
static int g_chat_layout_notes = 0;

static void compat_chat_layout_invalidate(id self, SEL _cmd, id context) {
    if (g_chat_layout_depth > 0) {
        Class sup = class_getSuperclass(g_chat_layout_cls);
        IMP simp = sup ? class_getMethodImplementation(sup, _cmd) : NULL;
        if (g_chat_layout_notes < 3) {
            g_chat_layout_notes++;
            char msg[160];
            snprintf(msg, sizeof msg, "[iOS16Compat] 消息列表布局失效重入（第 %d 层），嵌套这次只走父类实现，避免无限递归", g_chat_layout_depth + 1);
            ios16compat_note(msg);
        }
        if (simp) ((void (*)(id, SEL, id))simp)(self, _cmd, context);
        return;
    }
    g_chat_layout_depth++;
    ((void (*)(id, SEL, id))g_orig_chat_layout_invalidate)(self, _cmd, context);
    g_chat_layout_depth--;
}

static void compat_install_chat_layout_guard(void *unused) {
    if (g_orig_chat_layout_invalidate) return;
    Class cls = objc_getClass("_TtC25ChatGPTMessagesCollection23ChatCompositionalLayout");
    if (!cls) {
        if (!unused) { dispatch_async_f(dispatch_get_main_queue(), (void *)1, compat_install_chat_layout_guard); return; }
        ios16compat_note("[iOS16Compat] 消息列表防递归：找不到布局类，未启用");
        return;
    }
    SEL sel = sel_registerName("invalidateLayoutWithContext:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    g_chat_layout_cls = cls;
    g_orig_chat_layout_invalidate = compat_swizzle_class_only(cls, sel, (IMP)compat_chat_layout_invalidate, method_getTypeEncoding(m));
    if (!g_orig_chat_layout_invalidate) { ios16compat_note("[iOS16Compat] 消息列表防递归：替换失败"); return; }
    ios16compat_note("[iOS16Compat] 消息列表布局失效防递归已启用");
}

__attribute__((constructor))
static void compat_schedule_chat_layout_guard(void) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/compat_off_layoutreentry.flag", getenv("HOME") ?: "");
    if (access(path, F_OK) == 0) return;
    if (!strstr(getprogname() ?: "", "ChatGPT")) return;
    compat_install_chat_layout_guard(NULL);
}

// MARK: 网页新 JS 接口补齐（iOS 16 的 WebKit 较旧）
// ChatGPT 的连接器小组件（如“健康”）在沙箱 iframe 里运行，脚本用了 Promise.withResolvers（iOS 17.4 起才有），
// 在 iOS 16 上抛 TypeError，小组件不渲染，最后显示“此页面加载时间过长”。这里在每个 WKWebView 创建时
// 加一段文档开始时运行、作用于所有 frame 的脚本，只在缺失时补上几个新接口；系统已有的不动。
static const char *k_wk_polyfill_js =
"(function(){try{"
"var D=function(o,n,v){if(!(n in o))Object.defineProperty(o,n,{configurable:true,writable:true,value:v})};"
"D(Promise,'withResolvers',function(){var r,j;var p=new this(function(a,b){r=a;j=b});return{promise:p,resolve:r,reject:j}});"
"D(Object,'groupBy',function(it,f){var o=Object.create(null),i=0;for(var v of it){var k=f(v,i++);(o[k]||(o[k]=[])).push(v)}return o});"
"D(Map,'groupBy',function(it,f){var m=new Map(),i=0;for(var v of it){var k=f(v,i++);var a=m.get(k);if(!a)m.set(k,a=[]);a.push(v)}return m});"
"D(Array,'fromAsync',async function(it,f,t){var out=[],i=0;if(it!=null&&it[Symbol.asyncIterator]){for await(var v of it)out.push(f?await f.call(t,v,i++):v)}else{for(var w of Array.from(it)){w=await w;out.push(f?await f.call(t,w,i++):w)}}return out});"
"var S=Set.prototype,K=function(o){return o instanceof Set?o:new Set(Array.isArray(o)||!(o&&o.keys)?o:Array.from(o.keys()))};"
"D(S,'union',function(o){var r=new Set(this);for(var v of K(o))r.add(v);return r});"
"D(S,'intersection',function(o){var k=K(o),r=new Set();for(var v of this)if(k.has(v))r.add(v);return r});"
"D(S,'difference',function(o){var k=K(o),r=new Set();for(var v of this)if(!k.has(v))r.add(v);return r});"
"D(S,'symmetricDifference',function(o){var k=K(o),r=new Set(this);for(var v of k){if(this.has(v))r.delete(v);else r.add(v)}return r});"
"D(S,'isSubsetOf',function(o){var k=K(o);for(var v of this)if(!k.has(v))return false;return true});"
"D(S,'isSupersetOf',function(o){for(var v of K(o))if(!this.has(v))return false;return true});"
"D(S,'isDisjointFrom',function(o){var k=K(o);for(var v of this)if(k.has(v))return false;return true});"
"if(typeof self.requestIdleCallback!=='function'){self.requestIdleCallback=function(cb){var s=Date.now();return setTimeout(function(){cb({didTimeout:false,timeRemaining:function(){return Math.max(0,50-(Date.now()-s))}})},1)};self.cancelIdleCallback=function(id){clearTimeout(id)}}"
"}catch(e){}})();";

// 小组件 HTML 里的模块脚本用了 iOS 16.3 JavaScriptCore 解析不了的语法（类静态块 static{…}、正则后行断言字面量），
// 整段脚本因此报 SyntaxError，“健康”等连接器小组件显示“此页面加载时间过长”。宿主页（skybridge）通过 MessagePort
// 把 {html} 发给沙箱 iframe，这里在发送前把这两种语法改写成等价写法：静态块→静态字段里的箭头函数，
// 后行断言→运行时 new RegExp（失败时去掉后行断言）。只改含这两种语法的 html，其他消息不动。
static const char *k_wk_syntaxfix_js =
"(function(){if(window.__cFixHooked)return;window.__cFixHooked=1;\n"
"function __cFixSyntax(src) {\n"
"  var out = '', i = 0, n = src.length, sb = 0;\n"
"  function skipStr(j, q) { j++; while (j < n) { var c = src[j]; if (c === '\\\\') { j += 2; continue; } if (c === q) return j + 1; if (q === '`' && c === '$' && src[j + 1] === '{') { j = skipBraces(j + 1); continue; } j++; } return j; }\n"
"  function skipRe(j) { j++; var cls = false; while (j < n) { var c = src[j]; if (c === '\\\\') { j += 2; continue; } if (c === '[') cls = true; else if (c === ']') cls = false; else if (c === '/' && !cls) { j++; while (j < n && /[a-z]/.test(src[j])) j++; return j; } else if (c === '\\n') return j; j++; } return j; }\n"
"  function skipBraces(j) { var d = 0; while (j < n) { var c = src[j];\n"
"      if (c === '\"' || c === \"'\" || c === '`') { j = skipStr(j, c); continue; }\n"
"      if (c === '/' && src[j + 1] === '/') { while (j < n && src[j] !== '\\n') j++; continue; }\n"
"      if (c === '/' && src[j + 1] === '*') { j = src.indexOf('*/', j + 2); j = j < 0 ? n : j + 2; continue; }\n"
"      if (c === '/') { var k = j - 1; while (k >= 0 && /\\s/.test(src[k])) k--; if (k < 0 || /[(,=:[!&|?{};+\\-*%<>~^]/.test(src[k]) || /\\b(return|typeof|case|do|else|in|of|void|yield|await)$/.test(src.slice(Math.max(0, k - 6), k + 1))) { j = skipRe(j); continue; } }\n"
"      if (c === '{') d++; else if (c === '}') { d--; if (d === 0) return j + 1; }\n"
"      j++; } return j; }\n"
"  var re = /static\\s*\\{|\\/\\(\\?<[=!]/g, m;\n"
"  while ((m = re.exec(src))) {\n"
"    var at = m.index, k = at - 1; while (k >= 0 && /\\s/.test(src[k])) k--;\n"
"    if (m[0][0] === 's') {\n"
"      if (k < 0 || '};{'.indexOf(src[k]) < 0 || /[\\w$.]/.test(src[at - 1] || '')) continue;\n"
"      var open = src.indexOf('{', at), end = skipBraces(open);\n"
"      out += src.slice(i, at) + 'static __csb' + (sb++) + '=(()=>{' + src.slice(open + 1, end - 1) + '})();';\n"
"      i = end; re.lastIndex = end;\n"
"    } else {\n"
"      if (k >= 0 && /[\\w$)\\]]/.test(src[k]) && !/\\b(return|typeof|case|in|of)$/.test(src.slice(Math.max(0, k - 6), k + 1))) continue;\n"
"      var e = skipRe(at), lit = src.slice(at, e), last = lit.lastIndexOf('/');\n"
"      var body = lit.slice(1, last), flags = lit.slice(last + 1);\n"
"      out += src.slice(i, at) + '(function(s,f){try{return new RegExp(s,f)}catch(x){return new RegExp(s.replace(/\\\\(\\\\?<[=!](?:\\\\\\\\.|\\\\[(?:\\\\\\\\.|[^\\\\]])*\\\\]|[^()])*\\\\)/g,\"\"),f)}})(' + JSON.stringify(body) + ',\"' + flags + '\")';\n"
"      i = e; re.lastIndex = e;\n"
"    }\n"
"  }\n"
"  return i === 0 ? src : out + src.slice(i);\n"
"}\n"
"var NEED=/static\\s*\\{|\\/\\(\\?<[=!]/;var pp=MessagePort.prototype.postMessage;\n"
"MessagePort.prototype.postMessage=function(d){try{if(Array.isArray(d))for(var i=0;i<d.length;i++){var o=d[i];if(o&&typeof o.html==='string'&&NEED.test(o.html))o.html=__cFixSyntax(o.html)}}catch(e){}return pp.apply(this,arguments)};\n"
"})();\n";

static IMP g_orig_wk_init_frame_config;
static id g_wk_polyfill_script;
static int g_wk_polyfill_notes;

static void compat_wk_add_polyfill(id config) {
    if (!config || !g_wk_polyfill_script) return;
    id ucc = ((id (*)(id, SEL))objc_msgSend)(config, sel_registerName("userContentController"));
    if (!ucc) return;
    id scripts = ((id (*)(id, SEL))objc_msgSend)(ucc, sel_registerName("userScripts"));
    if (scripts && ((BOOL (*)(id, SEL, id))objc_msgSend)(scripts, sel_registerName("containsObject:"), g_wk_polyfill_script)) return;
    ((void (*)(id, SEL, id))objc_msgSend)(ucc, sel_registerName("addUserScript:"), g_wk_polyfill_script);
    if (g_wk_polyfill_notes < 2) { g_wk_polyfill_notes++; ios16compat_note("[iOS16Compat] 网页已补齐新 JS 接口与语法改写（Promise.withResolvers、静态块等）"); }
}

static id compat_wk_init_frame_config(id self, SEL _cmd, compat_rect_t frame, id config) {
    compat_wk_add_polyfill(config);
    return ((id (*)(id, SEL, compat_rect_t, id))g_orig_wk_init_frame_config)(self, _cmd, frame, config);
}

static void compat_install_wk_polyfill(void *unused) {
    (void)unused;
    Class cls = objc_getClass("WKWebView");
    Class us = objc_getClass("WKUserScript");
    if (!cls || !us) { ios16compat_note("[iOS16Compat] 网页接口补齐：WebKit 未加载，未启用"); return; }
    char *js = malloc(strlen(k_wk_polyfill_js) + strlen(k_wk_syntaxfix_js) + 2);
    if (!js) return;
    strcpy(js, k_wk_polyfill_js); strcat(js, "\n"); strcat(js, k_wk_syntaxfix_js);
    CFStringRef src = CFStringCreateWithCString(NULL, js, kCFStringEncodingUTF8);
    free(js);
    id script = ((id (*)(id, SEL))objc_msgSend)((id)us, sel_registerName("alloc"));
    // injectionTime 0 = 文档开始；forMainFrameOnly NO = 所有 frame（含跨域 iframe）
    script = ((id (*)(id, SEL, id, long, BOOL))objc_msgSend)(script, sel_registerName("initWithSource:injectionTime:forMainFrameOnly:"), (id)src, 0, NO);
    CFRelease(src);
    if (!script) return;
    g_wk_polyfill_script = script;
    Method m = class_getInstanceMethod(cls, sel_registerName("initWithFrame:configuration:"));
    if (!m) { ios16compat_note("[iOS16Compat] 网页接口补齐：找不到 initWithFrame:configuration:"); return; }
    g_orig_wk_init_frame_config = method_setImplementation(m, (IMP)compat_wk_init_frame_config);
    ios16compat_note("[iOS16Compat] 网页接口补齐与语法改写已启用");
}

__attribute__((constructor))
static void compat_schedule_wk_polyfill(void) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/compat_off_wkpolyfill.flag", getenv("HOME") ?: "");
    if (access(path, F_OK) == 0) return;
    dispatch_async_f(dispatch_get_main_queue(), NULL, compat_install_wk_polyfill);
}
