#pragma once

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <vector>

#include <ghostty/vt.h>

#include "renderer/surface_renderer.h"

namespace podpilot::ghostty {

struct NativeModesSnapshot {
    bool bracketedPasteMode = false;
    bool altScreen = false;
    std::string mouseTrackingMode = "none";
    int32_t kittyKeyboardFlags = 0;
    bool applicationCursorKeysMode = false;
    int32_t modifyOtherKeys = 0;
    bool focusEvents = false;
};

struct CursorPos {
    int32_t row = 0;
    int32_t col = 0;
};

struct GridSize {
    int32_t cols = 80;
    int32_t rows = 24;
};

struct ScrollbarState {
    uint64_t total = 0;
    uint64_t offset = 0;
    uint64_t len = 0;
    bool atBottom = true;
    std::vector<int32_t> promptRows;
};

struct SelectionState {
    bool active = false;
    int32_t textLength = 0;
    float startX = 0.0f;
    float startY = 0.0f;
    float endX = 0.0f;
    float endY = 0.0f;
    float rowHeight = 0.0f;
};

struct SearchStatus {
    bool active = false;
    int32_t total = 0;
    int32_t selected = -1;
    std::string query;
};

enum class ExportScope : int32_t {
    Viewport = 0,
    Screen = 1,
    Selection = 2,
};

/**
 * First-party C++17 headless VT session wrapping official libghostty-vt (vt-1.1.0).
 * Thread-safe via internal mutex; exposes locked GhosttyRenderState access so Wave C2
 * renderers (NativeDrawingDirtyRenderer / GlesAtlasRenderer) draw dirty rows directly.
 */
class GhosttyVtSession {
public:
    GhosttyVtSession(int32_t cols, int32_t rows, size_t maxScrollback = 10000);
    ~GhosttyVtSession();

    GhosttyVtSession(const GhosttyVtSession&) = delete;
    GhosttyVtSession& operator=(const GhosttyVtSession&) = delete;

    bool isValid() const;
    void setWritePtyCallback(std::function<void(const std::string&)> cb);
    void setTitleChangedCallback(std::function<void(const std::string&)> cb);
    void setClipboardWriteCallback(std::function<void(const std::string&)> cb);
    void setReplayActive(bool active);
    void setColors(uint32_t bgArgb, uint32_t fgArgb);
    void setScrollbackMaxLines(size_t maxLines);

    void feedOutput(const char* data, size_t len);
    void resize(int32_t cols, int32_t rows, uint32_t cellWidthPx = 0, uint32_t cellHeightPx = 0);

    // Viewport scrolling & scrollbar telemetry
    void scrollView(int32_t delta);
    void scrollToTop();
    void scrollToBottom();
    void resetScroll();
    void scrollToRow(int64_t row);
    void scrollByPrompt(int32_t delta);
    int32_t getScrollbackSize() const;
    bool isViewportAtBottom() const;
    ScrollbarState getScrollbarState() const;
    std::vector<int32_t> getPromptOffsets() const;

    GridSize getSize() const;
    CursorPos getCursorPosition() const;
    bool isCursorVisible() const;
    std::string getTitle() const;
    NativeModesSnapshot getNativeModes() const;
    std::string getScreenContent() const;
    std::string getHyperlinkAt(int32_t viewportRow, int32_t viewportCol) const;

    // Formatter / snapshot & rich copy
    std::string exportFormattedText(
        bool html,
        ExportScope scope,
        bool unwrap = true,
        bool trim = true) const;
    std::string copyLastOutput() const;

    // Input encoding (keyboard + mouse)
    std::string encodeKeyEvent(
        GhosttyKeyAction action,
        GhosttyKey key,
        GhosttyMods mods,
        const std::string& utf8,
        bool composing = false) const;

    std::string encodeMouseEvent(
        GhosttyMouseAction action,
        GhosttyMouseButton button,
        GhosttyMods mods,
        float xPx,
        float yPx,
        bool anyButtonPressed,
        uint32_t screenWidthPx,
        uint32_t screenHeightPx,
        uint32_t cellWidthPx,
        uint32_t cellHeightPx) const;

    // Tracked native selection & gestures
    void startSelection(int32_t row, int32_t col);
    void updateSelection(int32_t row, int32_t col);
    void selectAll();
    bool selectWordAt(int32_t col, int32_t row);
    bool selectLineAt(int32_t col, int32_t row);
    bool selectOutputAt(int32_t col, int32_t row);
    void adjustSelectionHandle(bool isStart, int32_t col, int32_t row);
    void clearSelection();
    bool hasSelection() const;
    std::string getSelectedText() const;
    SelectionState getSelectionState(float cellWidthPx, float cellHeightPx) const;

