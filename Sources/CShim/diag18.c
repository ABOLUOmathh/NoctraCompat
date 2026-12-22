// 调试用：异步任务跳到无效地址时，把任务与上下文链写入兼容库日志。正式版不编入。
#include <dlfcn.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <mach/mach.h>
#include <sys/ucontext.h>

extern void ios16compat_note(const char *text);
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
