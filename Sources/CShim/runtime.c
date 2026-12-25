// libiOS16Compat runtime part (C).
// - diagnostic trap for iOS 17+ APIs that are not implemented yet
// - small real implementations that are easier in C
#include <CoreFoundation/CoreFoundation.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <dlfcn.h>
#include <dispatch/dispatch.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CGGeometry.h>
#include <os/log.h>
#include <os/lock.h>
#include <objc/runtime.h>
#include <objc/message.h>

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
static double compat_ret_double_1(id self, SEL _cmd) { return 1.0; }
static float compat_ret_float_1(id self, SEL _cmd) { return 1.0f; }
static id compat_ret_tonemap_auto(id self, SEL _cmd) { return (id)CFSTR("automatic"); }
static void compat_noop_double(id self, SEL _cmd, double v) {}
static void compat_noop_float(id self, SEL _cmd, float v) {}
static void compat_noop_0(id self, SEL _cmd) {}
static void compat_noop_1(id self, SEL _cmd, id a) {}
static void compat_noop_bool(id self, SEL _cmd, signed char b) {}
static void compat_noop_long(id self, SEL _cmd, long v) {}

// UISheetPresentationController.Detent.identifier（iOS 16+）。Rex 的面板背景会读取它判断是否为全高档位；
// iOS 15 只有中、大两档（自定义档位已改用大档），按系统档位返回对应标识。
static id compat_detent_identifier(id self, SEL _cmd) {
    Class cls = object_getClass(self);
    SEL medium = sel_registerName("mediumDetent");
    int isMedium = 0;
    if (class_respondsToSelector(object_getClass((id)cls), medium)) {
        id m = ((id (*)(id, SEL))objc_msgSend)((id)cls, medium);
        isMedium = self == m || ((signed char (*)(id, SEL, id))objc_msgSend)(self, sel_registerName("isEqual:"), m);
    }
    const char *name = isMedium ? "UISheetPresentationControllerDetentIdentifierMedium"
                                : "UISheetPresentationControllerDetentIdentifierLarge";
    id *value = (id *)dlsym(RTLD_DEFAULT, name);
    if (value && *value) return *value;
    return isMedium ? (id)CFSTR("com.apple.UIKit.medium") : (id)CFSTR("com.apple.UIKit.large");
}

// UIView.anchorPoint（iOS 16+）：转到图层的同名属性
static CGPoint compat_view_anchor(id self, SEL _cmd) {
    id layer = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("layer"));
    return ((CGPoint (*)(id, SEL))objc_msgSend)(layer, sel_registerName("anchorPoint"));
}
static void compat_view_set_anchor(id self, SEL _cmd, CGPoint p) {
    id layer = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("layer"));
    ((void (*)(id, SEL, CGPoint))objc_msgSend)(layer, sel_registerName("setAnchorPoint:"), p);
}

// MLMultiArray getBytesWithHandler:（iOS 15.4+）：用 dataPointer 和各维步长算出范围
static void compat_ml_get_bytes(id self, SEL _cmd, void (^handler)(const void *, long)) {
    if (!handler) return;
    id shape = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("shape"));
    id strides = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("strides"));
    long type = ((long (*)(id, SEL))objc_msgSend)(self, sel_registerName("dataType"));
    const void *bytes = ((void *(*)(id, SEL))objc_msgSend)(self, sel_registerName("dataPointer"));
    long n = shape ? (long)CFArrayGetCount((CFArrayRef)shape) : 0, last = 0;
    for (long i = 0; i < n; i++) {
        long d = 0, st = 0;
        CFNumberGetValue((CFNumberRef)CFArrayGetValueAtIndex((CFArrayRef)shape, i), kCFNumberLongType, &d);
        CFNumberGetValue((CFNumberRef)CFArrayGetValueAtIndex((CFArrayRef)strides, i), kCFNumberLongType, &st);
        if (d <= 0) { last = -1; break; }
        last += (d - 1) * st;
    }
    handler(bytes, n && last >= 0 ? (last + 1) * ((type & 0xFFFF) / 8) : 0);
}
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

static void compat_vc_set_needs_orient(id self, SEL _cmd) {
    ((void (*)(id, SEL))objc_msgSend)((id)objc_getClass("UIViewController"), sel_registerName("attemptRotationToDeviceOrientation"));
}

static id compat_nclg_horiz_repeating(id self, SEL _cmd, id layoutSize, id subitem, long count) {
    return ((id (*)(id, SEL, id, id, long))objc_msgSend)(
        self, sel_registerName("horizontalGroupWithLayoutSize:subitem:count:"), layoutSize, subitem, count);
}

static id compat_nclg_vert_repeating(id self, SEL _cmd, id layoutSize, id subitem, long count) {
    return ((id (*)(id, SEL, id, id, long))objc_msgSend)(
        self, sel_registerName("verticalGroupWithLayoutSize:subitem:count:"), layoutSize, subitem, count);
}

static void compat_apply_badge_main(void *ctx) {
    long count = (long)(intptr_t)ctx;
    Class appCls = objc_getClass("UIApplication");
    if (!appCls) return;
    id app = ((id (*)(id, SEL))objc_msgSend)((id)appCls, sel_registerName("sharedApplication"));
    if (app) {
        ((void (*)(id, SEL, long))objc_msgSend)(app, sel_registerName("setApplicationIconBadgeNumber:"), count);
    }
}