    // Real incremental search (ghostty_search_*)
    void startSearch(const std::string& query);
    void searchSelection();
    void updateSearch(const std::string& query);
    bool navigateSearch(bool next);
    void endSearch();
    SearchStatus getSearchStatus() const;
    bool isSearchActive() const;
    bool tickSearch(int maxTicks = 16);
    std::vector<RendererSearchMatch> getViewportSearchMatches() const;

    // Background RAM compression
    int32_t compress(bool full = false);

    // Updates GhosttyRenderState dirty flags for Wave C2 renderers.
    bool syncRenderState();

    // Runs fn under the session mutex after optionally syncing GhosttyRenderState.
    // The renderer must only read the handle during the callback and never call IME/clipboard.
    bool withRenderState(bool syncFirst, const std::function<void(GhosttyRenderState)>& fn);

private:
    static void onWritePtyTrampoline(
        GhosttyTerminal terminal,
        void* userdata,
        const uint8_t* data,
        size_t len);
    static void onTitleChangedTrampoline(GhosttyTerminal terminal, void* userdata);
    static void onClipboardWriteTrampoline(
        GhosttyTerminal terminal,
        void* userdata,
        const GhosttyClipboardWrite* write);
    static void onSemanticPromptTrampoline(
        GhosttyTerminal terminal,
        void* userdata,
        const GhosttyTerminalSemanticPrompt* event);

    struct PendingPromptEvent {
        GhosttySemanticPromptKind kind = GHOSTTY_SEMANTIC_PROMPT_INVALID;
        GhosttySemanticPromptPromptKind promptKind = GHOSTTY_SEMANTIC_PROMPT_PROMPT_PRIMARY;
        uint64_t screenRow = 0;
    };

    GhosttyTerminalScrollbar readScrollbarLocked() const;
    bool readModeLocked(GhosttyMode mode) const;
    std::vector<int32_t> readPromptOffsetsLocked() const;
    void trackPromptAtLocked(uint64_t screenRow, bool isOutputStart);
    void applyTrackedSelectionLocked();
    void updateTrackedEndpointsFromSelectionLocked(const GhosttySelection& sel);
    void clearTrackedSelectionLocked();
    bool makeViewportGridRefLocked(int32_t col, int32_t row, GhosttyGridRef* outRef) const;
    bool setSearchNeedleLocked(const std::string& query);
    void driveSearchLocked(int maxTicks);
    std::string formatSelectionOrScreenLocked(
        const GhosttySelection* selection,
        bool html = false,
        bool unwrap = true,
        bool trim = true) const;
    std::string getSelectedTextLocked() const;

    mutable std::mutex mutex_;
    GhosttyTerminal terminal_ = nullptr;
    GhosttyRenderState renderState_ = nullptr;
    GhosttyKeyEncoder keyEncoder_ = nullptr;
    GhosttyMouseEncoder mouseEncoder_ = nullptr;
    GhosttySearch search_ = nullptr;
    GhosttySelectionGesture selectionGesture_ = nullptr;

    std::atomic<bool> replayActive_{false};

    std::mutex callbackMutex_;
    std::function<void(const std::string&)> writePtyCallback_;
    std::function<void(const std::string&)> titleChangedCallback_;
    std::function<void(const std::string&)> clipboardWriteCallback_;
    // Pending callback payloads captured while mutex_ is held inside ghostty_terminal_vt_write().
    std::string pendingPtyReply_;
    bool pendingTitleChanged_ = false;
    std::vector<std::string> pendingClipboardWrites_;
    std::vector<PendingPromptEvent> pendingPromptEvents_;

    int32_t cols_ = 80;
    int32_t rows_ = 24;
    uint32_t cellWidthPx_ = 0;
    uint32_t cellHeightPx_ = 0;

    bool selectionActive_ = false;
    bool selIsRectangle_ = false;
    GhosttyTrackedGridRef selStartTracked_ = nullptr;
    GhosttyTrackedGridRef selEndTracked_ = nullptr;

    std::vector<GhosttyTrackedGridRef> trackedPrompts_;
    GhosttyTrackedGridRef trackedLastOutputRef_ = nullptr;

    bool searchActive_ = false;
    bool searchNeedsTick_ = false;
    std::string searchQuery_;
};

}  // namespace podpilot::ghostty
