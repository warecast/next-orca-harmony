#include <ace/xcomponent/native_interface_xcomponent.h>
#include <arkui/ui_input_event.h>
#include <hilog/log.h>
#include <inputmethod/inputmethod_attach_options_capi.h>
#include <inputmethod/inputmethod_controller_capi.h>
#include <inputmethod/inputmethod_cursor_info_capi.h>
#include <inputmethod/inputmethod_inputmethod_proxy_capi.h>
#include <inputmethod/inputmethod_text_config_capi.h>
#include <inputmethod/inputmethod_text_editor_proxy_capi.h>
#include <napi/native_api.h>
#include <native_vsync/native_vsync.h>
#include <native_window/external_window.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

#include "ghostty_vt_session.h"
#include "renderer/native_drawing_dirty_renderer.h"

namespace {

using podpilot::ghostty::CursorPos;
using podpilot::ghostty::ExportScope;
using podpilot::ghostty::GhosttyVtSession;
using podpilot::ghostty::GridSize;
using podpilot::ghostty::NativeDrawingDirtyRenderer;
using podpilot::ghostty::NativeModesSnapshot;
using podpilot::ghostty::RendererColorConfig;
using podpilot::ghostty::RendererCursorConfig;
using podpilot::ghostty::RendererCursorRect;
using podpilot::ghostty::RendererSearchMatch;
using podpilot::ghostty::ScrollbarState;
using podpilot::ghostty::SearchStatus;
using podpilot::ghostty::SelectionState;

constexpr const char* kLogTag = "PodPilotGhosttyVT";
constexpr float kTapSlopPx = 12.0f;
constexpr int64_t kTapMaxNs = 320'000'000LL;
constexpr int64_t kLongPressMs = 380;
constexpr float kMinFlingVelocityPxPerSec = 180.0f;
constexpr float kStopFlingVelocityPxPerSec = 40.0f;
constexpr float kMaxFlingVelocityPxPerSec = 6000.0f;
constexpr float kFlingDecelRate = 4.2f;
constexpr size_t kDefaultScrollbackLines = 10000;

enum class TouchMode : int32_t {
    Auto = 0,
    Select = 1,
};

struct ScrollStatePayload {
    uint64_t total = 0;
    uint64_t offset = 0;
    uint64_t len = 0;
    bool atBottom = true;
};

struct SelectionStatePayload {
    bool active = false;
    int32_t textLength = 0;
    float startX = 0.0f;
    float startY = 0.0f;
    float endX = 0.0f;
    float endY = 0.0f;
    float rowHeight = 0.0f;
};

void AppendUtf8(std::string& out, uint32_t cp) {
    if (cp <= 0x7Fu) {
        out.push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FFu) {
        out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0xFFFFu) {
        out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0x10FFFFu) {
        out.push_back(static_cast<char>(0xF0u | (cp >> 18)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    }
}

std::string Utf16ToUtf8(const char16_t* text, size_t len) {
    if (text == nullptr || len == 0) {
        return {};
    }
    std::string out;
    out.reserve(len * 2);
    for (size_t i = 0; i < len; ++i) {
        const uint32_t unit = static_cast<uint32_t>(text[i]);
        if (unit >= 0xD800u && unit <= 0xDBFFu && i + 1 < len) {
            const uint32_t low = static_cast<uint32_t>(text[i + 1]);
            if (low >= 0xDC00u && low <= 0xDFFFu) {
                const uint32_t cp = 0x10000u + (((unit - 0xD800u) << 10) | (low - 0xDC00u));
                AppendUtf8(out, cp);
                ++i;
                continue;
            }
        }
        if (unit >= 0xDC00u && unit <= 0xDFFFu) {
            continue;
        }
        AppendUtf8(out, unit);
    }
    return out;
}

GhosttyKey MapOhosKeyToGhosttyKey(OH_NativeXComponent_KeyCode code) {
    if (code >= KEY_A && code <= KEY_Z) {
        return static_cast<GhosttyKey>(GHOSTTY_KEY_A + (code - KEY_A));
    }
    if (code >= KEY_0 && code <= KEY_9) {
        return static_cast<GhosttyKey>(GHOSTTY_KEY_DIGIT_0 + (code - KEY_0));
    }
    if (code >= KEY_F1 && code <= KEY_F12) {
        return static_cast<GhosttyKey>(GHOSTTY_KEY_F1 + (code - KEY_F1));
    }
    switch (code) {
        case KEY_ENTER:
        case KEY_NUMPAD_ENTER:
            return GHOSTTY_KEY_ENTER;
        case KEY_DEL:
            return GHOSTTY_KEY_BACKSPACE;
        case KEY_FORWARD_DEL:
            return GHOSTTY_KEY_DELETE;
        case KEY_TAB:
            return GHOSTTY_KEY_TAB;
        case KEY_ESCAPE:
            return GHOSTTY_KEY_ESCAPE;
        case KEY_SPACE:
            return GHOSTTY_KEY_SPACE;
        case KEY_DPAD_UP:
            return GHOSTTY_KEY_ARROW_UP;
        case KEY_DPAD_DOWN:
            return GHOSTTY_KEY_ARROW_DOWN;
        case KEY_DPAD_LEFT:
            return GHOSTTY_KEY_ARROW_LEFT;
        case KEY_DPAD_RIGHT:
            return GHOSTTY_KEY_ARROW_RIGHT;
        case KEY_MOVE_HOME:
            return GHOSTTY_KEY_HOME;
        case KEY_MOVE_END:
            return GHOSTTY_KEY_END;
        case KEY_PAGE_UP:
            return GHOSTTY_KEY_PAGE_UP;
        case KEY_PAGE_DOWN:
            return GHOSTTY_KEY_PAGE_DOWN;
        case KEY_INSERT:
            return GHOSTTY_KEY_INSERT;
        case KEY_MINUS:
            return GHOSTTY_KEY_MINUS;
        case KEY_EQUALS:
            return GHOSTTY_KEY_EQUAL;
        case KEY_LEFT_BRACKET:
            return GHOSTTY_KEY_BRACKET_LEFT;
        case KEY_RIGHT_BRACKET:
            return GHOSTTY_KEY_BRACKET_RIGHT;
        case KEY_BACKSLASH:
            return GHOSTTY_KEY_BACKSLASH;
        case KEY_SEMICOLON:
            return GHOSTTY_KEY_SEMICOLON;
        case KEY_APOSTROPHE:
            return GHOSTTY_KEY_QUOTE;
        case KEY_GRAVE:
            return GHOSTTY_KEY_BACKQUOTE;
        case KEY_COMMA:
            return GHOSTTY_KEY_COMMA;
        case KEY_PERIOD:
            return GHOSTTY_KEY_PERIOD;
        case KEY_SLASH:
            return GHOSTTY_KEY_SLASH;
        default:
            return GHOSTTY_KEY_UNIDENTIFIED;
    }
}

std::string KeyToDefaultUtf8(OH_NativeXComponent_KeyCode code, GhosttyMods mods) {
    const bool shift = (mods & GHOSTTY_MODS_SHIFT) != 0;
    if (code >= KEY_A && code <= KEY_Z) {
        const char ch = static_cast<char>((shift ? 'A' : 'a') + (code - KEY_A));
        return std::string(1, ch);
    }
    if (code >= KEY_0 && code <= KEY_9) {
        static const char kShiftedDigits[10] = {')', '!', '@', '#', '$', '%', '^', '&', '*', '('};
        const int idx = static_cast<int>(code - KEY_0);
        return std::string(1, shift ? kShiftedDigits[idx] : static_cast<char>('0' + idx));
    }
    switch (code) {
        case KEY_SPACE: return " ";
        case KEY_MINUS: return shift ? "_" : "-";
        case KEY_EQUALS: return shift ? "+" : "=";
        case KEY_LEFT_BRACKET: return shift ? "{" : "[";
        case KEY_RIGHT_BRACKET: return shift ? "}" : "]";
        case KEY_BACKSLASH: return shift ? "|" : "\\";
        case KEY_SEMICOLON: return shift ? ":" : ";";
        case KEY_APOSTROPHE: return shift ? "\"" : "'";
        case KEY_GRAVE: return shift ? "~" : "`";
        case KEY_COMMA: return shift ? "<" : ",";
        case KEY_PERIOD: return shift ? ">" : ".";
        case KEY_SLASH: return shift ? "?" : "/";
        default: return {};
    }
}

class NativeHost;

std::mutex g_imeMutex;
std::unordered_map<InputMethod_TextEditorProxy*, NativeHost*> g_imeHosts;

NativeHost* FindImeHost(InputMethod_TextEditorProxy* proxy) {
    std::lock_guard<std::mutex> lock(g_imeMutex);
    auto it = g_imeHosts.find(proxy);
    return it != g_imeHosts.end() ? it->second : nullptr;
}

class NativeHost {
public:
    explicit NativeHost(OH_NativeXComponent* component, std::thread::id mainThreadId)
        : component_(component),
          mainThreadId_(mainThreadId),
          session_(std::make_unique<GhosttyVtSession>(80, 24, kDefaultScrollbackLines)) {
        session_->setWritePtyCallback([this](const std::string& reply) {
            emitInput(reply);
        });
        session_->setTitleChangedCallback([this](const std::string& title) {
            emitTitle(title);
        });
        session_->setClipboardWriteCallback([this](const std::string& text) {
            emitClipboardWrite(text);
        });
        session_->setColors(colors_.bgArgb, colors_.fgArgb);
        vsync_ = OH_NativeVSync_Create("podpilot_ghostty_vt", 19);
    }

    ~NativeHost() {
        surfaceAlive_.store(false);
        wantsIme_.store(false);
        flingActive_.store(false);
        if (isMainThread()) {
            detachImeOnMainThread();
        }
        session_->setWritePtyCallback(nullptr);
        session_->setTitleChangedCallback(nullptr);
        session_->setClipboardWriteCallback(nullptr);
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            if (vsync_ != nullptr) {
                OH_NativeVSync_Destroy(vsync_);
                vsync_ = nullptr;
            }
            if (renderer_ != nullptr) {
                renderer_->destroy();
                renderer_.reset();
            }
            window_ = nullptr;
        }
        clearCallback(inputTsfn_);
        clearCallback(linkTsfn_);
        clearCallback(titleTsfn_);
        clearCallback(clipboardWriteTsfn_);
        clearCallback(scrollStateTsfn_);
        clearCallback(selectionTsfn_);
    }

    bool isMainThread() const {
        return std::this_thread::get_id() == mainThreadId_;
    }

    void setInputCallback(napi_env env, napi_value cb) {
        replaceCallback(env, cb, "podpilotGhosttyInput", inputTsfn_);
    }

    void clearInputCallback() {
        clearCallback(inputTsfn_);
    }

    void setLinkCallback(napi_env env, napi_value cb) {
        replaceCallback(env, cb, "podpilotGhosttyLink", linkTsfn_);
    }

    void clearLinkCallback() {
        clearCallback(linkTsfn_);
    }

    void setTitleCallback(napi_env env, napi_value cb) {
        replaceCallback(env, cb, "podpilotGhosttyTitle", titleTsfn_);
    }

    void clearTitleCallback() {
        clearCallback(titleTsfn_);
    }

    void setClipboardWriteCallback(napi_env env, napi_value cb) {
        replaceCallback(env, cb, "podpilotGhosttyClipboardWrite", clipboardWriteTsfn_);
    }

    void clearClipboardWriteCallback() {
        clearCallback(clipboardWriteTsfn_);
    }

    void setScrollStateCallback(napi_env env, napi_value cb) {
        replaceTypedCallback(
            env,
            cb,
            "podpilotGhosttyScrollState",
            invokeScrollStateCallback,
            scrollStateTsfn_);
        emitScrollState(true);
    }

    void clearScrollStateCallback() {
        clearCallback(scrollStateTsfn_);
    }

    void setSelectionCallback(napi_env env, napi_value cb) {
        replaceTypedCallback(
            env,
            cb,
            "podpilotGhosttySelection",
            invokeSelectionCallback,
            selectionTsfn_);
        emitSelectionState();
    }

    void clearSelectionCallback() {
        clearCallback(selectionTsfn_);
    }

    void emitInput(const std::string& data) {
        emitString(inputTsfn_, data);
    }

    void emitLink(const std::string& url) {
        emitString(linkTsfn_, url);
    }

    void emitTitle(const std::string& title) {
        emitString(titleTsfn_, title);
    }

    void emitClipboardWrite(const std::string& text) {
        emitString(clipboardWriteTsfn_, text);
    }

    void emitScrollState(bool force = false) {
        napi_threadsafe_function tsfn = nullptr;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            tsfn = scrollStateTsfn_;
        }
        if (tsfn == nullptr) {
            return;
        }
        const ScrollbarState st = session_->getScrollbarState();
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            if (!force &&
                hasLastPushedScroll_ &&
                lastPushedScroll_.total == st.total &&
                lastPushedScroll_.offset == st.offset &&
                lastPushedScroll_.len == st.len &&
                lastPushedScroll_.atBottom == st.atBottom) {
                return;
            }
            hasLastPushedScroll_ = true;
            lastPushedScroll_ = ScrollStatePayload{st.total, st.offset, st.len, st.atBottom};
        }
        auto* payload = new ScrollStatePayload{st.total, st.offset, st.len, st.atBottom};
        if (napi_call_threadsafe_function(tsfn, payload, napi_tsfn_nonblocking) != napi_ok) {
            delete payload;
        }
    }

