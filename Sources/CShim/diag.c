// 诊断记录：仅当 Info.plist 的包标记（DTAppStoreToolsBuild）以 "DIAG" 开头时启用，普通安装包不受影响。
// 写入 Documents/RexDiag.log：退出方式、信号、异常、内存变化、主线程卡顿、JS 引擎步骤。
// JS 与页面步骤只记录长度、耗时和类名，不记录链接、文件名和脚本内容。
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <time.h>
#include <pthread.h>
#include <execinfo.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <sys/sysctl.h>
#include <sys/ucontext.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <dispatch/dispatch.h>
#include <CoreFoundation/CoreFoundation.h>
#include <objc/runtime.h>
#include <objc/message.h>
#include <os/proc.h>

static int g_fd = -1;
static uint64_t g_start_ms;
static _Atomic size_t g_bytes;
static _Atomic uint64_t g_main_beat;
static _Atomic int g_js_lines, g_exc_lines, g_seq, g_ui_lines, g_front;
#define DIAG_MAX_BYTES (4u << 20)

static uint64_t now_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000; }

static uint64_t footprint_mb(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &n) != KERN_SUCCESS) return 0;
    return info.phys_footprint >> 20;
}

__attribute__((format(printf, 1, 2)))
static void diag(const char *fmt, ...) {
    if (g_fd < 0 || atomic_load(&g_bytes) > DIAG_MAX_BYTES) return;
    char b[1024];
    uint64_t t = now_ms() - g_start_ms;
    int n = snprintf(b, sizeof b, "+%llu.%03llu %s ", t / 1000, t % 1000, pthread_main_np() ? "主" : "后");
    va_list ap;
    va_start(ap, fmt);
    int m = vsnprintf(b + n, sizeof b - (size_t)n - 1, fmt, ap);
    va_end(ap);
    if (m < 0) return;
    size_t len = strnlen(b, sizeof b - 1);
    b[len++] = '\n';
    // write 直接进入内核，进程随后被强制结束也不会丢
    write(g_fd, b, len);
    atomic_fetch_add(&g_bytes, len);
}

static void diag_frames(void *const *pc, int n) {
    for (int i = 0; i < n; i++) {
        Dl_info di;
        if (dladdr(pc[i], &di) && di.dli_fname) {
            const char *s = strrchr(di.dli_fname, '/');
            diag("  #%d %s+0x%lx %s", i, s ? s + 1 : di.dli_fname,
                 (unsigned long)((uintptr_t)pc[i] - (uintptr_t)di.dli_fbase), di.dli_sname ? di.dli_sname : "");
        } else {
            diag("  #%d %p", i, pc[i]);
        }
    }
}

// ---- 信号 ----
static const int g_sigs[] = {SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE, SIGSYS, SIGTERM};
#define NSIGS (sizeof g_sigs / sizeof g_sigs[0])
static struct sigaction g_old[NSIGS];
static _Atomic int g_in_signal;

static void on_signal(int sig, siginfo_t *si, void *uc_) {
    if (atomic_exchange(&g_in_signal, 1) == 0) {
        ucontext_t *uc = (ucontext_t *)uc_;
        uintptr_t pc = (uintptr_t)uc->uc_mcontext->__ss.__pc, lr = (uintptr_t)uc->uc_mcontext->__ss.__lr;
        // 先写原始地址，后面的符号解析即使失败也有结果
        diag("【信号】%d code=%d addr=%p pc=0x%lx lr=0x%lx sp=0x%lx 内存=%lluMB", sig, si ? si->si_code : 0,
             si ? si->si_addr : NULL, (unsigned long)pc, (unsigned long)lr,
             (unsigned long)uc->uc_mcontext->__ss.__sp, footprint_mb());
        void *f[2] = {(void *)pc, (void *)lr};
        diag_frames(f, 2);
        void *bt[48];
        diag_frames(bt, backtrace(bt, 48));
        diag("【信号】记录完毕");
    }
    // 恢复原处理方式后返回，让系统照常生成闪退日志
    for (size_t i = 0; i < NSIGS; i++) sigaction(g_sigs[i], &g_old[i], NULL);
    if (sig == SIGABRT || sig == SIGTERM) raise(sig);
}

