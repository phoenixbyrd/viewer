// See sl_android_diag.h. Android-only; compiled into libnewview.a by
// android/scripts/build-viewer-libs-arm64.sh (like the llwebrtc
// fallback), never part of a desktop build.
#include "sl_android_diag.h"

#include <csignal>
#include <initializer_list>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <unistd.h>
#include <unwind.h>

#include <dlfcn.h>
#include <ucontext.h>
#include <jni.h>
#include <SDL3/SDL.h>

namespace {

bool g_diag_init = false;

void write_all(int fd, const char* buf, size_t len)
{
    while (len > 0)
    {
        ssize_t n = write(fd, buf, len);
        if (n <= 0) break;
        buf += n;
        len -= (size_t)n;
    }
}

struct BacktraceState
{
    void* frames[32];
    int count;
};

_Unwind_Reason_Code backtrace_cb(struct _Unwind_Context* ctx, void* arg)
{
    BacktraceState* state = (BacktraceState*)arg;
    uintptr_t pc = _Unwind_GetIP(ctx);
    if (pc && state->count < 32)
    {
        state->frames[state->count++] = (void*)pc;
    }
    return _URC_NO_REASON;
}

void crash_handler(int sig, siginfo_t* info, void* uctx)
{
    char buf[256];
    int len = snprintf(buf, sizeof(buf),
                       "\n[sl_android] CRASH signal=%d (%s) fault_addr=%p pid=%d\n",
                       sig, strsignal(sig),
                       info ? info->si_addr : nullptr, (int)getpid());
    if (len > 0) write_all(STDERR_FILENO, buf, (size_t)len);

    // android5's backtrace contained only this handler (symbolicated
    // libmain.so+0x3b19554 = crash_handler itself): _Unwind_Backtrace
    // from a signal handler does not cross the signal frame here.
    // The faulting PC/LR come from ucontext — print those first,
    // module-relative so they symbolicate with llvm-addr2line.
#if defined(__aarch64__)
    if (uctx)
    {
        ucontext_t* uc = (ucontext_t*)uctx;
        void* pcs[2] = {(void*)uc->uc_mcontext.pc,
                         (void*)uc->uc_mcontext.regs[30]}; // pc, lr
        const char* names[2] = {"fault_pc", "fault_lr"};
        for (int i = 0; i < 2; ++i)
        {
            Dl_info di{};
            if (pcs[i] && dladdr(pcs[i], &di) && di.dli_fbase)
            {
                len = snprintf(buf, sizeof(buf),
                               "[sl_android] %s %p %s+0x%lx %s\n",
                               names[i], pcs[i],
                               di.dli_fname ? di.dli_fname : "?",
                               (unsigned long)((uintptr_t)pcs[i] -
                                               (uintptr_t)di.dli_fbase),
                               di.dli_sname ? di.dli_sname : "");
            }
            else
            {
                len = snprintf(buf, sizeof(buf), "[sl_android] %s %p\n",
                               names[i], pcs[i]);
            }
            if (len > 0) write_all(STDERR_FILENO, buf, (size_t)len);
        }
    }
#endif

    BacktraceState state{};
    _Unwind_Backtrace(backtrace_cb, &state);
    for (int i = 0; i < state.count; ++i)
    {
        // Relative offset + module so frames symbolicate with
        // llvm-addr2line against the unstripped libmain.so kept
        // locally (android4's absolute pcs were useless).
        Dl_info info{};
        if (dladdr(state.frames[i], &info) && info.dli_fbase)
        {
            len = snprintf(buf, sizeof(buf),
                           "[sl_android]   #%02d pc %p %s+0x%lx %s\n",
                           i, state.frames[i],
                           info.dli_fname ? info.dli_fname : "?",
                           (unsigned long)((uintptr_t)state.frames[i] -
                                           (uintptr_t)info.dli_fbase),
                           info.dli_sname ? info.dli_sname : "");
        }
        else
        {
            len = snprintf(buf, sizeof(buf), "[sl_android]   #%02d pc %p\n",
                           i, state.frames[i]);
        }
        if (len > 0) write_all(STDERR_FILENO, buf, (size_t)len);
    }
    write_all(STDERR_FILENO,
              "[sl_android] end of crash backtrace; re-raising signal\n",
              strlen("[sl_android] end of crash backtrace; re-raising signal\n"));
    fsync(STDERR_FILENO);

    // Restore default and re-raise so Android records the crash normally.
    signal(sig, SIG_DFL);
    raise(sig);
}

} // namespace

