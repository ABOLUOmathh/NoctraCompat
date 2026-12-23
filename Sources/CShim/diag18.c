#include <mach-o/dyld.h>
#include <pthread.h>
// 调试用：异步任务跳到无效地址时，把任务与上下文链写入兼容库日志。正式版不编入。
#include <dlfcn.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <mach/mach.h>
#include <sys/ucontext.h>

extern void ios16compat_note(const char *text);
extern void ios16compat_dump_updates(void);
static struct sigaction previous[32];

static int read_words(uint64_t from, uint64_t *to, unsigned n) {
    vm_size_t got = 0;
    return vm_read_overwrite(mach_task_self(), from, n * 8, (vm_address_t)to, &got) == KERN_SUCCESS;
}

static void dump(const char *tag, uint64_t at, unsigned n) {
    uint64_t w[32];
    char line[250];
    if (n > 32 || !read_words(at, w, n)) return;
    for (unsigned i = 0; i < n; i++) {
        Dl_info d;
        uint64_t p = w[i] & 0xfffffffffull;
        if (p > 0x100000000ull && dladdr((void *)p, &d) && d.dli_fname) {
            const char *f = strrchr(d.dli_fname, '/');
            snprintf(line, sizeof line, "%s[%u] %s+0x%llx", tag, i, f ? f + 1 : d.dli_fname, p - (uint64_t)d.dli_fbase);
        } else
            snprintf(line, sizeof line, "%s[%u] 0x%llx", tag, i, w[i]);
        ios16compat_note(line);
    }
}

static void on_fault(int sig, siginfo_t *info, void *uc) {
    static volatile int once;
    ucontext_t *u = uc;
    if (!__sync_lock_test_and_set(&once, 1)) {
        uint64_t *x = (uint64_t *)&u->uc_mcontext->__ss;
        if (pthread_main_np()) ios16compat_dump_updates();
        dump("task", x[20], 28);
        uint64_t ctx = x[22];
        for (int i = 0; i < 6 && ctx; i++) {
            char tag[8];
            snprintf(tag, sizeof tag, "ctx%d", i);
            dump(tag, ctx, i ? 4 : 10);
            uint64_t next[1];
            if (!read_words(ctx, next, 1)) break;
            ctx = next[0] & 0xfffffffffull;
        }
    }
    sigaction(sig, &previous[sig], 0);
}

__attribute__((constructor)) static void install(void) {
    struct sigaction a;
    memset(&a, 0, sizeof a);
    a.sa_sigaction = on_fault;
    a.sa_flags = SA_SIGINFO;
    int s[] = {SIGBUS, SIGSEGV};
    for (int i = 0; i < 2; i++) sigaction(s[i], &a, &previous[s[i]]);
}

// ---- 以下仅用于独立标识的测试版 ----
#include <CoreFoundation/CoreFoundation.h>
#include <objc/objc-exception.h>
#include <Security/Security.h>
#include <dispatch/dispatch.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdlib.h>

#define MSG(ret, ...) ((ret(*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

static int is_test_build(void) {
    static int state = -1;
    if (state < 0) {
        // 打包时写入的本地签名标记；旧的独立标识测试版以 local. 开头
        CFTypeRef mark = CFBundleGetValueForInfoDictionaryKey(CFBundleGetMainBundle(), CFSTR("iOS16CompatLocalSign"));
        CFStringRef b = CFBundleGetIdentifier(CFBundleGetMainBundle());
        state = mark == kCFBooleanTrue || (b && CFStringHasPrefix(b, CFSTR("local.")));
    }
    return state;
}

// 测试版签名只含自己的钥匙串组：去掉应用写死的正式组，改用默认组，从而不触碰正式版的登录数据
static CFDictionaryRef own_group(CFDictionaryRef q) {
    CFMutableDictionaryRef m = CFDictionaryCreateMutableCopy(0, 0, q);
    if (is_test_build()) CFDictionaryRemoveValue(m, kSecAttrAccessGroup);
    return m;
}

static void *security(const char *name) {
    return dlsym(dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY), name);
}

static void field(CFDictionaryRef q, CFStringRef key, char *out, size_t n) {
    CFTypeRef v = CFDictionaryGetValue(q, key);
    out[0] = 0;
    if (v && CFGetTypeID(v) == CFStringGetTypeID()) CFStringGetCString(v, out, (CFIndex)n, kCFStringEncodingUTF8);
    else if (v) strlcpy(out, "(data)", n);
}