static void compat_un_set_badge_count(id self, SEL _cmd, long count, void *completionHandler) {
    (void)self;
    (void)_cmd;
    Class thCls = objc_getClass("NSThread");
    signed char isMain = thCls ? ((signed char (*)(id, SEL))objc_msgSend)((id)thCls, sel_registerName("isMainThread")) : 0;
    if (isMain) {
        compat_apply_badge_main((void *)(intptr_t)count);
    } else {
        dispatch_async_f(dispatch_get_main_queue(), (void *)(intptr_t)count, compat_apply_badge_main);
    }
    if (completionHandler) {
        struct compat_block_literal *blk = (struct compat_block_literal *)completionHandler;
        if (blk->invoke) {
            ((void (*)(void *, id))blk->invoke)(completionHandler, nil);
        }
    }
}

static id compat_font_sys_size_weight_width(id self, SEL _cmd, double size, double weight, double width) {
    (void)_cmd;
    (void)width;
    return ((id (*)(id, SEL, double, double))objc_msgSend)(
        self, sel_registerName("systemFontOfSize:weight:"), size, weight);
}

static void compat_ws_request_geom_update(id self, SEL _cmd, id prefs, void *errorHandler) {
    (void)self;
    (void)_cmd;
    // Apple API 规定 errorHandler 仅在错误发生时触发且参数非空；成功路径调用 errorHandler(nil) 会导致 Swift 错误桥接崩溃
    (void)errorHandler;
    if (prefs && ((signed char (*)(id, SEL, SEL))objc_msgSend)(prefs, sel_registerName("respondsToSelector:"), sel_registerName("interfaceOrientations"))) {
        unsigned long mask = ((unsigned long (*)(id, SEL))objc_msgSend)(prefs, sel_registerName("interfaceOrientations"));
        int allowPortrait = (mask & ((1UL << 1) | (1UL << 2))) != 0;
        int allowLandscape = (mask & ((1UL << 3) | (1UL << 4))) != 0;
        if (!(allowPortrait && allowLandscape)) {
            long devOrient = 0;
            if (mask & (1UL << 3)) {
                devOrient = 3;
            } else if (mask & (1UL << 4)) {
                devOrient = 4;
            } else if (mask & (1UL << 1)) {
                devOrient = 1;
            } else if (mask & (1UL << 2)) {
                devOrient = 2;
            }
            if (devOrient != 0) {
                Class devCls = objc_getClass("UIDevice");
                Class numCls = objc_getClass("NSNumber");
                if (devCls && numCls) {
                    id curDev = ((id (*)(id, SEL))objc_msgSend)((id)devCls, sel_registerName("currentDevice"));
                    id nsNum = ((id (*)(id, SEL, long))objc_msgSend)((id)numCls, sel_registerName("numberWithInteger:"), devOrient);
                    if (curDev && nsNum) {
                        id key = (id)CFSTR("orientation");
                        ((void (*)(id, SEL, id, id))objc_msgSend)(curDev, sel_registerName("setValue:forKey:"), nsNum, key);
                    }
                }
            }
        }
    }
    Class vcCls = objc_getClass("UIViewController");
    if (vcCls) {
        ((void (*)(id, SEL))objc_msgSend)((id)vcCls, sel_registerName("attemptRotationToDeviceOrientation"));
    }
}

