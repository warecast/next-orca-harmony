#include "ghostty_vt_session.h"

#include <algorithm>
#include <cstring>

namespace podpilot::ghostty {

namespace {

constexpr size_t kDefaultScrollbackMaxBytes = 16u * 1024u * 1024u;
constexpr size_t kClipboardWriteMaxBytes = 131072u;
constexpr size_t kMaxTrackedPrompts = 256u;

GhosttyColorRgb ArgbToRgb(uint32_t argb) {
    GhosttyColorRgb c{};
    c.r = static_cast<uint8_t>((argb >> 16) & 0xFFu);
    c.g = static_cast<uint8_t>((argb >> 8) & 0xFFu);
    c.b = static_cast<uint8_t>(argb & 0xFFu);
    return c;
}

bool MimeIsPlainText(const GhosttyString& mime) {
    if (mime.ptr == nullptr || mime.len == 0) {
        return true;
    }
    const std::string s(reinterpret_cast<const char*>(mime.ptr), mime.len);
    return s.rfind("text/plain", 0) == 0;
}

bool AsciiCaseInsensitiveEqual(const std::string& a, const std::string& b) {
    if (a.size() != b.size()) {
        return false;
    }
    for (size_t i = 0; i < a.size(); ++i) {
        unsigned char ca = static_cast<unsigned char>(a[i]);
        unsigned char cb = static_cast<unsigned char>(b[i]);
        if (ca >= 'A' && ca <= 'Z') {
            ca = static_cast<unsigned char>(ca - 'A' + 'a');
        }
        if (cb >= 'A' && cb <= 'Z') {
            cb = static_cast<unsigned char>(cb - 'A' + 'a');
        }
        if (ca != cb) {
            return false;
        }
    }
    return true;
}

void ReplyClipboardWrite(
    const GhosttyClipboardWrite* write,
    GhosttyClipboardWriteResult result) {
    if (write == nullptr || write->reply == nullptr) {
        return;
    }
    GhosttyClipboardWriteReply reply = GHOSTTY_INIT_SIZED(GhosttyClipboardWriteReply);
    reply.result = result;
    reply.remember = false;
    write->reply(write, &reply);
}

}  // namespace

void GhosttyVtSession::onWritePtyTrampoline(
    GhosttyTerminal,
    void* userdata,
    const uint8_t* data,
    size_t len) {
    if (userdata == nullptr || data == nullptr || len == 0) {
        return;
    }
    auto* self = static_cast<GhosttyVtSession*>(userdata);
    // Defer delivery until mutex_ is released after ghostty_terminal_vt_write().
    self->pendingPtyReply_.append(reinterpret_cast<const char*>(data), len);
}

void GhosttyVtSession::onTitleChangedTrampoline(GhosttyTerminal, void* userdata) {
    if (userdata == nullptr) {
        return;
    }
    auto* self = static_cast<GhosttyVtSession*>(userdata);
    self->pendingTitleChanged_ = true;
}

void GhosttyVtSession::onClipboardWriteTrampoline(
    GhosttyTerminal,
    void* userdata,
    const GhosttyClipboardWrite* write) {
    if (userdata == nullptr || write == nullptr) {
        return;
    }
    auto* self = static_cast<GhosttyVtSession*>(userdata);
    // Replay gate: never allow historical scrollback replay to mutate clipboard.
    if (self->replayActive_.load(std::memory_order_acquire)) {
        ReplyClipboardWrite(write, GHOSTTY_CLIPBOARD_WRITE_RESULT_DENIED);
        return;
    }
    // Block silent clear requests on mobile.
    if (write->contents == nullptr || write->contents_len == 0) {
        ReplyClipboardWrite(write, GHOSTTY_CLIPBOARD_WRITE_RESULT_DENIED);
        return;
    }
    const GhosttyClipboardContent* selected = nullptr;
    for (size_t i = 0; i < write->contents_len; ++i) {
        if (MimeIsPlainText(write->contents[i].mime)) {
            selected = &write->contents[i];
            break;
        }
    }
    if (selected == nullptr) {
        ReplyClipboardWrite(write, GHOSTTY_CLIPBOARD_WRITE_RESULT_UNSUPPORTED);
        return;
    }
    if (selected->data.len > kClipboardWriteMaxBytes) {
        ReplyClipboardWrite(write, GHOSTTY_CLIPBOARD_WRITE_RESULT_DENIED);
        return;
    }
    if (selected->data.ptr != nullptr && selected->data.len > 0) {
        self->pendingClipboardWrites_.emplace_back(
            reinterpret_cast<const char*>(selected->data.ptr),
            selected->data.len);
    }
    ReplyClipboardWrite(write, GHOSTTY_CLIPBOARD_WRITE_RESULT_SUCCESS);
}

void GhosttyVtSession::onSemanticPromptTrampoline(
    GhosttyTerminal terminal,
    void* userdata,
    const GhosttyTerminalSemanticPrompt* event) {
    if (userdata == nullptr || terminal == nullptr || event == nullptr) {
        return;
    }
    auto* self = static_cast<GhosttyVtSession*>(userdata);
    if (event->kind != GHOSTTY_SEMANTIC_PROMPT_PROMPT_START &&
        event->kind != GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START &&
        event->kind != GHOSTTY_SEMANTIC_PROMPT_COMMAND_END) {
        return;
    }
    GhosttyTerminalScrollbar bar{};
    uint16_t cursorY = 0;
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar);
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &cursorY);
    const uint64_t activeTop = (bar.total > bar.len) ? (bar.total - bar.len) : 0;
    uint64_t screenRow = activeTop + static_cast<uint64_t>(cursorY);
    if (event->kind == GHOSTTY_SEMANTIC_PROMPT_COMMAND_END && screenRow > 0) {
        --screenRow;
    }
    PendingPromptEvent pending{};
    pending.kind = event->kind;
    pending.promptKind = event->prompt_kind;
    pending.screenRow = screenRow;
    self->pendingPromptEvents_.push_back(pending);
}

