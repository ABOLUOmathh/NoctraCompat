// MARK: iOS 16.0/16.1 上把 ActivityKit 的绑定改指到兼容库替身
// ChatGPT 强链接 ActivityKit（实时活动）。这个库 iOS 16.1 才有，App 用到的 ActivityContent 等接口 16.2 才有。
// 打包时 ActivityKit 已改成弱链接：16.0 上 dyld 把它的所有符号绑定为空，16.1 上缺 16.2 的那部分。
// 这里在兼容库初始化时（早于 App 自己的初始化代码）检查：
//   系统没有 ActivityKit，或系统低于 16.2，或文稿目录有 compat_force_akstub.flag（在高版本系统上测试替身用）
// 满足任一条件，就从磁盘读出 App 里每个二进制的绑定表，把所有 ActivityKit 符号的绑定位置
// 全部改成兼容库导出的同名替身（CompatActivityKit16.swift），只用替身，不和真库混用。
// 16.2 及以上且有 ActivityKit 时什么也不做，继续用系统的实时活动。
// 开关：Documents/compat_off_akstub.flag 存在时关闭。

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

extern void ios16compat_note(const char *text);

#define AK_PATH "/System/Library/Frameworks/ActivityKit.framework/ActivityKit"

#ifndef LC_DYLD_CHAINED_FIXUPS
#define LC_DYLD_CHAINED_FIXUPS 0x80000034
#endif

struct ak_chained_header {
    uint32_t fixups_version, starts_offset, imports_offset, symbols_offset, imports_count, imports_format, symbols_format;
};

// iOS 16.1 才有的个别符号：打包时改成弱导入，16.0 上绑定为空，这里补成兼容库同名实现（16.1+ 不动）
static const char *const k_fill_null_161[] = {
    "_$s7SwiftUI4ViewPAAE10fontDesignyQrAA4FontV0E0OSgF",
    "_$s7SwiftUI4ViewPAAE10fontDesignyQrAA4FontV0E0OSgFQOMQ",
    // SKAdNetwork 4.0：头文件标 iOS 16.0，实际 16.1 才发布（16.0.3 真机 dyld 报 Symbol not found）
    "_SKAdNetworkCoarseConversionValueHigh",
    "_SKAdNetworkCoarseConversionValueMedium",
    "_SKAdNetworkCoarseConversionValueLow",
    NULL,
};

// 上面 3 个常量的兼容值（只在 16.0 上补进空槽；用到它们的 updatePostbackConversionValue:coarseValue: 是 16.1 接口，App 会先判断版本）
__attribute__((visibility("default"))) const CFStringRef SKAdNetworkCoarseConversionValueHigh = CFSTR("high");
__attribute__((visibility("default"))) const CFStringRef SKAdNetworkCoarseConversionValueMedium = CFSTR("medium");
__attribute__((visibility("default"))) const CFStringRef SKAdNetworkCoarseConversionValueLow = CFSTR("low");

static int ak_in_fill_list(const char *name) {
    for (int i = 0; k_fill_null_161[i]; i++) if (strcmp(name, k_fill_null_161[i]) == 0) return 1;
    return 0;
}

struct ak_seg {
    uint64_t vmaddr, fileoff, filesize;
};

static int ak_flag(const char *name) {
    char path[1024];
    snprintf(path, sizeof path, "%s/Documents/%s", getenv("HOME") ?: "", name);
    return access(path, F_OK) == 0;
}

static int ak_os_at_least(int maj, int min) {
    char buf[32] = {0};
    size_t n = sizeof buf - 1;
    if (sysctlbyname("kern.osproductversion", buf, &n, NULL, 0) != 0) return 1;
    int a = 0, b = 0;
    sscanf(buf, "%d.%d", &a, &b);
    return a > maj || (a == maj && b >= min);
}