// 只记录项目名称与结果码，不记录内容
static OSStatus report(const char *what, CFDictionaryRef q, OSStatus r) {
    static int count;
    if (is_test_build() && count++ < 60) {
        char line[250], cls[16], svc[70], acc[70], grp[50];
        field(q, kSecClass, cls, sizeof cls);
        field(q, kSecAttrService, svc, sizeof svc);
        field(q, kSecAttrAccount, acc, sizeof acc);
        field(q, kSecAttrAccessGroup, grp, sizeof grp);
        snprintf(line, sizeof line, "%s %s svc=%s acc=%s grp=%s -> %d", what, cls, svc, acc, grp, (int)r);
        ios16compat_note(line);
    }
    return r;
}

// 记录应用抛出的错误类型与位置
#include <execinfo.h>
typedef struct { void *box, *value; } BoxPair;
typedef struct { const char *data; size_t length; } TypeName;
__attribute__((used, visibility("default")))
BoxPair swift_allocError(const void *type, const void *witness, void *initial, bool take) {
    static BoxPair (*real)(const void *, const void *, void *, bool);
    static TypeName (*name)(const void *, bool);
    static int count;
    if (!real) {
        void *h = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY);
        name = dlsym(h, "swift_getTypeName");
        real = dlsym(h, "swift_allocError");
    }
    if (is_test_build() && count++ < 400) {
        void *f[14];
        int n = backtrace(f, 14);
        TypeName t = name(type, true);
        char line[250];
        int w = snprintf(line, sizeof line, "error %.*s:", (int)(t.length > 90 ? 90 : t.length), t.data);
        for (int i = 1; i < n && w < (int)sizeof line - 24; i++) {
            Dl_info d;
            if (!dladdr(f[i], &d) || !d.dli_fname) continue;
            const char *b = strrchr(d.dli_fname, '/');
            w += snprintf(line + w, sizeof line - (size_t)w, " %.7s+%lx", b ? b + 1 : "?", (unsigned long)((char *)f[i] - (char *)d.dli_fbase));
        }
        ios16compat_note(line);
    }
    return real(type, witness, initial, take);
}

#define EXPORT __attribute__((used, visibility("default")))
EXPORT OSStatus compat_SecItemAdd(CFDictionaryRef q, CFTypeRef *out) __asm__("_SecItemAdd");
EXPORT OSStatus compat_SecItemCopyMatching(CFDictionaryRef q, CFTypeRef *out) __asm__("_SecItemCopyMatching");
EXPORT OSStatus compat_SecItemDelete(CFDictionaryRef q) __asm__("_SecItemDelete");
EXPORT OSStatus compat_SecItemUpdate(CFDictionaryRef q, CFDictionaryRef a) __asm__("_SecItemUpdate");

OSStatus compat_SecItemAdd(CFDictionaryRef q, CFTypeRef *out) {
    OSStatus (*f)(CFDictionaryRef, CFTypeRef *) = security("SecItemAdd");
    CFDictionaryRef m = own_group(q);
    OSStatus r = f(m, out);
    CFRelease(m);
    return report("SecItemAdd", q, r);
}
OSStatus compat_SecItemCopyMatching(CFDictionaryRef q, CFTypeRef *out) {
    OSStatus (*f)(CFDictionaryRef, CFTypeRef *) = security("SecItemCopyMatching");
    CFDictionaryRef m = own_group(q);
    OSStatus r = f(m, out);
    CFRelease(m);
    return report("SecItemCopyMatching", q, r);
}
OSStatus compat_SecItemDelete(CFDictionaryRef q) {
    OSStatus (*f)(CFDictionaryRef) = security("SecItemDelete");
    CFDictionaryRef m = own_group(q);
    OSStatus r = f(m);
    CFRelease(m);
    return report("SecItemDelete", q, r);
}
OSStatus compat_SecItemUpdate(CFDictionaryRef q, CFDictionaryRef a) {
    OSStatus (*f)(CFDictionaryRef, CFDictionaryRef) = security("SecItemUpdate");
    CFDictionaryRef m = own_group(q), n = own_group(a);
    OSStatus r = f(m, n);
    CFRelease(m);
    CFRelease(n);
    return report("SecItemUpdate", q, r);
}