GhosttyVtSession::GhosttyVtSession(int32_t cols, int32_t rows, size_t maxScrollback)
    : cols_(std::max(1, cols)), rows_(std::max(1, rows)) {
    if (ghostty_terminal_new(
            nullptr,
            &terminal_,
            static_cast<uint16_t>(cols_),
            static_cast<uint16_t>(rows_)) != GHOSTTY_SUCCESS) {
        terminal_ = nullptr;
    }
    if (terminal_ != nullptr) {
        size_t maxBytes = kDefaultScrollbackMaxBytes;
        size_t maxLines = maxScrollback;
        size_t clipMaxBytes = kClipboardWriteMaxBytes;
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &maxBytes);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &maxLines);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE_MAX_BYTES, &clipMaxBytes);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_USERDATA, this);
        ghostty_terminal_set(
            terminal_,
            GHOSTTY_TERMINAL_OPT_WRITE_PTY,
            reinterpret_cast<const void*>(&GhosttyVtSession::onWritePtyTrampoline));
        ghostty_terminal_set(
            terminal_,
            GHOSTTY_TERMINAL_OPT_TITLE_CHANGED,
            reinterpret_cast<const void*>(&GhosttyVtSession::onTitleChangedTrampoline));
        // Write-only OSC 52 callback; never register GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ.
        ghostty_terminal_set(
            terminal_,
            GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE,
            reinterpret_cast<const void*>(&GhosttyVtSession::onClipboardWriteTrampoline));
        ghostty_terminal_set(
            terminal_,
            GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT,
            reinterpret_cast<const void*>(&GhosttyVtSession::onSemanticPromptTrampoline));
        if (ghostty_search_new(nullptr, &search_, terminal_) != GHOSTTY_SUCCESS) {
            search_ = nullptr;
        } else {
            const GhosttySearchScroll policy = GHOSTTY_SEARCH_SCROLL_IF_NEEDED;
            ghostty_search_set(search_, GHOSTTY_SEARCH_OPT_SELECT_SCROLL, &policy);
        }
    }
    if (ghostty_render_state_new(nullptr, &renderState_) != GHOSTTY_SUCCESS) {
        renderState_ = nullptr;
    }
    if (ghostty_key_encoder_new(nullptr, &keyEncoder_) != GHOSTTY_SUCCESS) {
        keyEncoder_ = nullptr;
    }
    if (ghostty_mouse_encoder_new(nullptr, &mouseEncoder_) != GHOSTTY_SUCCESS) {
        mouseEncoder_ = nullptr;
    } else {
        const bool trackLastCell = true;
        ghostty_mouse_encoder_set(
            mouseEncoder_,
            GHOSTTY_MOUSE_ENCODER_OPT_TRACK_LAST_CELL,
            &trackLastCell);
    }
    if (ghostty_selection_gesture_new(nullptr, &selectionGesture_) != GHOSTTY_SUCCESS) {
        selectionGesture_ = nullptr;
    }
}

GhosttyVtSession::~GhosttyVtSession() {
    {
        std::lock_guard<std::mutex> lock(callbackMutex_);
        writePtyCallback_ = nullptr;
        titleChangedCallback_ = nullptr;
        clipboardWriteCallback_ = nullptr;
    }
    std::lock_guard<std::mutex> lock(mutex_);
    clearTrackedSelectionLocked();
    for (GhosttyTrackedGridRef ref : trackedPrompts_) {
        ghostty_tracked_grid_ref_free(ref);
    }
    trackedPrompts_.clear();
    if (trackedLastOutputRef_ != nullptr) {
        ghostty_tracked_grid_ref_free(trackedLastOutputRef_);
        trackedLastOutputRef_ = nullptr;
    }
    if (selectionGesture_ != nullptr) {
        ghostty_selection_gesture_free(selectionGesture_, terminal_);
        selectionGesture_ = nullptr;
    }
    if (search_ != nullptr) {
        ghostty_search_free(search_);
        search_ = nullptr;
    }
    if (terminal_ != nullptr) {
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_WRITE_PTY, nullptr);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, nullptr);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE, nullptr);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT, nullptr);
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_USERDATA, nullptr);
    }
    if (mouseEncoder_ != nullptr) {
        ghostty_mouse_encoder_free(mouseEncoder_);
        mouseEncoder_ = nullptr;
    }
    if (keyEncoder_ != nullptr) {
        ghostty_key_encoder_free(keyEncoder_);
        keyEncoder_ = nullptr;
    }
    if (renderState_ != nullptr) {
        ghostty_render_state_free(renderState_);
        renderState_ = nullptr;
    }
    if (terminal_ != nullptr) {
        ghostty_terminal_free(terminal_);
        terminal_ = nullptr;
    }
}

bool GhosttyVtSession::isValid() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return terminal_ != nullptr;
}

void GhosttyVtSession::setWritePtyCallback(std::function<void(const std::string&)> cb) {
    std::lock_guard<std::mutex> lock(callbackMutex_);
    writePtyCallback_ = std::move(cb);
}

void GhosttyVtSession::setTitleChangedCallback(std::function<void(const std::string&)> cb) {
    std::lock_guard<std::mutex> lock(callbackMutex_);
    titleChangedCallback_ = std::move(cb);
}

void GhosttyVtSession::setClipboardWriteCallback(std::function<void(const std::string&)> cb) {
    std::lock_guard<std::mutex> lock(callbackMutex_);
    clipboardWriteCallback_ = std::move(cb);
}

void GhosttyVtSession::setReplayActive(bool active) {
    replayActive_.store(active, std::memory_order_release);
}

void GhosttyVtSession::setColors(uint32_t bgArgb, uint32_t fgArgb) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    GhosttyColorRgb bg = ArgbToRgb(bgArgb);
    GhosttyColorRgb fg = ArgbToRgb(fgArgb);
    ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &bg);
    ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &fg);
}

void GhosttyVtSession::setScrollbackMaxLines(size_t maxLines) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &maxLines);
}

void GhosttyVtSession::trackPromptAtLocked(uint64_t screenRow, bool isOutputStart) {
    if (terminal_ == nullptr) {
        return;
    }
    GhosttyPoint pt{};
    pt.tag = GHOSTTY_POINT_TAG_SCREEN;
    pt.value.coordinate.x = 0;
    pt.value.coordinate.y = static_cast<uint32_t>(std::min<uint64_t>(screenRow, UINT32_MAX));

    if (isOutputStart) {
        if (trackedLastOutputRef_ != nullptr) {
            if (ghostty_tracked_grid_ref_set(trackedLastOutputRef_, terminal_, pt) != GHOSTTY_SUCCESS) {
                ghostty_tracked_grid_ref_free(trackedLastOutputRef_);
                trackedLastOutputRef_ = nullptr;
            }
        }
        if (trackedLastOutputRef_ == nullptr) {
            ghostty_terminal_grid_ref_track(terminal_, pt, &trackedLastOutputRef_);
        }
        return;
    }

    // Deduplicate consecutive prompt markers on the same screen row.
    if (!trackedPrompts_.empty()) {
        GhosttyPointCoordinate lastCoord{};
        if (ghostty_tracked_grid_ref_point(
                trackedPrompts_.back(),
                GHOSTTY_POINT_TAG_SCREEN,
                &lastCoord) == GHOSTTY_SUCCESS &&
            lastCoord.y == pt.value.coordinate.y) {
            return;
        }
    }

    GhosttyTrackedGridRef tracked = nullptr;
    if (ghostty_terminal_grid_ref_track(terminal_, pt, &tracked) == GHOSTTY_SUCCESS &&
        tracked != nullptr) {
        trackedPrompts_.push_back(tracked);
        if (trackedPrompts_.size() > kMaxTrackedPrompts) {
            ghostty_tracked_grid_ref_free(trackedPrompts_.front());
            trackedPrompts_.erase(trackedPrompts_.begin());
        }
    }
}