// 自己（兼容库）的句柄，用来按名字找替身符号
static void *ak_self_handle(void) {
    Dl_info info;
    if (!dladdr((const void *)&ak_self_handle, &info) || !info.dli_fname) return NULL;
    return dlopen(info.dli_fname, RTLD_NOLOAD | RTLD_LAZY);
}

static int ak_write_ptr(uintptr_t addr, uintptr_t value) {
    vm_address_t page = addr & ~(vm_address_t)(vm_page_size - 1);
    kern_return_t kr = vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_WRITE);
    if (kr != KERN_SUCCESS) {
        kr = vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
        if (kr != KERN_SUCCESS) return 0;
    }
    *(volatile uintptr_t *)addr = value;
    return 1;
}

// 处理一个已加载的镜像：返回改绑个数，*missing 记录兼容库里找不到替身的个数
// doAK：把 ActivityKit 的绑定全部改到替身；doFill：k_fill_null_161 里的符号为空时补上（force 时不为空也补，测试用）
// doConst：__swiftImmortalRefCount（Swift 永久对象引用计数，iOS 17 运行库才导出的绝对值符号）。兼容库若以绝对值符号导出它，
// iOS 16.0 的 dyld 生成启动缓存时会断言失败（unencodeable absolute symbol value，高两位须为 0 或 3），
// 所以打包时改成指向 libswiftCore 的弱导入（iOS 16 上绑定为空），这里把空槽写成常量
#define AK_IMMORTAL_NAME "__swiftImmortalRefCount"
#define AK_IMMORTAL_VALUE 0x80000004ffffffffULL
static int ak_rebind_image(const struct mach_header_64 *mh, const char *path, void *self, int doAK, int doFill, int force,
                           int doConst, int *constFilled,
                           int *filled, int *missing, char *firstMissing, size_t fmLen) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;
    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size < (off_t)sizeof(struct mach_header_64)) { close(fd); return 0; }
    const uint8_t *file = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (file == MAP_FAILED) return 0;

    const uint8_t *base = file;
    uint64_t size = (uint64_t)st.st_size;
    uint32_t magic = *(const uint32_t *)file;
    if (magic == FAT_CIGAM || magic == FAT_MAGIC) {
        const struct fat_header *fh = (const struct fat_header *)file;
        uint32_t n = OSSwapBigToHostInt32(fh->nfat_arch);
        const struct fat_arch *fa = (const struct fat_arch *)(fh + 1);
        base = NULL;
        for (uint32_t i = 0; i < n; i++) {
            if (OSSwapBigToHostInt32((uint32_t)fa[i].cputype) == CPU_TYPE_ARM64) {
                base = file + OSSwapBigToHostInt32(fa[i].offset);
                size = OSSwapBigToHostInt32(fa[i].size);
                break;
            }
        }
        if (!base) { munmap((void *)file, (size_t)st.st_size); return 0; }
    }
    const struct mach_header_64 *fmh = (const struct mach_header_64 *)base;
    if (fmh->magic != MH_MAGIC_64) { munmap((void *)file, (size_t)st.st_size); return 0; }

    struct ak_seg segs[16];
    int nseg = 0, ord = 0, akOrd = 0;
    uint64_t textVm = 0;
    uint32_t fixOff = 0, fixSize = 0;
    const uint8_t *lc = base + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < fmh->ncmds; i++) {
        const struct load_command *c = (const struct load_command *)lc;
        if (c->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *sc = (const struct segment_command_64 *)c;
            if (strcmp(sc->segname, "__TEXT") == 0) textVm = sc->vmaddr;
            if (nseg < 16) { segs[nseg].vmaddr = sc->vmaddr; segs[nseg].fileoff = sc->fileoff; segs[nseg].filesize = sc->filesize; nseg++; }
        } else if (c->cmd == LC_LOAD_DYLIB || c->cmd == LC_LOAD_WEAK_DYLIB || c->cmd == LC_REEXPORT_DYLIB ||
                   c->cmd == LC_LOAD_UPWARD_DYLIB || c->cmd == LC_LAZY_LOAD_DYLIB) {
            ord++;
            const struct dylib_command *dc = (const struct dylib_command *)c;
            const char *name = (const char *)c + dc->dylib.name.offset;
            if (strcmp(name, AK_PATH) == 0) akOrd = ord;
        } else if (c->cmd == LC_DYLD_CHAINED_FIXUPS) {
            const struct linkedit_data_command *ld = (const struct linkedit_data_command *)c;
            fixOff = ld->dataoff;
            fixSize = ld->datasize;
        }
        lc += c->cmdsize;
    }
    int done = 0;
    if (!fixOff || (uint64_t)fixOff + fixSize > size) goto out;
    if (!doFill && !akOrd && !doConst) goto out;

    const uint8_t *fx = base + fixOff;
    const struct ak_chained_header *hdr = (const struct ak_chained_header *)fx;
    const uint8_t *imports = fx + hdr->imports_offset;
    const char *symbols = (const char *)fx + hdr->symbols_offset;
    const uint8_t *starts = fx + hdr->starts_offset;
    uint32_t segCount = *(const uint32_t *)starts;
    const uint32_t *segInfoOff = (const uint32_t *)(starts + 4);

    for (uint32_t s = 0; s < segCount; s++) {
        if (!segInfoOff[s]) continue;
        const uint8_t *si = starts + segInfoOff[s];
        uint16_t pageSize = *(const uint16_t *)(si + 4);
        uint16_t ptrFmt = *(const uint16_t *)(si + 6);
        uint64_t segOffset = *(const uint64_t *)(si + 8);
        uint16_t pageCount = *(const uint16_t *)(si + 20);
        const uint16_t *pageStart = (const uint16_t *)(si + 22);
        if (ptrFmt != 2 && ptrFmt != 6) continue;  // DYLD_CHAINED_PTR_64 / DYLD_CHAINED_PTR_64_OFFSET
        // 找到这个段在文件里的位置
        uint64_t segFile = 0;
        int found = 0;
        for (int k = 0; k < nseg; k++) {
            if (segs[k].vmaddr - textVm == segOffset) { segFile = segs[k].fileoff; found = 1; break; }
        }
        if (!found) continue;
        for (uint16_t p = 0; p < pageCount; p++) {
            if (pageStart[p] == 0xFFFF) continue;
            uint64_t off = (uint64_t)p * pageSize + pageStart[p];
            for (;;) {
                if (segFile + off + 8 > size) break;
                uint64_t raw = *(const uint64_t *)(base + segFile + off);
                if (raw >> 63) {
                    uint32_t idx = (uint32_t)(raw & 0xFFFFFF);
                    uint64_t addend = (raw >> 24) & 0xFF;
                    int libOrd = 0;
                    uint32_t nameOff = 0;
                    if (idx < hdr->imports_count) {
                        if (hdr->imports_format == 1) {
                            uint32_t v = ((const uint32_t *)imports)[idx];
                            libOrd = (int8_t)(v & 0xFF); nameOff = v >> 9;
                        } else if (hdr->imports_format == 2) {
                            uint32_t v = ((const uint32_t *)imports)[idx * 2];
                            libOrd = (int8_t)(v & 0xFF); nameOff = v >> 9;
                            addend += (uint64_t)(int64_t)((const int32_t *)imports)[idx * 2 + 1];
                        } else if (hdr->imports_format == 3) {
                            uint64_t v = ((const uint64_t *)imports)[idx * 2];
                            libOrd = (int16_t)(v & 0xFFFF); nameOff = (uint32_t)(v >> 32);
                            addend += ((const uint64_t *)imports)[idx * 2 + 1];
                        }
                    }
                    if (doConst && strcmp(symbols + nameOff, AK_IMMORTAL_NAME) == 0) {
                        uintptr_t where = (uintptr_t)mh + segOffset + off;
                        if (*(volatile uintptr_t *)where == (uintptr_t)addend &&
                            ak_write_ptr(where, (uintptr_t)(AK_IMMORTAL_VALUE + addend))) (*constFilled)++;
                    } else if (doFill && libOrd != akOrd && ak_in_fill_list(symbols + nameOff)) {
                        uintptr_t where = (uintptr_t)mh + segOffset + off;
                        if (force || *(volatile uintptr_t *)where == 0) {
                            const char *name = symbols + nameOff;
                            void *sym = self ? dlsym(self, name + 1) : NULL;
                            if (sym && ak_write_ptr(where, (uintptr_t)sym + addend)) (*filled)++;
                        }
                    } else if (doAK && akOrd && libOrd == akOrd) {
                        const char *name = symbols + nameOff;
                        void *sym = self ? dlsym(self, name[0] == '_' ? name + 1 : name) : NULL;
                        if (sym) {
                            if (ak_write_ptr((uintptr_t)mh + segOffset + off, (uintptr_t)sym + addend)) done++;
                        } else {
                            if (*missing == 0 && firstMissing) snprintf(firstMissing, fmLen, "%s", name);
                            (*missing)++;
                        }
                    }
                }
                uint64_t next = (raw >> 51) & 0xFFF;
                if (!next) break;
                off += next * 4;
            }
        }
    }