static void install_signals(void) {
    static char alt[65536];
    stack_t ss = {.ss_sp = alt, .ss_size = sizeof alt, .ss_flags = 0};
    sigaltstack(&ss, NULL);
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_sigaction = on_signal;
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa.sa_mask);
    for (size_t i = 0; i < NSIGS; i++) sigaction(g_sigs[i], &sa, &g_old[i]);
}

// ---- 主动退出 ----
static void on_exit_called(void) {
    diag("【退出】程序调用了 exit()，内存=%lluMB", footprint_mb());
    void *bt[48];
    diag_frames(bt, backtrace(bt, 48));
}

// ---- Objective-C 异常（含被捕获的） ----
// objc-exception.h 只对 Objective-C 源文件公开，这里自行声明
typedef id (*compat_exc_pre)(id);
extern compat_exc_pre objc_setExceptionPreprocessor(compat_exc_pre fn);
static compat_exc_pre g_prev_pre;

static void cstr_of(id s, char *out, size_t n) {
    out[0] = 0;
    if (s && CFGetTypeID((CFTypeRef)s) == CFStringGetTypeID())
        CFStringGetCString((CFStringRef)s, out, (CFIndex)n, kCFStringEncodingUTF8);
}

static id on_exception(id e) {
    if (atomic_fetch_add(&g_exc_lines, 1) < 100) {
        char name[128] = "", reason[512] = "";
        Class c = (Class)objc_getClass("NSException");
        if (e && c && ((BOOL (*)(id, SEL, Class))objc_msgSend)(e, sel_registerName("isKindOfClass:"), c)) {
            cstr_of(((id (*)(id, SEL))objc_msgSend)(e, sel_registerName("name")), name, sizeof name);
            cstr_of(((id (*)(id, SEL))objc_msgSend)(e, sel_registerName("reason")), reason, sizeof reason);
        }
        diag("【异常】%s: %s", name, reason);
        void *bt[32];
        diag_frames(bt, backtrace(bt, 32));
    }
    return g_prev_pre ? g_prev_pre(e) : e;
}

// ---- JS 引擎与页面步骤 ----
static IMP o_eval, o_evalURL, o_call, o_ctx, o_present, o_picker, o_appear, o_action, o_picked, o_urls, o_suspend;

static long text_len(id s) {
    return s && CFGetTypeID((CFTypeRef)s) == CFStringGetTypeID() ? (long)CFStringGetLength((CFStringRef)s) : -1;
}

static int js_begin(const char *what, long len) {
    if (atomic_fetch_add(&g_js_lines, 1) >= 4000) return 0;
    int k = atomic_fetch_add(&g_seq, 1) + 1;
    char here = 0;
    char *top = (char *)pthread_get_stackaddr_np(pthread_self());
    size_t size = pthread_get_stacksize_np(pthread_self());
    diag("JS#%d 开始 %s 长度=%ld 内存=%lluMB 栈已用=%ldK/%zuK", k, what, len, footprint_mb(),
         (long)(top - &here) / 1024, size / 1024);
    return k;
}

static void js_end(int k, uint64_t t) {
    if (k) diag("JS#%d 结束 %llums 内存=%lluMB", k, now_ms() - t, footprint_mb());
}

static id h_eval(id s, SEL c, id text) {
    uint64_t t = now_ms();
    int k = js_begin("evaluateScript", text_len(text));
    id r = ((id (*)(id, SEL, id))o_eval)(s, c, text);
    js_end(k, t);
    return r;
}

static id h_evalURL(id s, SEL c, id text, id url) {
    uint64_t t = now_ms();
    int k = js_begin("evaluateScript(source)", text_len(text));
    id r = ((id (*)(id, SEL, id, id))o_evalURL)(s, c, text, url);
    js_end(k, t);
    return r;
}

static id h_call(id s, SEL c, id args) {
    uint64_t t = now_ms();
    int k = js_begin("callWithArguments", args ? (long)CFArrayGetCount((CFArrayRef)args) : 0);
    id r = ((id (*)(id, SEL, id))o_call)(s, c, args);
    js_end(k, t);
    return r;
}

static id h_ctx(id s, SEL c, id vm) {
    diag("JS 新建环境");
    return ((id (*)(id, SEL, id))o_ctx)(s, c, vm);
}