void GhosttyVtSession::feedOutput(const char* data, size_t len) {
    if (data == nullptr || len == 0) {
        return;
    }
    std::string ptyReply;
    std::string newTitle;
    std::vector<std::string> clipWrites;
    bool titleChanged = false;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (terminal_ == nullptr) {
            return;
        }
        pendingPtyReply_.clear();
        pendingTitleChanged_ = false;
        pendingClipboardWrites_.clear();
        pendingPromptEvents_.clear();

        ghostty_terminal_vt_write(terminal_, reinterpret_cast<const uint8_t*>(data), len);

        if (!pendingPtyReply_.empty()) {
            ptyReply.swap(pendingPtyReply_);
        }
        if (pendingTitleChanged_) {
            pendingTitleChanged_ = false;
            titleChanged = true;
            GhosttyString titleStr{};
            if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_TITLE, &titleStr) == GHOSTTY_SUCCESS &&
                titleStr.ptr != nullptr && titleStr.len > 0) {
                newTitle.assign(reinterpret_cast<const char*>(titleStr.ptr), titleStr.len);
            }
        }
        if (!pendingClipboardWrites_.empty()) {
            clipWrites.swap(pendingClipboardWrites_);
        }
        if (!pendingPromptEvents_.empty()) {
            for (const auto& ev : pendingPromptEvents_) {
                if (ev.kind == GHOSTTY_SEMANTIC_PROMPT_PROMPT_START &&
                    ev.promptKind == GHOSTTY_SEMANTIC_PROMPT_PROMPT_PRIMARY) {
                    trackPromptAtLocked(ev.screenRow, false);
                } else if (ev.kind == GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START ||
                           ev.kind == GHOSTTY_SEMANTIC_PROMPT_COMMAND_END) {
                    trackPromptAtLocked(ev.screenRow, true);
                }
            }
            pendingPromptEvents_.clear();
        }
        if (searchActive_ && search_ != nullptr) {
            ghostty_search_feed(search_);
            driveSearchLocked(4);
        }
    }
    if (!ptyReply.empty() || titleChanged || !clipWrites.empty()) {
        std::function<void(const std::string&)> writeCb;
        std::function<void(const std::string&)> titleCb;
        std::function<void(const std::string&)> clipCb;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            writeCb = writePtyCallback_;
            titleCb = titleChangedCallback_;
            clipCb = clipboardWriteCallback_;
        }
        if (!ptyReply.empty() && writeCb) {
            writeCb(ptyReply);
        }
        if (titleChanged && titleCb) {
            titleCb(newTitle);
        }
        if (!clipWrites.empty() && clipCb) {
            for (const auto& text : clipWrites) {
                clipCb(text);
            }
        }
    }
}

void GhosttyVtSession::resize(
    int32_t cols,
    int32_t rows,
    uint32_t cellWidthPx,
    uint32_t cellHeightPx) {
    const int32_t safeCols = std::max(1, cols);
    const int32_t safeRows = std::max(1, rows);
    std::string ptyReply;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        cols_ = safeCols;
        rows_ = safeRows;
        if (cellWidthPx > 0) {
            cellWidthPx_ = cellWidthPx;
        }
        if (cellHeightPx > 0) {
            cellHeightPx_ = cellHeightPx;
        }
        if (terminal_ == nullptr) {
            return;
        }
        pendingPtyReply_.clear();
        ghostty_terminal_resize(
            terminal_,
            static_cast<uint16_t>(safeCols),
            static_cast<uint16_t>(safeRows),
            cellWidthPx_,
            cellHeightPx_);
        if (searchActive_ && search_ != nullptr) {
            ghostty_search_feed(search_);
            driveSearchLocked(4);
        }
        if (!pendingPtyReply_.empty()) {
            ptyReply.swap(pendingPtyReply_);
        }
    }
    if (!ptyReply.empty()) {
        std::function<void(const std::string&)> writeCb;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            writeCb = writePtyCallback_;
        }
        if (writeCb) {
            writeCb(ptyReply);
        }
    }
}

void GhosttyVtSession::scrollView(int32_t delta) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || delta == 0) {
        return;
    }
    GhosttyTerminalScrollViewport vp{};
    vp.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA;
    vp.value.delta = static_cast<intptr_t>(delta);
    ghostty_terminal_scroll_viewport(terminal_, vp);
    if (searchActive_ && search_ != nullptr) {
        ghostty_search_feed(search_);
    }
}

void GhosttyVtSession::scrollToTop() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    GhosttyTerminalScrollViewport vp{};
    vp.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP;
    ghostty_terminal_scroll_viewport(terminal_, vp);
    if (searchActive_ && search_ != nullptr) {
        ghostty_search_feed(search_);
    }
}

void GhosttyVtSession::scrollToBottom() {
    resetScroll();
}

void GhosttyVtSession::resetScroll() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    GhosttyTerminalScrollViewport vp{};
    vp.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM;
    ghostty_terminal_scroll_viewport(terminal_, vp);
    if (searchActive_ && search_ != nullptr) {
        ghostty_search_feed(search_);
    }
}

void GhosttyVtSession::scrollToRow(int64_t row) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    GhosttyTerminalScrollViewport vp{};
    vp.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW;
    vp.value.row = static_cast<size_t>(std::max<int64_t>(0, row));
    ghostty_terminal_scroll_viewport(terminal_, vp);
    if (searchActive_ && search_ != nullptr) {
        ghostty_search_feed(search_);
    }
}

void GhosttyVtSession::scrollByPrompt(int32_t delta) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || delta == 0) {
        return;
    }
    GhosttyTerminalScrollViewport vp{};
    vp.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT;
    vp.value.delta_prompt = static_cast<intptr_t>(delta);
    ghostty_terminal_scroll_viewport(terminal_, vp);
    if (searchActive_ && search_ != nullptr) {
        ghostty_search_feed(search_);
    }
}

GhosttyTerminalScrollbar GhosttyVtSession::readScrollbarLocked() const {
    GhosttyTerminalScrollbar bar{};
    if (terminal_ == nullptr) {
        return bar;
    }
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar) != GHOSTTY_SUCCESS) {
        bar.total = static_cast<uint64_t>(rows_);
        bar.len = static_cast<uint64_t>(rows_);
        bar.offset = 0;
    }
    return bar;
}

bool GhosttyVtSession::readModeLocked(GhosttyMode mode) const {
    if (terminal_ == nullptr) {
        return false;
    }
    GhosttyTerminalModeConfig cfg{};
    cfg.mode = mode;
    cfg.value = false;
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_MODE, &cfg) != GHOSTTY_SUCCESS) {
        return false;
    }
    return cfg.value;
}

std::vector<int32_t> GhosttyVtSession::readPromptOffsetsLocked() const {
    std::vector<int32_t> rows;
    if (terminal_ == nullptr || trackedPrompts_.empty()) {
        return rows;
    }
    rows.reserve(trackedPrompts_.size());
    for (GhosttyTrackedGridRef ref : trackedPrompts_) {
        if (ref == nullptr) {
            continue;
        }
        GhosttyPointCoordinate coord{};
        if (ghostty_tracked_grid_ref_point(ref, GHOSTTY_POINT_TAG_SCREEN, &coord) == GHOSTTY_SUCCESS) {
            const int32_t r = static_cast<int32_t>(coord.y);
            if (rows.empty() || rows.back() != r) {
                rows.push_back(r);
            }
        }
    }
    return rows;
}