out:
    munmap((void *)file, (size_t)st.st_size);
    return done;
}

__attribute__((constructor))
static void compat_activitykit_stub(void) {
    if (ak_flag("compat_off_akstub.flag")) return;
    int force = ak_flag("compat_force_akstub.flag");
    void *real = dlopen(AK_PATH, RTLD_NOLOAD | RTLD_LAZY);
    int doAK = force || !real || !ak_os_at_least(16, 2);
    int doFill = force || !ak_os_at_least(16, 1);
    int doConst = !ak_os_at_least(17, 0);
    if (!doAK && !doFill && !doConst) return;
    void *self = ak_self_handle();
    int total = 0, missing = 0, images = 0, filled = 0, constFilled = 0;
    char firstMissing[200] = {0};
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *path = _dyld_get_image_name(i);
        if (!path || strncmp(path, "/System/", 8) == 0 || strncmp(path, "/usr/", 5) == 0 || strstr(path, "/var/jb/") ||
            strstr(path, "/procursus/") || strstr(path, "libiOS16Compat")) continue;
        const struct mach_header_64 *mh = (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        int c = ak_rebind_image(mh, path, self, doAK, doFill, force, doConst, &constFilled, &filled, &missing, firstMissing, sizeof firstMissing);
        if (c) images++;
        total += c;
    }
    char msg[480];
    if (doAK) {
        snprintf(msg, sizeof msg, "[iOS16Compat] ActivityKit 替身已启用（%s）：%d 个镜像改绑 %d 处，缺替身 %d 处%s%s",
                 force ? "测试开关" : (!real ? "系统没有 ActivityKit" : "系统低于 16.2"), images, total, missing,
                 missing ? "，例如 " : "", missing ? firstMissing : "");
        ios16compat_note(msg);
    }
    if (doFill) {
        snprintf(msg, sizeof msg, "[iOS16Compat] iOS 16.1 新增接口补齐（%s）：补上 %d 处", force ? "测试开关" : "系统低于 16.1", filled);
        ios16compat_note(msg);
    }
    if (doConst && constFilled) {
        snprintf(msg, sizeof msg, "[iOS16Compat] Swift 永久对象引用计数已补 %d 处", constFilled);
        ios16compat_note(msg);
    }
}

