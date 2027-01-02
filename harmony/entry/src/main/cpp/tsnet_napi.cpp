#include <dlfcn.h>
#include <hilog/log.h>
#include <napi/native_api.h>
#include <unistd.h>

#include <cstdio>
#include <mutex>
#include <string>
#include <thread>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x0001
#define LOG_TAG "OrcaTsnetNapi"

namespace {

using FnSetCallback = void (*)(void*);
using FnStart = char* (*)(char*);
using FnNoArg = char* (*)();
using FnOneStr = char* (*)(char*);
using FnSetForeground = char* (*)(int);
using FnFreeString = void (*)(char*);

struct GoTsnetApi {
    void* handle = nullptr;
    FnSetCallback set_callback = nullptr;
    FnStart start = nullptr;
    FnNoArg stop = nullptr;
    FnNoArg logout = nullptr;
    FnNoArg status = nullptr;
    FnOneStr open_tunnel = nullptr;
    FnOneStr close_tunnel = nullptr;
    FnOneStr update_network = nullptr;
    FnSetForeground set_foreground = nullptr;
    FnNoArg ssh_generate_keypair = nullptr;
    FnOneStr ssh_open_bridge = nullptr;
    FnOneStr ssh_close_bridge = nullptr;
    FnOneStr ssh_git_read = nullptr;
    FnNoArg herdr_generate_keypair = nullptr;
    FnOneStr herdr_open_bridge = nullptr;
    FnOneStr herdr_close_bridge = nullptr;
    FnFreeString free_string = nullptr;
};

std::mutex g_goApiMutex;
GoTsnetApi g_goApi;
bool g_goLoadAttempted = false;
std::string g_goLoadError;
std::once_flag g_stderrPipeOnce;

void StartStderrForwarder() {
    std::call_once(g_stderrPipeOnce, []() {
        int fds[2] = {-1, -1};
        if (pipe(fds) != 0) {
            return;
        }
        dup2(fds[1], STDERR_FILENO);
        close(fds[1]);
        int readFd = fds[0];
        std::thread([readFd]() {
            char buf[512];
            std::string pending;
            while (true) {
                ssize_t n = read(readFd, buf, sizeof(buf));
                if (n <= 0) {
                    break;
                }
                pending.append(buf, static_cast<size_t>(n));
                size_t pos = 0;
                while ((pos = pending.find('\n')) != std::string::npos) {
                    std::string line = pending.substr(0, pos);
                    pending.erase(0, pos + 1);
                    if (!line.empty()) {
                        OH_LOG_DEBUG(LOG_APP, "go-stderr: %{private}s", line.c_str());
                    }
                }
                if (pending.size() > 1024) {
                    OH_LOG_DEBUG(LOG_APP, "go-stderr: %{private}s", pending.c_str());
                    pending.clear();
                }
            }
            if (!pending.empty()) {
                OH_LOG_DEBUG(LOG_APP, "go-stderr: %{private}s", pending.c_str());
            }
            close(readFd);
        }).detach();
    });
}

template <typename Fn>
bool LoadSym(void* handle, const char* name, Fn& out, std::string& errOut) {
    dlerror();
    void* sym = dlsym(handle, name);
    const char* err = dlerror();
    if (sym == nullptr || err != nullptr) {
        errOut = std::string("dlsym ") + name + " failed: " + (err ? err : "null");
        return false;
    }
    out = reinterpret_cast<Fn>(sym);
    return true;
}

bool EnsureGoLoaded(GoTsnetApi& apiOut, std::string& errOut) {
    StartStderrForwarder();
    std::lock_guard<std::mutex> lock(g_goApiMutex);
    if (g_goApi.handle != nullptr) {
        apiOut = g_goApi;
        return true;
    }
    if (g_goLoadAttempted && !g_goLoadError.empty()) {
        // Allow retry if previous failure was transient, or clear and retry
        g_goLoadError.clear();
    }
    g_goLoadAttempted = true;

    const char* candidates[] = {
        "liborca_tsnet.so",
        "/data/storage/el1/bundle/libs/arm64/liborca_tsnet.so",
    };

    void* handle = nullptr;
    std::string lastErr;
    for (const char* path : candidates) {
        dlerror();
        handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
        if (handle != nullptr) {
            OH_LOG_INFO(LOG_APP, "dlopen %{public}s succeeded", path);
            break;
        }
        const char* err = dlerror();
        lastErr = std::string(path) + ": " + (err ? err : "unknown dlopen error");
        OH_LOG_ERROR(LOG_APP, "dlopen failed for %{public}s", lastErr.c_str());
    }

    if (handle == nullptr) {
        g_goLoadError = "dlopen liborca_tsnet.so failed: " + lastErr;
        errOut = g_goLoadError;
        return false;
    }

    GoTsnetApi api;
    api.handle = handle;
    std::string symErr;
    if (!LoadSym(handle, "orca_tsnet_set_callback", api.set_callback, symErr) ||
        !LoadSym(handle, "orca_tsnet_start", api.start, symErr) ||
        !LoadSym(handle, "orca_tsnet_stop", api.stop, symErr) ||
        !LoadSym(handle, "orca_tsnet_logout", api.logout, symErr) ||
        !LoadSym(handle, "orca_tsnet_status", api.status, symErr) ||
        !LoadSym(handle, "orca_tsnet_open_tunnel", api.open_tunnel, symErr) ||
        !LoadSym(handle, "orca_tsnet_close_tunnel", api.close_tunnel, symErr) ||
        !LoadSym(handle, "orca_tsnet_update_network", api.update_network, symErr) ||
        !LoadSym(handle, "orca_tsnet_set_foreground", api.set_foreground, symErr) ||
        !LoadSym(handle, "orca_tsnet_free_string", api.free_string, symErr)) {
        OH_LOG_ERROR(LOG_APP, "%{public}s", symErr.c_str());
        dlclose(handle);
        g_goLoadError = symErr;
        errOut = g_goLoadError;
        return false;
    }

    // Optional generic SSH bridge symbols (with legacy Herdr symbol fallback for older prebuilt .so binaries).
    std::string optionalErr;
    if (!LoadSym(handle, "orca_ssh_generate_keypair", api.ssh_generate_keypair, optionalErr)) {
        api.ssh_generate_keypair = nullptr;
    }
    if (!LoadSym(handle, "orca_ssh_open_bridge", api.ssh_open_bridge, optionalErr)) {
        api.ssh_open_bridge = nullptr;
    }
    if (!LoadSym(handle, "orca_ssh_close_bridge", api.ssh_close_bridge, optionalErr)) {
        api.ssh_close_bridge = nullptr;
    }
    if (!LoadSym(handle, "orca_ssh_git_read", api.ssh_git_read, optionalErr)) {
        api.ssh_git_read = nullptr;
    }
    if (!LoadSym(handle, "orca_herdr_generate_keypair", api.herdr_generate_keypair, optionalErr)) {
        api.herdr_generate_keypair = api.ssh_generate_keypair;
    }
    if (!LoadSym(handle, "orca_herdr_open_bridge", api.herdr_open_bridge, optionalErr)) {
        api.herdr_open_bridge = api.ssh_open_bridge;
    }
    if (!LoadSym(handle, "orca_herdr_close_bridge", api.herdr_close_bridge, optionalErr)) {
        api.herdr_close_bridge = api.ssh_close_bridge;
    }

    g_goApi = api;
    apiOut = api;
    return true;
}

std::string JsonEscape(const std::string& src) {
    std::string out;
    out.reserve(src.size() + 8);
    for (unsigned char c : src) {
        switch (c) {
            case '"':
                out += "\\\"";
                break;
            case '\\':
                out += "\\\\";
                break;
            case '\n':
                out += "\\n";
                break;
            case '\r':
                out += "\\r";
                break;
            case '\t':
                out += "\\t";
                break;
            default:
                if (c < 0x20) {
                    char buf[7];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned int>(c));
                    out += buf;
                } else {
                    out += static_cast<char>(c);
                }
                break;
        }
    }
    return out;
}