int32_t GhosttyVtSession::getScrollbackSize() const {
    std::lock_guard<std::mutex> lock(mutex_);
    const GhosttyTerminalScrollbar bar = readScrollbarLocked();
    if (bar.total <= bar.len) {
        return 0;
    }
    return static_cast<int32_t>(bar.total - bar.len);
}

bool GhosttyVtSession::isViewportAtBottom() const {
    std::lock_guard<std::mutex> lock(mutex_);
    const GhosttyTerminalScrollbar bar = readScrollbarLocked();
    if (bar.total <= bar.len) {
        return true;
    }
    return bar.offset + bar.len >= bar.total;
}

ScrollbarState GhosttyVtSession::getScrollbarState() const {
    std::lock_guard<std::mutex> lock(mutex_);
    const GhosttyTerminalScrollbar bar = readScrollbarLocked();
    ScrollbarState state{};
    state.total = bar.total;
    state.offset = bar.offset;
    state.len = bar.len;
    state.atBottom = (bar.total <= bar.len) || (bar.offset + bar.len >= bar.total);
    state.promptRows = readPromptOffsetsLocked();
    return state;
}

std::vector<int32_t> GhosttyVtSession::getPromptOffsets() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return readPromptOffsetsLocked();
}

GridSize GhosttyVtSession::getSize() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return GridSize{cols_, rows_};
}

CursorPos GhosttyVtSession::getCursorPosition() const {
    std::lock_guard<std::mutex> lock(mutex_);
    CursorPos pos{};
    if (terminal_ == nullptr) {
        return pos;
    }
    uint16_t row = 0;
    uint16_t col = 0;
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_CURSOR_X, &col) == GHOSTTY_SUCCESS) {
        pos.col = static_cast<int32_t>(col);
    }
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &row) == GHOSTTY_SUCCESS) {
        pos.row = static_cast<int32_t>(row);
    }
    return pos;
}

bool GhosttyVtSession::isCursorVisible() const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return false;
    }
    bool visible = true;
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_CURSOR_VISIBLE, &visible) != GHOSTTY_SUCCESS) {
        return true;
    }
    return visible;
}

std::string GhosttyVtSession::getTitle() const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return {};
    }
    GhosttyString titleStr{};
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_TITLE, &titleStr) != GHOSTTY_SUCCESS ||
        titleStr.ptr == nullptr || titleStr.len == 0) {
        return {};
    }
    return std::string(reinterpret_cast<const char*>(titleStr.ptr), titleStr.len);
}

NativeModesSnapshot GhosttyVtSession::getNativeModes() const {
    std::lock_guard<std::mutex> lock(mutex_);
    NativeModesSnapshot snap{};
    if (terminal_ == nullptr) {
        return snap;
    }
    snap.applicationCursorKeysMode = readModeLocked(GHOSTTY_MODE_CURSOR_KEYS);
    snap.bracketedPasteMode = readModeLocked(GHOSTTY_MODE_BRACKETED_PASTE);
    snap.focusEvents = readModeLocked(GHOSTTY_MODE_FOCUS_EVENT);
    snap.altScreen =
        readModeLocked(GHOSTTY_MODE_ALT_SCREEN_LEGACY) ||
        readModeLocked(GHOSTTY_MODE_ALT_SCREEN) ||
        readModeLocked(GHOSTTY_MODE_ALT_SCREEN_SAVE_CURSOR_CLEAR_ENTER);
    if (readModeLocked(GHOSTTY_MODE_MOUSE_EVENT_ANY)) {
        snap.mouseTrackingMode = "any";
    } else if (readModeLocked(GHOSTTY_MODE_MOUSE_EVENT_BUTTON)) {
        snap.mouseTrackingMode = "drag";
    } else if (readModeLocked(GHOSTTY_MODE_MOUSE_EVENT_NORMAL)) {
        snap.mouseTrackingMode = "vt200";
    } else if (readModeLocked(GHOSTTY_MODE_MOUSE_EVENT_X10)) {
        snap.mouseTrackingMode = "x10";
    }
    GhosttyKittyKeyFlags kittyFlags = 0;
    if (ghostty_terminal_get(
            terminal_,
            GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS,
            &kittyFlags) == GHOSTTY_SUCCESS) {
        snap.kittyKeyboardFlags = static_cast<int32_t>(kittyFlags);
    }
    bool modifyOtherKeys2 = false;
    if (ghostty_terminal_get(
            terminal_,
            GHOSTTY_TERMINAL_DATA_MODIFY_OTHER_KEYS_STATE_2,
            &modifyOtherKeys2) == GHOSTTY_SUCCESS && modifyOtherKeys2) {
        snap.modifyOtherKeys = 2;
    }
    return snap;
}

std::string GhosttyVtSession::formatSelectionOrScreenLocked(
    const GhosttySelection* selection,
    bool html,
    bool unwrap,
    bool trim) const {
    if (terminal_ == nullptr) {
        return {};
    }
    GhosttyFormatter formatter = nullptr;
    if (ghostty_formatter_terminal_new(nullptr, &formatter, terminal_) != GHOSTTY_SUCCESS ||
        formatter == nullptr) {
        return {};
    }
    const GhosttyFormatterFormat emit =
        html ? GHOSTTY_FORMATTER_FORMAT_HTML : GHOSTTY_FORMATTER_FORMAT_PLAIN;
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EMIT, &emit);
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap);
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_TRIM, &trim);
    if (selection != nullptr) {
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, selection);
    }
    uint8_t* ptr = nullptr;
    size_t len = 0;
    std::string result;
    if (ghostty_formatter_format_alloc(formatter, nullptr, &ptr, &len) == GHOSTTY_SUCCESS) {
        if (ptr != nullptr && len > 0) {
            result.assign(reinterpret_cast<const char*>(ptr), len);
        }
        if (ptr != nullptr) {
            ghostty_free(nullptr, ptr, len);
        }
    }
    ghostty_formatter_free(formatter);
    return result;
}

std::string GhosttyVtSession::getScreenContent() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return formatSelectionOrScreenLocked(nullptr, false, false, true);
}

std::string GhosttyVtSession::exportFormattedText(
    bool html,
    ExportScope scope,
    bool unwrap,
    bool trim) const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return {};
    }
    if (scope == ExportScope::Selection) {
        if (!selectionActive_) {
            return {};
        }
        GhosttySelection sel{};
        if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_SELECTION, &sel) != GHOSTTY_SUCCESS) {
            return {};
        }
        return formatSelectionOrScreenLocked(&sel, html, unwrap, trim);
    }
    if (scope == ExportScope::Viewport) {
        GhosttySelection vpSel{};
        vpSel.rectangle = false;
        if (!makeViewportGridRefLocked(0, 0, &vpSel.start) ||
            !makeViewportGridRefLocked(std::max(0, cols_ - 1), std::max(0, rows_ - 1), &vpSel.end)) {
            return formatSelectionOrScreenLocked(nullptr, html, unwrap, trim);
        }
        return formatSelectionOrScreenLocked(&vpSel, html, unwrap, trim);
    }
    return formatSelectionOrScreenLocked(nullptr, html, unwrap, trim);
}