// 应用组共享目录改到测试版自己的 Library 下
static id group_container(id self, SEL cmd, id group) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Library/SharedGroup", getenv("HOME") ?: "");
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(0, (const UInt8 *)path, (CFIndex)strlen(path), true);
    MSG(BOOL, id, BOOL, id, id *)(self, sel_registerName("createDirectoryAtURL:withIntermediateDirectories:attributes:error:"),
                                  (id)url, 1, 0, 0);
    return MSG(id)((id)url, sel_registerName("autorelease"));
}

// 图标层取样：记录图片内容的尺寸与绘制参数，前几张另存为 PNG
#include <CoreGraphics/CoreGraphics.h>
static CFDataRef icon_png(CGImageRef im) {
    CFDataRef (*png)(id) = dlsym(RTLD_DEFAULT, "UIImagePNGRepresentation");
    id u = MSG(id, CGImageRef)((id)objc_getClass("UIImage"), sel_registerName("imageWithCGImage:"), im);
    return png && u ? png(u) : 0;
}

static int icon_count;
static void probe_layers(id layer, CFMutableStringRef out, int depth) {
    if (!layer || depth > 80) return;
    if (strstr(object_getClassName(layer), "ImageLayer")) {
        id c = MSG(id)(layer, sel_registerName("contents"));
        CGRect b = MSG(CGRect)(layer, sel_registerName("bounds")), r = MSG(CGRect)(layer, sel_registerName("contentsRect")),
               k = MSG(CGRect)(layer, sel_registerName("contentsCenter"));
        CFStringRef type = c ? CFCopyTypeIDDescription(CFGetTypeID((CFTypeRef)c)) : CFSTR("nil");
        CFStringAppendFormat(out, 0, CFSTR("icon %d bounds %.1fx%.1f contents %@ scale %.2f gravity %@ rect %.2f,%.2f,%.2f,%.2f center %.2f,%.2f,%.2f,%.2f tint %@ mask %@ filters %@"),
                             icon_count, b.size.width, b.size.height, type, MSG(double)(layer, sel_registerName("contentsScale")),
                             MSG(id)(layer, sel_registerName("contentsGravity")), r.origin.x, r.origin.y, r.size.width, r.size.height,
                             k.origin.x, k.origin.y, k.size.width, k.size.height, MSG(id)(layer, sel_registerName("contentsMultiplyColor")),
                             MSG(id)(layer, sel_registerName("mask")), MSG(id)(layer, sel_registerName("filters")));
        if (c && CFGetTypeID((CFTypeRef)c) == CGImageGetTypeID()) {
            CGImageRef im = (CGImageRef)c;
            CFStringAppendFormat(out, 0, CFSTR(" image %zux%zu bpc %zu bpp %zu alpha %d mask %d"), CGImageGetWidth(im), CGImageGetHeight(im),
                                 CGImageGetBitsPerComponent(im), CGImageGetBitsPerPixel(im), (int)CGImageGetAlphaInfo(im), (int)CGImageIsMask(im));
            CFDataRef png = icon_count < 12 ? icon_png(im) : 0;
            if (png) {
                char path[1024];
                snprintf(path, sizeof path, "%s/Documents/icon%d.png", getenv("HOME") ?: "", icon_count);
                FILE *f = fopen(path, "w");
                if (f) {
                    fwrite(CFDataGetBytePtr(png), 1, (size_t)CFDataGetLength(png), f);
                    fclose(f);
                }
            }
        } else if (c)
            CFStringAppendFormat(out, 0, CFSTR(" value %@"), c);
        CFStringAppend(out, CFSTR("\n"));
        icon_count++;
    }
    CFArrayRef subs = (CFArrayRef)MSG(id)(layer, sel_registerName("sublayers"));
    for (CFIndex i = 0; subs && i < CFArrayGetCount(subs); i++) probe_layers((id)CFArrayGetValueAtIndex(subs, i), out, depth + 1);
}

