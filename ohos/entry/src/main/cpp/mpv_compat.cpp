#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <errno.h>
#include <napi/native_api.h>

#include <cstdint>
#include <cstring>
#include <cstdio>

// -----------------------------------------------------------------------------
// libmpv_compat.so —— libmpv 缺失符号的兜底层 + 按需提升。
//
// ## 为什么需要
// 新版 libmpv.so（HelloZeroNick/libmpv-ohos-build 20261205）以 -Wl,-z,now
// 链接，未定义符号里含 API 20 才引入的
//   OH_AudioStreamBuilder_SetRendererInterruptCallback / ...ErrorCallback
// 以及 musl 较新的 fchmodat / renameat / mkdirat。
// BIND_NOW 意味着加载期就要解析全部符号：设备系统库只要缺其中任意一个，
// dlopen("libmpv.so") 整体失败（errno=2），media_kit 抛异常，main() 在
// runApp 之前中断 —— 表现为启动全白屏。
//
// ## 为什么不能写假实现
// 本库一旦进入全局符号作用域，libmpv 的 R_AARCH64_JUMP_SLOT 会绑定到本库。
// 若这里直接 return 成功/失败，正常设备上本来可用的音频中断/错误回调与
// fchmodat 等文件操作就被静默降级了。因此本库在构造期一次性解析出系统真实
// 实现并缓存函数指针，之后每次调用原样转发：
//   * 正常设备 -> 转发到系统实现，行为与不装本库等价
//   * 缺符号设备 -> 返回"能力不支持" / -1+ENOSYS，mpv 走降级路径；
//     视频解码与渲染完全不经过这些符号，因此不受影响
//
// ## 为什么不用 RTLD_NEXT
// RTLD_NEXT 只按全局作用域的加载顺序往后找。libohaudio.so 若早于本库被
// 加载（例如 audio_service 先行拉起），RTLD_NEXT 就找不到它，正常设备会被
// 误判成"缺符号"。这里改为显式 dlopen 提供者库再 dlsym，与加载顺序无关。
//
// ## 为什么要自提升
// ArkTS 静态 import 一个 NAPI 模块时，加载器可能用 RTLD_LOCAL，符号不会
// 进入全局作用域，后续 dlopen("libmpv.so") 依然看不见。构造期用 dladdr 取到
// 自身路径，仅在确实缺符号时才 dlopen(self, RTLD_NOW|RTLD_GLOBAL) 提升。
// 正常设备不提升，本库对全局符号表零影响。
// -----------------------------------------------------------------------------

// 先声明本库导出的符号，供下面 ResolveAll() 取地址做"排除自身"比较。
extern "C" {
int32_t OH_AudioStreamBuilder_SetRendererInterruptCallback(void *, void *, void *);
int32_t OH_AudioStreamBuilder_SetRendererErrorCallback(void *, void *, void *);
int32_t OH_AudioStreamBuilder_SetRendererOutputDeviceChangeCallback(void *, void *, void *);
int32_t OH_AudioRenderer_GetCurrentState(void *, void *);
int fchmodat(int, const char *, mode_t, int);
int renameat(int, const char *, int, const char *);
int mkdirat(int, const char *, mode_t);
}