enum class WorkKind {
    Start,
    Stop,
    Logout,
    Status,
    OpenTunnel,
    CloseTunnel,
    UpdateNetwork,
    SetForeground,
    SshGenerateKeypair,
    SshOpenBridge,
    SshCloseBridge,
    SshGitRead,
    HerdrGenerateKeypair,
    HerdrOpenBridge,
    HerdrCloseBridge,
};

struct AsyncWorkContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    WorkKind kind = WorkKind::Status;
    std::string input;
    int intInput = 0;
    std::string output;
};

std::mutex g_tsfnMutex;
napi_threadsafe_function g_eventTsfn = nullptr;

std::string ReadStringArg(napi_env env, napi_value value) {
    if (value == nullptr) {
        return "";
    }
    napi_valuetype type = napi_undefined;
    if (napi_typeof(env, value, &type) != napi_ok || type != napi_string) {
        return "";
    }
    size_t len = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &len) != napi_ok) {
        return "";
    }
    std::string out(len, '\0');
    if (len > 0) {
        napi_get_value_string_utf8(env, value, out.data(), len + 1, &len);
    }
    return out;
}

std::string TakeGoString(const GoTsnetApi& api, char* raw) {
    if (raw == nullptr) {
        return R"({"ok":false,"error":"null response from native tsnet"})";
    }
    std::string result(raw);
    if (api.free_string != nullptr) {
        api.free_string(raw);
    }
    return result;
}