std::string GhosttyVtSession::copyLastOutput() const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return {};
    }
    GhosttyGridRef ref{};
    bool hasRef = false;
    if (trackedLastOutputRef_ != nullptr &&
        ghostty_tracked_grid_ref_snapshot(trackedLastOutputRef_, &ref) == GHOSTTY_SUCCESS) {
        hasRef = true;
    } else if (!trackedPrompts_.empty()) {
        GhosttyPointCoordinate coord{};
        if (ghostty_tracked_grid_ref_point(
                trackedPrompts_.back(),
                GHOSTTY_POINT_TAG_SCREEN,
                &coord) == GHOSTTY_SUCCESS) {
            GhosttyPoint nextPt{};
            nextPt.tag = GHOSTTY_POINT_TAG_SCREEN;
            nextPt.value.coordinate.x = 0;
            nextPt.value.coordinate.y = coord.y + 1;
            hasRef = (ghostty_terminal_grid_ref(terminal_, nextPt, &ref) == GHOSTTY_SUCCESS);
        }
    }
    if (!hasRef) {
        return {};
    }
    GhosttySelection sel{};
    if (ghostty_terminal_select_output(terminal_, &ref, &sel) != GHOSTTY_SUCCESS) {
        return {};
    }
    return formatSelectionOrScreenLocked(&sel, false, true, true);
}

std::string GhosttyVtSession::getHyperlinkAt(int32_t viewportRow, int32_t viewportCol) const {
    std::lock_guard<std::mutex> lock(mutex_);
    GhosttyGridRef ref{};
    if (!makeViewportGridRefLocked(viewportCol, viewportRow, &ref)) {
        return {};
    }
    size_t len = 0;
    const GhosttyResult probe = ghostty_grid_ref_hyperlink_uri(&ref, nullptr, 0, &len);
    if (probe != GHOSTTY_OUT_OF_SPACE || len == 0) {
        return {};
    }
    std::string uri(len, '\0');
    size_t written = 0;
    if (ghostty_grid_ref_hyperlink_uri(
            &ref,
            reinterpret_cast<uint8_t*>(uri.data()),
            uri.size(),
            &written) != GHOSTTY_SUCCESS) {
        return {};
    }
    uri.resize(written);
    return uri;
}

std::string GhosttyVtSession::encodeKeyEvent(
    GhosttyKeyAction action,
    GhosttyKey key,
    GhosttyMods mods,
    const std::string& utf8,
    bool composing) const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || keyEncoder_ == nullptr) {
        return {};
    }
    if (ghostty_key_encoder_set_from_terminal(keyEncoder_, terminal_) != GHOSTTY_SUCCESS) {
        return {};
    }
    GhosttyKeyEvent event = nullptr;
    if (ghostty_key_event_new(nullptr, &event) != GHOSTTY_SUCCESS || event == nullptr) {
        return {};
    }
    ghostty_key_event_set_action(event, action);
    ghostty_key_event_set_key(event, key);
    ghostty_key_event_set_mods(event, mods);
    ghostty_key_event_set_composing(event, composing);
    if (!utf8.empty()) {
        GhosttyString text{};
        text.ptr = reinterpret_cast<const uint8_t*>(utf8.data());
        text.len = utf8.size();
        ghostty_key_event_set_utf8(event, text);
    }

    uint8_t stackBuf[128];
    size_t written = 0;
    std::string encoded;
    GhosttyResult res = ghostty_key_encoder_encode(keyEncoder_, event, stackBuf, sizeof(stackBuf), &written);
    if (res == GHOSTTY_SUCCESS && written > 0) {
        encoded.assign(reinterpret_cast<const char*>(stackBuf), written);
    } else if (res == GHOSTTY_OUT_OF_SPACE && written > 0) {
        encoded.resize(written);
        size_t actual = 0;
        if (ghostty_key_encoder_encode(
                keyEncoder_,
                event,
                reinterpret_cast<uint8_t*>(encoded.data()),
                encoded.size(),
                &actual) == GHOSTTY_SUCCESS) {
            encoded.resize(actual);
        } else {
            encoded.clear();
        }
    }
    ghostty_key_event_free(event);
    return encoded;
}

std::string GhosttyVtSession::encodeMouseEvent(
    GhosttyMouseAction action,
    GhosttyMouseButton button,
    GhosttyMods mods,
    float xPx,
    float yPx,
    bool anyButtonPressed,
    uint32_t screenWidthPx,
    uint32_t screenHeightPx,
    uint32_t cellWidthPx,
    uint32_t cellHeightPx) const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || mouseEncoder_ == nullptr) {
        return {};
    }
    if (ghostty_mouse_encoder_set_from_terminal(mouseEncoder_, terminal_) != GHOSTTY_SUCCESS) {
        return {};
    }
    GhosttyMouseEncoderSize size = GHOSTTY_INIT_SIZED(GhosttyMouseEncoderSize);
    size.screen_width = std::max(1u, screenWidthPx);
    size.screen_height = std::max(1u, screenHeightPx);
    size.cell_width = std::max(1u, cellWidthPx);
    size.cell_height = std::max(1u, cellHeightPx);
    ghostty_mouse_encoder_set(mouseEncoder_, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size);
    ghostty_mouse_encoder_set(
        mouseEncoder_,
        GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED,
        &anyButtonPressed);

    GhosttyMouseEvent event = nullptr;
    if (ghostty_mouse_event_new(nullptr, &event) != GHOSTTY_SUCCESS || event == nullptr) {
        return {};
    }
    ghostty_mouse_event_set_action(event, action);
    if (button == GHOSTTY_MOUSE_BUTTON_UNKNOWN) {
        ghostty_mouse_event_clear_button(event);
    } else {
        ghostty_mouse_event_set_button(event, button);
    }
    ghostty_mouse_event_set_mods(event, mods);
    GhosttyMousePosition pos{std::max(0.0f, xPx), std::max(0.0f, yPx)};
    ghostty_mouse_event_set_position(event, pos);

    uint8_t stackBuf[128];
    size_t written = 0;
    std::string encoded;
    if (ghostty_mouse_encoder_encode(
            mouseEncoder_,
            event,
            stackBuf,
            sizeof(stackBuf),
            &written) == GHOSTTY_SUCCESS && written > 0) {
        encoded.assign(reinterpret_cast<const char*>(stackBuf), written);
    }
    ghostty_mouse_event_free(event);
    return encoded;
}

bool GhosttyVtSession::makeViewportGridRefLocked(
    int32_t col,
    int32_t row,
    GhosttyGridRef* outRef) const {
    if (terminal_ == nullptr || outRef == nullptr || cols_ <= 0 || rows_ <= 0) {
        return false;
    }
    GhosttyPoint pt{};
    pt.tag = GHOSTTY_POINT_TAG_VIEWPORT;
    pt.value.coordinate.x = static_cast<uint16_t>(std::clamp(col, 0, cols_ - 1));
    pt.value.coordinate.y = static_cast<uint32_t>(std::clamp(row, 0, rows_ - 1));
    return ghostty_terminal_grid_ref(terminal_, pt, outRef) == GHOSTTY_SUCCESS;
}