namespace {

// OH_AudioStream_Result 中表示"能力不支持"的取值（API 26 起定义）。
// 旧 SDK 上退化为 AUDIOSTREAM_ERROR_SYSTEM(3)，两者都会被 mpv 当作不可用。
constexpr int32_t kUnsupportedAbility = 6800104;
constexpr int32_t kErrorSystem = 3;
// OH_AudioStream_State 取值，见 native_audiostream_base.h。
constexpr int32_t kStatePrepared = 1;

using FnSetCallback = int32_t (*)(void *, void *, void *);
using FnGetState = int32_t (*)(void *, void *);
using FnAt2 = int (*)(int, const char *, int, const char *);
using FnAt3 = int (*)(int, const char *, int, int);
using FnMkdirAt = int (*)(int, const char *, int);

// 系统真实实现，构造期解析一次。
FnSetCallback g_setInterrupt = nullptr;
FnSetCallback g_setError = nullptr;
FnSetCallback g_setDeviceChange = nullptr;
FnGetState g_getState = nullptr;
FnAt3 g_fchmodat = nullptr;
FnAt2 g_renameat = nullptr;
FnMkdirAt g_mkdirat = nullptr;

void *g_libohaudio = nullptr;
void *g_libc = nullptr;

/// 本库自身的完整路径，用于识别"解析到本库自己"的地址。
/// 不能用 &symbol 取自身地址做比较：libc 这类早已加载的库在全局作用域里，
/// 本库内对 fchmodat 的引用会被符号插桩解析成 libc 的实现，导致 &fchmodat
/// 恰好等于系统真实地址，进而把真实现误判成"自身"而丢弃。
char g_self_path[4096] = {0};

/// 判断地址是否落在本库内。
bool IsOwnSymbol(const void *p)
{
    if (p == nullptr || g_self_path[0] == '\0') {
        return false;
    }
    Dl_info info{};
    if (dladdr(p, &info) == 0 || info.dli_fname == nullptr) {
        return false;
    }
    return strcmp(info.dli_fname, g_self_path) == 0;
}

/// 解析系统实现，排除本库自身。
void *Lookup(void *provider, const char *name)
{
    if (provider != nullptr) {
        void *p = dlsym(provider, name);
        if (p != nullptr && !IsOwnSymbol(p)) {
            return p;
        }
    }
    // 兜底：全局作用域（同样要排除自身）。
    void *p = dlsym(RTLD_DEFAULT, name);
    if (p != nullptr && !IsOwnSymbol(p)) {
        return p;
    }
    return nullptr;
}

/// 本库是否存在系统未提供的符号（即是否真的需要兜底）。
bool HasGap()
{
    return g_setInterrupt == nullptr || g_setError == nullptr ||
           g_setDeviceChange == nullptr || g_getState == nullptr ||
           g_fchmodat == nullptr || g_renameat == nullptr || g_mkdirat == nullptr;
}

/// 本库独有的标记符号：用它可以判断本库是否已进入全局符号作用域。
/// dlsym(RTLD_DEFAULT, "mpv_compat_marker") 若返回本库地址，说明已全局可见。
extern "C" int mpv_compat_marker = 0x4D505643; // 'MPVC'

/// 本库是否已在全局符号作用域中（即 libmpv 能否解析到本库导出的符号）。
bool IsGloballyVisible()
{
    void *p = dlsym(RTLD_DEFAULT, "mpv_compat_marker");
    return p == reinterpret_cast<void *>(&mpv_compat_marker);
}

/// 把本库提升到全局符号作用域，使后续 dlopen 的 libmpv 能解析到这些符号。
void PromoteSelfToGlobal()
{
    Dl_info info{};
    if (dladdr(reinterpret_cast<void *>(&PromoteSelfToGlobal), &info) == 0 ||
        info.dli_fname == nullptr) {
        return;
    }
    // 已加载的库再次 dlopen 只增加引用计数；带 RTLD_GLOBAL 时同时提升作用域。
    dlopen(info.dli_fname, RTLD_NOW | RTLD_GLOBAL);
}

void ResolveAll()
{
    // 先记录本库路径，Lookup() 靠它排除自身。
    Dl_info self{};
    if (dladdr(reinterpret_cast<const void *>(&ResolveAll), &self) != 0 && self.dli_fname != nullptr) {
        snprintf(g_self_path, sizeof(g_self_path), "%s", self.dli_fname);
    }

    g_libohaudio = dlopen("libohaudio.so", RTLD_NOW);
    // libc 已随进程加载，dlopen 只是取句柄，不会重复映射。
    g_libc = dlopen("libc.so", RTLD_NOW);

    g_setInterrupt = reinterpret_cast<FnSetCallback>(Lookup(
        g_libohaudio, "OH_AudioStreamBuilder_SetRendererInterruptCallback"));
    g_setError = reinterpret_cast<FnSetCallback>(Lookup(
        g_libohaudio, "OH_AudioStreamBuilder_SetRendererErrorCallback"));
    g_setDeviceChange = reinterpret_cast<FnSetCallback>(Lookup(
        g_libohaudio, "OH_AudioStreamBuilder_SetRendererOutputDeviceChangeCallback"));
    g_getState = reinterpret_cast<FnGetState>(Lookup(
        g_libohaudio, "OH_AudioRenderer_GetCurrentState"));

    g_fchmodat = reinterpret_cast<FnAt3>(Lookup(
        g_libc, "fchmodat"));
    g_renameat = reinterpret_cast<FnAt2>(Lookup(
        g_libc, "renameat"));
    g_mkdirat = reinterpret_cast<FnMkdirAt>(Lookup(
        g_libc, "mkdirat"));
}

} // namespace