    void emitSelectionState() {
        napi_threadsafe_function tsfn = nullptr;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            tsfn = selectionTsfn_;
        }
        if (tsfn == nullptr) {
            return;
        }
        const SelectionState st = session_->getSelectionState(cellWidth(), cellHeight());
        auto* payload = new SelectionStatePayload{
            st.active,
            st.textLength,
            st.startX,
            st.startY,
            st.endX,
            st.endY,
            st.rowHeight,
        };
        if (napi_call_threadsafe_function(tsfn, payload, napi_tsfn_nonblocking) != napi_ok) {
            delete payload;
        }
    }

    void cancelFling() {
        flingActive_.store(false);
        std::lock_guard<std::mutex> lock(touchMutex_);
        flingVelocityPxPerSec_ = 0.0f;
        flingAccumPx_ = 0.0f;
        lastFlingTickNs_ = 0;
    }

    void setTouchMode(TouchMode mode) {
        touchMode_.store(static_cast<int32_t>(mode));
    }

    uint32_t surfaceWidthPx() const {
        std::lock_guard<std::mutex> lock(renderMutex_);
        return surfaceWidthPx_;
    }

    uint32_t surfaceHeightPx() const {
        std::lock_guard<std::mutex> lock(renderMutex_);
        return surfaceHeightPx_;
    }

    GhosttyVtSession& session() { return *session_; }
    const GhosttyVtSession& session() const { return *session_; }

    bool isRendererReady() const {
        std::lock_guard<std::mutex> lock(renderMutex_);
        if (rendererReady_) {
            return true;
        }
        return session_->isValid() && rendererError_.empty();
    }

    std::string getRendererError() const {
        std::lock_guard<std::mutex> lock(renderMutex_);
        return rendererError_;
    }

    void setDensity(float density) {
        if (density <= 0.0f) {
            return;
        }
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            density_ = density;
            if (renderer_ != nullptr) {
                renderer_->setDensity(density_);
                renderer_->setFontSize(fontSize_);
            }
        }
        updateGridFromSurface();
        markDirtyAndSchedule();
    }

    void setFontSize(float size) {
        const float clamped = std::clamp(size, 8.0f, 32.0f);
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            fontSize_ = clamped;
            if (renderer_ != nullptr) {
                renderer_->setFontSize(fontSize_);
            }
        }
        updateGridFromSurface();
        markDirtyAndSchedule();
    }

    void setColors(uint32_t bgArgb, uint32_t fgArgb) {
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            colors_.bgArgb = bgArgb;
            colors_.fgArgb = fgArgb;
            if (renderer_ != nullptr) {
                renderer_->setColors(colors_);
                RendererCursorConfig cursorCfg{};
                cursorCfg.cursorBgArgb = fgArgb;
                cursorCfg.cursorFgArgb = bgArgb;
                cursorCfg.blinkEnabled = cursorBlink_;
                renderer_->setCursorConfig(cursorCfg);
            }
        }
        session_->setColors(bgArgb, fgArgb);
        markDirtyAndSchedule();
    }

    void setCursorBlink(bool blink) {
        std::lock_guard<std::mutex> lock(renderMutex_);
        cursorBlink_ = blink;
        if (renderer_ != nullptr) {
            RendererCursorConfig cursorCfg{};
            cursorCfg.cursorBgArgb = colors_.fgArgb;
            cursorCfg.cursorFgArgb = colors_.bgArgb;
            cursorCfg.blinkEnabled = cursorBlink_;
            renderer_->setCursorConfig(cursorCfg);
        }
    }

    void setWindowInfo(int32_t windowId, float leftPx, float topPx) {
        std::lock_guard<std::mutex> lock(imeStateMutex_);
        windowId_ = windowId;
        windowLeftPx_ = leftPx;
        windowTopPx_ = topPx;
    }

    void setSurfaceOrigin(float leftPx, float topPx) {
        std::lock_guard<std::mutex> lock(imeStateMutex_);
        surfaceLeftPx_ = leftPx;
        surfaceTopPx_ = topPx;
    }

    float cellWidth() const {
        std::lock_guard<std::mutex> lock(renderMutex_);
        if (renderer_ != nullptr && renderer_->cellWidthPx() > 0.0f) {
            return renderer_->cellWidthPx();
        }
        return std::max(1.0f, fontSize_ * 0.6f * density_);
    }

    float cellHeight() const {
        std::lock_guard<std::mutex> lock(renderMutex_);
        if (renderer_ != nullptr && renderer_->cellHeightPx() > 0.0f) {
            return renderer_->cellHeightPx();
        }
        return std::max(1.0f, fontSize_ * 1.2f * density_);
    }

    void setSurfaceFrame(uint32_t widthPx, uint32_t heightPx) {
        if (widthPx == 0 || heightPx == 0) {
            return;
        }
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            surfaceWidthPx_ = widthPx;
            surfaceHeightPx_ = heightPx;
            if (renderer_ != nullptr && window_ != nullptr) {
                renderer_->resize(widthPx, heightPx);
            }
        }
        updateGridFromSurface();
        markDirtyAndSchedule();
    }

    void markDirtyAndSchedule() {
        dirty_.store(true);
        scheduleFrame();
    }

    void onSurfaceCreated(OHNativeWindow* window, uint32_t widthPx, uint32_t heightPx) {
        if (window == nullptr) {
            return;
        }
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            window_ = window;
            surfaceWidthPx_ = widthPx;
            surfaceHeightPx_ = heightPx;
            if (renderer_ == nullptr) {
                renderer_ = std::make_unique<NativeDrawingDirtyRenderer>(nullptr);
            }
            renderer_->setDensity(density_);
            renderer_->setFontSize(fontSize_);
            renderer_->setColors(colors_);
            RendererCursorConfig cursorCfg{};
            cursorCfg.cursorBgArgb = colors_.fgArgb;
            cursorCfg.cursorFgArgb = colors_.bgArgb;
            cursorCfg.blinkEnabled = cursorBlink_;
            renderer_->setCursorConfig(cursorCfg);
            if (renderer_->init(window_, widthPx, heightPx)) {
                rendererReady_ = true;
                rendererError_.clear();
                OH_LOG_INFO(LOG_APP, "[%{public}s] renderer init ok (%{public}ux%{public}u)",
                    kLogTag, widthPx, heightPx);
            } else {
                rendererReady_ = false;
                rendererError_ = "NativeDrawingDirtyRenderer init failed";
                OH_LOG_ERROR(LOG_APP, "[%{public}s] renderer init failed (%{public}ux%{public}u)",
                    kLogTag, widthPx, heightPx);
            }
        }
        surfaceAlive_.store(true);
        updateGridFromSurface();
        markDirtyAndSchedule();
    }

    void onSurfaceChanged(OHNativeWindow* window, uint32_t widthPx, uint32_t heightPx) {
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            if (window != nullptr) {
                window_ = window;
            }
            surfaceWidthPx_ = widthPx;
            surfaceHeightPx_ = heightPx;
            if (renderer_ != nullptr && widthPx > 0 && heightPx > 0) {
                renderer_->resize(widthPx, heightPx);
            }
        }
        updateGridFromSurface();
        markDirtyAndSchedule();
    }

    void onSurfaceDestroyed() {
        surfaceAlive_.store(false);
        wantsIme_.store(false);
        cancelFling();
        {
            std::lock_guard<std::mutex> lock(touchMutex_);
            touchDown_ = false;
            longPressSelecting_ = false;
            edgeAutoscrollDir_ = 0;
        }
        if (isMainThread()) {
            detachImeOnMainThread();
        }
        std::lock_guard<std::mutex> lock(renderMutex_);
        rendererReady_ = false;
        if (renderer_ != nullptr) {
            renderer_->destroy();
        }
        window_ = nullptr;
    }

    void onTouchEvent(const OH_NativeXComponent_TouchEvent& ev) {
        if (ev.numPoints == 0) {
            return;
        }
        const OH_NativeXComponent_TouchPoint& pt = ev.touchPoints[0];
        const float cw = std::max(1.0f, cellWidth());
        const float ch = std::max(1.0f, cellHeight());
        const int32_t col = std::max(0, static_cast<int32_t>(pt.x / cw));
        const int32_t row = std::max(0, static_cast<int32_t>(pt.y / ch));
        const auto mode = static_cast<TouchMode>(touchMode_.load());

        if (ev.type == OH_NATIVEXCOMPONENT_DOWN) {
            cancelFling();
            bool enteredSelect = false;
            {
                std::lock_guard<std::mutex> lock(touchMutex_);
                touchDown_ = true;
                touchDownX_ = pt.x;
                touchDownY_ = pt.y;
                lastScrollY_ = pt.y;
                lastTouchY_ = pt.y;
                lastTouchMoveNs_ = ev.timeStamp;
                touchDownTimeNs_ = ev.timeStamp;
                touchDownSteady_ = std::chrono::steady_clock::now();
                touchMoved_ = false;
                longPressTriggered_ = false;
                longPressSelecting_ = (mode == TouchMode::Select);
                edgeAutoscrollDir_ = 0;
                scrollAccumPx_ = 0.0f;
                flingVelocityPxPerSec_ = 0.0f;
                enteredSelect = longPressSelecting_;
            }
            if (enteredSelect) {
                session_->startSelection(row, col);
                emitSelectionState();
                markDirtyAndSchedule();
            } else {
                // Schedule VSync to drive ~380ms long-press detection without spawning a thread.
                scheduleFrame();
            }
            return;
        }

        if (ev.type == OH_NATIVEXCOMPONENT_MOVE) {
            bool isSelecting = false;
            bool becameMoved = false;
            int32_t scrollLines = 0;
            int32_t edgeDir = 0;
            {
                std::lock_guard<std::mutex> lock(touchMutex_);
                const float dx = pt.x - touchDownX_;
                const float dy = pt.y - touchDownY_;
                if (!touchMoved_ && (std::fabs(dx) > kTapSlopPx || std::fabs(dy) > kTapSlopPx)) {
                    touchMoved_ = true;
                    becameMoved = true;
                }
                lastTouchY_ = pt.y;
                isSelecting = longPressSelecting_ || (mode == TouchMode::Select);
                if (isSelecting) {
                    const uint32_t hPx = surfaceHeightPx();
                    const float edgeThreshold = ch * 1.5f;
                    if (hPx > 0 && pt.y < edgeThreshold) {
                        edgeDir = -1;
                    } else if (hPx > 0 && pt.y > static_cast<float>(hPx) - edgeThreshold) {
                        edgeDir = 1;
                    }
                    edgeAutoscrollDir_ = edgeDir;
                } else if (touchMoved_) {
                    const float stepDy = pt.y - lastScrollY_;
                    lastScrollY_ = pt.y;
                    const int64_t dtNs = ev.timeStamp - lastTouchMoveNs_;
                    lastTouchMoveNs_ = ev.timeStamp;
                    if (dtNs > 0 && dtNs < 100'000'000LL) {
                        const float dtSec = std::max(0.001f, static_cast<float>(dtNs) * 1e-9f);
                        const float instantVel = std::clamp(
                            stepDy / dtSec,
                            -kMaxFlingVelocityPxPerSec,
                            kMaxFlingVelocityPxPerSec);
                        flingVelocityPxPerSec_ = flingVelocityPxPerSec_ * 0.45f + instantVel * 0.55f;
                    } else if (becameMoved) {
                        flingVelocityPxPerSec_ = 0.0f;
                    }
                    scrollAccumPx_ += stepDy;
                    scrollLines = static_cast<int32_t>(scrollAccumPx_ / ch);
                    if (scrollLines != 0) {
                        scrollAccumPx_ -= static_cast<float>(scrollLines) * ch;
                    }
                }
            }
            if (isSelecting) {
                session_->adjustSelectionHandle(false, col, row);
                emitSelectionState();
                markDirtyAndSchedule();
                return;
            }
            if (scrollLines != 0) {
                const NativeModesSnapshot modes = session_->getNativeModes();
                if (modes.mouseTrackingMode != "none") {
                    const GhosttyMouseButton wheelBtn =
                        scrollLines > 0 ? GHOSTTY_MOUSE_BUTTON_FOUR : GHOSTTY_MOUSE_BUTTON_FIVE;
                    const int32_t repeat = std::min(8, std::abs(scrollLines));
                    const uint32_t wPx = std::max(1u, surfaceWidthPx());
                    const uint32_t hPx = std::max(1u, surfaceHeightPx());
                    const uint32_t cwPx = static_cast<uint32_t>(std::max(1.0f, std::round(cw)));
                    const uint32_t chPx = static_cast<uint32_t>(std::max(1.0f, std::round(ch)));
                    std::string batch;
                    for (int32_t i = 0; i < repeat; ++i) {
                        batch.append(session_->encodeMouseEvent(
                            GHOSTTY_MOUSE_ACTION_PRESS,
                            wheelBtn,
                            0,
                            pt.x,
                            pt.y,
                            false,
                            wPx,
                            hPx,
                            cwPx,
                            chPx));
                    }
                    if (!batch.empty()) {
                        emitInput(batch);
                    }
                } else {
                    // Drag down scrolls viewport up into history (negative delta).
                    session_->scrollView(-scrollLines);
                    emitScrollState();
                    markDirtyAndSchedule();
                }
            }
            return;
        }

        if (ev.type == OH_NATIVEXCOMPONENT_CANCEL) {
            std::lock_guard<std::mutex> lock(touchMutex_);
            touchDown_ = false;
            longPressSelecting_ = false;
            edgeAutoscrollDir_ = 0;
            flingVelocityPxPerSec_ = 0.0f;
            return;
        }

        if (ev.type == OH_NATIVEXCOMPONENT_UP) {
            bool wasSelecting = false;
            bool wasMoved = false;
            bool wasLongPress = false;
            int64_t elapsed = 0;
            float releaseVel = 0.0f;
            {
                std::lock_guard<std::mutex> lock(touchMutex_);
                wasSelecting = longPressSelecting_ || (mode == TouchMode::Select);
                wasMoved = touchMoved_;
                wasLongPress = longPressTriggered_;
                elapsed = ev.timeStamp - touchDownTimeNs_;
                releaseVel = flingVelocityPxPerSec_;
                touchDown_ = false;
                longPressSelecting_ = false;
                edgeAutoscrollDir_ = 0;
            }
            if (wasSelecting) {
                emitSelectionState();
                return;
            }
            if (!wasMoved && !wasLongPress && elapsed >= 0 && elapsed < kTapMaxNs) {
                const std::string url = session_->getHyperlinkAt(row, col);
                if (!url.empty()) {
                    emitLink(url);
                    return;
                }
                const NativeModesSnapshot modes = session_->getNativeModes();
                if (modes.mouseTrackingMode != "none") {
                    const uint32_t wPx = std::max(1u, surfaceWidthPx());
                    const uint32_t hPx = std::max(1u, surfaceHeightPx());
                    const uint32_t cwPx = static_cast<uint32_t>(std::max(1.0f, std::round(cw)));
                    const uint32_t chPx = static_cast<uint32_t>(std::max(1.0f, std::round(ch)));
                    std::string seq = session_->encodeMouseEvent(
                        GHOSTTY_MOUSE_ACTION_PRESS,
                        GHOSTTY_MOUSE_BUTTON_LEFT,
                        0,
                        pt.x,
                        pt.y,
                        true,
                        wPx,
                        hPx,
                        cwPx,
                        chPx);
                    seq.append(session_->encodeMouseEvent(
                        GHOSTTY_MOUSE_ACTION_RELEASE,
                        GHOSTTY_MOUSE_BUTTON_LEFT,
                        0,
                        pt.x,
                        pt.y,
                        false,
                        wPx,
                        hPx,
                        cwPx,
                        chPx));
                    if (!seq.empty()) {
                        emitInput(seq);
                    }
                }
                return;
            }
            if (wasMoved && std::fabs(releaseVel) >= kMinFlingVelocityPxPerSec) {
                const NativeModesSnapshot modes = session_->getNativeModes();
                if (modes.mouseTrackingMode == "none") {
                    {
                        std::lock_guard<std::mutex> lock(touchMutex_);
                        flingVelocityPxPerSec_ = std::clamp(
                            releaseVel,
                            -kMaxFlingVelocityPxPerSec,
                            kMaxFlingVelocityPxPerSec);
                        flingAccumPx_ = 0.0f;
                        lastFlingTickNs_ = 0;
                    }
                    flingActive_.store(true);
                    scheduleFrame();
                }
            }
        }
    }

    bool onKeyEvent(OH_NativeXComponent_KeyEvent* keyEvent) {
        if (keyEvent == nullptr) {
            return false;
        }
        OH_NativeXComponent_KeyAction action = OH_NATIVEXCOMPONENT_KEY_ACTION_UNKNOWN;
        OH_NativeXComponent_KeyCode code = KEY_UNKNOWN;
        if (OH_NativeXComponent_GetKeyEventAction(keyEvent, &action) != OH_NATIVEXCOMPONENT_RESULT_SUCCESS ||
            OH_NativeXComponent_GetKeyEventCode(keyEvent, &code) != OH_NATIVEXCOMPONENT_RESULT_SUCCESS) {
            return false;
        }
        if (action != OH_NATIVEXCOMPONENT_KEY_ACTION_DOWN &&
            action != OH_NATIVEXCOMPONENT_KEY_ACTION_UP) {
            return false;
        }
        const GhosttyKey ghosttyKey = MapOhosKeyToGhosttyKey(code);
        if (ghosttyKey == GHOSTTY_KEY_UNIDENTIFIED) {
            return false;
        }
        uint64_t modState = 0;
        OH_NativeXComponent_GetKeyEventModifierKeyStates(keyEvent, &modState);
        GhosttyMods mods = 0;
        if ((modState & ARKUI_MODIFIER_KEY_SHIFT) != 0) {
            mods |= GHOSTTY_MODS_SHIFT;
        }
        if ((modState & ARKUI_MODIFIER_KEY_CTRL) != 0) {
            mods |= GHOSTTY_MODS_CTRL;
        }
        if ((modState & ARKUI_MODIFIER_KEY_ALT) != 0) {
            mods |= GHOSTTY_MODS_ALT;
        }

        const GhosttyKeyAction gAction =
            action == OH_NATIVEXCOMPONENT_KEY_ACTION_DOWN
                ? GHOSTTY_KEY_ACTION_PRESS
                : GHOSTTY_KEY_ACTION_RELEASE;
        const std::string utf8 =
            (mods & (GHOSTTY_MODS_CTRL | GHOSTTY_MODS_ALT)) == 0
                ? KeyToDefaultUtf8(code, mods)
                : std::string();
        const std::string encoded = session_->encodeKeyEvent(gAction, ghosttyKey, mods, utf8, false);
        if (!encoded.empty()) {
            emitInput(encoded);
            return true;
        }
        return false;
    }

    // Main-thread-only IME control. Strict wantsIme_ guard prevents APP_INPUT_BLOCK / THREAD_BLOCK_6S.
    void setImeEnabledOnMainThread(bool enabled) {
        if (!isMainThread()) {
            return;
        }
        wantsIme_.store(enabled);
        if (enabled && surfaceAlive_.load()) {
            attachImeOnMainThread();
        } else {
            detachImeOnMainThread();
        }
    }

