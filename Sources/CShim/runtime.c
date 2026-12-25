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
extern void ios16compat_surge_install(void);
void compat_surge16_install_c(void);
extern const char _compat_never_intent_result_mc __asm__("_$ss5NeverO10AppIntents12IntentResultACMc");
extern void *g_never_intent_result_wt[16];

__attribute__((used, aligned(8)))
void *_compat_gge_wp_storage[16] __asm__("_$s7SwiftUI20_GeometryGroupEffectVAA12ViewModifierAAWP");

__attribute__((used, aligned(8)))
void *_compat_cuc_wp_storage[16] __asm__("_$s5UIKit33UIContentUnavailableConfigurationVAA0bD0AAWP");

// ============================================================================
// iOS 17+ UIKit ObjC Selector 运行时动态补齐 (class_addMethod 仅在系统缺失时注入)
// ============================================================================
static long compat_ret_long_1(id self, SEL _cmd) { return 1; } // UISceneCaptureStateInactive / UIImageDynamicRangeStandard
static long compat_ret_long_0(id self, SEL _cmd) { return 0; }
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

// ---- iOS 17/18 新增、应用未做版本判断就直接调用的方法（2026-12-23 排查结果） ----
#define MSGC(R, ...) ((R(*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

// CASpringAnimation：按“感知时长 + 回弹”换算弹簧参数（质量为 1）
static id compat_ca_spring_init(id self, SEL _cmd, double duration, double bounce) {
    double w = 2 * 3.14159265358979323846 / (duration > 0.001 ? duration : 0.001);
    if (bounce > 1) bounce = 1;
    if (bounce < -0.99) bounce = -0.99;
    self = MSGC(id)(self, sel_registerName("init"));
    MSGC(void, double)(self, sel_registerName("setMass:"), 1.0);
    MSGC(void, double)(self, sel_registerName("setStiffness:"), w * w);
    MSGC(void, double)(self, sel_registerName("setDamping:"), 2 * w * (bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)));
    MSGC(void, double)(self, sel_registerName("setDuration:"), MSGC(double)(self, sel_registerName("settlingDuration")));
    return self;
}

// WKWebsiteDataStore：按标识区分的数据存储（iOS 17）在旧系统统一使用默认存储，保留登录状态
static id compat_web_store_for_identifier(id self, SEL _cmd, id identifier) {
    return MSGC(id)(self, sel_registerName("defaultDataStore"));
}
static void compat_remove_web_store(id self, SEL _cmd, id identifier, void *completion) {
    struct compat_block_literal *blk = completion;
    if (blk && blk->invoke) ((void (*)(void *, id))blk->invoke)(blk, nil);
}

// Metal：带步长参数的版本（iOS 17）转为旧接口；步长与顶点描述一致时结果相同
static void compat_mtl_buf_stride(id self, SEL _cmd, id buf, unsigned long offset, unsigned long stride, unsigned long index) {
    MSGC(void, id, unsigned long, unsigned long)(self, sel_registerName("setVertexBuffer:offset:atIndex:"), buf, offset, index);
}
static void compat_mtl_bufoff_stride(id self, SEL _cmd, unsigned long offset, unsigned long stride, unsigned long index) {
    MSGC(void, unsigned long, unsigned long)(self, sel_registerName("setVertexBufferOffset:atIndex:"), offset, index);
}
static void compat_mtl_bytes_stride(id self, SEL _cmd, const void *bytes, unsigned long len, unsigned long stride, unsigned long index) {
    MSGC(void, const void *, unsigned long, unsigned long)(self, sel_registerName("setVertexBytes:length:atIndex:"), bytes, len, index);
}
static void compat_mtl_cbuf_stride(id self, SEL _cmd, id buf, unsigned long offset, unsigned long stride, unsigned long index) {
    MSGC(void, id, unsigned long, unsigned long)(self, sel_registerName("setBuffer:offset:atIndex:"), buf, offset, index);
}
static void compat_mtl_cbufoff_stride(id self, SEL _cmd, unsigned long offset, unsigned long stride, unsigned long index) {
    MSGC(void, unsigned long, unsigned long)(self, sel_registerName("setBufferOffset:atIndex:"), offset, index);
}
static void compat_mtl_cbytes_stride(id self, SEL _cmd, const void *bytes, unsigned long len, unsigned long stride, unsigned long index) {
    MSGC(void, const void *, unsigned long, unsigned long)(self, sel_registerName("setBytes:length:atIndex:"), bytes, len, index);
}

static void compat_install_ios17_methods(void) {
    Class c;
// 系统已有（含父类）时不覆盖
#define ADD(name, imp, types) do { SEL s_ = sel_registerName(name); \
        if (!class_respondsToSelector(c, s_)) class_addMethod(c, s_, (IMP)(imp), types); } while (0)
    if ((c = objc_getClass("CASpringAnimation"))) ADD("initWithPerceptualDuration:bounce:", compat_ca_spring_init, "@@:dd");
    if ((c = objc_getClass("WKWebsiteDataStore"))) {
        c = object_getClass((id)c);
        ADD("dataStoreForIdentifier:", compat_web_store_for_identifier, "@@:@");
        ADD("removeDataStoreForIdentifier:completionHandler:", compat_remove_web_store, "v@:@@?");
    }
    if ((c = objc_getClass("MLModelConfiguration"))) {
        ADD("optimizationHints", compat_ret_nil, "@@:");
        ADD("setOptimizationHints:", compat_noop_1, "v@:@");
    }
    // Metal 编码器是驱动里的私有类，加在 NSObject 上即可覆盖所有实现
    if ((c = objc_getClass("NSObject"))) {
        ADD("setVertexBuffer:offset:attributeStride:atIndex:", compat_mtl_buf_stride, "v@:@QQQ");
        ADD("setVertexBufferOffset:attributeStride:atIndex:", compat_mtl_bufoff_stride, "v@:QQQ");
        ADD("setVertexBytes:length:attributeStride:atIndex:", compat_mtl_bytes_stride, "v@:^vQQQ");
        ADD("setBuffer:offset:attributeStride:atIndex:", compat_mtl_cbuf_stride, "v@:@QQQ");
        ADD("setBufferOffset:attributeStride:atIndex:", compat_mtl_cbufoff_stride, "v@:QQQ");
        ADD("setBytes:length:attributeStride:atIndex:", compat_mtl_cbytes_stride, "v@:^vQQQ");
    }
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

    // Surge 专用（surge16 分支）
    compat_surge16_install_c();
    ios16compat_surge_install();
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

// Surge 专用 C 部分（surge16 分支）
#include "surge16.c"