extern "C" {

// ---- OHAudio：API 20 新增的渲染器回调 ---------------------------------------
// 正常设备转发到 libohaudio.so；缺失时返回"能力不支持"，mpv 跳过注册回调。

int32_t OH_AudioStreamBuilder_SetRendererInterruptCallback(void *builder, void *callback, void *userData)
{
    if (g_setInterrupt != nullptr) {
        return g_setInterrupt(builder, callback, userData);
    }
    return kUnsupportedAbility;
}

int32_t OH_AudioStreamBuilder_SetRendererErrorCallback(void *builder, void *callback, void *userData)
{
    if (g_setError != nullptr) {
        return g_setError(builder, callback, userData);
    }
    return kUnsupportedAbility;
}

int32_t OH_AudioStreamBuilder_SetRendererOutputDeviceChangeCallback(void *builder, void *callback, void *userData)
{
    if (g_setDeviceChange != nullptr) {
        return g_setDeviceChange(builder, callback, userData);
    }
    return kUnsupportedAbility;
}

int32_t OH_AudioRenderer_GetCurrentState(void *renderer, void *state)
{
    if (g_getState != nullptr) {
        return g_getState(renderer, state);
    }
    // 系统没有这个符号时仍然要写回一个合法状态：返回错误码不代表调用方一定
    // 会检查它，若 mpv 无视返回值直接读 *state，未初始化栈内存会让它做出
    // 随机判断（例如误以为渲染器在 RUNNING 而继续等待）。
    // 这里写 PREPARED(1)：既不是 RUNNING 也不是 RELEASED，最不容易触发
    // 错误分支，同时语义上诚实（渲染器确实没跑起来）。
    if (state != nullptr) {
        *reinterpret_cast<int32_t *>(state) = kStatePrepared;
    }
    return kErrorSystem;
}

// ---- musl：较新的 *at 系列 ---------------------------------------------------
// 缺失时返回 -1/ENOSYS 而不是假装成功：假装成功会让目录没建、改名没做，
// 变成静默的数据丢失，比显式失败更难排查。

// 降级策略分两级，顺序很重要：
//   1) 系统有这个符号        -> 原样转发，正常设备行为完全不变
//   2) 系统没有，但参数等价   -> 退到非 *at 版本（所有设备都有），功能照常
//   3) 参数无法等价转换       -> -1/ENOSYS，显式失败
// 第 2 级是关键：绝大多数真实调用用 AT_FDCWD（相对当前目录），此时
// *at 与非 *at 语义严格等价。若这里直接返回 ENOSYS，下载/缓存导出/截图
// 保存会静默失败，而那些功能跟音频视频毫无关系，没有理由跟着一起坏。

int fchmodat(int dirfd, const char *pathname, mode_t mode, int flags)
{
    if (g_fchmodat != nullptr) {
        return g_fchmodat(dirfd, pathname, mode, flags);
    }
    // flags 非 0 时（AT_SYMLINK_NOFOLLOW 等）chmod 无法表达，不能等价替换。
    if (dirfd == AT_FDCWD && flags == 0) {
        return chmod(pathname, mode);
    }
    errno = ENOSYS;
    return -1;
}

int renameat(int olddirfd, const char *oldpath, int newdirfd, const char *newpath)
{
    if (g_renameat != nullptr) {
        return g_renameat(olddirfd, oldpath, newdirfd, newpath);
    }
    // rename 没有 dirfd 概念，只有两端都在当前目录时才等价。
    if (olddirfd == AT_FDCWD && newdirfd == AT_FDCWD) {
        return rename(oldpath, newpath);
    }
    errno = ENOSYS;
    return -1;
}

int mkdirat(int dirfd, const char *pathname, mode_t mode)
{
    if (g_mkdirat != nullptr) {
        return g_mkdirat(dirfd, pathname, mode);
    }
    if (dirfd == AT_FDCWD) {
        return mkdir(pathname, mode);
    }
    errno = ENOSYS;
    return -1;
}

} // extern "C"

// -----------------------------------------------------------------------------
// NAPI：只用于诊断与日志，不参与播放逻辑。
// -----------------------------------------------------------------------------

namespace {

/// 返回系统缺失的符号名数组；空数组表示本库完全透明转发。
napi_value MissingSymbols(napi_env env, napi_callback_info info)
{
    (void)info;
    struct Item {
        const char *name;
        const void *resolved;
    };
    const Item items[] = {
        {"OH_AudioStreamBuilder_SetRendererInterruptCallback", reinterpret_cast<const void *>(g_setInterrupt)},
        {"OH_AudioStreamBuilder_SetRendererErrorCallback", reinterpret_cast<const void *>(g_setError)},
        {"OH_AudioStreamBuilder_SetRendererOutputDeviceChangeCallback", reinterpret_cast<const void *>(g_setDeviceChange)},
        {"OH_AudioRenderer_GetCurrentState", reinterpret_cast<const void *>(g_getState)},
        {"fchmodat", reinterpret_cast<const void *>(g_fchmodat)},
        {"renameat", reinterpret_cast<const void *>(g_renameat)},
        {"mkdirat", reinterpret_cast<const void *>(g_mkdirat)},
    };

    napi_value arr = nullptr;
    napi_create_array(env, &arr);
    uint32_t n = 0;
    for (const Item &it : items) {
        if (it.resolved == nullptr) {
            napi_value s = nullptr;
            napi_create_string_utf8(env, it.name, NAPI_AUTO_LENGTH, &s);
            napi_set_element(env, arr, n++, s);
        }
    }
    return arr;
}

/// 本库当前是否已进入全局符号作用域。
/// true 表示 libmpv 能解析到本库导出的符号（即兜底生效）。
napi_value GloballyVisible(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value v = nullptr;
    napi_get_boolean(env, IsGloballyVisible(), &v);
    return v;
}

napi_value Init(napi_env env, napi_value exports)
{
    ResolveAll();
    // 仅当系统确实缺符号时才提升到全局；正常设备保持 LOCAL，对全局零影响。
    if (HasGap()) {
        PromoteSelfToGlobal();
    }

    napi_property_descriptor desc[] = {
        {"missingSymbols", nullptr, MissingSymbols, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"globallyVisible", nullptr, GloballyVisible, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

} // namespace

static napi_module mpvCompatModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "mpvcompat",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterMpvCompat()
{
    napi_module_register(&mpvCompatModule);
}