private:
    static void OnVsyncTrampoline(long long timestamp, void* data) {
        if (data == nullptr) {
            return;
        }
        auto* self = static_cast<NativeHost*>(data);
        self->lastVsyncTimestampNs_.store(static_cast<int64_t>(timestamp));
        self->onVsyncTick();
    }

    void scheduleFrame() {
        if (!surfaceAlive_.load()) {
            return;
        }
        bool expected = false;
        if (!frameScheduled_.compare_exchange_strong(expected, true)) {
            return;
        }
        OH_NativeVSync* vsync = nullptr;
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            vsync = vsync_;
        }
        if (vsync == nullptr || OH_NativeVSync_RequestFrame(vsync, OnVsyncTrampoline, this) != 0) {
            frameScheduled_.store(false);
        }
    }

    void onVsyncTick() {
        frameScheduled_.store(false);
        if (!surfaceAlive_.load()) {
            return;
        }
        const int64_t vsyncTsNs = lastVsyncTimestampNs_.load();
        bool needSync = dirty_.exchange(false);
        bool shouldReschedule = false;
        bool pushScroll = false;
        bool pushSelection = false;

        // 1. Long-press detection (~380ms) on VSync (zero extra threads).
        bool fireLongPress = false;
        float lpX = 0.0f;
        float lpY = 0.0f;
        int32_t autoscrollDir = 0;
        {
            std::lock_guard<std::mutex> lock(touchMutex_);
            if (touchDown_ && !touchMoved_ && !longPressTriggered_ &&
                static_cast<TouchMode>(touchMode_.load()) == TouchMode::Auto) {
                const auto elapsedMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                    std::chrono::steady_clock::now() - touchDownSteady_).count();
                if (elapsedMs >= kLongPressMs) {
                    longPressTriggered_ = true;
                    longPressSelecting_ = true;
                    fireLongPress = true;
                    lpX = touchDownX_;
                    lpY = touchDownY_;
                } else {
                    shouldReschedule = true;
                }
            } else if (touchDown_ && longPressSelecting_ && edgeAutoscrollDir_ != 0) {
                autoscrollDir = edgeAutoscrollDir_;
            }
        }
        if (fireLongPress) {
            const float cw = std::max(1.0f, cellWidth());
            const float ch = std::max(1.0f, cellHeight());
            const int32_t col = std::max(0, static_cast<int32_t>(lpX / cw));
            const int32_t row = std::max(0, static_cast<int32_t>(lpY / ch));
            session_->selectWordAt(col, row);
            pushSelection = true;
            needSync = true;
        }
        if (autoscrollDir != 0) {
            session_->scrollView(autoscrollDir);
            const GridSize sz = session_->getSize();
            const int32_t edgeRow = (autoscrollDir < 0) ? 0 : std::max(0, sz.rows - 1);
            session_->adjustSelectionHandle(false, autoscrollDir < 0 ? 0 : std::max(0, sz.cols - 1), edgeRow);
            pushScroll = true;
            pushSelection = true;
            needSync = true;
            shouldReschedule = true;
        }

        // 2. Inertial fling deceleration for local viewport scroll.
        if (flingActive_.load()) {
            const float ch = std::max(1.0f, cellHeight());
            int32_t flingLines = 0;
            bool stopFling = false;
            {
                std::lock_guard<std::mutex> lock(touchMutex_);
                float dtSec = 0.016f;
                if (lastFlingTickNs_ > 0 && vsyncTsNs > lastFlingTickNs_) {
                    dtSec = std::clamp(
                        static_cast<float>(vsyncTsNs - lastFlingTickNs_) * 1e-9f,
                        0.001f,
                        0.05f);
                }
                lastFlingTickNs_ = vsyncTsNs;
                flingAccumPx_ += flingVelocityPxPerSec_ * dtSec;
                flingLines = static_cast<int32_t>(flingAccumPx_ / ch);
                if (flingLines != 0) {
                    flingAccumPx_ -= static_cast<float>(flingLines) * ch;
                }
                flingVelocityPxPerSec_ *= std::exp(-dtSec * kFlingDecelRate);
                if (std::fabs(flingVelocityPxPerSec_) < kStopFlingVelocityPxPerSec) {
                    stopFling = true;
                }
            }
            if (flingLines != 0) {
                const ScrollbarState before = session_->getScrollbarState();
                session_->scrollView(-flingLines);
                const ScrollbarState after = session_->getScrollbarState();
                pushScroll = true;
                needSync = true;
                if (after.offset == before.offset) {
                    stopFling = true;
                }
            }
            if (stopFling) {
                cancelFling();
            } else {
                shouldReschedule = true;
            }
        }

        // 3. Drive incremental search ticks when active.
        if (session_->tickSearch(16)) {
            needSync = true;
            shouldReschedule = true;
        }

        RendererCursorRect rect{};
        {
            // Never invoke IME or clipboard APIs from the VSync / render callback.
            std::lock_guard<std::mutex> lock(renderMutex_);
            if (renderer_ == nullptr || !rendererReady_) {
                return;
            }
            const std::vector<RendererSearchMatch> searchMatches =
                session_->isSearchActive()
                    ? session_->getViewportSearchMatches()
                    : std::vector<RendererSearchMatch>{};
            renderer_->setSearchMatches(searchMatches);

            bool rendered = false;
            session_->withRenderState(needSync, [this, &rendered](GhosttyRenderState state) {
                rendered = renderer_->renderState(state);
            });
            const bool hasDamage = renderer_->hasPendingDamage();
            rect = renderer_->getLastCursorRect();
            if (rendered) {
                renderRetryCount_ = 0;
            }
            if (surfaceAlive_.load() && (dirty_.load() || (!rendered && hasDamage && renderRetryCount_ < 3))) {
                if (!rendered && hasDamage) {
                    ++renderRetryCount_;
                }
                shouldReschedule = true;
            }
        }
        if (rect.valid) {
            std::lock_guard<std::mutex> imeLock(imeStateMutex_);
            lastCursorRect_ = rect;
        }
        if (pushScroll) {
            emitScrollState();
        }
        if (pushSelection) {
            emitSelectionState();
        }
        if (shouldReschedule) {
            scheduleFrame();
        }
    }

    void updateGridFromSurface() {
        uint32_t w = 0;
        uint32_t h = 0;
        float cw = 1.0f;
        float ch = 1.0f;
        {
            std::lock_guard<std::mutex> lock(renderMutex_);
            w = surfaceWidthPx_;
            h = surfaceHeightPx_;
            if (renderer_ != nullptr && renderer_->cellWidthPx() > 0.0f) {
                cw = renderer_->cellWidthPx();
                ch = renderer_->cellHeightPx();
            } else {
                cw = std::max(1.0f, fontSize_ * 0.6f * density_);
                ch = std::max(1.0f, fontSize_ * 1.2f * density_);
            }
        }
        if (w == 0 || h == 0) {
            return;
        }
        const int32_t cols = std::max(1, static_cast<int32_t>(static_cast<float>(w) / cw));
        const int32_t rows = std::max(1, static_cast<int32_t>(static_cast<float>(h) / ch));
        session_->resize(
            cols,
            rows,
            static_cast<uint32_t>(std::max(1.0f, std::round(cw))),
            static_cast<uint32_t>(std::max(1.0f, std::round(ch))));
    }

    void attachImeOnMainThread() {
        if (!isMainThread() || !wantsIme_.load() || !surfaceAlive_.load()) {
            return;
        }
        if (imeProxy_ != nullptr) {
            OH_InputMethodProxy_ShowKeyboard(imeProxy_);
            return;
        }
        if (textEditorProxy_ == nullptr) {
            textEditorProxy_ = OH_TextEditorProxy_Create();
            if (textEditorProxy_ == nullptr) {
                return;
            }
            {
                std::lock_guard<std::mutex> lock(g_imeMutex);
                g_imeHosts[textEditorProxy_] = this;
            }
            OH_TextEditorProxy_SetCallbackInMainThread(textEditorProxy_, true);
            OH_TextEditorProxy_SetGetTextConfigFunc(textEditorProxy_, &NativeHost::ImeGetTextConfig);
            OH_TextEditorProxy_SetInsertTextFunc(textEditorProxy_, &NativeHost::ImeInsertText);
            OH_TextEditorProxy_SetDeleteForwardFunc(textEditorProxy_, &NativeHost::ImeDeleteForward);
            OH_TextEditorProxy_SetDeleteBackwardFunc(textEditorProxy_, &NativeHost::ImeDeleteBackward);
            OH_TextEditorProxy_SetSendKeyboardStatusFunc(textEditorProxy_, &NativeHost::ImeKeyboardStatus);
            OH_TextEditorProxy_SetSendEnterKeyFunc(textEditorProxy_, &NativeHost::ImeSendEnterKey);
            OH_TextEditorProxy_SetMoveCursorFunc(textEditorProxy_, &NativeHost::ImeMoveCursor);
            OH_TextEditorProxy_SetSetPreviewTextFunc(textEditorProxy_, &NativeHost::ImeSetPreviewText);
            OH_TextEditorProxy_SetFinishTextPreviewFunc(textEditorProxy_, &NativeHost::ImeFinishTextPreview);
        }
        InputMethod_AttachOptions* opts = OH_AttachOptions_Create(true);
        if (opts == nullptr) {
            return;
        }
        InputMethod_InputMethodProxy* proxy = nullptr;
        const InputMethod_ErrorCode err = OH_InputMethodController_Attach(textEditorProxy_, opts, &proxy);
        OH_AttachOptions_Destroy(opts);
        if (err == IME_ERR_OK && proxy != nullptr) {
            imeProxy_ = proxy;
        } else {
            OH_LOG_WARN(LOG_APP, "[%{public}s] IME attach returned %{public}d", kLogTag, static_cast<int>(err));
        }
    }

    void detachImeOnMainThread() {
        if (!isMainThread()) {
            return;
        }
        if (imeProxy_ != nullptr) {
            InputMethod_InputMethodProxy* proxy = imeProxy_;
            imeProxy_ = nullptr;
            OH_InputMethodController_Detach(proxy);
        }
        if (textEditorProxy_ != nullptr) {
            InputMethod_TextEditorProxy* editor = textEditorProxy_;
            textEditorProxy_ = nullptr;
            {
                std::lock_guard<std::mutex> lock(g_imeMutex);
                g_imeHosts.erase(editor);
            }
            OH_TextEditorProxy_Destroy(editor);
        }
        previewText_.clear();
    }

    static void ImeGetTextConfig(InputMethod_TextEditorProxy* proxy, InputMethod_TextConfig* config) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || config == nullptr) {
            return;
        }
        OH_TextConfig_SetInputType(config, IME_TEXT_INPUT_TYPE_TEXT);
        OH_TextConfig_SetEnterKeyType(config, IME_ENTER_KEY_NEWLINE);
        OH_TextConfig_SetPreviewTextSupport(config, true);
        int32_t winId = -1;
        {
            std::lock_guard<std::mutex> lock(host->imeStateMutex_);
            winId = host->windowId_;
        }
        if (winId >= 0) {
            OH_TextConfig_SetWindowId(config, winId);
        }
    }

    static void ImeInsertText(InputMethod_TextEditorProxy* proxy, const char16_t* text, size_t length) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load()) {
            return;
        }
        host->previewText_.clear();
        const std::string utf8 = Utf16ToUtf8(text, length);
        if (!utf8.empty()) {
            host->emitInput(utf8);
        }
    }

    static void ImeDeleteForward(InputMethod_TextEditorProxy* proxy, int32_t length) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load() || length <= 0) {
            return;
        }
        std::string seq;
        seq.reserve(static_cast<size_t>(length) * 4);
        for (int32_t i = 0; i < length; ++i) {
            seq.append("\x1b[3~");
        }
        host->emitInput(seq);
    }

    static void ImeDeleteBackward(InputMethod_TextEditorProxy* proxy, int32_t length) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load() || length <= 0) {
            return;
        }
        host->emitInput(std::string(static_cast<size_t>(length), '\x7f'));
    }

    static void ImeKeyboardStatus(InputMethod_TextEditorProxy*, InputMethod_KeyboardStatus) {}

    static void ImeSendEnterKey(InputMethod_TextEditorProxy* proxy, InputMethod_EnterKeyType) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load()) {
            return;
        }
        const std::string seq = host->session_->encodeKeyEvent(
            GHOSTTY_KEY_ACTION_PRESS, GHOSTTY_KEY_ENTER, 0, "", false);
        host->emitInput(seq.empty() ? std::string("\r") : seq);
    }

    static void ImeMoveCursor(InputMethod_TextEditorProxy* proxy, InputMethod_Direction direction) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load()) {
            return;
        }
        GhosttyKey key = GHOSTTY_KEY_UNIDENTIFIED;
        switch (direction) {
            case IME_DIRECTION_UP: key = GHOSTTY_KEY_ARROW_UP; break;
            case IME_DIRECTION_DOWN: key = GHOSTTY_KEY_ARROW_DOWN; break;
            case IME_DIRECTION_LEFT: key = GHOSTTY_KEY_ARROW_LEFT; break;
            case IME_DIRECTION_RIGHT: key = GHOSTTY_KEY_ARROW_RIGHT; break;
            default: return;
        }
        const std::string seq = host->session_->encodeKeyEvent(
            GHOSTTY_KEY_ACTION_PRESS, key, 0, "", false);
        if (!seq.empty()) {
            host->emitInput(seq);
        }
    }

    static int32_t ImeSetPreviewText(
        InputMethod_TextEditorProxy* proxy,
        const char16_t text[],
        size_t length,
        int32_t,
        int32_t) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load()) {
            return IME_ERR_OK;
        }
        host->previewText_ = Utf16ToUtf8(text, length);
        return IME_ERR_OK;
    }

    static void ImeFinishTextPreview(InputMethod_TextEditorProxy* proxy) {
        NativeHost* host = FindImeHost(proxy);
        if (host == nullptr || !host->wantsIme_.load()) {
            return;
        }
        if (!host->previewText_.empty()) {
            std::string committed;
            committed.swap(host->previewText_);
            host->emitInput(committed);
        }
    }

    static void invokeStringCallback(napi_env env, napi_value jsCb, void*, void* data) {
        std::unique_ptr<std::string> payload(static_cast<std::string*>(data));
        if (!env || !jsCb || !payload) {
            return;
        }
        napi_value undefined = nullptr;
        napi_get_undefined(env, &undefined);
        napi_value arg = nullptr;
        napi_create_string_utf8(env, payload->c_str(), payload->size(), &arg);
        napi_call_function(env, undefined, jsCb, 1, &arg, nullptr);
    }

    static void invokeScrollStateCallback(napi_env env, napi_value jsCb, void*, void* data) {
        std::unique_ptr<ScrollStatePayload> payload(static_cast<ScrollStatePayload*>(data));
        if (!env || !jsCb || !payload) {
            return;
        }
        napi_value undefined = nullptr;
        napi_get_undefined(env, &undefined);
        napi_value obj = nullptr;
        napi_value totalVal = nullptr;
        napi_value offsetVal = nullptr;
        napi_value lenVal = nullptr;
        napi_value bottomVal = nullptr;
        napi_create_object(env, &obj);
        napi_create_double(env, static_cast<double>(payload->total), &totalVal);
        napi_create_double(env, static_cast<double>(payload->offset), &offsetVal);
        napi_create_double(env, static_cast<double>(payload->len), &lenVal);
        napi_get_boolean(env, payload->atBottom, &bottomVal);
        napi_set_named_property(env, obj, "total", totalVal);
        napi_set_named_property(env, obj, "offset", offsetVal);
        napi_set_named_property(env, obj, "len", lenVal);
        napi_set_named_property(env, obj, "atBottom", bottomVal);
        napi_call_function(env, undefined, jsCb, 1, &obj, nullptr);
    }

    static void invokeSelectionCallback(napi_env env, napi_value jsCb, void*, void* data) {
        std::unique_ptr<SelectionStatePayload> payload(static_cast<SelectionStatePayload*>(data));
        if (!env || !jsCb || !payload) {
            return;
        }
        napi_value undefined = nullptr;
        napi_get_undefined(env, &undefined);
        napi_value obj = nullptr;
        napi_value vActive = nullptr;
        napi_value vLen = nullptr;
        napi_value vStartX = nullptr;
        napi_value vStartY = nullptr;
        napi_value vEndX = nullptr;
        napi_value vEndY = nullptr;
        napi_value vRowH = nullptr;
        napi_create_object(env, &obj);
        napi_get_boolean(env, payload->active, &vActive);
        napi_create_int32(env, payload->textLength, &vLen);
        napi_create_double(env, static_cast<double>(payload->startX), &vStartX);
        napi_create_double(env, static_cast<double>(payload->startY), &vStartY);
        napi_create_double(env, static_cast<double>(payload->endX), &vEndX);
        napi_create_double(env, static_cast<double>(payload->endY), &vEndY);
        napi_create_double(env, static_cast<double>(payload->rowHeight), &vRowH);
        napi_set_named_property(env, obj, "active", vActive);
        napi_set_named_property(env, obj, "textLength", vLen);
        napi_set_named_property(env, obj, "startX", vStartX);
        napi_set_named_property(env, obj, "startY", vStartY);
        napi_set_named_property(env, obj, "endX", vEndX);
        napi_set_named_property(env, obj, "endY", vEndY);
        napi_set_named_property(env, obj, "rowHeight", vRowH);
        napi_call_function(env, undefined, jsCb, 1, &obj, nullptr);
    }

    void replaceTypedCallback(
        napi_env env,
        napi_value cb,
        const char* resourceLabel,
        napi_threadsafe_function_call_js jsCallback,
        napi_threadsafe_function& slot) {
        napi_threadsafe_function next = nullptr;
        napi_value name = nullptr;
        napi_create_string_utf8(env, resourceLabel, NAPI_AUTO_LENGTH, &name);
        napi_create_threadsafe_function(
            env, cb, nullptr, name, 0, 1, nullptr, nullptr, nullptr, jsCallback, &next);
        napi_threadsafe_function previous = nullptr;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            previous = slot;
            slot = next;
        }
        if (previous != nullptr) {
            napi_release_threadsafe_function(previous, napi_tsfn_abort);
        }
    }

    void replaceCallback(
        napi_env env,
        napi_value cb,
        const char* resourceLabel,
        napi_threadsafe_function& slot) {
        replaceTypedCallback(env, cb, resourceLabel, invokeStringCallback, slot);
    }

    void clearCallback(napi_threadsafe_function& slot) {
        napi_threadsafe_function previous = nullptr;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            previous = slot;
            slot = nullptr;
        }
        if (previous != nullptr) {
            napi_release_threadsafe_function(previous, napi_tsfn_abort);
        }
    }

    void emitString(napi_threadsafe_function& slot, const std::string& payload) {
        napi_threadsafe_function tsfn = nullptr;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            tsfn = slot;
        }
        if (tsfn == nullptr) {
            return;
        }
        auto* copy = new std::string(payload);
        if (napi_call_threadsafe_function(tsfn, copy, napi_tsfn_nonblocking) != napi_ok) {
            delete copy;
        }
    }

    OH_NativeXComponent* component_ = nullptr;
    std::thread::id mainThreadId_;
    std::unique_ptr<GhosttyVtSession> session_;

    mutable std::mutex renderMutex_;
    std::unique_ptr<NativeDrawingDirtyRenderer> renderer_;
    OHNativeWindow* window_ = nullptr;
    OH_NativeVSync* vsync_ = nullptr;
    bool rendererReady_ = false;
    uint32_t renderRetryCount_ = 0;
    std::string rendererError_;
    float density_ = 1.0f;
    float fontSize_ = 14.0f;
    bool cursorBlink_ = true;
    RendererColorConfig colors_{};
    uint32_t surfaceWidthPx_ = 0;
    uint32_t surfaceHeightPx_ = 0;

    std::atomic<bool> surfaceAlive_{false};
    std::atomic<bool> dirty_{false};
    std::atomic<bool> frameScheduled_{false};
    std::atomic<bool> wantsIme_{false};
    std::atomic<bool> flingActive_{false};
    std::atomic<int64_t> lastVsyncTimestampNs_{0};
    std::atomic<int32_t> touchMode_{static_cast<int32_t>(TouchMode::Auto)};

    std::mutex imeStateMutex_;
    int32_t windowId_ = -1;
    float windowLeftPx_ = 0.0f;
    float windowTopPx_ = 0.0f;
    float surfaceLeftPx_ = 0.0f;
    float surfaceTopPx_ = 0.0f;
    RendererCursorRect lastCursorRect_{};

    InputMethod_TextEditorProxy* textEditorProxy_ = nullptr;
    InputMethod_InputMethodProxy* imeProxy_ = nullptr;
    std::string previewText_;

    std::mutex touchMutex_;
    bool touchDown_ = false;
    float touchDownX_ = 0.0f;
    float touchDownY_ = 0.0f;
    float lastScrollY_ = 0.0f;
    float lastTouchY_ = 0.0f;
    float scrollAccumPx_ = 0.0f;
    int64_t lastTouchMoveNs_ = 0;
    int64_t touchDownTimeNs_ = 0;
    std::chrono::steady_clock::time_point touchDownSteady_{};
    bool touchMoved_ = false;
    bool longPressTriggered_ = false;
    bool longPressSelecting_ = false;
    int32_t edgeAutoscrollDir_ = 0;
    float flingVelocityPxPerSec_ = 0.0f;
    float flingAccumPx_ = 0.0f;
    int64_t lastFlingTickNs_ = 0;

    std::mutex callbackMutex_;
    napi_threadsafe_function inputTsfn_ = nullptr;
    napi_threadsafe_function linkTsfn_ = nullptr;
    napi_threadsafe_function titleTsfn_ = nullptr;
    napi_threadsafe_function clipboardWriteTsfn_ = nullptr;
    napi_threadsafe_function scrollStateTsfn_ = nullptr;
    napi_threadsafe_function selectionTsfn_ = nullptr;
    bool hasLastPushedScroll_ = false;
    ScrollStatePayload lastPushedScroll_{};
};