void GhosttyVtSession::clearTrackedSelectionLocked() {
    if (selStartTracked_ != nullptr) {
        ghostty_tracked_grid_ref_free(selStartTracked_);
        selStartTracked_ = nullptr;
    }
    if (selEndTracked_ != nullptr) {
        ghostty_tracked_grid_ref_free(selEndTracked_);
        selEndTracked_ = nullptr;
    }
    selectionActive_ = false;
    selIsRectangle_ = false;
}

void GhosttyVtSession::updateTrackedEndpointsFromSelectionLocked(const GhosttySelection& sel) {
    if (terminal_ == nullptr) {
        return;
    }
    GhosttyPointCoordinate startCoord{};
    GhosttyPointCoordinate endCoord{};
    if (ghostty_terminal_point_from_grid_ref(
            terminal_, &sel.start, GHOSTTY_POINT_TAG_SCREEN, &startCoord) != GHOSTTY_SUCCESS ||
        ghostty_terminal_point_from_grid_ref(
            terminal_, &sel.end, GHOSTTY_POINT_TAG_SCREEN, &endCoord) != GHOSTTY_SUCCESS) {
        return;
    }
    GhosttyPoint startPt{};
    startPt.tag = GHOSTTY_POINT_TAG_SCREEN;
    startPt.value.coordinate = startCoord;
    GhosttyPoint endPt{};
    endPt.tag = GHOSTTY_POINT_TAG_SCREEN;
    endPt.value.coordinate = endCoord;

    if (selStartTracked_ == nullptr) {
        ghostty_terminal_grid_ref_track(terminal_, startPt, &selStartTracked_);
    } else if (ghostty_tracked_grid_ref_set(selStartTracked_, terminal_, startPt) != GHOSTTY_SUCCESS) {
        ghostty_tracked_grid_ref_free(selStartTracked_);
        selStartTracked_ = nullptr;
        ghostty_terminal_grid_ref_track(terminal_, startPt, &selStartTracked_);
    }

    if (selEndTracked_ == nullptr) {
        ghostty_terminal_grid_ref_track(terminal_, endPt, &selEndTracked_);
    } else if (ghostty_tracked_grid_ref_set(selEndTracked_, terminal_, endPt) != GHOSTTY_SUCCESS) {
        ghostty_tracked_grid_ref_free(selEndTracked_);
        selEndTracked_ = nullptr;
        ghostty_terminal_grid_ref_track(terminal_, endPt, &selEndTracked_);
    }

    selIsRectangle_ = sel.rectangle;
    selectionActive_ = (selStartTracked_ != nullptr && selEndTracked_ != nullptr);
    if (selectionActive_) {
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SELECTION, &sel);
    }
}

void GhosttyVtSession::applyTrackedSelectionLocked() {
    if (terminal_ == nullptr) {
        return;
    }
    if (!selectionActive_ || selStartTracked_ == nullptr || selEndTracked_ == nullptr) {
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SELECTION, nullptr);
        return;
    }
    GhosttySelection sel{};
    sel.rectangle = selIsRectangle_;
    if (ghostty_tracked_grid_ref_snapshot(selStartTracked_, &sel.start) == GHOSTTY_SUCCESS &&
        ghostty_tracked_grid_ref_snapshot(selEndTracked_, &sel.end) == GHOSTTY_SUCCESS) {
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SELECTION, &sel);
    } else {
        clearTrackedSelectionLocked();
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SELECTION, nullptr);
    }
}

void GhosttyVtSession::startSelection(int32_t row, int32_t col) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    GhosttySelection sel{};
    sel.rectangle = false;
    if (!makeViewportGridRefLocked(col, row, &sel.start)) {
        return;
    }
    sel.end = sel.start;
    updateTrackedEndpointsFromSelectionLocked(sel);
}

void GhosttyVtSession::updateSelection(int32_t row, int32_t col) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || !selectionActive_ || selStartTracked_ == nullptr) {
        return;
    }
    GhosttyGridRef endRef{};
    if (!makeViewportGridRefLocked(col, row, &endRef)) {
        return;
    }
    GhosttyPointCoordinate endCoord{};
    if (ghostty_terminal_point_from_grid_ref(
            terminal_, &endRef, GHOSTTY_POINT_TAG_SCREEN, &endCoord) != GHOSTTY_SUCCESS) {
        return;
    }
    GhosttyPoint endPt{};
    endPt.tag = GHOSTTY_POINT_TAG_SCREEN;
    endPt.value.coordinate = endCoord;
    if (selEndTracked_ == nullptr) {
        ghostty_terminal_grid_ref_track(terminal_, endPt, &selEndTracked_);
    } else {
        ghostty_tracked_grid_ref_set(selEndTracked_, terminal_, endPt);
    }
    applyTrackedSelectionLocked();
}

void GhosttyVtSession::selectAll() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return;
    }
    GhosttySelection sel{};
    if (ghostty_terminal_select_all(terminal_, &sel) == GHOSTTY_SUCCESS) {
        updateTrackedEndpointsFromSelectionLocked(sel);
    }
}

bool GhosttyVtSession::selectWordAt(int32_t col, int32_t row) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return false;
    }
    GhosttyGridRef ref{};
    if (!makeViewportGridRefLocked(col, row, &ref)) {
        return false;
    }
    GhosttyTerminalSelectWordOptions opts = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectWordOptions);
    opts.ref = ref;
    GhosttySelection sel{};
    if (ghostty_terminal_select_word(terminal_, &opts, &sel) != GHOSTTY_SUCCESS) {
        return false;
    }
    updateTrackedEndpointsFromSelectionLocked(sel);
    return selectionActive_;
}

bool GhosttyVtSession::selectLineAt(int32_t col, int32_t row) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return false;
    }
    GhosttyGridRef ref{};
    if (!makeViewportGridRefLocked(col, row, &ref)) {
        return false;
    }
    GhosttyTerminalSelectLineOptions opts = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectLineOptions);
    opts.ref = ref;
    opts.semantic_prompt_boundary = true;
    GhosttySelection sel{};
    if (ghostty_terminal_select_line(terminal_, &opts, &sel) != GHOSTTY_SUCCESS) {
        return false;
    }
    updateTrackedEndpointsFromSelectionLocked(sel);
    return selectionActive_;
}

bool GhosttyVtSession::selectOutputAt(int32_t col, int32_t row) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return false;
    }
    GhosttyGridRef ref{};
    if (!makeViewportGridRefLocked(col, row, &ref)) {
        return false;
    }
    GhosttySelection sel{};
    if (ghostty_terminal_select_output(terminal_, &ref, &sel) != GHOSTTY_SUCCESS) {
        return false;
    }
    updateTrackedEndpointsFromSelectionLocked(sel);
    return selectionActive_;
}