static void compat_install_objc_selectors(void) {
    Class tcCls139 = objc_getClass("UITraitCollection");
    if (tcCls139) {
        class_addMethod(object_getClass((id)tcCls139), sel_registerName("traitCollectionWithTraits:"), (IMP)compat_tc_with_traits, "@@:@?");
        class_addMethod(tcCls139, sel_registerName("traitCollectionByModifyingTraits:"), (IMP)compat_tc_by_modifying_traits, "@@:@?");
    }
    Class vcCls139 = objc_getClass("UIViewController");
    if (vcCls139) {
        class_addMethod(vcCls139, sel_registerName("preferredTransition"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(vcCls139, sel_registerName("setPreferredTransition:"), (IMP)compat_noop_1, "v@:@");
    }
    Class mtlCls139 = objc_getClass("MTLCompileOptions");
    if (mtlCls139) {
        class_addMethod(mtlCls139, sel_registerName("optimizationLevel"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(mtlCls139, sel_registerName("setOptimizationLevel:"), (IMP)compat_noop_long, "v@:q");
    }
    Class tcCls = objc_getClass("UITraitCollection");
    if (tcCls) {
        class_addMethod(tcCls, sel_registerName("sceneCaptureState"), (IMP)compat_ret_long_1, "q@:");
        class_addMethod(tcCls, sel_registerName("imageDynamicRange"), (IMP)compat_ret_long_1, "q@:");
        class_addMethod(object_getClass((id)tcCls), sel_registerName("traitCollectionWithImageDynamicRange:"), (IMP)compat_tc_with_dynamic_range, "@@:q");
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
        class_addMethod(wsCls, sel_registerName("requestGeometryUpdateWithPreferences:errorHandler:"), (IMP)compat_ws_request_geom_update, "v@:@@?");
        class_addMethod(wsCls, sel_registerName("effectiveGeometry"), (IMP)compat_ret_self, "@@:");
        class_addMethod(wsCls, sel_registerName("isInteractivelyResizing"), (IMP)compat_ret_no, "c@:");
    }
    Class fontCls = objc_getClass("UIFont");
    if (fontCls) {
        class_addMethod(object_getClass((id)fontCls), sel_registerName("systemFontOfSize:weight:width:"), (IMP)compat_font_sys_size_weight_width, "@@:ddd");
    }
    if (vcCls) {
        class_addMethod(vcCls, sel_registerName("setNeedsUpdateOfSupportedInterfaceOrientations"), (IMP)compat_vc_set_needs_orient, "v@:");
    }
    Class btnCls = objc_getClass("UIButton");
    if (btnCls) {
        class_addMethod(btnCls, sel_registerName("setPreferredBehavioralStyle:"), (IMP)compat_noop_long, "v@:q");
        class_addMethod(btnCls, sel_registerName("preferredMenuElementOrder"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(btnCls, sel_registerName("setPreferredMenuElementOrder:"), (IMP)compat_noop_long, "v@:q");
    }
    Class bbiCls = objc_getClass("UIBarButtonItem");
    if (bbiCls) {
        class_addMethod(bbiCls, sel_registerName("preferredMenuElementOrder"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(bbiCls, sel_registerName("setPreferredMenuElementOrder:"), (IMP)compat_noop_long, "v@:q");
    }
    Class cmcCls = objc_getClass("UIContextMenuConfiguration");
    if (cmcCls) {
        class_addMethod(cmcCls, sel_registerName("preferredMenuElementOrder"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(cmcCls, sel_registerName("setPreferredMenuElementOrder:"), (IMP)compat_noop_long, "v@:q");
    }
    Class nbCls = objc_getClass("UINavigationBar");
    if (nbCls) {
        class_addMethod(nbCls, sel_registerName("preferredBehavioralStyle"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(nbCls, sel_registerName("setPreferredBehavioralStyle:"), (IMP)compat_noop_long, "v@:q");
    }
    Class nclgCls = objc_getClass("NSCollectionLayoutGroup");
    if (nclgCls) {
        Class nclgMeta = object_getClass((id)nclgCls);
        class_addMethod(nclgMeta, sel_registerName("horizontalGroupWithLayoutSize:repeatingSubitem:count:"), (IMP)compat_nclg_horiz_repeating, "@@:@@q");
        class_addMethod(nclgMeta, sel_registerName("verticalGroupWithLayoutSize:repeatingSubitem:count:"), (IMP)compat_nclg_vert_repeating, "@@:@@q");
    }
    Class cvCls = objc_getClass("UICollectionView");
    if (cvCls) {
        class_addMethod(cvCls, sel_registerName("selfSizingInvalidation"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(cvCls, sel_registerName("setSelfSizingInvalidation:"), (IMP)compat_noop_long, "v@:q");
    }
    Class tvCls = objc_getClass("UITableView");
    if (tvCls) {
        class_addMethod(tvCls, sel_registerName("selfSizingInvalidation"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(tvCls, sel_registerName("setSelfSizingInvalidation:"), (IMP)compat_noop_long, "v@:q");
    }
    Class sheetCls = objc_getClass("UISheetPresentationController");
    if (sheetCls) {
        class_addMethod(sheetCls, sel_registerName("invalidateDetents"), (IMP)compat_noop_0, "v@:");
    }
    Class detentCls = objc_getClass("UISheetPresentationControllerDetent");
    if (detentCls) {
        class_addMethod(detentCls, sel_registerName("identifier"), (IMP)compat_detent_identifier, "@@:");
    }
    if (viewCls) {
        class_addMethod(viewCls, sel_registerName("anchorPoint"), (IMP)compat_view_anchor, "{CGPoint=dd}@:");
        class_addMethod(viewCls, sel_registerName("setAnchorPoint:"), (IMP)compat_view_set_anchor, "v@:{CGPoint=dd}");
    }
    if (bbiCls) {
        class_addMethod(bbiCls, sel_registerName("isHidden"), (IMP)compat_ret_no, "c@:");
        class_addMethod(bbiCls, sel_registerName("setHidden:"), (IMP)compat_noop_bool, "v@:c");
    }
    Class pageCls = objc_getClass("UIPageControl");
    if (pageCls) {
        class_addMethod(pageCls, sel_registerName("direction"), (IMP)compat_ret_long_0, "q@:");
        class_addMethod(pageCls, sel_registerName("setDirection:"), (IMP)compat_noop_long, "v@:q");
    }
    Class mlArrCls = objc_getClass("MLMultiArray");
    if (mlArrCls) {
        class_addMethod(mlArrCls, sel_registerName("getBytesWithHandler:"), (IMP)compat_ml_get_bytes, "v@:@?");
    }
    Class scrCls = objc_getClass("UIScreen");
    if (scrCls) {
        class_addMethod(scrCls, sel_registerName("currentEDRHeadroom"), (IMP)compat_ret_double_1, "d@:");
        class_addMethod(scrCls, sel_registerName("potentialEDRHeadroom"), (IMP)compat_ret_double_1, "d@:");
    }
    if (layerCls) {
        class_addMethod(layerCls, sel_registerName("toneMapMode"), (IMP)compat_ret_tonemap_auto, "@@:");
        class_addMethod(layerCls, sel_registerName("setToneMapMode:"), (IMP)compat_noop_1, "v@:@");
        class_addMethod(layerCls, sel_registerName("contentsHeadroom"), (IMP)compat_ret_double_1, "d@:");
        class_addMethod(layerCls, sel_registerName("setContentsHeadroom:"), (IMP)compat_noop_double, "v@:d");
    }
    Class mlCls = objc_getClass("CAMetalLayer");
    if (mlCls) {
        class_addMethod(mlCls, sel_registerName("wantsExtendedDynamicRangeContent"), (IMP)compat_ret_no, "c@:");
        class_addMethod(mlCls, sel_registerName("setWantsExtendedDynamicRangeContent:"), (IMP)compat_noop_bool, "v@:c");
        class_addMethod(mlCls, sel_registerName("EDRMetadata"), (IMP)compat_ret_nil, "@@:");
        class_addMethod(mlCls, sel_registerName("setEDRMetadata:"), (IMP)compat_noop_1, "v@:@");
    }
    Class avpCls = objc_getClass("AVPlayer");
    if (!avpCls) {
        dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY);
        avpCls = objc_getClass("AVPlayer");
    }
    if (avpCls) {
        class_addMethod(avpCls, sel_registerName("defaultRate"), (IMP)compat_ret_float_1, "f@:");
        class_addMethod(avpCls, sel_registerName("setDefaultRate:"), (IMP)compat_noop_float, "v@:f");
    }
    Class unCls = objc_getClass("UNUserNotificationCenter");
    if (!unCls) {
        dlopen("/System/Library/Frameworks/UserNotifications.framework/UserNotifications", RTLD_LAZY);
        unCls = objc_getClass("UNUserNotificationCenter");
    }
    if (unCls) {
        class_addMethod(unCls, sel_registerName("setBadgeCount:withCompletionHandler:"), (IMP)compat_un_set_badge_count, "v@:q@?");
    }
}

// iOS 16.0 新增可写全局常量（在 iOS 15.x 兜底，iOS 16+ 构造函数中自动透传原生指针）
__attribute__((used, visibility("default")))
CFStringRef UIWindowSceneSessionRoleExternalDisplayNonInteractive = CFSTR("UIWindowSceneSessionRoleExternalDisplayNonInteractive");

__attribute__((used, visibility("default")))
CFStringRef kCGColorSpaceITUR_709_HLG = CFSTR("kCGColorSpaceITUR_2100_HLG");

__attribute__((used, visibility("default")))
CFStringRef kCGColorSpaceITUR_709_PQ = CFSTR("kCGColorSpaceITUR_2100_PQ");

// iOS 16.0 (20A362) 缺失的 CoreMedia 常量（头文件标 ios(16.0)，实际 16.1 起导出）
// 编译期初始化为原生字符串值，确保任意时机读取均有效；
// 运行在 iOS 16.1+ 时在构造函数内自动更新为 CoreMedia 原生指针。
__attribute__((used, visibility("default")))
CFStringRef kCMSampleAttachmentKey_HDR10PlusPerFrameData = CFSTR("HDR10PlusPerFrameData");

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
    void *cg_handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY | RTLD_NOLOAD);
    if (!cg_handle) {
        cg_handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
    }
    if (cg_handle) {
        CFStringRef *n709hlg = (CFStringRef *)dlsym(cg_handle, "kCGColorSpaceITUR_709_HLG");
        CFStringRef *n2100hlg = (CFStringRef *)dlsym(cg_handle, "kCGColorSpaceITUR_2100_HLG");
        if (n709hlg && *n709hlg) {
            kCGColorSpaceITUR_709_HLG = *n709hlg;
        } else if (n2100hlg && *n2100hlg) {
            kCGColorSpaceITUR_709_HLG = *n2100hlg;
        }
        CFStringRef *n709pq = (CFStringRef *)dlsym(cg_handle, "kCGColorSpaceITUR_709_PQ");
        CFStringRef *n2100pq = (CFStringRef *)dlsym(cg_handle, "kCGColorSpaceITUR_2100_PQ");
        if (n709pq && *n709pq) {
            kCGColorSpaceITUR_709_PQ = *n709pq;
        } else if (n2100pq && *n2100pq) {
            kCGColorSpaceITUR_709_PQ = *n2100pq;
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

// ============================================================================
// Swift 5.5 (iOS 15.0-15.2) libswift_Concurrency.dylib 取消持锁防重入保护层
// 修复 TaskGroup.cancelAll / Task.cancel 执行取消回调时同步再次触发 Task.cancel
// 导致的 os_unfair_lock 递归自锁 (_os_unfair_lock_recursive_abort / SIGTRAP)。
// ============================================================================
extern void *swift_retain(void *object);
extern void swift_release(void *object);
extern void compat_cancellation_handler_thunk(void);

typedef void (*compat_task_cancel_fn)(void *, const void *, const void *, const void *);
typedef void (*compat_tg_cancelall_fn)(void *, const void *);
typedef void (*compat_ttg_cancelall_fn)(void *, const void *, const void *, const void *);
typedef void (*compat_tg_destroy_fn)(void *);
typedef void *(*compat_add_cancel_handler_fn)(void *, void *);
typedef void (*compat_remove_cancel_handler_fn)(void *);

static compat_task_cancel_fn g_orig_task_cancel = NULL;
static compat_tg_cancelall_fn g_orig_tg_cancel_all = NULL;
static compat_ttg_cancelall_fn g_orig_ttg_cancel_all = NULL;
static compat_tg_destroy_fn g_orig_tg_destroy = NULL;
static compat_add_cancel_handler_fn g_orig_add_cancel_handler = NULL;
static compat_remove_cancel_handler_fn g_orig_remove_cancel_handler = NULL;

static void init_concurrency_syms_once(void *ctx) {
    (void)ctx;
    void *h = dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_LAZY | RTLD_NOLOAD);
    if (!h) {
        h = dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_LAZY);
    }
    if (!h) return;
    g_orig_task_cancel = (compat_task_cancel_fn)dlsym(h, "$sScT6cancelyyF");
    g_orig_tg_cancel_all = (compat_tg_cancelall_fn)dlsym(h, "$sScG9cancelAllyyF");
    g_orig_ttg_cancel_all = (compat_ttg_cancelall_fn)dlsym(h, "$sScg9cancelAllyyF");
    g_orig_tg_destroy = (compat_tg_destroy_fn)dlsym(h, "swift_taskGroup_destroy");
    g_orig_add_cancel_handler = (compat_add_cancel_handler_fn)dlsym(h, "swift_task_addCancellationHandler");
    g_orig_remove_cancel_handler = (compat_remove_cancel_handler_fn)dlsym(h, "swift_task_removeCancellationHandler");
}

static inline void ensure_concurrency_syms(void) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, init_concurrency_syms_once);
}

enum {
    COMPAT_CANCEL_TASK = 1,
    COMPAT_CANCEL_TG = 2,
    COMPAT_CANCEL_TTG = 3
};

typedef struct {
    int kind;
    void *arg0;
    const void *arg1;
    const void *arg2;
    const void *arg3;
} CompatCancelItem;

#define COMPAT_TLS_INLINE_CAP 64

typedef struct {
    int managed_depth;
    int handler_depth;
    int flushing;
    void *destroying_group;
    size_t count;
    CompatCancelItem inline_items[COMPAT_TLS_INLINE_CAP];
    CompatCancelItem *overflow;
    size_t overflow_cap;
} CompatCancelTLS;

static _Thread_local CompatCancelTLS g_cancel_tls;

static int compat_tls_push(CompatCancelTLS *tls, int kind, void *arg0,
                           const void *arg1, const void *arg2, const void *arg3) {
    CompatCancelItem *slot = NULL;
    if (tls->count < COMPAT_TLS_INLINE_CAP) {
        slot = &tls->inline_items[tls->count++];
    } else {
        size_t oidx = tls->count - COMPAT_TLS_INLINE_CAP;
        if (oidx >= tls->overflow_cap) {
            size_t new_cap = tls->overflow_cap ? tls->overflow_cap * 2 : 64;
            CompatCancelItem *new_buf = (CompatCancelItem *)realloc(
                tls->overflow, new_cap * sizeof(CompatCancelItem));
            if (!new_buf) return 0;
            tls->overflow = new_buf;
            tls->overflow_cap = new_cap;
        }
        slot = &tls->overflow[oidx];
        tls->count++;
    }
    slot->kind = kind;
    slot->arg0 = arg0;
    slot->arg1 = arg1;
    slot->arg2 = arg2;
    slot->arg3 = arg3;
    return 1;
}

static void compat_tls_drain(CompatCancelTLS *tls) {
    if (tls->count == 0) return;
    tls->flushing = 1;
    size_t idx = 0;
    while (idx < tls->count) {
        CompatCancelItem item = (idx < COMPAT_TLS_INLINE_CAP)
            ? tls->inline_items[idx]
            : tls->overflow[idx - COMPAT_TLS_INLINE_CAP];
        idx++;
        if (item.kind == COMPAT_CANCEL_TASK) {
            if (g_orig_task_cancel) {
                tls->managed_depth++;
                g_orig_task_cancel(item.arg0, item.arg1, item.arg2, item.arg3);
                tls->managed_depth--;
            }
            if (item.arg0) swift_release(item.arg0);
        } else if (item.kind == COMPAT_CANCEL_TG) {
            if (item.arg0 && item.arg0 == tls->destroying_group) continue;
            if (g_orig_tg_cancel_all) {
                tls->managed_depth++;
                g_orig_tg_cancel_all(item.arg0, item.arg1);
                tls->managed_depth--;
            }
        } else if (item.kind == COMPAT_CANCEL_TTG) {
            if (item.arg0 && item.arg0 == tls->destroying_group) continue;
            if (g_orig_ttg_cancel_all) {
                tls->managed_depth++;
                g_orig_ttg_cancel_all(item.arg0, item.arg1, item.arg2, item.arg3);
                tls->managed_depth--;
            }
        }
    }
    tls->count = 0;
    if (tls->overflow) {
        free(tls->overflow);
        tls->overflow = NULL;
        tls->overflow_cap = 0;
    }
    tls->flushing = 0;
}

typedef struct {
    void *task;
    const void *succ_type;
    const void *fail_type;
    const void *fail_wt;
} CompatAsyncCancelWork;

void compat_concurrency_Task_cancel(void *task, const void *succ_type,
                                    const void *fail_type, const void *fail_wt);

static void compat_async_cancel_worker(void *ctx) {
    CompatAsyncCancelWork *w = (CompatAsyncCancelWork *)ctx;
    if (!w) return;
    compat_concurrency_Task_cancel(w->task, w->succ_type, w->fail_type, w->fail_wt);
    if (w->task) swift_release(w->task);
    free(w);
}

void compat_concurrency_handler_enter(void) {
    g_cancel_tls.handler_depth++;
}

void compat_concurrency_handler_exit(void) {
    if (g_cancel_tls.handler_depth > 0) {
        g_cancel_tls.handler_depth--;
    }
}

void compat_concurrency_Task_cancel(void *task, const void *succ_type,
                                    const void *fail_type, const void *fail_wt) {
    ensure_concurrency_syms();
    CompatCancelTLS *tls = &g_cancel_tls;
    if (tls->managed_depth > 0) {
        if (task) swift_retain(task);
        if (!compat_tls_push(tls, COMPAT_CANCEL_TASK, task, succ_type, fail_type, fail_wt)) {
            if (task) swift_release(task);
        }
        return;
    }
    if (tls->handler_depth > 0) {
        CompatAsyncCancelWork *w = (CompatAsyncCancelWork *)malloc(sizeof(CompatAsyncCancelWork));
        if (w) {
            if (task) swift_retain(task);
            w->task = task;
            w->succ_type = succ_type;
            w->fail_type = fail_type;
            w->fail_wt = fail_wt;
            dispatch_async_f(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0),
                             w, compat_async_cancel_worker);
        }
        return;
    }
    if (g_orig_task_cancel) {
        tls->managed_depth++;
        g_orig_task_cancel(task, succ_type, fail_type, fail_wt);
        tls->managed_depth--;
        if (tls->managed_depth == 0 && !tls->flushing) {
            compat_tls_drain(tls);
        }
    }
}

void compat_concurrency_TaskGroup_cancelAll(void *group, const void *child_result_type) {
    ensure_concurrency_syms();
    CompatCancelTLS *tls = &g_cancel_tls;
    if (tls->managed_depth > 0) {
        if (group && group == tls->destroying_group) return;
        compat_tls_push(tls, COMPAT_CANCEL_TG, group, child_result_type, NULL, NULL);
        return;
    }
    if (g_orig_tg_cancel_all) {
        tls->managed_depth++;
        g_orig_tg_cancel_all(group, child_result_type);
        tls->managed_depth--;
        if (tls->managed_depth == 0 && !tls->flushing) {
            compat_tls_drain(tls);
        }
    }
}

void compat_concurrency_ThrowingTaskGroup_cancelAll(void *group, const void *child_result_type,
                                                     const void *fail_type, const void *fail_wt) {
    ensure_concurrency_syms();
    CompatCancelTLS *tls = &g_cancel_tls;
    if (tls->managed_depth > 0) {
        if (group && group == tls->destroying_group) return;
        compat_tls_push(tls, COMPAT_CANCEL_TTG, group, child_result_type, fail_type, fail_wt);
        return;
    }
    if (g_orig_ttg_cancel_all) {
        tls->managed_depth++;
        g_orig_ttg_cancel_all(group, child_result_type, fail_type, fail_wt);
        tls->managed_depth--;
        if (tls->managed_depth == 0 && !tls->flushing) {
            compat_tls_drain(tls);
        }
    }
}

void compat_concurrency_taskGroup_destroy(void *group) {
    ensure_concurrency_syms();
    CompatCancelTLS *tls = &g_cancel_tls;
    if (g_orig_tg_destroy) {
        void *prev_destroying = tls->destroying_group;
        tls->destroying_group = group;
        tls->managed_depth++;
        g_orig_tg_destroy(group);
        tls->managed_depth--;
        tls->destroying_group = prev_destroying;
        if (tls->managed_depth == 0 && !tls->flushing) {
            compat_tls_drain(tls);
        }
    }
}

// 第二层保护: 拦截 _swift_task_addCancellationHandler / removeCancellationHandler
typedef struct CompatCancelHandlerNode {
    void *real_fn;                          // +0  (ASM thunk 通过 x20 读取)
    void *real_ctx;                         // +8  (ASM thunk 通过 x20 读取)
    void *record;                           // +16
    struct CompatCancelHandlerNode *next;   // +24
} CompatCancelHandlerNode;

#define COMPAT_CANCEL_MAP_BUCKETS 1024
static os_unfair_lock g_cancel_map_lock = OS_UNFAIR_LOCK_INIT;
static CompatCancelHandlerNode *g_cancel_map[COMPAT_CANCEL_MAP_BUCKETS];

static inline size_t compat_ptr_hash(const void *p) {
    uintptr_t v = (uintptr_t)p;
    v ^= v >> 16;
    v *= 0x9e3779b97f4a7c15ULL;
    return (size_t)((v >> 32) ^ v) & (COMPAT_CANCEL_MAP_BUCKETS - 1);
}

void *compat_concurrency_addCancellationHandler(void *real_fn, void *real_ctx) {
    ensure_concurrency_syms();
    if (!g_orig_add_cancel_handler) return NULL;
    CompatCancelHandlerNode *node = (CompatCancelHandlerNode *)malloc(sizeof(CompatCancelHandlerNode));
    if (!node) {
        return g_orig_add_cancel_handler(real_fn, real_ctx);
    }
    node->real_fn = real_fn;
    node->real_ctx = real_ctx;
    node->record = NULL;
    node->next = NULL;

    // 在无锁状态注册，若任务已取消则会同步经 thunk 进入 handler_enter/exit
    void *rec = g_orig_add_cancel_handler((void *)&compat_cancellation_handler_thunk, node);
    if (!rec) {
        free(node);
        return NULL;
    }

    os_unfair_lock_lock(&g_cancel_map_lock);
    node->record = rec;
    size_t b = compat_ptr_hash(rec);
    node->next = g_cancel_map[b];
    g_cancel_map[b] = node;
    os_unfair_lock_unlock(&g_cancel_map_lock);
    return rec;
}

void compat_concurrency_removeCancellationHandler(void *rec) {
    ensure_concurrency_syms();
    CompatCancelHandlerNode *found = NULL;
    if (rec != NULL) {
        os_unfair_lock_lock(&g_cancel_map_lock);
        size_t b = compat_ptr_hash(rec);
        CompatCancelHandlerNode **pp = &g_cancel_map[b];
        while (*pp) {
            if ((*pp)->record == rec) {
                found = *pp;
                *pp = found->next;
                break;
            }
            pp = &(*pp)->next;
        }
        os_unfair_lock_unlock(&g_cancel_map_lock);
    }
    if (g_orig_remove_cancel_handler) {
        g_orig_remove_cancel_handler(rec);
    }
    if (found) free(found);
}

// iOS 17 的公开键名；iOS 15 上使用作用相同的旧键名
__attribute__((used, visibility("default")))
CFStringRef AVURLAssetOverrideMIMETypeKey = CFSTR("AVURLAssetOutOfBandMIMETypeKey");

// iOS 16 的路径布尔运算。Rex 在结果为空时会改用等比缩放计算轮廓，因此返回空即可
__attribute__((used, visibility("default")))
const void *CGPathCreateCopyByUnioningPath(const void *path, const void *mask, _Bool evenOdd) {
    (void)path; (void)mask; (void)evenOdd;
    return NULL;
}
__attribute__((used, visibility("default")))
const void *CGPathCreateCopyBySubtractingPath(const void *path, const void *mask, _Bool evenOdd) {
    (void)path; (void)mask; (void)evenOdd;
    return NULL;
}

// ============================================================================
// iOS 17 Core Data 分阶段迁移：选项键常量；versionChecksum 与选项过滤在 CompatCoreDataStaged17.swift
// ============================================================================
__attribute__((used, visibility("default")))
const CFStringRef NSPersistentStoreStagedMigrationManagerOptionKey = CFSTR("NSPersistentStoreStagedMigrationManagerOptionKey");

extern void ios15compat_install_coredata17(void);
__attribute__((constructor)) static void install_coredata17(void) { ios15compat_install_coredata17(); }

// ============================================================================
// iOS 16 VideoToolbox 画面旋转会话（VTPixelRotationSession）：iOS 15 没有，创建时如实返回错误，应用走自己的退路
// ============================================================================
#define COMPAT_VT_PARAM_ERR (-12902)  /* kVTParameterErr */
__attribute__((used, visibility("default")))
int32_t VTPixelRotationSessionCreate(CFAllocatorRef allocator, void **sessionOut) {
    (void)allocator;
    if (sessionOut) *sessionOut = NULL;
    return COMPAT_VT_PARAM_ERR;
}
__attribute__((used, visibility("default")))
void VTPixelRotationSessionInvalidate(void *session) { (void)session; }
__attribute__((used, visibility("default")))
int32_t VTPixelRotationSessionRotateImage(void *session, void *src, void *dst) {
    (void)session; (void)src; (void)dst;
    return COMPAT_VT_PARAM_ERR;
}
__attribute__((used, visibility("default"))) const CFStringRef kVTPixelRotationPropertyKey_Rotation = CFSTR("Rotation");
__attribute__((used, visibility("default"))) const CFStringRef kVTPixelRotationPropertyKey_FlipHorizontalOrientation = CFSTR("FlipHorizontalOrientation");
__attribute__((used, visibility("default"))) const CFStringRef kVTPixelRotationPropertyKey_FlipVerticalOrientation = CFSTR("FlipVerticalOrientation");
__attribute__((used, visibility("default"))) const CFStringRef kVTRotation_0 = CFSTR("0");
__attribute__((used, visibility("default"))) const CFStringRef kVTRotation_CW90 = CFSTR("CW90");
__attribute__((used, visibility("default"))) const CFStringRef kVTRotation_180 = CFSTR("180");
__attribute__((used, visibility("default"))) const CFStringRef kVTRotation_CCW90 = CFSTR("CCW90");

// ============================================================================
// iOS 17：+[UIImageConfiguration configurationWithLocale:]（SenPlayer 设置页用到；iOS 15/16 没有）。
// 返回不带额外特征的配置（与传入 nil 区域时系统的结果一致）。移植自 senplayer16。
// ============================================================================
#include <objc/runtime.h>
#include <objc/message.h>
// iOS 17：+[UIImageConfiguration configurationWithTraitCollection:]。iOS 13 起已有同名实例方法，
// 以“未指定”的符号配置为底套上特征（传 nil 时就是未指定配置）。F8 日志：该类方法缺失被安全网忽略、返回 nil，
// 而 configurationWithLocale: 原先也是转调它，同样拿到 nil。
static id compat_image_config_with_traits(id cls, SEL cmd, id traits) {
    (void)cls; (void)cmd;
    Class sym = objc_getClass("UIImageSymbolConfiguration");
    if (!sym) return (id)0;
    id base = ((id(*)(id, SEL))objc_msgSend)((id)sym, sel_registerName("unspecifiedConfiguration"));
    if (base && traits)
        base = ((id(*)(id, SEL, id))objc_msgSend)(base, sel_registerName("configurationWithTraitCollection:"), traits);
    return base;
}
static id compat_image_config_with_locale(id cls, SEL cmd, id locale) {
    (void)cmd; (void)locale;
    return compat_image_config_with_traits(cls, cmd, (id)0);
}
// F5 实测（iOS 15.2）仍报找不到该方法，原因未明：这里改为三重保险并记录安装状态——
// 构造时安装；主线程启动后再装一次；再给 UIImageConfiguration 加 +resolveClassMethod:，
// 调用时若仍找不到就当场补上。状态写入 Documents/iOS16Compat.log，并附在闪退报告里。
static char g_imgcfg_state[160];
static void imgcfg_state(const char *step, int code) {
    size_t n = strlen(g_imgcfg_state);
    if (n < sizeof g_imgcfg_state - 24)
        snprintf(g_imgcfg_state + n, sizeof g_imgcfg_state - n, "%s%s=%d", n ? " " : "imgcfgLocale ", step, code);
    if (!gCRAnnotations.message) gCRAnnotations.message = (uint64_t)(uintptr_t)g_imgcfg_state;
    char line[200];
    snprintf(line, sizeof line, "[iOS15Compat] UIImageConfiguration configurationWithLocale: %s=%d", step, code);
    compat_log_file(line);
}
static int imgcfg_add(void) {
    Class c = objc_getClass("UIImageConfiguration");
    if (!c) return -1;
    Class meta = object_getClass((id)c);
    SEL st = sel_registerName("configurationWithTraitCollection:");
    if (!class_getInstanceMethod(meta, st))
        class_addMethod(meta, st, (IMP)compat_image_config_with_traits, "@@:@");
    SEL sel = sel_registerName("configurationWithLocale:");
    if (class_getInstanceMethod(meta, sel)) return 2;          // 已有（系统自带或已补）
    return class_addMethod(meta, sel, (IMP)compat_image_config_with_locale, "@@:@") ? 1 : 0;
}
static BOOL compat_imgcfg_resolve(id cls, SEL cmd, SEL sel) {
    (void)cls; (void)cmd;
    if (sel == sel_registerName("configurationWithLocale:") || sel == sel_registerName("configurationWithTraitCollection:")) {
        int r = imgcfg_add();
        imgcfg_state("resolve", r);
        return r > 0;
    }
    return NO;
}
static void imgcfg_late(void *ctx) { (void)ctx; imgcfg_state("late", imgcfg_add()); }
__attribute__((constructor)) static void install_image_config_locale(void) {
    imgcfg_state("init", imgcfg_add());
    Class c = objc_getClass("UIImageConfiguration");
    if (c) {
        // 只在 UIImageConfiguration 自己没有实现 +resolveClassMethod: 时加入（class_addMethod 不覆盖已有实现）
        int r = class_addMethod(object_getClass((id)c), sel_registerName("resolveClassMethod:"), (IMP)compat_imgcfg_resolve, "c@::") ? 1 : 0;
        imgcfg_state("resolver", r);
    }
    dispatch_async_f(dispatch_get_main_queue(), NULL, imgcfg_late);
}

// ----------------------------------------------------------------------------
// 未实现选择器安全网（移植自 senplayer16）：App 最低按 iOS 18 编译，会不加判断地调用 iOS 15.x–18 才有的系统方法。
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
        snprintf(line, sizeof line, "[iOS15Compat] 缺失方法已忽略: %c[%s %s]", isClass ? '+' : '-',
                 class_getName(isClass ? (Class)self : cls), sel_getName(sel));
        compat_log_file(line);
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
    g_sink_cls = objc_allocateClassPair(ns, "iOS15CompatNilSink", 0);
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