static void h_present(id s, SEL c, id vc, BOOL animated, id done) {
    diag("弹出页面 %s", vc ? object_getClassName(vc) : "(空)");
    ((void (*)(id, SEL, id, BOOL, id))o_present)(s, c, vc, animated, done);
}

static id h_picker(id s, SEL c, id types, BOOL copy) {
    diag("打开文件选择器 copy=%d", (int)copy);
    return ((id (*)(id, SEL, id, BOOL))o_picker)(s, c, types, copy);
}

static int ui_ok(void) { return atomic_fetch_add(&g_ui_lines, 1) < 3000; }

static void h_appear(id s, SEL c, BOOL animated) {
    if (ui_ok()) diag("页面出现 %s", object_getClassName(s));
    ((void (*)(id, SEL, BOOL))o_appear)(s, c, animated);
}

static BOOL h_action(id s, SEL c, SEL action, id target, id sender, id event) {
    if (ui_ok()) diag("操作 %s -> %s", action ? sel_getName(action) : "?", target ? object_getClassName(target) : "(空)");
    return ((BOOL (*)(id, SEL, SEL, id, id, id))o_action)(s, c, action, target, sender, event);
}

static void h_picked(id s, SEL c, id picker, id urls) {
    diag("【导入】文件选择器返回 %ld 个文件", urls ? (long)CFArrayGetCount((CFArrayRef)urls) : 0L);
    ((void (*)(id, SEL, id, id))o_picked)(s, c, picker, urls);
    diag("【导入】文件回调处理完毕");
}

static void h_urls(id s, SEL c, id scene, id contexts) {
    diag("【导入】从其他应用打开 %ld 个项目", contexts ? (long)CFSetGetCount((CFSetRef)contexts) : 0L);
    ((void (*)(id, SEL, id, id))o_urls)(s, c, scene, contexts);
    diag("【导入】打开回调处理完毕");
}

static void h_suspend(id s, SEL c) {
    diag("【挂起】程序要求自己退到后台");
    void *bt[32];
    diag_frames(bt, backtrace(bt, 32));
    ((void (*)(id, SEL))o_suspend)(s, c);
}