std::mutex g_hostsMutex;
std::unordered_map<OH_NativeXComponent*, std::unique_ptr<NativeHost>> g_hosts;

NativeHost* FindHost(OH_NativeXComponent* component) {
    std::lock_guard<std::mutex> lock(g_hostsMutex);
    auto it = g_hosts.find(component);
    return it != g_hosts.end() ? it->second.get() : nullptr;
}

NativeHost* EnsureHost(OH_NativeXComponent* component) {
    std::lock_guard<std::mutex> lock(g_hostsMutex);
    auto it = g_hosts.find(component);
    if (it != g_hosts.end()) {
        return it->second.get();
    }
    auto host = std::make_unique<NativeHost>(component, std::this_thread::get_id());
    NativeHost* raw = host.get();
    g_hosts.emplace(component, std::move(host));
    return raw;
}

void OnSurfaceCreatedCb(OH_NativeXComponent* component, void* window) {
    NativeHost* host = FindHost(component);
    if (host == nullptr || window == nullptr) {
        return;
    }
    uint64_t width = 0;
    uint64_t height = 0;
    OH_NativeXComponent_GetXComponentSize(component, window, &width, &height);
    host->onSurfaceCreated(
        static_cast<OHNativeWindow*>(window),
        static_cast<uint32_t>(width),
        static_cast<uint32_t>(height));
}