// MARK: 分享扩展跳回主程序的诊断日志
// 分享扩展通过响应链找到 UIApplication 并调用 openURL:options:completionHandler: 跳回 ChatGPT。
// 用户分享后主程序没读入图片，而手动打开同一链接能读入，所以记下扩展实际发出的链接和系统回调的结果。
#include <objc/message.h>
#include <objc/runtime.h>

static IMP g_ext_orig_openurl = NULL;
static IMP g_ext_orig_ctx_openurl = NULL;

static const char *ext_url_cstr(id url) {
    if (!url) return "(空)";
    id s = ((id (*)(id, SEL))objc_msgSend)(url, sel_registerName("absoluteString"));
    const char *c = s ? ((const char *(*)(id, SEL))objc_msgSend)(s, sel_registerName("UTF8String")) : NULL;
    return c ? c : "(无法读取)";
}

static void ext_log_url(const char *via, id url, int hasCompletion) {
    char msg[360];
    snprintf(msg, sizeof msg, "[iOS16Compat] 分享扩展请求打开链接（%s）：%.200s，%s回调", via, ext_url_cstr(url),
             hasCompletion ? "有" : "无");
    ios16compat_note(msg);
}

static void compat_ext_app_openurl(id self, SEL _cmd, id url, id options, id completion) {
    ext_log_url("UIApplication", url, completion != nil);
    ((void (*)(id, SEL, id, id, id))g_ext_orig_openurl)(self, _cmd, url, options, completion);
}