static void hook(const char *cls, const char *sel, IMP imp, IMP *old) {
    Class k = (Class)objc_getClass(cls);
    SEL name = sel_registerName(sel);
    Method m = k ? class_getInstanceMethod(k, name) : NULL;
    if (!m) {
        diag("未找到 %s %s", cls, sel);
        return;
    }
    // 先存原实现再替换，避免其他线程在两步之间调用到空指针；继承来的方法只加到本类
    *old = method_getImplementation(m);
    if (!class_addMethod(k, name, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

static void on_note(CFNotificationCenterRef c, void *o, CFStringRef name, const void *obj, CFDictionaryRef u) {
    (void)c; (void)o; (void)obj; (void)u;
    char b[128] = "";
    CFStringGetCString(name, b, sizeof b, kCFStringEncodingUTF8);
    if (strstr(b, "DidBecomeActive")) atomic_store(&g_front, 1);
    if (strstr(b, "DidEnterBackground")) atomic_store(&g_front, 0);
    diag("【状态】%s 内存=%lluMB 剩余=%zuMB", b, footprint_mb(), os_proc_available_memory() >> 20);
}

// ---- 内存与卡顿 ----
static void *sampler(void *x) {
    (void)x;
    pthread_setname_np("compat.diag");
    uint64_t last = 0, last_t = 0;
    int stuck = 0, lost = 0;
    for (;;) {
        usleep(100000);
        uint64_t m = footprint_mb(), t = now_ms();
        uint64_t d = m > last ? m - last : last - m;
        // 前台每秒记一次，进程被强制结束时可以看出最后存活的时刻
        if (d >= 15 || t - last_t >= (atomic_load(&g_front) ? 1000 : 10000)) {
            diag("内存=%lluMB 剩余=%zuMB", m, os_proc_available_memory() >> 20);
            last = m;
            last_t = t;
        }
        if (t > atomic_load(&g_main_beat) + 2000) {
            if (!stuck) {
                diag("主线程已超过 2 秒没有响应");
                stuck = 1;
            }
        } else if (stuck) {
            diag("主线程恢复响应");
            stuck = 0;
        }
        struct sigaction cur;
        if (!lost && !atomic_load(&g_in_signal) && sigaction(SIGSEGV, NULL, &cur) == 0 &&
            cur.sa_sigaction != on_signal) {
            diag("提示：信号处理已被程序自己接管");
            lost = 1;
        }
    }
    return NULL;
}

static void beat(void *x) {
    (void)x;
    atomic_store(&g_main_beat, now_ms());
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), NULL, beat);
}

static int diag_enabled(char *stamp, size_t n) {
    CFBundleRef b = CFBundleGetMainBundle();
    CFTypeRef v = b ? CFBundleGetValueForInfoDictionaryKey(b, CFSTR("DTAppStoreToolsBuild")) : NULL;
    if (!v || CFGetTypeID(v) != CFStringGetTypeID()) return 0;
    if (!CFStringGetCString((CFStringRef)v, stamp, (CFIndex)n, kCFStringEncodingUTF8)) return 0;
    return strncmp(stamp, "DIAG", 4) == 0;
}

__attribute__((constructor))
static void compat_diag_init(void) {
    char stamp[64], path[1024], model[64] = "?", os[64] = "?";
    if (!diag_enabled(stamp, sizeof stamp)) return;
    const char *home = getenv("HOME");
    if (!home) return;
    snprintf(path, sizeof path, "%s/Documents/RexDiag.log", home);
    g_fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    if (g_fd < 0) return;
    g_start_ms = now_ms();
    size_t n = sizeof model;
    sysctlbyname("hw.machine", model, &n, NULL, 0);
    n = sizeof os;
    sysctlbyname("kern.osproductversion", os, &n, NULL, 0);
    time_t t = time(NULL);
    struct tm tm;
    localtime_r(&t, &tm);
    diag("======== 启动 %04d-%02d-%02d %02d:%02d:%02d 包=%s 机型=%s iOS=%s 可用内存=%zuMB 主程序基址=%p",
         tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec, stamp, model, os,
         os_proc_available_memory() >> 20, (const void *)_dyld_get_image_header(0));

    install_signals();
    atexit(on_exit_called);
    g_prev_pre = objc_setExceptionPreprocessor(on_exception);
    hook("JSContext", "evaluateScript:", (IMP)h_eval, &o_eval);
    hook("JSContext", "evaluateScript:withSourceURL:", (IMP)h_evalURL, &o_evalURL);
    hook("JSContext", "initWithVirtualMachine:", (IMP)h_ctx, &o_ctx);
    hook("JSValue", "callWithArguments:", (IMP)h_call, &o_call);
    hook("UIViewController", "presentViewController:animated:completion:", (IMP)h_present, &o_present);
    hook("UIDocumentPickerViewController", "initForOpeningContentTypes:asCopy:", (IMP)h_picker, &o_picker);

    hook("UIViewController", "viewDidAppear:", (IMP)h_appear, &o_appear);
    hook("UIApplication", "sendAction:to:from:forEvent:", (IMP)h_action, &o_action);
    hook("UIApplication", "suspend", (IMP)h_suspend, &o_suspend);
    hook("Rex.RexModuleManagementViewController", "documentPicker:didPickDocumentsAtURLs:", (IMP)h_picked, &o_picked);
    hook("Rex.RexSceneDelegate", "scene:openURLContexts:", (IMP)h_urls, &o_urls);
    diag("诊断功能已就绪 v2");

    CFStringRef names[] = {CFSTR("UIApplicationDidReceiveMemoryWarningNotification"),
                           CFSTR("UIApplicationWillTerminateNotification"),
                           CFSTR("UIApplicationDidEnterBackgroundNotification"),
                           CFSTR("UIApplicationWillResignActiveNotification"),
                           CFSTR("UIApplicationWillEnterForegroundNotification"),
                           CFSTR("UIApplicationDidBecomeActiveNotification")};
    for (size_t i = 0; i < sizeof names / sizeof names[0]; i++)
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &g_fd, on_note, names[i], NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

    atomic_store(&g_main_beat, now_ms() + 15000);  // 启动阶段不判断卡顿
    dispatch_async_f(dispatch_get_main_queue(), NULL, beat);
    pthread_t th;
    if (pthread_create(&th, NULL, sampler, NULL) == 0) pthread_detach(th);
}