void GhosttyVtSession::adjustSelectionHandle(bool isStart, int32_t col, int32_t row) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || !selectionActive_) {
        return;
    }
    GhosttyGridRef ref{};
    if (!makeViewportGridRefLocked(col, row, &ref)) {
        return;
    }
    GhosttyPointCoordinate coord{};
    if (ghostty_terminal_point_from_grid_ref(
            terminal_, &ref, GHOSTTY_POINT_TAG_SCREEN, &coord) != GHOSTTY_SUCCESS) {
        return;
    }
    GhosttyPoint pt{};
    pt.tag = GHOSTTY_POINT_TAG_SCREEN;
    pt.value.coordinate = coord;

    GhosttyTrackedGridRef& target = isStart ? selStartTracked_ : selEndTracked_;
    if (target == nullptr) {
        ghostty_terminal_grid_ref_track(terminal_, pt, &target);
    } else {
        ghostty_tracked_grid_ref_set(target, terminal_, pt);
    }
    applyTrackedSelectionLocked();
}

void GhosttyVtSession::clearSelection() {
    std::lock_guard<std::mutex> lock(mutex_);
    clearTrackedSelectionLocked();
    if (selectionGesture_ != nullptr && terminal_ != nullptr) {
        ghostty_selection_gesture_reset(selectionGesture_, terminal_);
    }
    if (terminal_ != nullptr) {
        ghostty_terminal_set(terminal_, GHOSTTY_TERMINAL_OPT_SELECTION, nullptr);
    }
}

bool GhosttyVtSession::hasSelection() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return selectionActive_;
}

std::string GhosttyVtSession::getSelectedTextLocked() const {
    if (!selectionActive_ || terminal_ == nullptr) {
        return {};
    }
    GhosttySelection sel{};
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_SELECTION, &sel) != GHOSTTY_SUCCESS) {
        return {};
    }
    return formatSelectionOrScreenLocked(&sel, false, true, true);
}

std::string GhosttyVtSession::getSelectedText() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return getSelectedTextLocked();
}

SelectionState GhosttyVtSession::getSelectionState(float cellWidthPx, float cellHeightPx) const {
    std::lock_guard<std::mutex> lock(mutex_);
    SelectionState st{};
    st.rowHeight = cellHeightPx;
    if (!selectionActive_ || terminal_ == nullptr) {
        return st;
    }
    GhosttySelection rawSel{};
    if (ghostty_terminal_get(terminal_, GHOSTTY_TERMINAL_DATA_SELECTION, &rawSel) != GHOSTTY_SUCCESS) {
        return st;
    }
    GhosttySelection ordered{};
    if (ghostty_terminal_selection_ordered(
            terminal_,
            &rawSel,
            GHOSTTY_SELECTION_ORDER_FORWARD,
            &ordered) != GHOSTTY_SUCCESS) {
        ordered = rawSel;
    }
    const std::string text = formatSelectionOrScreenLocked(&ordered, false, true, true);
    st.active = true;
    st.textLength = static_cast<int32_t>(text.size());

    const GhosttyTerminalScrollbar bar = readScrollbarLocked();
    const int64_t vpTop = static_cast<int64_t>(bar.offset);
    const int64_t vpBottom = vpTop + static_cast<int64_t>(rows_) - 1;

    GhosttyPointCoordinate startCoord{};
    if (ghostty_terminal_point_from_grid_ref(
            terminal_, &ordered.start, GHOSTTY_POINT_TAG_VIEWPORT, &startCoord) == GHOSTTY_SUCCESS) {
        st.startX = static_cast<float>(startCoord.x) * cellWidthPx;
        st.startY = static_cast<float>(startCoord.y) * cellHeightPx;
    } else if (ghostty_terminal_point_from_grid_ref(
            terminal_, &ordered.start, GHOSTTY_POINT_TAG_SCREEN, &startCoord) == GHOSTTY_SUCCESS) {
        const int64_t relY = static_cast<int64_t>(startCoord.y) - vpTop;
        st.startX = static_cast<float>(startCoord.x) * cellWidthPx;
        st.startY = static_cast<float>(std::clamp<int64_t>(relY, -1, rows_)) * cellHeightPx;
    }

    GhosttyPointCoordinate endCoord{};
    if (ghostty_terminal_point_from_grid_ref(
            terminal_, &ordered.end, GHOSTTY_POINT_TAG_VIEWPORT, &endCoord) == GHOSTTY_SUCCESS) {
        st.endX = static_cast<float>(endCoord.x + 1) * cellWidthPx;
        st.endY = static_cast<float>(endCoord.y + 1) * cellHeightPx;
    } else if (ghostty_terminal_point_from_grid_ref(
            terminal_, &ordered.end, GHOSTTY_POINT_TAG_SCREEN, &endCoord) == GHOSTTY_SUCCESS) {
        const int64_t relY = (static_cast<int64_t>(endCoord.y) > vpBottom)
            ? static_cast<int64_t>(rows_)
            : static_cast<int64_t>(endCoord.y) - vpTop;
        st.endX = static_cast<float>(endCoord.x + 1) * cellWidthPx;
        st.endY = static_cast<float>(std::clamp<int64_t>(relY + 1, 0, rows_ + 1)) * cellHeightPx;
    }
    return st;
}

bool GhosttyVtSession::setSearchNeedleLocked(const std::string& query) {
    if (terminal_ == nullptr || search_ == nullptr) {
        return false;
    }
    if (query.empty()) {
        searchQuery_.clear();
        searchNeedsTick_ = false;
        ghostty_search_set(search_, GHOSTTY_SEARCH_OPT_NEEDLE, nullptr);
        return true;
    }
    const bool same = AsciiCaseInsensitiveEqual(searchQuery_, query);
    searchQuery_ = query;
    GhosttyString needle{};
    needle.ptr = reinterpret_cast<const uint8_t*>(searchQuery_.data());
    needle.len = searchQuery_.size();
    const GhosttyResult res = ghostty_search_set(search_, GHOSTTY_SEARCH_OPT_NEEDLE, &needle);
    if (res != GHOSTTY_SUCCESS) {
        return false;
    }
    if (!same) {
        searchNeedsTick_ = true;
    }
    return true;
}

void GhosttyVtSession::driveSearchLocked(int maxTicks) {
    if (search_ == nullptr || searchQuery_.empty()) {
        searchNeedsTick_ = false;
        return;
    }
    GhosttySearchStatus status = GHOSTTY_SEARCH_STATUS_COMPLETE;
    ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_STATUS, &status);
    for (int i = 0; i < maxTicks; ++i) {
        if (status == GHOSTTY_SEARCH_STATUS_FEED_REQUIRED) {
            ghostty_search_feed(search_);
        }
        if (ghostty_search_tick(search_, &status) != GHOSTTY_SUCCESS) {
            break;
        }
        if (status == GHOSTTY_SEARCH_STATUS_COMPLETE) {
            break;
        }
    }
    searchNeedsTick_ = (status != GHOSTTY_SEARCH_STATUS_COMPLETE);
}

void GhosttyVtSession::startSearch(const std::string& query) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (search_ == nullptr) {
        return;
    }
    searchActive_ = true;
    if (!setSearchNeedleLocked(query)) {
        return;
    }
    if (!searchQuery_.empty()) {
        ghostty_search_feed(search_);
        driveSearchLocked(64);
        size_t total = 0;
        if (ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total) == GHOSTTY_SUCCESS &&
            total > 0) {
            size_t selIdx = 0;
            if (ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &selIdx) != GHOSTTY_SUCCESS) {
                ghostty_search_select_next(search_);
            }
        }
    }
}