static void compat_ext_ctx_openurl(id self, SEL _cmd, id url, id completion) {
    ext_log_url("NSExtensionContext", url, completion != nil);
    ((void (*)(id, SEL, id, id))g_ext_orig_ctx_openurl)(self, _cmd, url, completion);
}

__attribute__((constructor))
static void compat_share_ext_openurl_diag(void) {
    const char *prog = getprogname();
    if (!prog || !strstr(prog, "ShareExtension")) return;
    if (ak_flag("compat_off_sharediag.flag")) return;
    Class app = objc_getClass("UIApplication");
    Method m = app ? class_getInstanceMethod(app, sel_registerName("openURL:options:completionHandler:")) : NULL;
    if (m) g_ext_orig_openurl = method_setImplementation(m, (IMP)compat_ext_app_openurl);
    Class ctx = objc_getClass("NSExtensionContext");
    Method m2 = ctx ? class_getInstanceMethod(ctx, sel_registerName("openURL:completionHandler:")) : NULL;
    if (m2) g_ext_orig_ctx_openurl = method_setImplementation(m2, (IMP)compat_ext_ctx_openurl);
    ios16compat_note(m ? "[iOS16Compat] 分享扩展跳转诊断日志已启用" : "[iOS16Compat] 分享扩展跳转诊断：找不到 UIApplication 跳转方法");
}

// MARK: Activity<A>.activities 不依赖类型信息的替身
// 16.0.3 真机：登录后回到前台时 ChatGPT 用类型名构造 Activity<某属性类型> 的元数据，得到空（16.0 的 dyld 生成启动缓存时
// ActivityKit 的协议地址为空，运行库认定属性类型不遵循 ActivityAttributes），再调 activities，Swift 替身从空元数据
// 读泛型参数（[x20, #0x50]）闪退。这里直接以系统符号名实现：不读 x20，返回 Swift 的空数组（永久对象，不需要引用计数）。
extern char _swiftEmptyArrayStorage[];
static int g_ak_activities_notes = 0;
__attribute__((visibility("default"))) void *ak_activities_getter(void) __asm__("_$s11ActivityKit0A0C10activitiesSayACyxGGvgZ");
void *ak_activities_getter(void) {
    void *selfType;
    __asm__ volatile("mov %0, x20" : "=r"(selfType));
    if (g_ak_activities_notes < 2) {
        g_ak_activities_notes++;
        ios16compat_note(selfType ? "[iOS16Compat] ActivityKit 替身：activities 返回空列表"
                                  : "[iOS16Compat] ActivityKit 替身：activities 调用时类型元数据为空（已返回空列表，不闪退）");
    }
    return _swiftEmptyArrayStorage;
}