extern "C" void sl_android_log(const char* fmt, ...)
{
    char msg[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof(msg), fmt, ap);
    va_end(ap);

    char ts[32] = "";
    time_t now = time(nullptr);
    struct tm tmv;
    if (localtime_r(&now, &tmv))
    {
        strftime(ts, sizeof(ts), "%H:%M:%S", &tmv);
    }
    fprintf(stderr, "[sl_android %s] %s\n", ts, msg);
    fflush(stderr);
    SDL_Log("[sl_android] %s", msg);
}

extern "C" void sl_android_diag_init(void)
{
    if (g_diag_init) return;
    g_diag_init = true;

    const char* fd_env = getenv("SL_LOG_FD");
    if (fd_env && *fd_env)
    {
        int fd = atoi(fd_env);
        if (fd > STDERR_FILENO)
        {
            // LLError's stderr recorder + printf + SDL log all land in
            // Download/secondlife.log from here on.
            dup2(fd, STDOUT_FILENO);
            dup2(fd, STDERR_FILENO);
            setvbuf(stdout, nullptr, _IOLBF, 0);
            setvbuf(stderr, nullptr, _IOLBF, 0);
        }
    }

    struct sigaction sa{};
    sa.sa_sigaction = crash_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    for (int sig : {SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGTRAP})
    {
        sigaction(sig, &sa, nullptr);
    }

    sl_android_log("diag init: pid=%d SL_LOG_FD=%s HOME=%s "
                   "SECONDLIFE_USER_DIR=%s TMPDIR=%s SL_VIEWER_DATA_DIR=%s cwd=%s",
                   (int)getpid(),
                   fd_env ? fd_env : "(unset)",
                   getenv("HOME") ? getenv("HOME") : "(unset)",
                   getenv("SECONDLIFE_USER_DIR") ? getenv("SECONDLIFE_USER_DIR") : "(unset)",
                   getenv("TMPDIR") ? getenv("TMPDIR") : "(unset)",
                   getenv("SL_VIEWER_DATA_DIR") ? getenv("SL_VIEWER_DATA_DIR") : "(unset)",
                   "(see LLDir)");
}

extern "C" void sl_android_reinstall_crash_handler(void)
{
    // LLApp::setupErrorHandling() installs the viewer's signal
    // handler after diag init, replacing ours — android3's segfault
    // produced no backtrace. Reinstall ours on top (called from
    // createContext entry); we log signal+backtrace, then re-raise
    // with default disposition as before.
    struct sigaction sa{};
    sa.sa_sigaction = crash_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    for (int sig : {SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGTRAP})
    {
        sigaction(sig, &sa, nullptr);
    }
}

extern "C" void sl_android_status(const char* text)
{
    // ViewerActivity.setStatus(String) — static, thread-safe (posts to
    // the UI thread). Any JNI failure is non-fatal: the log still has
    // the milestone.
    JNIEnv* env = (JNIEnv*)SDL_GetAndroidJNIEnv();
    if (!env) return;
    jclass cls = env->FindClass("com/james/secondlifeviewer/ViewerActivity");
    if (!cls)
    {
        if (env->ExceptionCheck()) env->ExceptionClear();
        return;
    }
    jmethodID mid = env->GetStaticMethodID(
        cls, "setStatus", "(Ljava/lang/String;)V");
    if (mid)
    {
        jstring jtext = text ? env->NewStringUTF(text) : nullptr;
        env->CallStaticVoidMethod(cls, mid, jtext);
        if (jtext) env->DeleteLocalRef(jtext);
    }
    if (env->ExceptionCheck()) env->ExceptionClear();
    env->DeleteLocalRef(cls);
}