// 启动一段时间后保存界面结构，用于分析空白页
static void dump_ui(void *unused) {
    id app = MSG(id)((id)objc_getClass("UIApplication"), sel_registerName("sharedApplication"));
    id windows = MSG(id)(app, sel_registerName("windows"));
    CFMutableStringRef text = CFStringCreateMutable(0, 0);
    for (CFIndex i = 0; i < CFArrayGetCount((CFArrayRef)windows); i++) {
        id w = (id)CFArrayGetValueAtIndex((CFArrayRef)windows, i);
        CFStringRef views = (CFStringRef)MSG(id)(w, sel_registerName("recursiveDescription"));
        id root = MSG(id)(w, sel_registerName("rootViewController"));
        CFStringRef vcs = root ? (CFStringRef)MSG(id)(root, sel_registerName("_printHierarchy")) : CFSTR("(no root)");
        if (i == 0) icon_count = 0;
        probe_layers(MSG(id)(w, sel_registerName("layer")), text, 0);
        CFStringAppendFormat(text, 0, CFSTR("== window %d\n%@\n-- controllers\n%@\n"), (int)i, views, vcs);
    }
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/ui.txt", getenv("HOME") ?: "");
    CFDataRef data = CFStringCreateExternalRepresentation(0, text, kCFStringEncodingUTF8, '?');
    FILE *f = data ? fopen(path, "w") : 0;
    if (f) {
        fwrite(CFDataGetBytePtr(data), 1, (size_t)CFDataGetLength(data), f);
        fclose(f);
    }
    if (data) CFRelease(data);
    CFRelease(text);
}

// 仅测试版：程序因未捕获的异常退出前，把异常名称、原因和调用栈写进 Documents/exception.txt
static void (*prev_exc_handler)(id);
static void log_uncaught(id e) {
    id (*msg)(id, SEL) = (id (*)(id, SEL))objc_msgSend;
    const char *(*cs)(id, SEL) = (const char *(*)(id, SEL))objc_msgSend;
    id name = msg(e, sel_registerName("name")), reason = msg(e, sel_registerName("reason"));
    id stack = msg(msg(e, sel_registerName("callStackSymbols")), sel_registerName("description"));
    const char *home = getenv("HOME");
    char path[600];
    snprintf(path, sizeof path, "%s/Documents/exception.txt", home ?: "/tmp");
    FILE *f = fopen(path, "w");
    if (f) {
        fprintf(f, "name: %s\nreason: %s\n%s\n", name ? cs(name, sel_registerName("UTF8String")) : "?",
                reason ? cs(reason, sel_registerName("UTF8String")) : "?",
                stack ? cs(stack, sel_registerName("UTF8String")) : "");
        fclose(f);
    }
    if (prev_exc_handler) prev_exc_handler(e);
}
__attribute__((constructor(101))) static void install_exception_log(void) {
    if (!is_test_build()) return;
    prev_exc_handler = (void (*)(id))objc_setUncaughtExceptionHandler((objc_uncaught_exception_handler)log_uncaught);
}

// 仅测试版：记录读取系统版本的调用位置（用于定位应用内的系统版本门槛）
static void note_caller(const char *what) {
    static int count;
    if (count++ >= 400) return;
    void *f[10];
    int n = backtrace(f, 10);
    char line[300];
    int w = snprintf(line, sizeof line, "osver %s:", what);
    for (int i = 2; i < n && w < (int)sizeof line - 24; i++) {
        Dl_info d;
        if (!dladdr(f[i], &d) || !d.dli_fname) continue;
        const char *b = strrchr(d.dli_fname, '/');
        w += snprintf(line + w, sizeof line - (size_t)w, " %.7s+%lx", b ? b + 1 : "?", (unsigned long)((char *)f[i] - (char *)d.dli_fbase));
    }
    ios16compat_note(line);
}
typedef struct { long major, minor, patch; } os_ver;
static id (*orig_sys_version)(id, SEL);
static os_ver (*orig_os_version)(id, SEL);
static signed char (*orig_os_at_least)(id, SEL, os_ver);
static id (*orig_os_version_string)(id, SEL);
static id trace_sys_version(id self, SEL c) { note_caller("UIDevice.systemVersion"); return orig_sys_version(self, c); }
static os_ver trace_os_version(id self, SEL c) { note_caller("operatingSystemVersion"); return orig_os_version(self, c); }
static signed char trace_os_at_least(id self, SEL c, os_ver v) {
    char t[80];
    snprintf(t, sizeof t, "isOperatingSystemAtLeastVersion(%ld.%ld.%ld)", v.major, v.minor, v.patch);
    note_caller(t);
    return orig_os_at_least(self, c, v);
}
static id trace_os_version_string(id self, SEL c) { note_caller("operatingSystemVersionString"); return orig_os_version_string(self, c); }
static void trace_version_reads(void) {
    Method m;
    if ((m = class_getInstanceMethod(objc_getClass("UIDevice"), sel_registerName("systemVersion"))))
        orig_sys_version = (void *)method_setImplementation(m, (IMP)trace_sys_version);
    Class pi = objc_getClass("NSProcessInfo");
    if ((m = class_getInstanceMethod(pi, sel_registerName("operatingSystemVersion"))))
        orig_os_version = (void *)method_setImplementation(m, (IMP)trace_os_version);
    if ((m = class_getInstanceMethod(pi, sel_registerName("isOperatingSystemAtLeastVersion:"))))
        orig_os_at_least = (void *)method_setImplementation(m, (IMP)trace_os_at_least);
    if ((m = class_getInstanceMethod(pi, sel_registerName("operatingSystemVersionString"))))
        orig_os_version_string = (void *)method_setImplementation(m, (IMP)trace_os_version_string);
}