void OnSurfaceChangedCb(OH_NativeXComponent* component, void* window) {
    NativeHost* host = FindHost(component);
    if (host == nullptr || window == nullptr) {
        return;
    }
    uint64_t width = 0;
    uint64_t height = 0;
    OH_NativeXComponent_GetXComponentSize(component, window, &width, &height);
    host->onSurfaceChanged(
        static_cast<OHNativeWindow*>(window),
        static_cast<uint32_t>(width),
        static_cast<uint32_t>(height));
}

void OnSurfaceDestroyedCb(OH_NativeXComponent* component, void*) {
    NativeHost* host = FindHost(component);
    if (host != nullptr) {
        host->onSurfaceDestroyed();
    }
}

void DispatchTouchEventCb(OH_NativeXComponent* component, void* window) {
    NativeHost* host = FindHost(component);
    if (host == nullptr || window == nullptr) {
        return;
    }
    OH_NativeXComponent_TouchEvent touchEvent{};
    if (OH_NativeXComponent_GetTouchEvent(component, window, &touchEvent) == OH_NATIVEXCOMPONENT_RESULT_SUCCESS) {
        host->onTouchEvent(touchEvent);
    }
}

bool OnKeyEventCb(OH_NativeXComponent* component, void*) {
    NativeHost* host = FindHost(component);
    if (host == nullptr) {
        return false;
    }
    OH_NativeXComponent_KeyEvent* keyEvent = nullptr;
    if (OH_NativeXComponent_GetKeyEvent(component, &keyEvent) != OH_NATIVEXCOMPONENT_RESULT_SUCCESS) {
        return false;
    }
    return host->onKeyEvent(keyEvent);
}

