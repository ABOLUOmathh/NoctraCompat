// Surge 6.1.1 专用（surge16 分支）：iOS 17 的代理配置接口在 iOS 16 上的替代
//   nw_proxy_config_create_socksv5 / nw_proxy_config_set_failover_allowed（主程序强引用，缺了启动失败）
//   -[NSURLSessionConfiguration setProxyConfigurations:] / proxyConfigurations
// 做法：代理配置用一个字典保存主机与端口；设置到会话配置时换成 iOS 16 已有的
// connectionProxyDictionary（SOCKS 代理），效果相同：该会话的请求经由指定的 SOCKS5 代理。
#include <CoreFoundation/CoreFoundation.h>
#include <Network/Network.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

static const void *kCompatProxyConfigsKey = &kCompatProxyConfigsKey;

__attribute__((visibility("default")))
nw_proxy_config_t nw_proxy_config_create_socksv5(nw_endpoint_t endpoint) {
    if (!endpoint) return NULL;
    char host[256] = {0};
    const char *name = nw_endpoint_get_hostname(endpoint);
    if (name) {
        snprintf(host, sizeof host, "%s", name);
    } else {
        char *addr = nw_endpoint_copy_address_string(endpoint);
        if (addr) { snprintf(host, sizeof host, "%s", addr); free(addr); }
    }
    int port = (int)nw_endpoint_get_port(endpoint);
    if (!host[0] || port <= 0) return NULL;

    CFStringRef h = CFStringCreateWithCString(NULL, host, kCFStringEncodingUTF8);
    CFNumberRef p = CFNumberCreate(NULL, kCFNumberIntType, &port);
    const void *keys[] = { CFSTR("compat.socks.host"), CFSTR("compat.socks.port") };
    const void *vals[] = { h, p };
    CFDictionaryRef d = CFDictionaryCreate(NULL, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(h);
    CFRelease(p);
    return (nw_proxy_config_t)(void *)d;  // 创建规则：调用方持有（与原接口一致，由 ARC 释放）
}

__attribute__((visibility("default")))
void nw_proxy_config_set_failover_allowed(nw_proxy_config_t config, bool allowed) {
    (void)config; (void)allowed;  // iOS 16 的 SOCKS 设置没有“失败时直连”选项
}

static void compat_set_proxy_configs(id self, SEL _cmd, CFArrayRef configs) {
    (void)_cmd;
    objc_setAssociatedObject(self, kCompatProxyConfigsKey, (id)(const void *)configs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CFDictionaryRef proxy = NULL;
    CFIndex n = configs ? CFArrayGetCount(configs) : 0;
    for (CFIndex i = 0; i < n; i++) {
        CFTypeRef c = CFArrayGetValueAtIndex(configs, i);
        if (!c || CFGetTypeID(c) != CFDictionaryGetTypeID()) continue;
        CFTypeRef h = CFDictionaryGetValue((CFDictionaryRef)c, CFSTR("compat.socks.host"));
        CFTypeRef p = CFDictionaryGetValue((CFDictionaryRef)c, CFSTR("compat.socks.port"));
        if (!h || !p) continue;
        int one = 1;
        CFNumberRef enable = CFNumberCreate(NULL, kCFNumberIntType, &one);
        const void *keys[] = { CFSTR("SOCKSEnable"), CFSTR("SOCKSProxy"), CFSTR("SOCKSPort") };
        const void *vals[] = { enable, h, p };
        proxy = CFDictionaryCreate(NULL, keys, vals, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFRelease(enable);
        break;  // 与系统一致：取第一个可用配置
    }
    ((void (*)(id, SEL, CFDictionaryRef))objc_msgSend)(self, sel_registerName("setConnectionProxyDictionary:"), proxy);
    if (proxy) CFRelease(proxy);
}

static CFArrayRef compat_get_proxy_configs(id self, SEL _cmd) {
    (void)_cmd;
    id v = objc_getAssociatedObject(self, kCompatProxyConfigsKey);
    static CFArrayRef empty;
    if (!empty) empty = CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
    return v ? (CFArrayRef)(const void *)v : empty;
}

// ---- UDP/TCP 收发缓冲区：iOS 16 上限较低时自动降档 ----
// Surge 6 把 SO_SNDBUF / SO_RCVBUF 设为 4 MB。系统 kern.ipc.maxsockbuf 较小的设备上会以
// ENOBUFS(55) 拒绝，Surge 只记一条错误日志、缓冲区停留在系统默认值。这里在被拒绝时按
// 减半重试，取系统能接受的最大值，并返回成功；其它选项与其它错误原样交给系统。
// 兼容库自身对 setsockopt 的调用不受 __interpose 影响，所以下面调用的是系统原版。
#include <errno.h>
#include <sys/socket.h>

static int compat_setsockopt(int fd, int level, int name, const void *value, socklen_t len) {
    int r = setsockopt(fd, level, name, value, len);
    if (r == 0 || errno != ENOBUFS || level != SOL_SOCKET
        || (name != SO_SNDBUF && name != SO_RCVBUF) || !value || len != sizeof(int))
        return r;
    int want = *(const int *)value;
    for (int v = want / 2; v >= 64 * 1024; v /= 2) {
        if (setsockopt(fd, level, name, &v, sizeof v) == 0) {
            static int logged;
            if (!logged) {
                logged = 1;
                char line[160];
                snprintf(line, sizeof line,
                         "[iOS16Compat] %s %d 被系统拒绝（ENOBUFS），已改用 %d",
                         name == SO_SNDBUF ? "SO_SNDBUF" : "SO_RCVBUF", want, v);
                compat_log_file(line);
            }
            return 0;
        }
    }
    errno = ENOBUFS;
    return r;
}

__attribute__((used, section("__DATA,__interpose")))
static const struct { const void *replacement; const void *original; } compat_interpose_setsockopt = {
    (const void *)compat_setsockopt, (const void *)setsockopt};

void compat_surge16_install_c(void) {
    Class cfg = objc_getClass("NSURLSessionConfiguration");
    if (!cfg) return;
    if (!class_getInstanceMethod(cfg, sel_registerName("setProxyConfigurations:")))
        class_addMethod(cfg, sel_registerName("setProxyConfigurations:"), (IMP)compat_set_proxy_configs, "v@:@");
    if (!class_getInstanceMethod(cfg, sel_registerName("proxyConfigurations")))
        class_addMethod(cfg, sel_registerName("proxyConfigurations"), (IMP)compat_get_proxy_configs, "@@:");
}