// 仅测试版：记录 App Attest 各步结果与弹窗（只观察，不改变参数和结果）
static const char *objc_utf8(id o) {
    if (!o) return "(nil)";
    id d = ((id (*)(id, SEL))objc_msgSend)(o, sel_registerName("description"));
    const char *c = d ? ((const char *(*)(id, SEL))objc_msgSend)(d, sel_registerName("UTF8String")) : 0;
    return c ? c : "?";
}
static void note_error(const char *what, id obj, id err) {
    char line[600];
    if (err) {
        id domain = ((id (*)(id, SEL))objc_msgSend)(err, sel_registerName("domain"));
        long code = ((long (*)(id, SEL))objc_msgSend)(err, sel_registerName("code"));
        id desc = ((id (*)(id, SEL))objc_msgSend)(err, sel_registerName("localizedDescription"));
        snprintf(line, sizeof line, "attest %s: 失败 %s %ld %.300s", what, objc_utf8(domain), code, objc_utf8(desc));
    } else {
        unsigned long len = 0;
        if (obj && ((signed char (*)(id, SEL, SEL))objc_msgSend)(obj, sel_registerName("respondsToSelector:"), sel_registerName("length")))
            len = ((unsigned long (*)(id, SEL))objc_msgSend)(obj, sel_registerName("length"));
        snprintf(line, sizeof line, "attest %s: 成功 结果长度 %lu", what, len);
    }
    ios16compat_note(line);
}
static signed char (*orig_attest_supported)(id, SEL);
static void (*orig_attest_generate)(id, SEL, void (^)(id, id));
static void (*orig_attest_attest)(id, SEL, id, id, void (^)(id, id));
static void (*orig_attest_assert)(id, SEL, id, id, void (^)(id, id));
static signed char trace_attest_supported(id self, SEL c) {
    signed char r = orig_attest_supported(self, c);
    char t[60];
    snprintf(t, sizeof t, "attest isSupported = %d", r);
    ios16compat_note(t);
    return r;
}
static void trace_attest_generate(id self, SEL c, void (^done)(id, id)) {
    orig_attest_generate(self, c, ^(id key, id err) { note_error("generateKey", key, err); if (done) done(key, err); });
}
static void trace_attest_attest(id self, SEL c, id key, id hash, void (^done)(id, id)) {
    orig_attest_attest(self, c, key, hash, ^(id obj, id err) { note_error("attestKey", obj, err); if (done) done(obj, err); });
}
static void trace_attest_assert(id self, SEL c, id key, id hash, void (^done)(id, id)) {
    orig_attest_assert(self, c, key, hash, ^(id obj, id err) { note_error("generateAssertion", obj, err); if (done) done(obj, err); });
}
static id (*orig_alert_make)(id, SEL, id, id, long);
static id trace_alert_make(id self, SEL c, id title, id message, long style) {
    char t[700];
    snprintf(t, sizeof t, "alert 标题=%.200s 内容=%.300s", objc_utf8(title), objc_utf8(message));
    ios16compat_note(t);
    note_caller("alert");
    return orig_alert_make(self, c, title, message, style);
}
static void trace_attest(void) {
    Class k = objc_getClass("DCAppAttestService");
    Method m;
    if (k) {
        if ((m = class_getInstanceMethod(k, sel_registerName("isSupported"))))
            orig_attest_supported = (void *)method_setImplementation(m, (IMP)trace_attest_supported);
        if ((m = class_getInstanceMethod(k, sel_registerName("generateKeyWithCompletionHandler:"))))
            orig_attest_generate = (void *)method_setImplementation(m, (IMP)trace_attest_generate);
        if ((m = class_getInstanceMethod(k, sel_registerName("attestKey:clientDataHash:completionHandler:"))))
            orig_attest_attest = (void *)method_setImplementation(m, (IMP)trace_attest_attest);
        if ((m = class_getInstanceMethod(k, sel_registerName("generateAssertion:clientDataHash:completionHandler:"))))
            orig_attest_assert = (void *)method_setImplementation(m, (IMP)trace_attest_assert);
    } else {
        ios16compat_note("attest DCAppAttestService 类不存在");
    }
    Class ac = objc_getClass("UIAlertController");
    if (ac && (m = class_getClassMethod(ac, sel_registerName("alertControllerWithTitle:message:preferredStyle:"))))
        orig_alert_make = (void *)method_setImplementation(m, (IMP)trace_alert_make);
}