OH_NativeXComponent_Callback g_xcomponentCallback = {
    .OnSurfaceCreated = OnSurfaceCreatedCb,
    .OnSurfaceChanged = OnSurfaceChangedCb,
    .OnSurfaceDestroyed = OnSurfaceDestroyedCb,
    .DispatchTouchEvent = DispatchTouchEventCb,
};

NativeHost* GetHost(napi_env env, napi_callback_info info, size_t* argc, napi_value* argv) {
    void* data = nullptr;
    napi_get_cb_info(env, info, argc, argv, nullptr, &data);
    return static_cast<NativeHost*>(data);
}

std::string ReadUtf8(napi_env env, napi_value val) {
    size_t len = 0;
    napi_get_value_string_utf8(env, val, nullptr, 0, &len);
    std::vector<char> buf(len + 1, '\0');
    napi_get_value_string_utf8(env, val, buf.data(), buf.size(), &len);
    return std::string(buf.data(), len);
}

static napi_value WriteInput(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        host->emitInput(ReadUtf8(env, args[0]));
    }
    return nullptr;
}

static napi_value FeedOutput(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        const std::string data = ReadUtf8(env, args[0]);
        host->session().feedOutput(data.data(), data.size());
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value SetInputCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (!host) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }
    if (argc >= 1 && type == napi_function) {
        host->setInputCallback(env, args[0]);
    } else {
        host->clearInputCallback();
    }
    return nullptr;
}

static napi_value SetLinkCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (!host) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }
    if (argc >= 1 && type == napi_function) {
        host->setLinkCallback(env, args[0]);
    } else {
        host->clearLinkCallback();
    }
    return nullptr;
}

static napi_value SetTitleCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (!host) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }
    if (argc >= 1 && type == napi_function) {
        host->setTitleCallback(env, args[0]);
    } else {
        host->clearTitleCallback();
    }
    return nullptr;
}

static napi_value SetClipboardWriteCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (!host) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }
    if (argc >= 1 && type == napi_function) {
        host->setClipboardWriteCallback(env, args[0]);
    } else {
        host->clearClipboardWriteCallback();
    }
    return nullptr;
}

static napi_value SetScrollStateCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (!host) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }
    if (argc >= 1 && type == napi_function) {
        host->setScrollStateCallback(env, args[0]);
    } else {
        host->clearScrollStateCallback();
    }
    return nullptr;
}

static napi_value SetSelectionCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (!host) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    if (argc >= 1) {
        napi_typeof(env, args[0], &type);
    }
    if (argc >= 1 && type == napi_function) {
        host->setSelectionCallback(env, args[0]);
    } else {
        host->clearSelectionCallback();
    }
    return nullptr;
}

static napi_value SetReplayActive(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        bool active = false;
        if (napi_get_value_bool(env, args[0], &active) == napi_ok) {
            host->session().setReplayActive(active);
        }
    }
    return nullptr;
}

static napi_value SetTouchMode(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        const std::string mode = ReadUtf8(env, args[0]);
        host->setTouchMode(mode == "select" ? TouchMode::Select : TouchMode::Auto);
    }
    return nullptr;
}

static napi_value SetImeEnabled(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        bool enabled = false;
        if (napi_get_value_bool(env, args[0], &enabled) == napi_ok) {
            host->setImeEnabledOnMainThread(enabled);
        }
    }
    return nullptr;
}