void GhosttyVtSession::searchSelection() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (search_ == nullptr) {
        return;
    }
    const std::string text = getSelectedTextLocked();
    if (text.empty()) {
        return;
    }
    searchActive_ = true;
    if (!setSearchNeedleLocked(text)) {
        return;
    }
    ghostty_search_feed(search_);
    driveSearchLocked(64);
    size_t total = 0;
    if (ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total) == GHOSTTY_SUCCESS &&
        total > 0) {
        ghostty_search_select_next(search_);
    }
}

void GhosttyVtSession::updateSearch(const std::string& query) {
    startSearch(query);
}

bool GhosttyVtSession::navigateSearch(bool next) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (search_ == nullptr || !searchActive_ || searchQuery_.empty()) {
        return false;
    }
    const GhosttyResult res = next
        ? ghostty_search_select_next(search_)
        : ghostty_search_select_prev(search_);
    if (res == GHOSTTY_SUCCESS) {
        ghostty_search_feed(search_);
        return true;
    }
    return false;
}

void GhosttyVtSession::endSearch() {
    std::lock_guard<std::mutex> lock(mutex_);
    searchActive_ = false;
    searchNeedsTick_ = false;
    searchQuery_.clear();
    if (search_ != nullptr) {
        ghostty_search_set(search_, GHOSTTY_SEARCH_OPT_NEEDLE, nullptr);
    }
}

SearchStatus GhosttyVtSession::getSearchStatus() const {
    std::lock_guard<std::mutex> lock(mutex_);
    SearchStatus st{};
    st.active = searchActive_;
    st.query = searchQuery_;
    if (search_ == nullptr || !searchActive_) {
        return st;
    }
    size_t total = 0;
    if (ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total) == GHOSTTY_SUCCESS) {
        st.total = static_cast<int32_t>(total);
    }
    size_t selected = 0;
    if (ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &selected) == GHOSTTY_SUCCESS) {
        st.selected = static_cast<int32_t>(selected);
    }
    return st;
}

bool GhosttyVtSession::isSearchActive() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return searchActive_;
}

bool GhosttyVtSession::tickSearch(int maxTicks) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!searchActive_ || !searchNeedsTick_ || search_ == nullptr) {
        return false;
    }
    driveSearchLocked(maxTicks);
    return searchNeedsTick_;
}

std::vector<RendererSearchMatch> GhosttyVtSession::getViewportSearchMatches() const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<RendererSearchMatch> out;
    if (!searchActive_ || search_ == nullptr || terminal_ == nullptr || searchQuery_.empty()) {
        return out;
    }
    GhosttySelectionBuffer probe{};
    const GhosttyResult probeRes =
        ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &probe);
    if (probeRes != GHOSTTY_OUT_OF_SPACE || probe.len == 0) {
        return out;
    }
    std::vector<GhosttySelection> raw(probe.len);
    GhosttySelectionBuffer buf{raw.data(), raw.size(), 0};
    if (ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &buf) != GHOSTTY_SUCCESS ||
        buf.len == 0) {
        return out;
    }

    GhosttySelection selectedMatch{};
    const bool hasSelected =
        ghostty_search_get(search_, GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &selectedMatch) == GHOSTTY_SUCCESS;

    const GhosttyTerminalScrollbar bar = readScrollbarLocked();
    const int64_t vpTop = static_cast<int64_t>(bar.offset);
    const int64_t vpBottom = vpTop + static_cast<int64_t>(rows_) - 1;

    out.reserve(buf.len);
    for (size_t i = 0; i < buf.len; ++i) {
        GhosttySelection ordered{};
        if (ghostty_terminal_selection_ordered(
                terminal_, &raw[i], GHOSTTY_SELECTION_ORDER_FORWARD, &ordered) != GHOSTTY_SUCCESS) {
            continue;
        }
        GhosttyPointCoordinate startScreen{};
        GhosttyPointCoordinate endScreen{};
        if (ghostty_terminal_point_from_grid_ref(
                terminal_, &ordered.start, GHOSTTY_POINT_TAG_SCREEN, &startScreen) != GHOSTTY_SUCCESS ||
            ghostty_terminal_point_from_grid_ref(
                terminal_, &ordered.end, GHOSTTY_POINT_TAG_SCREEN, &endScreen) != GHOSTTY_SUCCESS) {
            continue;
        }
        const int64_t r0 = static_cast<int64_t>(startScreen.y);
        const int64_t r1 = static_cast<int64_t>(endScreen.y);
        if (r1 < vpTop || r0 > vpBottom) {
            continue;
        }
        RendererSearchMatch match{};
        match.startRow = (r0 < vpTop) ? 0 : static_cast<int32_t>(r0 - vpTop);
        match.startCol = (r0 < vpTop) ? 0 : static_cast<int32_t>(startScreen.x);
        match.endRow = (r1 > vpBottom) ? (rows_ - 1) : static_cast<int32_t>(r1 - vpTop);
        match.endCol = (r1 > vpBottom) ? (cols_ - 1) : static_cast<int32_t>(endScreen.x);
        if (hasSelected) {
            bool eq = false;
            if (ghostty_terminal_selection_equal(terminal_, &raw[i], &selectedMatch, &eq) == GHOSTTY_SUCCESS && eq) {
                match.selected = true;
            }
        }
        out.push_back(match);
    }
    return out;
}

int32_t GhosttyVtSession::compress(bool full) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr) {
        return static_cast<int32_t>(GHOSTTY_TERMINAL_COMPRESSION_RESULT_UNSUPPORTED);
    }
    GhosttyTerminalCompressionResult result = GHOSTTY_TERMINAL_COMPRESSION_RESULT_UNSUPPORTED;
    const GhosttyTerminalCompressionMode mode = full
        ? GHOSTTY_TERMINAL_COMPRESSION_MODE_FULL
        : GHOSTTY_TERMINAL_COMPRESSION_MODE_INCREMENTAL;
    if (ghostty_terminal_compress(terminal_, mode, &result) != GHOSTTY_SUCCESS) {
        return static_cast<int32_t>(GHOSTTY_TERMINAL_COMPRESSION_RESULT_UNSUPPORTED);
    }
    return static_cast<int32_t>(result);
}

bool GhosttyVtSession::syncRenderState() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || renderState_ == nullptr) {
        return false;
    }
    return ghostty_render_state_update(renderState_, terminal_) == GHOSTTY_SUCCESS;
}

bool GhosttyVtSession::withRenderState(
    bool syncFirst,
    const std::function<void(GhosttyRenderState)>& fn) {
    if (!fn) {
        return false;
    }
    std::lock_guard<std::mutex> lock(mutex_);
    if (terminal_ == nullptr || renderState_ == nullptr) {
        return false;
    }
    if (syncFirst) {
        if (ghostty_render_state_update(renderState_, terminal_) != GHOSTTY_SUCCESS) {
            return false;
        }
    }
    fn(renderState_);
    return true;
}

}  // namespace podpilot::ghostty