// 仅测试版：记录与注册、登录有关的网络应答（应用自己的 URLSession 代理方法之前插入记录）
static int net_interesting(id task) {
    id req = ((id (*)(id, SEL))objc_msgSend)(task, sel_registerName("currentRequest"));
    id url = req ? ((id (*)(id, SEL))objc_msgSend)(req, sel_registerName("URL")) : 0;
    id path = url ? ((id (*)(id, SEL))objc_msgSend)(url, sel_registerName("path")) : 0;
    const char *c = path ? ((const char *(*)(id, SEL))objc_msgSend)(path, sel_registerName("UTF8String")) : 0;
    return c && (strstr(c, "signup") || strstr(c, "gateway") || strstr(c, "regist") || strstr(c, "login") ||
                 strstr(c, "auth") || strstr(c, "attest") || strstr(c, "account"));
}
static const char *net_path(id task) {
    id req = ((id (*)(id, SEL))objc_msgSend)(task, sel_registerName("currentRequest"));
    id url = req ? ((id (*)(id, SEL))objc_msgSend)(req, sel_registerName("URL")) : 0;
    id path = url ? ((id (*)(id, SEL))objc_msgSend)(url, sel_registerName("path")) : 0;
    const char *c = path ? ((const char *(*)(id, SEL))objc_msgSend)(path, sel_registerName("UTF8String")) : 0;
    return c ? c : "?";
}
typedef void (*net_resp_fn)(id, SEL, id, id, id, id);
typedef void (*net_data_fn)(id, SEL, id, id, id);
#define NET_MAX 24
static int net_count, net_logged;
static void net_resp_log(id task, id response) {
    if (net_interesting(task) && net_logged < 200) {
        long code = ((signed char (*)(id, SEL, SEL))objc_msgSend)(response, sel_registerName("respondsToSelector:"), sel_registerName("statusCode"))
                    ? ((long (*)(id, SEL))objc_msgSend)(response, sel_registerName("statusCode")) : -1;
        char line[400];
        snprintf(line, sizeof line, "net 应答 %ld %.300s", code, net_path(task));
        ios16compat_note(line);
        net_logged++;
    }
}
static void net_data_log(id task, id data) {
    if (net_interesting(task) && net_logged < 200) {
        unsigned long n = ((unsigned long (*)(id, SEL))objc_msgSend)(data, sel_registerName("length"));
        const unsigned char *b = ((const unsigned char *(*)(id, SEL))objc_msgSend)(data, sel_registerName("bytes"));
        char line[1300];
        int w = snprintf(line, sizeof line, "net 内容 %.200s [%lu] ", net_path(task), n);
        for (unsigned long k = 0; k < n && w < (int)sizeof line - 2; k++)
            line[w++] = (b[k] >= 32 && b[k] < 127) ? (char)b[k] : '.';
        line[w] = 0;
        ios16compat_note(line);
        net_logged++;
    }
}
// 应用加载完后，找应用自己实现了 URLSession 数据代理方法的类，在其方法前插入记录
static void trace_net(void *ctx) {
    (void)ctx;
    SEL sr = sel_registerName("URLSession:dataTask:didReceiveResponse:completionHandler:");
    SEL sd = sel_registerName("URLSession:dataTask:didReceiveData:");
    unsigned int n = 0;
    Class *all = objc_copyClassList(&n);
    for (unsigned int i = 0; i < n && net_count < NET_MAX; i++) {
        Class k = all[i];
        const char *img = class_getImageName(k);
        if (!img || (!strstr(img, "HCHNetworkStack") && !strstr(img, "/HatchApp.app/HatchApp"))) continue;
        Method mr = 0, md = 0;
        unsigned int mc = 0;
        Method *ms = class_copyMethodList(k, &mc);   // 只看本类自己定义的方法
        for (unsigned int j = 0; j < mc; j++) {
            if (method_getName(ms[j]) == sr) mr = ms[j];
            if (method_getName(ms[j]) == sd) md = ms[j];
        }
        free(ms);
        if (!mr && !md) continue;
        if (mr) {
            net_resp_fn orig = (net_resp_fn)method_getImplementation(mr);
            method_setImplementation(mr, imp_implementationWithBlock((id)^(id self, id session, id task, id response, id handler) {
                net_resp_log(task, response);
                orig(self, sr, session, task, response, handler);
            }));
        }
        if (md) {
            net_data_fn orig = (net_data_fn)method_getImplementation(md);
            method_setImplementation(md, imp_implementationWithBlock((id)^(id self, id session, id task, id data) {
                net_data_log(task, data);
                orig(self, sd, session, task, data);
            }));
        }
        char line[200];
        snprintf(line, sizeof line, "net 已观察 %s", class_getName(k));
        ios16compat_note(line);
        net_count++;
    }
    free(all);
}