static napi_value ResizeTerminal(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 2) {
        int32_t cols = 80;
        int32_t rows = 24;
        napi_get_value_int32(env, args[0], &cols);
        napi_get_value_int32(env, args[1], &rows);
        host->session().resize(cols, rows);
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value GetTerminalSize(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const GridSize sz = host ? host->session().getSize() : GridSize{0, 0};
    napi_value obj = nullptr;
    napi_value colsVal = nullptr;
    napi_value rowsVal = nullptr;
    napi_create_object(env, &obj);
    napi_create_int32(env, sz.cols, &colsVal);
    napi_create_int32(env, sz.rows, &rowsVal);
    napi_set_named_property(env, obj, "cols", colsVal);
    napi_set_named_property(env, obj, "rows", rowsVal);
    return obj;
}

static napi_value GetCursorPosition(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const CursorPos pos = host ? host->session().getCursorPosition() : CursorPos{0, 0};
    napi_value obj = nullptr;
    napi_value rowVal = nullptr;
    napi_value colVal = nullptr;
    napi_create_object(env, &obj);
    napi_create_int32(env, pos.row, &rowVal);
    napi_create_int32(env, pos.col, &colVal);
    napi_set_named_property(env, obj, "row", rowVal);
    napi_set_named_property(env, obj, "col", colVal);
    return obj;
}

static napi_value GetCellMetrics(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    napi_value obj = nullptr;
    napi_value w = nullptr;
    napi_value h = nullptr;
    napi_create_object(env, &obj);
    napi_create_double(env, host ? host->cellWidth() : 0.0, &w);
    napi_create_double(env, host ? host->cellHeight() : 0.0, &h);
    napi_set_named_property(env, obj, "width", w);
    napi_set_named_property(env, obj, "height", h);
    return obj;
}

static napi_value GetNativeModes(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const NativeModesSnapshot m = host ? host->session().getNativeModes() : NativeModesSnapshot{};
    napi_value obj = nullptr;
    napi_value vBracketed = nullptr;
    napi_value vAlt = nullptr;
    napi_value vMouse = nullptr;
    napi_value vKitty = nullptr;
    napi_value vAppCursor = nullptr;
    napi_value vModify = nullptr;
    napi_value vFocus = nullptr;
    napi_create_object(env, &obj);
    napi_get_boolean(env, m.bracketedPasteMode, &vBracketed);
    napi_get_boolean(env, m.altScreen, &vAlt);
    napi_create_string_utf8(env, m.mouseTrackingMode.c_str(), m.mouseTrackingMode.size(), &vMouse);
    napi_create_int32(env, m.kittyKeyboardFlags, &vKitty);
    napi_get_boolean(env, m.applicationCursorKeysMode, &vAppCursor);
    napi_create_int32(env, m.modifyOtherKeys, &vModify);
    napi_get_boolean(env, m.focusEvents, &vFocus);
    napi_set_named_property(env, obj, "bracketedPasteMode", vBracketed);
    napi_set_named_property(env, obj, "altScreen", vAlt);
    napi_set_named_property(env, obj, "mouseTrackingMode", vMouse);
    napi_set_named_property(env, obj, "kittyKeyboardFlags", vKitty);
    napi_set_named_property(env, obj, "applicationCursorKeysMode", vAppCursor);
    napi_set_named_property(env, obj, "modifyOtherKeys", vModify);
    napi_set_named_property(env, obj, "focusEvents", vFocus);
    return obj;
}

static napi_value GetScrollbackSize(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    napi_value res = nullptr;
    napi_create_int32(env, host ? host->session().getScrollbackSize() : 0, &res);
    return res;
}

static napi_value IsViewportAtBottom(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    napi_value res = nullptr;
    napi_get_boolean(env, host ? host->session().isViewportAtBottom() : true, &res);
    return res;
}

static napi_value ScrollView(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        int32_t delta = 0;
        napi_get_value_int32(env, args[0], &delta);
        host->cancelFling();
        host->session().scrollView(delta);
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value ScrollToTop(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->cancelFling();
        host->session().scrollToTop();
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value ScrollToBottom(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->cancelFling();
        host->session().scrollToBottom();
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value ResetScroll(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->cancelFling();
        host->session().resetScroll();
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value ScrollToRow(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        double row = 0.0;
        napi_get_value_double(env, args[0], &row);
        host->cancelFling();
        host->session().scrollToRow(static_cast<int64_t>(row));
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value ScrollByPrompt(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        int32_t delta = 0;
        napi_get_value_int32(env, args[0], &delta);
        host->cancelFling();
        host->session().scrollByPrompt(delta);
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value GetScrollbarState(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const ScrollbarState st = host ? host->session().getScrollbarState() : ScrollbarState{};
    napi_value obj = nullptr;
    napi_value vTotal = nullptr;
    napi_value vOffset = nullptr;
    napi_value vLen = nullptr;
    napi_value vBottom = nullptr;
    napi_value vPrompts = nullptr;
    napi_create_object(env, &obj);
    napi_create_double(env, static_cast<double>(st.total), &vTotal);
    napi_create_double(env, static_cast<double>(st.offset), &vOffset);
    napi_create_double(env, static_cast<double>(st.len), &vLen);
    napi_get_boolean(env, st.atBottom, &vBottom);
    napi_create_array_with_length(env, st.promptRows.size(), &vPrompts);
    for (size_t i = 0; i < st.promptRows.size(); ++i) {
        napi_value rv = nullptr;
        napi_create_int32(env, st.promptRows[i], &rv);
        napi_set_element(env, vPrompts, static_cast<uint32_t>(i), rv);
    }
    napi_set_named_property(env, obj, "total", vTotal);
    napi_set_named_property(env, obj, "offset", vOffset);
    napi_set_named_property(env, obj, "len", vLen);
    napi_set_named_property(env, obj, "atBottom", vBottom);
    napi_set_named_property(env, obj, "promptRows", vPrompts);
    return obj;
}

static napi_value GetPromptOffsets(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const std::vector<int32_t> rows = host ? host->session().getPromptOffsets() : std::vector<int32_t>{};
    napi_value arr = nullptr;
    napi_create_array_with_length(env, rows.size(), &arr);
    for (size_t i = 0; i < rows.size(); ++i) {
        napi_value rv = nullptr;
        napi_create_int32(env, rows[i], &rv);
        napi_set_element(env, arr, static_cast<uint32_t>(i), rv);
    }
    return arr;
}

static napi_value NoOp(napi_env, napi_callback_info) {
    return nullptr;
}

static napi_value EmptyString(napi_env env, napi_callback_info) {
    napi_value res = nullptr;
    napi_create_string_utf8(env, "", 0, &res);
    return res;
}

static napi_value GetScreenContent(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const std::string text = host ? host->session().getScreenContent() : std::string();
    napi_value res = nullptr;
    napi_create_string_utf8(env, text.c_str(), text.size(), &res);
    return res;
}

static napi_value GetTitle(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const std::string title = host ? host->session().getTitle() : std::string();
    napi_value res = nullptr;
    napi_create_string_utf8(env, title.c_str(), title.size(), &res);
    return res;
}

static napi_value GetHyperlinkAt(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    std::string url;
    if (host != nullptr && argc >= 2) {
        int32_t row = 0;
        int32_t col = 0;
        napi_get_value_int32(env, args[0], &row);
        napi_get_value_int32(env, args[1], &col);
        url = host->session().getHyperlinkAt(row, col);
    }
    napi_value res = nullptr;
    napi_create_string_utf8(env, url.c_str(), url.size(), &res);
    return res;
}

static napi_value StartSelection(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 2) {
        int32_t row = 0;
        int32_t col = 0;
        napi_get_value_int32(env, args[0], &row);
        napi_get_value_int32(env, args[1], &col);
        host->session().startSelection(row, col);
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value UpdateSelection(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 2) {
        int32_t row = 0;
        int32_t col = 0;
        napi_get_value_int32(env, args[0], &row);
        napi_get_value_int32(env, args[1], &col);
        host->session().updateSelection(row, col);
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value SelectAll(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->session().selectAll();
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value SelectWordAt(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    bool ok = false;
    if (host != nullptr && argc >= 2) {
        int32_t col = 0;
        int32_t row = 0;
        napi_get_value_int32(env, args[0], &col);
        napi_get_value_int32(env, args[1], &row);
        ok = host->session().selectWordAt(col, row);
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value SelectLineAt(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    bool ok = false;
    if (host != nullptr && argc >= 2) {
        int32_t col = 0;
        int32_t row = 0;
        napi_get_value_int32(env, args[0], &col);
        napi_get_value_int32(env, args[1], &row);
        ok = host->session().selectLineAt(col, row);
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value SelectOutputAt(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    bool ok = false;
    if (host != nullptr && argc >= 2) {
        int32_t col = 0;
        int32_t row = 0;
        napi_get_value_int32(env, args[0], &col);
        napi_get_value_int32(env, args[1], &row);
        ok = host->session().selectOutputAt(col, row);
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value AdjustSelectionHandle(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 3) {
        const std::string handle = ReadUtf8(env, args[0]);
        int32_t col = 0;
        int32_t row = 0;
        napi_get_value_int32(env, args[1], &col);
        napi_get_value_int32(env, args[2], &row);
        host->session().adjustSelectionHandle(handle == "start", col, row);
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value ClearSelection(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->session().clearSelection();
        host->emitSelectionState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value GetSelectedText(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const std::string text = host ? host->session().getSelectedText() : std::string();
    napi_value res = nullptr;
    napi_create_string_utf8(env, text.c_str(), text.size(), &res);
    return res;
}

static napi_value GetSelectionState(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const SelectionState st = host
        ? host->session().getSelectionState(host->cellWidth(), host->cellHeight())
        : SelectionState{};
    napi_value obj = nullptr;
    napi_value vActive = nullptr;
    napi_value vLen = nullptr;
    napi_value vStartX = nullptr;
    napi_value vStartY = nullptr;
    napi_value vEndX = nullptr;
    napi_value vEndY = nullptr;
    napi_value vRowH = nullptr;
    napi_create_object(env, &obj);
    napi_get_boolean(env, st.active, &vActive);
    napi_create_int32(env, st.textLength, &vLen);
    napi_create_double(env, static_cast<double>(st.startX), &vStartX);
    napi_create_double(env, static_cast<double>(st.startY), &vStartY);
    napi_create_double(env, static_cast<double>(st.endX), &vEndX);
    napi_create_double(env, static_cast<double>(st.endY), &vEndY);
    napi_create_double(env, static_cast<double>(st.rowHeight), &vRowH);
    napi_set_named_property(env, obj, "active", vActive);
    napi_set_named_property(env, obj, "textLength", vLen);
    napi_set_named_property(env, obj, "startX", vStartX);
    napi_set_named_property(env, obj, "startY", vStartY);
    napi_set_named_property(env, obj, "endX", vEndX);
    napi_set_named_property(env, obj, "endY", vEndY);
    napi_set_named_property(env, obj, "rowHeight", vRowH);
    return obj;
}

static napi_value ExportFormattedText(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    std::string text;
    if (host != nullptr && argc >= 2) {
        const std::string format = ReadUtf8(env, args[0]);
        const std::string scopeStr = ReadUtf8(env, args[1]);
        bool unwrap = true;
        bool trim = true;
        if (argc >= 3) {
            napi_valuetype t = napi_undefined;
            napi_typeof(env, args[2], &t);
            if (t == napi_boolean) {
                napi_get_value_bool(env, args[2], &unwrap);
            }
        }
        if (argc >= 4) {
            napi_valuetype t = napi_undefined;
            napi_typeof(env, args[3], &t);
            if (t == napi_boolean) {
                napi_get_value_bool(env, args[3], &trim);
            }
        }
        ExportScope scope = ExportScope::Screen;
        if (scopeStr == "viewport") {
            scope = ExportScope::Viewport;
        } else if (scopeStr == "selection") {
            scope = ExportScope::Selection;
        }
        text = host->session().exportFormattedText(format == "html", scope, unwrap, trim);
    }
    napi_value res = nullptr;
    napi_create_string_utf8(env, text.c_str(), text.size(), &res);
    return res;
}

static napi_value CopyLastOutput(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const std::string text = host ? host->session().copyLastOutput() : std::string();
    napi_value res = nullptr;
    napi_create_string_utf8(env, text.c_str(), text.size(), &res);
    return res;
}

static napi_value StartSearch(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr) {
        const std::string query = (argc >= 1) ? ReadUtf8(env, args[0]) : std::string();
        host->session().startSearch(query);
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value SearchSelection(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->session().searchSelection();
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value UpdateSearch(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        const std::string query = ReadUtf8(env, args[0]);
        host->session().updateSearch(query);
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value NavigateSearch(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr) {
        bool next = true;
        if (argc >= 1) {
            napi_get_value_bool(env, args[0], &next);
        }
        host->cancelFling();
        host->session().navigateSearch(next);
        host->emitScrollState();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value EndSearch(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    if (host != nullptr) {
        host->session().endSearch();
        host->markDirtyAndSchedule();
    }
    return nullptr;
}

static napi_value GetSearchStatus(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const SearchStatus st = host ? host->session().getSearchStatus() : SearchStatus{};
    napi_value obj = nullptr;
    napi_value active = nullptr;
    napi_value total = nullptr;
    napi_value selected = nullptr;
    napi_value query = nullptr;
    napi_create_object(env, &obj);
    napi_get_boolean(env, st.active, &active);
    napi_create_int32(env, st.total, &total);
    napi_create_int32(env, st.selected, &selected);
    napi_create_string_utf8(env, st.query.c_str(), st.query.size(), &query);
    napi_set_named_property(env, obj, "active", active);
    napi_set_named_property(env, obj, "total", total);
    napi_set_named_property(env, obj, "selected", selected);
    napi_set_named_property(env, obj, "query", query);
    return obj;
}

static napi_value Compress(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    int32_t res = 0;
    if (host != nullptr) {
        bool full = false;
        if (argc >= 1) {
            napi_valuetype t = napi_undefined;
            napi_typeof(env, args[0], &t);
            if (t == napi_boolean) {
                napi_get_value_bool(env, args[0], &full);
            }
        }
        res = host->session().compress(full);
    }
    napi_value out = nullptr;
    napi_create_int32(env, res, &out);
    return out;
}

static napi_value SetConfig(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host == nullptr || argc < 1) {
        return nullptr;
    }
    napi_value val = nullptr;
    if (napi_get_named_property(env, args[0], "fontSize", &val) == napi_ok) {
        double fontSize = 14.0;
        if (napi_get_value_double(env, val, &fontSize) == napi_ok) {
            host->setFontSize(static_cast<float>(fontSize));
        }
    }
    if (napi_get_named_property(env, args[0], "scrollbackLines", &val) == napi_ok) {
        int32_t lines = static_cast<int32_t>(kDefaultScrollbackLines);
        if (napi_get_value_int32(env, val, &lines) == napi_ok && lines >= 0) {
            host->session().setScrollbackMaxLines(static_cast<size_t>(lines));
        }
    }
    uint32_t bgArgb = 0xFF1A1B26u;
    uint32_t fgArgb = 0xFFC0CAF5u;
    bool hasColors = false;
    if (napi_get_named_property(env, args[0], "bgColor", &val) == napi_ok) {
        double bgNum = 0.0;
        if (napi_get_value_double(env, val, &bgNum) == napi_ok) {
            bgArgb = static_cast<uint32_t>(bgNum);
            hasColors = true;
        }
    }
    if (napi_get_named_property(env, args[0], "fgColor", &val) == napi_ok) {
        double fgNum = 0.0;
        if (napi_get_value_double(env, val, &fgNum) == napi_ok) {
            fgArgb = static_cast<uint32_t>(fgNum);
            hasColors = true;
        }
    }
    if (hasColors) {
        host->setColors(bgArgb, fgArgb);
    }
    if (napi_get_named_property(env, args[0], "cursorBlink", &val) == napi_ok) {
        bool blink = true;
        if (napi_get_value_bool(env, val, &blink) == napi_ok) {
            host->setCursorBlink(blink);
        }
    }
    return nullptr;
}

static napi_value SetDensity(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 1) {
        double d = 1.0;
        if (napi_get_value_double(env, args[0], &d) == napi_ok) {
            host->setDensity(static_cast<float>(d));
        }
    }
    return nullptr;
}

static napi_value SetWindowInfo(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 3) {
        int32_t winId = -1;
        double left = 0.0;
        double top = 0.0;
        napi_get_value_int32(env, args[0], &winId);
        napi_get_value_double(env, args[1], &left);
        napi_get_value_double(env, args[2], &top);
        host->setWindowInfo(winId, static_cast<float>(left), static_cast<float>(top));
    }
    return nullptr;
}

static napi_value SetSurfaceOrigin(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 2) {
        double left = 0.0;
        double top = 0.0;
        napi_get_value_double(env, args[0], &left);
        napi_get_value_double(env, args[1], &top);
        host->setSurfaceOrigin(static_cast<float>(left), static_cast<float>(top));
    }
    return nullptr;
}

static napi_value SetSurfaceFrame(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
    NativeHost* host = GetHost(env, info, &argc, args);
    if (host != nullptr && argc >= 4) {
        double left = 0.0;
        double top = 0.0;
        double w = 0.0;
        double h = 0.0;
        napi_get_value_double(env, args[0], &left);
        napi_get_value_double(env, args[1], &top);
        napi_get_value_double(env, args[2], &w);
        napi_get_value_double(env, args[3], &h);
        host->setSurfaceOrigin(static_cast<float>(left), static_cast<float>(top));
        if (w > 0.0 && h > 0.0) {
            host->setSurfaceFrame(static_cast<uint32_t>(w), static_cast<uint32_t>(h));
        }
    }
    return nullptr;
}

static napi_value LoadTheme(napi_env env, napi_callback_info) {
    napi_value res = nullptr;
    napi_get_boolean(env, true, &res);
    return res;
}

static napi_value GetThemeList(napi_env env, napi_callback_info) {
    napi_value arr = nullptr;
    napi_create_array_with_length(env, 0, &arr);
    return arr;
}

static napi_value IsRendererReady(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    napi_value res = nullptr;
    napi_get_boolean(env, host ? host->isRendererReady() : false, &res);
    return res;
}

static napi_value GetRendererError(napi_env env, napi_callback_info info) {
    size_t argc = 0;
    NativeHost* host = GetHost(env, info, &argc, nullptr);
    const std::string err = host ? host->getRendererError() : std::string();
    napi_value res = nullptr;
    napi_create_string_utf8(env, err.c_str(), err.size(), &res);
    return res;
}

static napi_value Init(napi_env env, napi_value exports) {
    napi_value exportInstance = nullptr;
    OH_NativeXComponent* xComponent = nullptr;
    napi_get_named_property(env, exports, OH_NATIVE_XCOMPONENT_OBJ, &exportInstance);
    if (exportInstance != nullptr) {
        napi_valuetype type = napi_undefined;
        napi_typeof(env, exportInstance, &type);
        if (type == napi_object) {
            napi_unwrap(env, exportInstance, reinterpret_cast<void**>(&xComponent));
        }
    }

    NativeHost* host = xComponent ? EnsureHost(xComponent) : nullptr;
    if (xComponent != nullptr) {
        OH_NativeXComponent_RegisterCallback(xComponent, &g_xcomponentCallback);
        OH_NativeXComponent_RegisterKeyEventCallbackWithResult(xComponent, OnKeyEventCb);
    }

    napi_property_descriptor desc[] = {
        {"writeInput", nullptr, WriteInput, nullptr, nullptr, nullptr, napi_default, host},
        {"feedOutput", nullptr, FeedOutput, nullptr, nullptr, nullptr, napi_default, host},
        {"setInputCallback", nullptr, SetInputCallback, nullptr, nullptr, nullptr, napi_default, host},
        {"setLinkCallback", nullptr, SetLinkCallback, nullptr, nullptr, nullptr, napi_default, host},
        {"setTitleCallback", nullptr, SetTitleCallback, nullptr, nullptr, nullptr, napi_default, host},
        {"setClipboardWriteCallback", nullptr, SetClipboardWriteCallback, nullptr, nullptr, nullptr, napi_default, host},
        {"setScrollStateCallback", nullptr, SetScrollStateCallback, nullptr, nullptr, nullptr, napi_default, host},
        {"setSelectionCallback", nullptr, SetSelectionCallback, nullptr, nullptr, nullptr, napi_default, host},
        {"setReplayActive", nullptr, SetReplayActive, nullptr, nullptr, nullptr, napi_default, host},
        {"setTouchMode", nullptr, SetTouchMode, nullptr, nullptr, nullptr, napi_default, host},
        {"setImeEnabled", nullptr, SetImeEnabled, nullptr, nullptr, nullptr, napi_default, host},
        {"resizeTerminal", nullptr, ResizeTerminal, nullptr, nullptr, nullptr, napi_default, host},
        {"getScreenContent", nullptr, GetScreenContent, nullptr, nullptr, nullptr, napi_default, host},
        {"exportFormattedText", nullptr, ExportFormattedText, nullptr, nullptr, nullptr, napi_default, host},
        {"copyLastOutput", nullptr, CopyLastOutput, nullptr, nullptr, nullptr, napi_default, host},
        {"getTitle", nullptr, GetTitle, nullptr, nullptr, nullptr, napi_default, host},
        {"getHyperlinkAt", nullptr, GetHyperlinkAt, nullptr, nullptr, nullptr, napi_default, host},
        {"getCursorPosition", nullptr, GetCursorPosition, nullptr, nullptr, nullptr, napi_default, host},
        {"getTerminalSize", nullptr, GetTerminalSize, nullptr, nullptr, nullptr, napi_default, host},
        {"getCellMetrics", nullptr, GetCellMetrics, nullptr, nullptr, nullptr, napi_default, host},
        {"getNativeModes", nullptr, GetNativeModes, nullptr, nullptr, nullptr, napi_default, host},
        {"setFilesDir", nullptr, NoOp, nullptr, nullptr, nullptr, napi_default, host},
        {"setResourceManager", nullptr, NoOp, nullptr, nullptr, nullptr, napi_default, host},
        {"setWindowInfo", nullptr, SetWindowInfo, nullptr, nullptr, nullptr, napi_default, host},
        {"setSurfaceOrigin", nullptr, SetSurfaceOrigin, nullptr, nullptr, nullptr, napi_default, host},
        {"setSurfaceFrame", nullptr, SetSurfaceFrame, nullptr, nullptr, nullptr, napi_default, host},
        {"scrollView", nullptr, ScrollView, nullptr, nullptr, nullptr, napi_default, host},
        {"scrollToTop", nullptr, ScrollToTop, nullptr, nullptr, nullptr, napi_default, host},
        {"scrollToBottom", nullptr, ScrollToBottom, nullptr, nullptr, nullptr, napi_default, host},
        {"resetScroll", nullptr, ResetScroll, nullptr, nullptr, nullptr, napi_default, host},
        {"scrollToRow", nullptr, ScrollToRow, nullptr, nullptr, nullptr, napi_default, host},
        {"scrollByPrompt", nullptr, ScrollByPrompt, nullptr, nullptr, nullptr, napi_default, host},
        {"getScrollbarState", nullptr, GetScrollbarState, nullptr, nullptr, nullptr, napi_default, host},
        {"getPromptOffsets", nullptr, GetPromptOffsets, nullptr, nullptr, nullptr, napi_default, host},
        {"getScrollbackSize", nullptr, GetScrollbackSize, nullptr, nullptr, nullptr, napi_default, host},
        {"isViewportAtBottom", nullptr, IsViewportAtBottom, nullptr, nullptr, nullptr, napi_default, host},
        {"startSelection", nullptr, StartSelection, nullptr, nullptr, nullptr, napi_default, host},
        {"updateSelection", nullptr, UpdateSelection, nullptr, nullptr, nullptr, napi_default, host},
        {"selectAll", nullptr, SelectAll, nullptr, nullptr, nullptr, napi_default, host},
        {"selectWordAt", nullptr, SelectWordAt, nullptr, nullptr, nullptr, napi_default, host},
        {"selectLineAt", nullptr, SelectLineAt, nullptr, nullptr, nullptr, napi_default, host},
        {"selectOutputAt", nullptr, SelectOutputAt, nullptr, nullptr, nullptr, napi_default, host},
        {"adjustSelectionHandle", nullptr, AdjustSelectionHandle, nullptr, nullptr, nullptr, napi_default, host},
        {"clearSelection", nullptr, ClearSelection, nullptr, nullptr, nullptr, napi_default, host},
        {"getSelectedText", nullptr, GetSelectedText, nullptr, nullptr, nullptr, napi_default, host},
        {"getSelectionState", nullptr, GetSelectionState, nullptr, nullptr, nullptr, napi_default, host},
        {"startSearch", nullptr, StartSearch, nullptr, nullptr, nullptr, napi_default, host},
        {"searchSelection", nullptr, SearchSelection, nullptr, nullptr, nullptr, napi_default, host},
        {"updateSearch", nullptr, UpdateSearch, nullptr, nullptr, nullptr, napi_default, host},
        {"navigateSearch", nullptr, NavigateSearch, nullptr, nullptr, nullptr, napi_default, host},
        {"endSearch", nullptr, EndSearch, nullptr, nullptr, nullptr, napi_default, host},
        {"getSearchStatus", nullptr, GetSearchStatus, nullptr, nullptr, nullptr, napi_default, host},
        {"compress", nullptr, Compress, nullptr, nullptr, nullptr, napi_default, host},
        {"setConfig", nullptr, SetConfig, nullptr, nullptr, nullptr, napi_default, host},
        {"setDensity", nullptr, SetDensity, nullptr, nullptr, nullptr, napi_default, host},
        {"loadTheme", nullptr, LoadTheme, nullptr, nullptr, nullptr, napi_default, host},
        {"getThemeList", nullptr, GetThemeList, nullptr, nullptr, nullptr, napi_default, host},
        {"isRendererReady", nullptr, IsRendererReady, nullptr, nullptr, nullptr, napi_default, host},
        {"getRendererError", nullptr, GetRendererError, nullptr, nullptr, nullptr, napi_default, host},
        {"drainPendingInput", nullptr, EmptyString, nullptr, nullptr, nullptr, napi_default, host},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

}  // namespace

EXTERN_C_START
static napi_module podpilotGhosttyModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "podpilot_ghostty_vt",
    .nm_priv = nullptr,
    .reserved = {0},
};
EXTERN_C_END

extern "C" __attribute__((constructor)) void RegisterPodPilotGhosttyModule(void) {
    napi_module_register(&podpilotGhosttyModule);
}