void ExecuteWork(napi_env /*env*/, void* data) {
    auto* ctx = static_cast<AsyncWorkContext*>(data);
    GoTsnetApi api;
    std::string loadErr;
    if (!EnsureGoLoaded(api, loadErr)) {
        ctx->output = std::string(R"({"ok":false,"error":")") + JsonEscape(loadErr) + R"("})";
        return;
    }
    char* raw = nullptr;
    switch (ctx->kind) {
        case WorkKind::Start:
            raw = api.start(const_cast<char*>(ctx->input.c_str()));
            break;
        case WorkKind::Stop:
            raw = api.stop();
            break;
        case WorkKind::Logout:
            raw = api.logout();
            break;
        case WorkKind::Status:
            raw = api.status();
            break;
        case WorkKind::OpenTunnel:
            raw = api.open_tunnel(const_cast<char*>(ctx->input.c_str()));
            break;
        case WorkKind::CloseTunnel:
            raw = api.close_tunnel(const_cast<char*>(ctx->input.c_str()));
            break;
        case WorkKind::UpdateNetwork:
            raw = api.update_network(const_cast<char*>(ctx->input.c_str()));
            break;
        case WorkKind::SetForeground:
            raw = api.set_foreground(ctx->intInput);
            break;
        case WorkKind::SshGenerateKeypair: {
            FnNoArg fn = api.ssh_generate_keypair != nullptr ? api.ssh_generate_keypair : api.herdr_generate_keypair;
            if (fn == nullptr) {
                ctx->output = R"({"ok":false,"error":"liborca_tsnet.so missing ssh bridge symbols; rebuild tailscale-go"})";
                return;
            }
            raw = fn();
            break;
        }
        case WorkKind::SshOpenBridge: {
            FnOneStr fn = api.ssh_open_bridge != nullptr ? api.ssh_open_bridge : api.herdr_open_bridge;
            if (fn == nullptr) {
                ctx->output = R"({"ok":false,"error":"liborca_tsnet.so missing ssh bridge symbols; rebuild tailscale-go"})";
                return;
            }
            raw = fn(const_cast<char*>(ctx->input.c_str()));
            break;
        }
        case WorkKind::SshCloseBridge: {
            FnOneStr fn = api.ssh_close_bridge != nullptr ? api.ssh_close_bridge : api.herdr_close_bridge;
            if (fn == nullptr) {
                ctx->output = R"({"ok":false,"error":"liborca_tsnet.so missing ssh bridge symbols; rebuild tailscale-go"})";
                return;
            }
            raw = fn(const_cast<char*>(ctx->input.c_str()));
            break;
        }
        case WorkKind::SshGitRead:
            if (api.ssh_git_read == nullptr) {
                ctx->output = R"({"ok":false,"errorCode":"unsupported","error":"liborca_tsnet.so missing orca_ssh_git_read symbol; rebuild tailscale-go"})";
                return;
            }
            raw = api.ssh_git_read(const_cast<char*>(ctx->input.c_str()));
            break;
        case WorkKind::HerdrGenerateKeypair:
            if (api.herdr_generate_keypair == nullptr) {
                ctx->output = R"({"ok":false,"error":"liborca_tsnet.so missing herdr bridge symbols; rebuild tailscale-go"})";
                return;
            }
            raw = api.herdr_generate_keypair();
            break;
        case WorkKind::HerdrOpenBridge:
            if (api.herdr_open_bridge == nullptr) {
                ctx->output = R"({"ok":false,"error":"liborca_tsnet.so missing herdr bridge symbols; rebuild tailscale-go"})";
                return;
            }
            raw = api.herdr_open_bridge(const_cast<char*>(ctx->input.c_str()));
            break;
        case WorkKind::HerdrCloseBridge:
            if (api.herdr_close_bridge == nullptr) {
                ctx->output = R"({"ok":false,"error":"liborca_tsnet.so missing herdr bridge symbols; rebuild tailscale-go"})";
                return;
            }
            raw = api.herdr_close_bridge(const_cast<char*>(ctx->input.c_str()));
            break;
    }
    ctx->output = TakeGoString(api, raw);
}

void CompleteWork(napi_env env, napi_status status, void* data) {
    auto* ctx = static_cast<AsyncWorkContext*>(data);
    napi_value result = nullptr;
    if (status == napi_ok) {
        napi_create_string_utf8(env, ctx->output.c_str(), ctx->output.size(), &result);
        napi_resolve_deferred(env, ctx->deferred, result);
    } else {
        std::string errMsg = R"({"ok":false,"error":"async work failed"})";
        napi_create_string_utf8(env, errMsg.c_str(), errMsg.size(), &result);
        napi_reject_deferred(env, ctx->deferred, result);
    }
    napi_delete_async_work(env, ctx->work);
    delete ctx;
}

napi_value QueueAsyncWork(napi_env env, WorkKind kind, const char* resourceName, std::string input, int intInput = 0) {
    auto* ctx = new AsyncWorkContext();
    ctx->kind = kind;
    ctx->input = std::move(input);
    ctx->intInput = intInput;

    napi_value promise = nullptr;
    if (napi_create_promise(env, &ctx->deferred, &promise) != napi_ok) {
        delete ctx;
        return nullptr;
    }

    napi_value nameVal = nullptr;
    napi_create_string_utf8(env, resourceName, NAPI_AUTO_LENGTH, &nameVal);
    if (napi_create_async_work(env, nullptr, nameVal, ExecuteWork, CompleteWork, ctx, &ctx->work) != napi_ok) {
        delete ctx;
        return nullptr;
    }
    napi_queue_async_work(env, ctx->work);
    return promise;
}

void CallJsEventCallback(napi_env env, napi_value jsCallback, void* /*context*/, void* data) {
    auto* payload = static_cast<std::string*>(data);
    if (payload == nullptr) {
        return;
    }
    if (env != nullptr && jsCallback != nullptr) {
        napi_value undefined = nullptr;
        napi_get_undefined(env, &undefined);
        napi_value arg = nullptr;
        napi_create_string_utf8(env, payload->c_str(), payload->size(), &arg);
        napi_value ignored = nullptr;
        napi_call_function(env, undefined, jsCallback, 1, &arg, &ignored);
    }
    delete payload;
}

static std::string ExtractSafeField(const std::string& json, const std::string& key) {
    std::string pattern = "\"" + key + "\":\"";
    size_t pos = json.find(pattern);
    if (pos == std::string::npos) {
        return "-";
    }
    size_t start = pos + pattern.size();
    size_t end = json.find('"', start);
    if (end == std::string::npos || end <= start) {
        return "-";
    }
    size_t len = end - start;
    if (len > 32) {
        len = 32;
    }
    return json.substr(start, len);
}

void OnGoEvent(const char* jsonEvent) {
    if (jsonEvent == nullptr) {
        return;
    }
    std::string payloadStr(jsonEvent);
    std::string eventType = ExtractSafeField(payloadStr, "type");
    std::string eventState = ExtractSafeField(payloadStr, "state");
    OH_LOG_INFO(LOG_APP, "tsnet event type=%{public}s state=%{public}s bytes=%{public}zu",
        eventType.c_str(), eventState.c_str(), payloadStr.size());
    std::lock_guard<std::mutex> lock(g_tsfnMutex);
    if (g_eventTsfn == nullptr) {
        return;
    }
    auto* payload = new std::string(std::move(payloadStr));
    napi_status st = napi_call_threadsafe_function(g_eventTsfn, payload, napi_tsfn_nonblocking);
    if (st != napi_ok) {
        delete payload;
    }
}

napi_value Start(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string cfg = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    return QueueAsyncWork(env, WorkKind::Start, "orca_tsnet_start", std::move(cfg));
}

napi_value Stop(napi_env env, napi_callback_info /*info*/) {
    return QueueAsyncWork(env, WorkKind::Stop, "orca_tsnet_stop", "");
}

napi_value Logout(napi_env env, napi_callback_info /*info*/) {
    return QueueAsyncWork(env, WorkKind::Logout, "orca_tsnet_logout", "");
}

napi_value Status(napi_env env, napi_callback_info /*info*/) {
    return QueueAsyncWork(env, WorkKind::Status, "orca_tsnet_status", "");
}

napi_value OpenTunnel(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string target = argc >= 1 ? ReadStringArg(env, args[0]) : "";
    return QueueAsyncWork(env, WorkKind::OpenTunnel, "orca_tsnet_open_tunnel", std::move(target));
}

napi_value CloseTunnel(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string tunnelId = argc >= 1 ? ReadStringArg(env, args[0]) : "";
    return QueueAsyncWork(env, WorkKind::CloseTunnel, "orca_tsnet_close_tunnel", std::move(tunnelId));
}

napi_value UpdateNetwork(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string networkJson = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    return QueueAsyncWork(env, WorkKind::UpdateNetwork, "orca_tsnet_update_network", std::move(networkJson));
}

napi_value SetForeground(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool fg = true;
    if (argc >= 1) {
        napi_get_value_bool(env, args[0], &fg);
    }
    return QueueAsyncWork(env, WorkKind::SetForeground, "orca_tsnet_set_foreground", "", fg ? 1 : 0);
}

napi_value SshGenerateKeypair(napi_env env, napi_callback_info /*info*/) {
    return QueueAsyncWork(env, WorkKind::SshGenerateKeypair, "orca_ssh_generate_keypair", "");
}

napi_value SshOpenBridge(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string cfg = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    return QueueAsyncWork(env, WorkKind::SshOpenBridge, "orca_ssh_open_bridge", std::move(cfg));
}

napi_value SshCloseBridge(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string bridgeId = argc >= 1 ? ReadStringArg(env, args[0]) : "";
    return QueueAsyncWork(env, WorkKind::SshCloseBridge, "orca_ssh_close_bridge", std::move(bridgeId));
}

napi_value SshGitRead(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string req = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    return QueueAsyncWork(env, WorkKind::SshGitRead, "orca_ssh_git_read", std::move(req));
}

napi_value HerdrGenerateKeypair(napi_env env, napi_callback_info /*info*/) {
    return QueueAsyncWork(env, WorkKind::HerdrGenerateKeypair, "orca_herdr_generate_keypair", "");
}

napi_value HerdrOpenBridge(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string cfg = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    return QueueAsyncWork(env, WorkKind::HerdrOpenBridge, "orca_herdr_open_bridge", std::move(cfg));
}

napi_value HerdrCloseBridge(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string bridgeId = argc >= 1 ? ReadStringArg(env, args[0]) : "";
    return QueueAsyncWork(env, WorkKind::HerdrCloseBridge, "orca_herdr_close_bridge", std::move(bridgeId));
}

napi_value SetEventCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }

    std::lock_guard<std::mutex> lock(g_tsfnMutex);
    if (g_eventTsfn != nullptr) {
        FnSetCallback setCb = nullptr;
        {
            std::lock_guard<std::mutex> apiLock(g_goApiMutex);
            setCb = g_goApi.set_callback;
        }
        if (setCb != nullptr) {
            setCb(nullptr);
        }
        napi_release_threadsafe_function(g_eventTsfn, napi_tsfn_abort);
        g_eventTsfn = nullptr;
    }

    if (type == napi_function) {
        GoTsnetApi api;
        std::string loadErr;
        if (!EnsureGoLoaded(api, loadErr)) {
            OH_LOG_ERROR(LOG_APP, "SetEventCallback cannot register Go callback: %{public}s", loadErr.c_str());
        } else {
            napi_value workName = nullptr;
            napi_create_string_utf8(env, "orca_tsnet_event", NAPI_AUTO_LENGTH, &workName);
            napi_status st = napi_create_threadsafe_function(
                env,
                args[0],
                nullptr,
                workName,
                0,
                1,
                nullptr,
                nullptr,
                nullptr,
                CallJsEventCallback,
                &g_eventTsfn);
            if (st == napi_ok && g_eventTsfn != nullptr) {
                api.set_callback(reinterpret_cast<void*>(&OnGoEvent));
            } else {
                OH_LOG_ERROR(LOG_APP, "Failed to create threadsafe function for tsnet events");
                g_eventTsfn = nullptr;
            }
        }
    }

    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    return undefined;
}

napi_value Init(napi_env env, napi_value exports) {
    OH_LOG_INFO(LOG_APP, "tsnet_napi Init registered");
    napi_property_descriptor desc[] = {
        {"start", nullptr, Start, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stop", nullptr, Stop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"logout", nullptr, Logout, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"status", nullptr, Status, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"openTunnel", nullptr, OpenTunnel, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"closeTunnel", nullptr, CloseTunnel, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"updateNetwork", nullptr, UpdateNetwork, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setForeground", nullptr, SetForeground, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setEventCallback", nullptr, SetEventCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sshGenerateKeypair", nullptr, SshGenerateKeypair, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sshOpenBridge", nullptr, SshOpenBridge, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sshCloseBridge", nullptr, SshCloseBridge, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sshGitRead", nullptr, SshGitRead, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"herdrGenerateKeypair", nullptr, HerdrGenerateKeypair, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"herdrOpenBridge", nullptr, HerdrOpenBridge, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"herdrCloseBridge", nullptr, HerdrCloseBridge, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

napi_module g_tsnetModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "tsnet_napi",
    .nm_priv = nullptr,
    .reserved = {nullptr},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterTsnetNapiModule(void) {
    napi_module_register(&g_tsnetModule);
}