__attribute__((constructor)) static void install_test_only(void) {
    if (!is_test_build()) return;
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), 0, trace_net);
    dlopen("/System/Library/Frameworks/DeviceCheck.framework/DeviceCheck", RTLD_LAZY);
    trace_attest();
    trace_version_reads();
    SEL sel = sel_registerName("containerURLForSecurityApplicationGroupIdentifier:");
    Class fm = objc_getClass("NSFileManager");
    Method m = class_getInstanceMethod(fm, sel);
    if (m) method_setImplementation(m, (IMP)group_container);
    for (int t = 8; t <= 40; t += 16)
        dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, t * NSEC_PER_SEC), dispatch_get_main_queue(), 0, dump_ui);
}

// 仅测试版：列出应用引用、但系统选择器表中没有的方法名（再由电脑端去掉应用自己实现的）
#include <mach-o/getsect.h>
__attribute__((constructor(200))) static void list_missing_selectors(void) {
    if (!is_test_build()) return;
    const char *(*known)(const char *) = dlsym(RTLD_DEFAULT, "_dyld_get_objc_selector");
    const char *home = getenv("HOME");
    char path[600];
    if (!known || !home) { ios16compat_note("selector table lookup unavailable"); return; }
    snprintf(path, sizeof path, "%s/Documents/missing_sels.txt", home);
    FILE *f = fopen(path, "w");
    if (!f) return;
    setvbuf(f, 0, _IOLBF, 0);
    const char *segments[] = {"__DATA", "__DATA_CONST", "__DATA_DIRTY"};
    // 主程序所在的 .app 目录
    char app[300];
    const char *main_path = _dyld_get_image_name(0) ?: "", *end = strstr(main_path, ".app/"), *beg = end;
    if (!end) { fclose(f); return; }
    while (beg > main_path && beg[-1] != '/') beg--;
    snprintf(app, sizeof app, "/%.*s", (int)(end + 5 - beg), beg);
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, app) || strstr(name, "iOS16Compat")) continue;
        for (int s = 0; s < 3; s++) {
            unsigned long size = 0;
            const char *const *refs = (const char *const *)getsectiondata((const struct mach_header_64 *)_dyld_get_image_header(i), segments[s], "__objc_selrefs", &size);
            for (unsigned long k = 0; refs && k < size / 8; k++)
                if (refs[k] && !known(refs[k])) fprintf(f, "%s %s\n", strrchr(name, '/') + 1, refs[k]);
        }
    }
    fclose(f);
}
