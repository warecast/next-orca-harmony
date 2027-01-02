// SPDX-License-Identifier: Apache-2.0
// Copyright (c) PodPilot Contributors. All rights reserved.

#include "native_drawing_dirty_renderer.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <unistd.h>

#include <hilog/log.h>
#include <native_buffer/buffer_common.h>
#include <native_drawing/drawing_register_font.h>
#include <native_drawing/drawing_text_blob.h>

#include <ghostty/vt/screen.h>

#undef LOG_TAG
#define LOG_TAG "PodPilotDirtyRenderer"

namespace podpilot::ghostty {

namespace {

constexpr uint64_t kWindowBufferUsage = NATIVEBUFFER_USAGE_CPU_WRITE;
constexpr size_t kMaxGlyphCacheEntries = 4096;
constexpr size_t kGlyphCacheHighWater = 3072;
constexpr size_t kGlyphCacheTarget = 2048;
constexpr uint64_t kGlyphCacheIdleFrames = 120;
constexpr uint8_t kFaintAlpha = 140;  // ~55% opacity toward background.

bool IsBoxOrBlockCodepoint(uint32_t cp) {
    return cp >= 0x2500u && cp <= 0x259Fu;
}

bool SameColorConfig(const RendererColorConfig& a, const RendererColorConfig& b) {
    return a.bgArgb == b.bgArgb &&
           a.fgArgb == b.fgArgb &&
           a.selectionBgArgb == b.selectionBgArgb &&
           a.selectionFgArgb == b.selectionFgArgb &&
           a.searchMatchBgArgb == b.searchMatchBgArgb &&
           a.searchSelectedBgArgb == b.searchSelectedBgArgb &&
           a.searchSelectedFgArgb == b.searchSelectedFgArgb;
}

bool SameSelectionRange(const RendererSelectionRange& a, const RendererSelectionRange& b) {
    return a.active == b.active &&
           a.startRow == b.startRow &&
           a.startCol == b.startCol &&
           a.endRow == b.endRow &&
           a.endCol == b.endCol;
}

bool SameRgb(const GhosttyColorRgb& a, const GhosttyColorRgb& b) {
    return a.r == b.r && a.g == b.g && a.b == b.b;
}

bool IsBlankUtf8(const std::string& s) {
    return s.empty() || (s.size() == 1 && s[0] == ' ');
}

bool IsPrintableAsciiCell(const std::string& utf8) {
    return utf8.size() == 1 &&
           static_cast<unsigned char>(utf8[0]) >= 0x20 &&
           static_cast<unsigned char>(utf8[0]) <= 0x7E;
}

enum class BoxLineKind : uint8_t {
    None,
    Light,
    Heavy,
    Double,
};

struct BoxEdges {
    BoxLineKind up = BoxLineKind::None;
    BoxLineKind right = BoxLineKind::None;
    BoxLineKind down = BoxLineKind::None;
    BoxLineKind left = BoxLineKind::None;
};

BoxEdges LookupBoxEdges(uint32_t cp) {
    using K = BoxLineKind;
    switch (cp) {
        case 0x2500: return {K::None, K::Light, K::None, K::Light};
        case 0x2501: return {K::None, K::Heavy, K::None, K::Heavy};
        case 0x2502: return {K::Light, K::None, K::Light, K::None};
        case 0x2503: return {K::Heavy, K::None, K::Heavy, K::None};
        case 0x250C: return {K::None, K::Light, K::Light, K::None};
        case 0x250F: return {K::None, K::Heavy, K::Heavy, K::None};
        case 0x2510: return {K::None, K::None, K::Light, K::Light};
        case 0x2513: return {K::None, K::None, K::Heavy, K::Heavy};
        case 0x2514: return {K::Light, K::Light, K::None, K::None};
        case 0x2517: return {K::Heavy, K::Heavy, K::None, K::None};
        case 0x2518: return {K::Light, K::None, K::None, K::Light};
        case 0x251B: return {K::Heavy, K::None, K::None, K::Heavy};
        case 0x251C: return {K::Light, K::Light, K::Light, K::None};
        case 0x2523: return {K::Heavy, K::Heavy, K::Heavy, K::None};
        case 0x2524: return {K::Light, K::None, K::Light, K::Light};
        case 0x252B: return {K::Heavy, K::None, K::Heavy, K::Heavy};
        case 0x252C: return {K::None, K::Light, K::Light, K::Light};
        case 0x2533: return {K::None, K::Heavy, K::Heavy, K::Heavy};
        case 0x2534: return {K::Light, K::Light, K::None, K::Light};
        case 0x253B: return {K::Heavy, K::Heavy, K::None, K::Heavy};
        case 0x253C: return {K::Light, K::Light, K::Light, K::Light};
        case 0x254B: return {K::Heavy, K::Heavy, K::Heavy, K::Heavy};
        case 0x2550: return {K::None, K::Double, K::None, K::Double};
        case 0x2551: return {K::Double, K::None, K::Double, K::None};
        case 0x2554: return {K::None, K::Double, K::Double, K::None};
        case 0x2557: return {K::None, K::None, K::Double, K::Double};
        case 0x255A: return {K::Double, K::Double, K::None, K::None};
        case 0x255D: return {K::Double, K::None, K::None, K::Double};
        case 0x2560: return {K::Double, K::Double, K::Double, K::None};
        case 0x2563: return {K::Double, K::None, K::Double, K::Double};
        case 0x2566: return {K::None, K::Double, K::Double, K::Double};
        case 0x2569: return {K::Double, K::Double, K::None, K::Double};
        case 0x256C: return {K::Double, K::Double, K::Double, K::Double};
        case 0x256D: return {K::None, K::Light, K::Light, K::None};
        case 0x256E: return {K::None, K::None, K::Light, K::Light};
        case 0x256F: return {K::Light, K::None, K::None, K::Light};
        case 0x2570: return {K::Light, K::Light, K::None, K::None};
        case 0x2574: return {K::None, K::None, K::None, K::Light};
        case 0x2575: return {K::Light, K::None, K::None, K::None};
        case 0x2576: return {K::None, K::Light, K::None, K::None};
        case 0x2577: return {K::None, K::None, K::Light, K::None};
        case 0x2578: return {K::None, K::None, K::None, K::Heavy};
        case 0x2579: return {K::Heavy, K::None, K::None, K::None};
        case 0x257A: return {K::None, K::Heavy, K::None, K::None};
        case 0x257B: return {K::None, K::None, K::Heavy, K::None};
        case 0x257C: return {K::None, K::Heavy, K::None, K::Light};
        case 0x257D: return {K::Light, K::None, K::Heavy, K::None};
        case 0x257E: return {K::None, K::Light, K::None, K::Heavy};
        case 0x257F: return {K::Heavy, K::None, K::Light, K::None};
        default: return {};
    }
}

uint32_t ResolveStyleColor(const GhosttyStyleColor& color,
                           const GhosttyColorRgb (&palette)[256],
                           uint32_t fallbackArgb) {
    switch (color.tag) {
        case GHOSTTY_STYLE_COLOR_PALETTE: {
            const GhosttyColorRgb& rgb = palette[color.value.palette];
            return (0xFFu << 24) | (static_cast<uint32_t>(rgb.r) << 16) |
                   (static_cast<uint32_t>(rgb.g) << 8) | static_cast<uint32_t>(rgb.b);
        }
        case GHOSTTY_STYLE_COLOR_RGB: {
            const GhosttyColorRgb& rgb = color.value.rgb;
            return (0xFFu << 24) | (static_cast<uint32_t>(rgb.r) << 16) |
                   (static_cast<uint32_t>(rgb.g) << 8) | static_cast<uint32_t>(rgb.b);
        }
        default:
            return fallbackArgb;
    }
}

class NativeBufferGuard {
public:
    NativeBufferGuard(OHNativeWindow* window, OHNativeWindowBuffer* buffer, int fenceFd)
        : window_(window), buffer_(buffer), fenceFd_(fenceFd) {}

    ~NativeBufferGuard() {
        if (mapped_ && nativeBuffer_ != nullptr) {
            OH_NativeBuffer_Unmap(nativeBuffer_);
        }
        if (buffer_ != nullptr && window_ != nullptr) {
            OH_NativeWindow_NativeWindowAbortBuffer(window_, buffer_);
        }
        if (fenceFd_ >= 0) {
            close(fenceFd_);
        }
    }

    NativeBufferGuard(const NativeBufferGuard&) = delete;
    NativeBufferGuard& operator=(const NativeBufferGuard&) = delete;

    void setNativeBuffer(OH_NativeBuffer* nb) { nativeBuffer_ = nb; }
    void setMapped(bool mapped) { mapped_ = mapped; }

    void unmapIfNeeded() {
        if (mapped_ && nativeBuffer_ != nullptr) {
            OH_NativeBuffer_Unmap(nativeBuffer_);
            mapped_ = false;
        }
    }

    // Transfers buffer + fence ownership to OH_NativeWindow_NativeWindowFlushBuffer on success.
    void releaseAfterFlush() {
        buffer_ = nullptr;
        fenceFd_ = -1;
    }

    int fenceFd() const { return fenceFd_; }

private:
    OHNativeWindow* window_ = nullptr;
    OHNativeWindowBuffer* buffer_ = nullptr;
    OH_NativeBuffer* nativeBuffer_ = nullptr;
    int fenceFd_ = -1;
    bool mapped_ = false;
};

}  // namespace

size_t NativeDrawingDirtyRenderer::GlyphKeyHash::operator()(const GlyphKey& key) const noexcept {
    size_t h = std::hash<std::string>{}(key.text);
    h ^= static_cast<size_t>(key.fgArgb) + 0x9e3779b9u + (h << 6) + (h >> 2);
    h ^= static_cast<size_t>(key.styleBits) + 0x9e3779b9u + (h << 6) + (h >> 2);
    h ^= static_cast<size_t>(key.span) + 0x9e3779b9u + (h << 6) + (h >> 2);
    return h;
}

NativeDrawingDirtyRenderer::NativeDrawingDirtyRenderer(GhosttyRenderState renderState)
    : boundRenderState_(renderState) {}

NativeDrawingDirtyRenderer::~NativeDrawingDirtyRenderer() {
    destroy();
}

bool NativeDrawingDirtyRenderer::init(OHNativeWindow* window, uint32_t widthPx, uint32_t heightPx) {
    if (window == nullptr || widthPx == 0 || heightPx == 0) {
        OH_LOG_ERROR(LOG_APP, "init rejected: window=%{public}p size=%ux%u", window, widthPx, heightPx);
        return false;
    }

    window_ = window;
    widthPx_ = widthPx;
    heightPx_ = heightPx;

    if (!configureWindow()) {
        return false;
    }
    if (!ensureDrawingObjects() || !ensureFontCollection() || !ensureRenderIterators()) {
        return false;
    }

    loadDefaultSystemFonts();
    updateCellMetrics();
    fullRepaintPending_ = true;
    clearBufferSyncState();
    OH_LOG_INFO(LOG_APP, "NativeDrawingDirtyRenderer initialized: %ux%u cell=%.1fx%.1f",
                widthPx_, heightPx_, cellWidthPx_, cellHeightPx_);
    return true;
}

void NativeDrawingDirtyRenderer::resize(uint32_t widthPx, uint32_t heightPx) {
    if (widthPx == 0 || heightPx == 0) {
        return;
    }
    if (widthPx_ == widthPx && heightPx_ == heightPx) {
        return;
    }
    widthPx_ = widthPx;
    heightPx_ = heightPx;
    destroyBackingBuffer();
    clearBufferSyncState();
    fullRepaintPending_ = true;
    if (window_ != nullptr) {
        configureWindow();
    }
}

void NativeDrawingDirtyRenderer::setFontSize(float fontSizePx) {
    const float clamped = std::clamp(fontSizePx, 8.0f, 48.0f);
    if (std::fabs(fontSizePx_ - clamped) < 0.01f) {
        return;
    }
    fontSizePx_ = clamped;
    destroyGlyphCache();
    updateCellMetrics();
    fullRepaintPending_ = true;
}

void NativeDrawingDirtyRenderer::setDensity(float density) {
    const float normalized = density > 0.0f ? density : 1.0f;
    if (std::fabs(density_ - normalized) < 0.001f) {
        return;
    }
    density_ = normalized;
    destroyGlyphCache();
    updateCellMetrics();
    fullRepaintPending_ = true;
}

void NativeDrawingDirtyRenderer::setColors(const RendererColorConfig& colors) {
    if (SameColorConfig(colorConfig_, colors) && hasColorConfigOverride_) {
        return;
    }
    colorConfig_ = colors;
    hasColorConfigOverride_ = true;
    hasLastTerminalDefaults_ = false;
    fullRepaintPending_ = true;
}

void NativeDrawingDirtyRenderer::setCursorConfig(const RendererCursorConfig& config) {
    cursorConfig_ = config;
}

void NativeDrawingDirtyRenderer::setSelection(const RendererSelectionRange& selection) {
    if (!SameSelectionRange(externalSelection_, selection)) {
        externalSelection_ = selection;
        fullRepaintPending_ = true;
    }
}

void NativeDrawingDirtyRenderer::setSearchMatches(const std::vector<RendererSearchMatch>& matches) {
    if (searchMatches_ == matches) {
        return;
    }
    searchMatches_ = matches;
    searchMatchesDirty_ = true;
}

void NativeDrawingDirtyRenderer::setFocused(bool focused) {
    cursorConfig_.focused = focused;
}

void NativeDrawingDirtyRenderer::setSubpixelScrollOffset(float offsetPx) {
    subpixelScrollOffsetPx_ = offsetPx;
}

void NativeDrawingDirtyRenderer::invalidate() {
    fullRepaintPending_ = true;
    clearBufferSyncState();
}

void NativeDrawingDirtyRenderer::setRenderState(GhosttyRenderState renderState) {
    if (boundRenderState_ != renderState) {
        boundRenderState_ = renderState;
        fullRepaintPending_ = true;
    }
}

bool NativeDrawingDirtyRenderer::setPrimaryFont(const char* familyName, const char* filePath) {
    if (!familyName || !*familyName || !filePath || !*filePath) {
        return false;
    }
    if (access(filePath, R_OK) != 0) {
        return false;
    }
    if (!ensureFontCollection()) {
        return false;
    }

    const uint32_t rc = OH_Drawing_RegisterFont(fontCollection_.get(), familyName, filePath);
    if (rc != 0) {
        OH_LOG_WARN(LOG_APP, "RegisterFont failed rc=%u path=%{public}s", rc, filePath);
    }

    TypefacePtr typeface(OH_Drawing_TypefaceCreateFromFile(filePath, 0));
    if (!typeface) {
        return false;
    }

    FontPtr regular(OH_Drawing_FontCreate());
    FontPtr bold(OH_Drawing_FontCreate());
    if (!regular || !bold) {
        return false;
    }

    OH_Drawing_FontSetTypeface(regular.get(), typeface.get());
    OH_Drawing_FontSetSubpixel(regular.get(), true);
    OH_Drawing_FontSetEdging(regular.get(), FONT_EDGING_SUBPIXEL_ANTI_ALIAS);
    OH_Drawing_FontSetHinting(regular.get(), FONT_HINTING_SLIGHT);

    OH_Drawing_FontSetTypeface(bold.get(), typeface.get());
    OH_Drawing_FontSetSubpixel(bold.get(), true);
    OH_Drawing_FontSetEdging(bold.get(), FONT_EDGING_SUBPIXEL_ANTI_ALIAS);
    OH_Drawing_FontSetHinting(bold.get(), FONT_HINTING_SLIGHT);
    OH_Drawing_FontSetFakeBoldText(bold.get(), true);

    primaryFontFamily_ = familyName;
    monoTypeface_ = std::move(typeface);
    monoFontRegular_ = std::move(regular);
    monoFontBold_ = std::move(bold);
    destroyGlyphCache();
    updateCellMetrics();
    fullRepaintPending_ = true;
    return true;
}

bool NativeDrawingDirtyRenderer::registerFallbackFont(const char* familyName, const char* filePath) {
    if (!familyName || !*familyName || !filePath || !*filePath) {
        return false;
    }
    if (access(filePath, R_OK) != 0) {
        return false;
    }
    if (!ensureFontCollection()) {
        return false;
    }
    const uint32_t rc = OH_Drawing_RegisterFont(fontCollection_.get(), familyName, filePath);
    if (rc != 0) {
        OH_LOG_WARN(LOG_APP, "Fallback RegisterFont rc=%u path=%{public}s", rc, filePath);
    }
    if (std::find(fallbackFontFamilies_.begin(), fallbackFontFamilies_.end(), familyName) ==
        fallbackFontFamilies_.end()) {
        fallbackFontFamilies_.emplace_back(familyName);
    }
    destroyGlyphCache();
    fullRepaintPending_ = true;
    return true;
}

void NativeDrawingDirtyRenderer::destroy() {
    destroyGlyphCache();
    destroyFonts();
    destroyBackingBuffer();
    rowCells_.reset();
    rowIterator_.reset();
    scratchPath_.reset();
    scratchRect_.reset();
    pen_.reset();
    brush_.reset();
    canvas_.reset();
    fontCollection_.reset();

    rowCellsScratch_.clear();
    asciiPosScratch_.clear();
    utf8Scratch_.clear();
    rowDirtyBits_.clear();
    prevRowIds_.clear();
    prevRowSelections_.clear();
    prevRowSearchSpans_.clear();
    searchMatches_.clear();
    searchMatchesDirty_ = false;
    clearBufferSyncState();

    prevCols_ = 0;
    prevRows_ = 0;
    prevCursorRow_ = -1;
    prevCursorCol_ = -1;
    prevCursorVisible_ = false;
    lastCursorRect_ = {};
    systemFontsLoaded_ = false;
    monoMetricsValid_ = false;
    fullRepaintPending_ = true;
    window_ = nullptr;
}

void NativeDrawingDirtyRenderer::renderDirtyFrame() {
    if (boundRenderState_ == nullptr) {
        return;
    }
    renderState(boundRenderState_);
}

bool NativeDrawingDirtyRenderer::renderState(GhosttyRenderState state) {
    if (window_ == nullptr || state == nullptr || widthPx_ == 0 || heightPx_ == 0) {
        return false;
    }
    if (!ensureDrawingObjects() || !ensureFontCollection() || !ensureRenderIterators()) {
        return false;
    }
    if (!ensureBackingBuffer(widthPx_, heightPx_, preferredFormat_)) {
        return false;
    }

    ++frameCounter_;

    uint16_t rawCols = 0;
    uint16_t rawRows = 0;
    if (ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLS, &rawCols) != GHOSTTY_SUCCESS ||
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROWS, &rawRows) != GHOSTTY_SUCCESS) {
        return false;
    }
    const int32_t cols = static_cast<int32_t>(rawCols);
    const int32_t rows = static_cast<int32_t>(rawRows);
    if (cols <= 0 || rows <= 0) {
        return false;
    }

    GhosttyRenderStateDirty rsDirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE;
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_DIRTY, &rsDirty);

    GhosttyRenderStateColors rsColors = GHOSTTY_INIT_SIZED(GhosttyRenderStateColors);
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLORS, &rsColors);

    uint32_t themeBgArgb = colorConfig_.bgArgb;
    uint32_t themeFgArgb = colorConfig_.fgArgb;
    uint32_t cursorBgArgb = cursorConfig_.cursorBgArgb;
    uint32_t cursorFgArgb = cursorConfig_.cursorFgArgb;
    resolveThemeColors(rsColors, themeBgArgb, themeFgArgb, cursorBgArgb, cursorFgArgb);

    GhosttyRenderStateCursor cursor = GHOSTTY_INIT_SIZED(GhosttyRenderStateCursor);
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor);

    const bool blinkAllows = !cursor.blinking || !cursorConfig_.blinkEnabled || cursorConfig_.blinkPhaseVisible;
    const bool drawCursor = cursor.viewport_has_value && cursor.visible && (blinkAllows || !cursorConfig_.focused);
    int32_t cursorRow = cursor.viewport_has_value ? static_cast<int32_t>(cursor.viewport_y) : -1;
    int32_t cursorCol = cursor.viewport_has_value ? static_cast<int32_t>(cursor.viewport_x) : -1;
    if (cursor.viewport_has_value && cursor.wide_tail && cursorCol > 0) {
        --cursorCol;
    }
    if (cursorRow >= 0 && cursorRow < rows && cursorCol >= 0 && cursorCol < cols) {
        lastCursorRect_.leftPx = static_cast<float>(cursorCol) * cellWidthPx_;
        lastCursorRect_.topPx = static_cast<float>(cursorRow) * cellHeightPx_ - subpixelScrollOffsetPx_;
        lastCursorRect_.widthPx = cellWidthPx_;
        lastCursorRect_.heightPx = cellHeightPx_;
        lastCursorRect_.valid = true;
    } else {
        lastCursorRect_.valid = false;
    }

    bool needFullRepaint = fullRepaintPending_ ||
                           rsDirty == GHOSTTY_RENDER_STATE_DIRTY_FULL ||
                           cols != prevCols_ ||
                           rows != prevRows_ ||
                           std::fabs(fontSizePx_ - prevFontSizePx_) >= 0.01f ||
                           std::fabs(density_ - prevDensity_) >= 0.001f ||
                           !SameColorConfig(colorConfig_, prevColorConfig_) ||
                           themeBgArgb != prevResolvedBgArgb_ ||
                           themeFgArgb != prevResolvedFgArgb_ ||
                           cursorBgArgb != prevResolvedCursorBgArgb_ ||
                           cursorFgArgb != prevResolvedCursorFgArgb_ ||
                           !SameSelectionRange(externalSelection_, prevExternalSelection_);

    const bool cursorChanged = (drawCursor != prevCursorVisible_) ||
                               (cursorRow != prevCursorRow_) ||
                               (cursorCol != prevCursorCol_) ||
                               (cursor.visual_style != prevCursorStyle_) ||
                               (cursorConfig_.focused != prevFocused_);

    if (!needFullRepaint &&
        rsDirty == GHOSTTY_RENDER_STATE_DIRTY_FALSE &&
        !cursorChanged &&
        !searchMatchesDirty_) {
        lastDirtyRowCount_ = 0;
        lastRenderFull_ = false;
        return false;
    }

    if (static_cast<int32_t>(rowDirtyBits_.size()) != rows) {
        rowDirtyBits_.assign(static_cast<size_t>(rows), 0);
        prevRowIds_.assign(static_cast<size_t>(rows), GhosttyRenderStateRowId{});
        prevRowSelections_.assign(static_cast<size_t>(rows), RowSelectionSpan{});
        prevRowSearchSpans_.assign(static_cast<size_t>(rows), {});
        needFullRepaint = true;
    } else {
        std::fill(rowDirtyBits_.begin(), rowDirtyBits_.end(), 0);
    }

    // Pass 1: inspect row identities, selections & search spans to catch scrolls / overlays
    // even when Ghostty reports only partial dirty flags.
    GhosttyRenderStateRowIterator it = rowIterator_.get();
    const GhosttyResult itRes1 =
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &it);
    if (itRes1 != GHOSTTY_SUCCESS || it == nullptr) {
        OH_LOG_ERROR(LOG_APP, "DATA_ROW_ITERATOR pass1 failed: rc=%d", static_cast<int>(itRes1));
        return false;
    }

    std::vector<RowSelectionSpan> currentSelections(static_cast<size_t>(rows));
    std::vector<std::vector<RowSearchSpan>> currentSearchSpans(static_cast<size_t>(rows));
    std::vector<GhosttyRenderStateRowId> currentIds(static_cast<size_t>(rows));
    bool anyRowIdChanged = false;
    int32_t visited = 0;
    while (ghostty_render_state_row_iterator_next(it)) {
        int32_t vpY = visited;
        ghostty_render_state_row_get(it, GHOSTTY_RENDER_STATE_ROW_DATA_VIEWPORT_Y, &vpY);
        ++visited;
        if (vpY < 0 || vpY >= rows) {
            continue;
        }
        const size_t idx = static_cast<size_t>(vpY);

        bool rowDirty = false;
        ghostty_render_state_row_get(it, GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &rowDirty);
        if (rowDirty) {
            rowDirtyBits_[idx] = 1;
        }

        GhosttyRenderStateRowId rowId{};
        if (ghostty_render_state_row_get(it, GHOSTTY_RENDER_STATE_ROW_DATA_ID, &rowId) == GHOSTTY_SUCCESS) {
            currentIds[idx] = rowId;
            if (!rowIdsEqual(rowId, prevRowIds_[idx])) {
                anyRowIdChanged = true;
            }
        }

        RowSelectionSpan sel{};
        if (externalSelection_.active) {
            sel = computeExternalRowSelection(vpY, cols);
        } else {
            GhosttyRenderStateRowSelection nativeSel = GHOSTTY_INIT_SIZED(GhosttyRenderStateRowSelection);
            if (ghostty_render_state_row_get(
                    it,
                    GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION,
                    &nativeSel) == GHOSTTY_SUCCESS) {
                sel.active = true;
                sel.startCol = static_cast<int32_t>(nativeSel.start_x);
                sel.endCol = static_cast<int32_t>(nativeSel.end_x);
            }
        }
        currentSelections[idx] = sel;
        computeRowSearchSpans(vpY, cols, currentSearchSpans[idx]);
    }

    bool didBlitScroll = false;
    if (!needFullRepaint && anyRowIdChanged) {
        const int32_t shift = detectCleanScrollShift(currentIds, rows);
        if (shift != 0 && blitScrollBackingPixels(shift, rows)) {
            didBlitScroll = true;
            // Mark newly exposed rows dirty.
            if (shift > 0) {
                for (int32_t y = rows - shift; y < rows; ++y) {
                    rowDirtyBits_[static_cast<size_t>(y)] = 1;
                }
            } else {
                const int32_t count = -shift;
                for (int32_t y = 0; y < count; ++y) {
                    rowDirtyBits_[static_cast<size_t>(y)] = 1;
                }
            }
            // Also redraw overlapping rows whose selection/search overlay shifted or changed.
            const int32_t overlapStart = std::max(0, -shift);
            const int32_t overlapEnd = std::min(rows, rows - shift);
            for (int32_t y = overlapStart; y < overlapEnd; ++y) {
                const size_t dst = static_cast<size_t>(y);
                const size_t src = static_cast<size_t>(y + shift);
                if (currentSelections[dst] != prevRowSelections_[src] ||
                    currentSearchSpans[dst] != prevRowSearchSpans_[src]) {
                    rowDirtyBits_[dst] = 1;
                }
            }
            // Erase previous cursor at its shifted screen location.
            if (prevCursorVisible_ && prevCursorRow_ >= 0 && prevCursorRow_ < rows) {
                const int32_t shiftedOldCursor = prevCursorRow_ - shift;
                if (shiftedOldCursor >= 0 && shiftedOldCursor < rows) {
                    rowDirtyBits_[static_cast<size_t>(shiftedOldCursor)] = 1;
                }
            }
            // Redraw bottom row if backing buffer has trailing pixels below rows * cellHeightPx_.
            if (static_cast<float>(rows) * cellHeightPx_ < static_cast<float>(backingHeightPx_) - 0.5f) {
                rowDirtyBits_[static_cast<size_t>(rows - 1)] = 1;
            }
        } else {
            needFullRepaint = true;
        }
    }

    if (!needFullRepaint && !didBlitScroll) {
        for (int32_t y = 0; y < rows; ++y) {
            const size_t idx = static_cast<size_t>(y);
            if (currentSelections[idx] != prevRowSelections_[idx] ||
                currentSearchSpans[idx] != prevRowSearchSpans_[idx]) {
                rowDirtyBits_[idx] = 1;
            }
        }
    }

    if (cursorChanged || didBlitScroll) {
        if (!didBlitScroll && prevCursorRow_ >= 0 && prevCursorRow_ < rows) {
            rowDirtyBits_[static_cast<size_t>(prevCursorRow_)] = 1;
        }
        if (cursorRow >= 0 && cursorRow < rows) {
            rowDirtyBits_[static_cast<size_t>(cursorRow)] = 1;
        }
    }

    if (needFullRepaint) {
        std::fill(rowDirtyBits_.begin(), rowDirtyBits_.end(), 1);
        OH_Drawing_CanvasClear(canvas_.get(), themeBgArgb);
    }

    uint64_t dirtyRowsPainted = 0;
    uint32_t dirtyMinY = backingHeightPx_;
    uint32_t dirtyMaxY = 0;

    // Pass 2: decode and paint only dirty rows (all rows when needFullRepaint is true).
    it = rowIterator_.get();
    const GhosttyResult itRes2 =
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &it);
    if (itRes2 != GHOSTTY_SUCCESS || it == nullptr) {
        OH_LOG_ERROR(LOG_APP, "DATA_ROW_ITERATOR pass2 failed: rc=%d", static_cast<int>(itRes2));
        return false;
    }

    while (ghostty_render_state_row_iterator_next(it)) {
        int32_t vpY = -1;
        if (ghostty_render_state_row_get(it, GHOSTTY_RENDER_STATE_ROW_DATA_VIEWPORT_Y, &vpY) != GHOSTTY_SUCCESS ||
            vpY < 0 || vpY >= rows) {
            continue;
        }
        const size_t idx = static_cast<size_t>(vpY);
        if (!rowDirtyBits_[idx]) {
            continue;
        }

        decodeRow(it,
                  rowCells_.get(),
                  vpY,
                  cols,
                  rsColors,
                  themeBgArgb,
                  themeFgArgb,
                  currentSelections[idx],
                  currentSearchSpans[idx]);

        const float topPx = static_cast<float>(vpY) * cellHeightPx_;
        const float stripHeightPx = (vpY == rows - 1)
            ? std::max(cellHeightPx_, static_cast<float>(backingHeightPx_) - topPx)
            : cellHeightPx_;

        paintRow(vpY,
                 cols,
                 topPx,
                 stripHeightPx,
                 !needFullRepaint,
                 drawCursor,
                 cursorRow,
                 cursorCol,
                 cursor.visual_style,
                 themeBgArgb,
                 cursorBgArgb,
                 cursorFgArgb);

        const uint32_t y0 = static_cast<uint32_t>(std::max(0.0f, std::floor(topPx)));
        const uint32_t y1 = std::min(backingHeightPx_, static_cast<uint32_t>(std::ceil(topPx + stripHeightPx)));
        dirtyMinY = std::min(dirtyMinY, y0);
        dirtyMaxY = std::max(dirtyMaxY, y1);
        ++dirtyRowsPainted;
    }

    if (dirtyRowsPainted == 0 && !needFullRepaint && !didBlitScroll) {
        lastDirtyRowCount_ = 0;
        lastRenderFull_ = false;
        searchMatchesDirty_ = false;
        return false;
    }

    const bool fullPresentBlit = needFullRepaint || didBlitScroll;
    if (fullPresentBlit) {
        dirtyMinY = 0;
        dirtyMaxY = backingHeightPx_;
    }

    // Advance backing generation and record dirty band for swapchain buffer sync.
    ++backingGen_;
    dirtyHistory_[dirtyHistoryHead_] = {backingGen_, dirtyMinY, dirtyMaxY, fullPresentBlit};
    dirtyHistoryHead_ = (dirtyHistoryHead_ + 1) % kDirtyHistoryCap;

    if (!presentDirtyRegion(dirtyMinY, dirtyMaxY, fullPresentBlit)) {
        fullRepaintPending_ = true;
        return false;
    }

    // Commit frame snapshot state only after successful flush.
    prevRowIds_ = std::move(currentIds);
    prevRowSelections_ = std::move(currentSelections);
    prevRowSearchSpans_ = std::move(currentSearchSpans);
    searchMatchesDirty_ = false;
    prevCols_ = cols;
    prevRows_ = rows;
    prevCursorRow_ = cursorRow;
    prevCursorCol_ = cursorCol;
    prevCursorVisible_ = drawCursor;
    prevFocused_ = cursorConfig_.focused;
    prevCursorStyle_ = cursor.visual_style;
    prevColorConfig_ = colorConfig_;
    prevExternalSelection_ = externalSelection_;
    prevResolvedBgArgb_ = themeBgArgb;
    prevResolvedFgArgb_ = themeFgArgb;
    prevResolvedCursorBgArgb_ = cursorBgArgb;
    prevResolvedCursorFgArgb_ = cursorFgArgb;
    prevFontSizePx_ = fontSizePx_;
    prevDensity_ = density_;

    fullRepaintPending_ = false;
    lastRenderFull_ = needFullRepaint;
    lastDirtyRowCount_ = dirtyRowsPainted;
    ++framesPresented_;
    if (needFullRepaint) {
        ++fullRepaintCount_;
    }

    trimGlyphCache();
    ghostty_render_state_clean(state);
    return true;
}

bool NativeDrawingDirtyRenderer::configureWindow() {
    if (window_ == nullptr) {
        return false;
    }
    if (OH_NativeWindow_NativeWindowHandleOpt(
            window_,
            SET_BUFFER_GEOMETRY,
            static_cast<int32_t>(widthPx_),
            static_cast<int32_t>(heightPx_)) != 0) {
        OH_LOG_ERROR(LOG_APP, "SET_BUFFER_GEOMETRY failed: %ux%u", widthPx_, heightPx_);
        return false;
    }
    if (OH_NativeWindow_NativeWindowHandleOpt(
            window_,
            SET_FORMAT,
            static_cast<int32_t>(preferredFormat_)) != 0) {
        OH_LOG_ERROR(LOG_APP, "SET_FORMAT failed: %d", preferredFormat_);
        return false;
    }
    if (OH_NativeWindow_NativeWindowHandleOpt(
            window_,
            SET_USAGE,
            static_cast<uint64_t>(kWindowBufferUsage)) != 0) {
        OH_LOG_ERROR(LOG_APP, "SET_USAGE failed");
        return false;
    }
    return true;
}

bool NativeDrawingDirtyRenderer::ensureDrawingObjects() {
    if (!canvas_) {
        canvas_.reset(OH_Drawing_CanvasCreate());
    }
    if (!brush_) {
        brush_.reset(OH_Drawing_BrushCreate());
    }
    if (!pen_) {
        pen_.reset(OH_Drawing_PenCreate());
    }
    if (!scratchRect_) {
        scratchRect_.reset(OH_Drawing_RectCreate(0.0f, 0.0f, 0.0f, 0.0f));
    }
    if (!scratchPath_) {
        scratchPath_.reset(OH_Drawing_PathCreate());
    }
    return canvas_ && brush_ && pen_ && scratchRect_ && scratchPath_;
}

bool NativeDrawingDirtyRenderer::ensureFontCollection() {
    if (!fontCollection_) {
        fontCollection_.reset(OH_Drawing_CreateSharedFontCollection());
        if (!fontCollection_) {
            fontCollection_.reset(OH_Drawing_CreateFontCollection());
        }
    }
    return fontCollection_ != nullptr;
}

bool NativeDrawingDirtyRenderer::ensureRenderIterators() {
    if (!rowIterator_) {
        GhosttyRenderStateRowIterator raw = nullptr;
        if (ghostty_render_state_row_iterator_new(nullptr, &raw) != GHOSTTY_SUCCESS || raw == nullptr) {
            return false;
        }
        rowIterator_.reset(raw);
    }
    if (!rowCells_) {
        GhosttyRenderStateRowCells raw = nullptr;
        if (ghostty_render_state_row_cells_new(nullptr, &raw) != GHOSTTY_SUCCESS || raw == nullptr) {
            return false;
        }
        rowCells_.reset(raw);
    }
    return true;
}

bool NativeDrawingDirtyRenderer::ensureBackingBuffer(uint32_t widthPx, uint32_t heightPx, int32_t format) {
    if (!canvas_ || widthPx == 0 || heightPx == 0) {
        return false;
    }
    if (backingBitmap_ &&
        backingWidthPx_ == widthPx &&
        backingHeightPx_ == heightPx &&
        backingFormat_ == format) {
        return true;
    }

    destroyBackingBuffer();
    const size_t byteCount = static_cast<size_t>(widthPx) * static_cast<size_t>(heightPx) * sizeof(uint32_t);
    backingPixels_.assign(byteCount, 0);

    OH_Drawing_Image_Info info{};
    info.width = static_cast<int32_t>(widthPx);
    info.height = static_cast<int32_t>(heightPx);
    info.colorType = (format == NATIVEBUFFER_PIXEL_FMT_BGRA_8888)
        ? COLOR_FORMAT_BGRA_8888
        : COLOR_FORMAT_RGBA_8888;
    info.alphaType = ALPHA_FORMAT_PREMUL;

    BitmapPtr bitmap(OH_Drawing_BitmapCreateFromPixels(
        &info,
        backingPixels_.data(),
        widthPx * static_cast<uint32_t>(sizeof(uint32_t))));
    if (!bitmap) {
        OH_LOG_ERROR(LOG_APP, "BitmapCreateFromPixels failed: %ux%u fmt=%d", widthPx, heightPx, format);
        backingPixels_.clear();
        return false;
    }

    backingBitmap_ = std::move(bitmap);
    backingWidthPx_ = widthPx;
    backingHeightPx_ = heightPx;
    backingFormat_ = format;
    OH_Drawing_CanvasBind(canvas_.get(), backingBitmap_.get());
    fullRepaintPending_ = true;
    return true;
}

void NativeDrawingDirtyRenderer::destroyBackingBuffer() {
    backingBitmap_.reset();
    backingPixels_.clear();
    backingWidthPx_ = 0;
    backingHeightPx_ = 0;
}

void NativeDrawingDirtyRenderer::destroyFonts() {
    monoFontBold_.reset();
    monoFontRegular_.reset();
    monoTypeface_.reset();
    monoMetricsValid_ = false;
}

void NativeDrawingDirtyRenderer::destroyGlyphCache() {
    glyphCache_.clear();
}

void NativeDrawingDirtyRenderer::trimGlyphCache() {
    if (glyphCache_.size() <= kMaxGlyphCacheEntries) {
        return;
    }

    for (auto it = glyphCache_.begin(); it != glyphCache_.end(); ) {
        if (frameCounter_ > it->second.lastUsedFrame + kGlyphCacheIdleFrames) {
            it = glyphCache_.erase(it);
        } else {
            ++it;
        }
    }

    if (glyphCache_.size() <= kGlyphCacheHighWater) {
        return;
    }

    std::vector<std::unordered_map<GlyphKey, CachedGlyph, GlyphKeyHash>::iterator> entries;
    entries.reserve(glyphCache_.size());
    for (auto it = glyphCache_.begin(); it != glyphCache_.end(); ++it) {
        entries.push_back(it);
    }
    std::sort(entries.begin(), entries.end(), [](const auto& a, const auto& b) {
        return a->second.lastUsedFrame < b->second.lastUsedFrame;
    });
    const size_t evictCount = entries.size() > kGlyphCacheTarget ? entries.size() - kGlyphCacheTarget : 0;
    for (size_t i = 0; i < evictCount; ++i) {
        glyphCache_.erase(entries[i]);
    }
}

void NativeDrawingDirtyRenderer::loadDefaultSystemFonts() {
    if (systemFontsLoaded_) {
        return;
    }
    systemFontsLoaded_ = true;

    constexpr std::array<const char*, 2> kMonoCandidates = {
        "/system/fonts/NotoSansMono[wdth,wght].ttf",
        "/system/fonts/NotoSansMono-Regular.ttf",
    };
    for (const char* path : kMonoCandidates) {
        if (setPrimaryFont(primaryFontFamily_.c_str(), path)) {
            break;
        }
    }
}

void NativeDrawingDirtyRenderer::updateCellMetrics() {
    const float pxSize = std::max(1.0f, fontSizePx_ * density_);
    cellWidthPx_ = std::max(1.0f, std::ceil(pxSize * 0.6f));
    cellHeightPx_ = std::max(1.0f, std::ceil(pxSize * 1.25f));
    monoBaselineOffsetPx_ = cellHeightPx_ * 0.8f;

    if (monoFontRegular_ && monoFontBold_) {
        OH_Drawing_FontSetTextSize(monoFontRegular_.get(), pxSize);
        OH_Drawing_FontSetTextSize(monoFontBold_.get(), pxSize);
        OH_Drawing_Font_Metrics metrics{};
        OH_Drawing_FontGetMetrics(monoFontRegular_.get(), &metrics);
        const float textHeight = std::max(1.0f, metrics.descent - metrics.ascent);
        cellHeightPx_ = std::max(cellHeightPx_, std::ceil(textHeight * 1.08f));
        monoBaselineOffsetPx_ = std::max(0.0f, (cellHeightPx_ - textHeight) * 0.5f) - metrics.ascent;
        monoMetricsValid_ = true;
    }

    if (fontCollection_) {
        CachedGlyph* probe = getOrCreateGlyphLayout("M", colorConfig_.fgArgb, false, false, 1);
        if (probe != nullptr && probe->width > 0.5f) {
            cellWidthPx_ = std::max(1.0f, std::ceil(probe->width));
        }
        if (probe != nullptr && probe->height > 0.5f && !monoMetricsValid_) {
            cellHeightPx_ = std::max(1.0f, std::ceil(probe->height * 1.08f));
            monoBaselineOffsetPx_ = cellHeightPx_ * 0.8f;
        }
    }
}

void NativeDrawingDirtyRenderer::clearBufferSyncState() {
    syncedBuffers_ = {};
    syncedBufferCursor_ = 0;
    dirtyHistory_ = {};
    dirtyHistoryHead_ = 0;
}

uint64_t NativeDrawingDirtyRenderer::lookupBufferSyncedGen(uint32_t seqNum) const {
    for (const auto& slot : syncedBuffers_) {
        if (slot.valid && slot.seqNum == seqNum) {
            return slot.gen;
        }
    }
    return 0;
}

void NativeDrawingDirtyRenderer::recordBufferSyncedGen(uint32_t seqNum, uint64_t gen) {
    for (auto& slot : syncedBuffers_) {
        if (slot.valid && slot.seqNum == seqNum) {
            slot.gen = gen;
            return;
        }
    }
    syncedBuffers_[syncedBufferCursor_] = {seqNum, gen, true};
    syncedBufferCursor_ = (syncedBufferCursor_ + 1) % kSyncedGenCap;
}

void NativeDrawingDirtyRenderer::resolveThemeColors(
    const GhosttyRenderStateColors& rsColors,
    uint32_t& themeBgArgb,
    uint32_t& themeFgArgb,
    uint32_t& cursorBgArgb,
    uint32_t& cursorFgArgb) {
    const bool rsHasColors = rsColors.size >= sizeof(GhosttyRenderStateColors);
    if (rsHasColors) {
        if (!hasLastTerminalDefaults_) {
            lastTerminalBg_ = rsColors.background;
            lastTerminalFg_ = rsColors.foreground;
            hasLastTerminalDefaults_ = true;
            if (!hasColorConfigOverride_) {
                themeBgArgb = rgbToArgb(rsColors.background);
                themeFgArgb = rgbToArgb(rsColors.foreground);
            }
        } else {
            // Respect runtime OSC 11 / OSC 10 color changes issued by terminal apps.
            if (!SameRgb(rsColors.background, lastTerminalBg_)) {
                colorConfig_.bgArgb = rgbToArgb(rsColors.background);
                lastTerminalBg_ = rsColors.background;
            }
            if (!SameRgb(rsColors.foreground, lastTerminalFg_)) {
                colorConfig_.fgArgb = rgbToArgb(rsColors.foreground);
                lastTerminalFg_ = rsColors.foreground;
            }
            themeBgArgb = colorConfig_.bgArgb;
            themeFgArgb = colorConfig_.fgArgb;
        }
    }

    if (rsHasColors && rsColors.cursor_has_value) {
        cursorBgArgb = rgbToArgb(rsColors.cursor);
        cursorFgArgb = pickContrastingFg(cursorBgArgb);
    } else {
        cursorBgArgb = cursorConfig_.cursorBgArgb ? cursorConfig_.cursorBgArgb : themeFgArgb;
        cursorFgArgb = cursorConfig_.cursorFgArgb ? cursorConfig_.cursorFgArgb : themeBgArgb;
    }
}

NativeDrawingDirtyRenderer::RowSelectionSpan NativeDrawingDirtyRenderer::computeExternalRowSelection(
    int32_t row,
    int32_t cols) const {
    RowSelectionSpan span{};
    if (!externalSelection_.active || cols <= 0) {
        return span;
    }

    int32_t r0 = externalSelection_.startRow;
    int32_t c0 = externalSelection_.startCol;
    int32_t r1 = externalSelection_.endRow;
    int32_t c1 = externalSelection_.endCol;
    if (r0 > r1 || (r0 == r1 && c0 > c1)) {
        std::swap(r0, r1);
        std::swap(c0, c1);
    }
    if (row < r0 || row > r1) {
        return span;
    }

    span.active = true;
    span.startCol = (row == r0) ? std::clamp(c0, 0, cols - 1) : 0;
    span.endCol = (row == r1) ? std::clamp(c1, 0, cols - 1) : cols - 1;
    if (span.endCol < span.startCol) {
        span.active = false;
    }
    return span;
}

void NativeDrawingDirtyRenderer::computeRowSearchSpans(
    int32_t row,
    int32_t cols,
    std::vector<RowSearchSpan>& out) const {
    out.clear();
    if (searchMatches_.empty() || cols <= 0) {
        return;
    }
    for (const auto& m : searchMatches_) {
        int32_t r0 = m.startRow;
        int32_t c0 = m.startCol;
        int32_t r1 = m.endRow;
        int32_t c1 = m.endCol;
        if (r0 > r1 || (r0 == r1 && c0 > c1)) {
            std::swap(r0, r1);
            std::swap(c0, c1);
        }
        if (row < r0 || row > r1) {
            continue;
        }
        RowSearchSpan span{};
        span.startCol = (row == r0) ? std::clamp(c0, 0, cols - 1) : 0;
        span.endCol = (row == r1) ? std::clamp(c1, 0, cols - 1) : cols - 1;
        span.selected = m.selected;
        if (span.endCol >= span.startCol) {
            out.push_back(span);
        }
    }
}

int32_t NativeDrawingDirtyRenderer::detectCleanScrollShift(
    const std::vector<GhosttyRenderStateRowId>& currentIds,
    int32_t rows) const {
    if (rows <= 1 ||
        static_cast<int32_t>(currentIds.size()) != rows ||
        static_cast<int32_t>(prevRowIds_.size()) != rows) {
        return 0;
    }
    // Check shift candidates anchored on the first/last overlapping row for O(rows) detection.
    auto matchesShift = [&](int32_t shift) -> bool {
        if (shift == 0 || shift <= -rows || shift >= rows) {
            return false;
        }
        const int32_t start = std::max(0, -shift);
        const int32_t end = std::min(rows, rows - shift);
        if (end - start < 2) {
            return false;
        }
        for (int32_t y = start; y < end; ++y) {
            if (!rowIdsEqual(currentIds[static_cast<size_t>(y)],
                             prevRowIds_[static_cast<size_t>(y + shift)])) {
                return false;
            }
        }
        return true;
    };

    // Content scrolled UP (positive shift): currentIds[0] came from prevRowIds_[shift].
    for (int32_t s = 1; s < rows; ++s) {
        if (rowIdsEqual(currentIds[0], prevRowIds_[static_cast<size_t>(s)]) && matchesShift(s)) {
            return s;
        }
    }
    // Content scrolled DOWN (negative shift): currentIds[-s] came from prevRowIds_[0].
    for (int32_t s = 1; s < rows; ++s) {
        if (rowIdsEqual(currentIds[static_cast<size_t>(s)], prevRowIds_[0]) && matchesShift(-s)) {
            return -s;
        }
    }
    return 0;
}

bool NativeDrawingDirtyRenderer::blitScrollBackingPixels(int32_t shiftRows, int32_t rows) {
    if (shiftRows == 0 || rows <= 0 || backingPixels_.empty() || backingWidthPx_ == 0 || backingHeightPx_ == 0) {
        return false;
    }
    if (std::fabs(cellHeightPx_ - std::round(cellHeightPx_)) > 0.01f) {
        return false;
    }
    const int32_t cellH = static_cast<int32_t>(std::round(cellHeightPx_));
    if (cellH <= 0) {
        return false;
    }
    const int32_t gridHeightPx = rows * cellH;
    const int32_t absShift = std::abs(shiftRows);
    const int32_t shiftPx = absShift * cellH;
    if (gridHeightPx <= shiftPx || gridHeightPx > static_cast<int32_t>(backingHeightPx_)) {
        return false;
    }
    const size_t rowBytes = static_cast<size_t>(backingWidthPx_) * sizeof(uint32_t);
    const size_t copyBytes = static_cast<size_t>(gridHeightPx - shiftPx) * rowBytes;
    const size_t shiftBytes = static_cast<size_t>(shiftPx) * rowBytes;
    uint8_t* base = backingPixels_.data();
    if (shiftRows > 0) {
        // Content moves UP: pull rows from lower Y to upper Y.
        std::memmove(base, base + shiftBytes, copyBytes);
    } else {
        // Content moves DOWN: push rows from upper Y to lower Y.
        std::memmove(base + shiftBytes, base, copyBytes);
    }
    return true;
}

void NativeDrawingDirtyRenderer::decodeRow(
    GhosttyRenderStateRowIterator rowIt,
    GhosttyRenderStateRowCells cellsHandle,
    int32_t /*row*/,
    int32_t cols,
    const GhosttyRenderStateColors& rsColors,
    uint32_t themeBgArgb,
    uint32_t themeFgArgb,
    const RowSelectionSpan& selection,
    const std::vector<RowSearchSpan>& searchSpans) {
    rowCellsScratch_.assign(static_cast<size_t>(cols), CellRecord{});
    GhosttyRenderStateRowCells cells = cellsHandle;
    const GhosttyResult cellsRes =
        ghostty_render_state_row_get(rowIt, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cells);
    if (cellsRes != GHOSTTY_SUCCESS || cells == nullptr) {
        OH_LOG_ERROR(LOG_APP, "ROW_DATA_CELLS failed: rc=%d", static_cast<int>(cellsRes));
        return;
    }

    int32_t col = 0;
    while (ghostty_render_state_row_cells_next(cells) && col < cols) {
        CellRecord& rec = rowCellsScratch_[static_cast<size_t>(col)];

        GhosttyCell rawCell = 0;
        ghostty_render_state_row_cells_get(cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &rawCell);

        GhosttyCellWide wide = GHOSTTY_CELL_WIDE_NARROW;
        ghostty_cell_get(rawCell, GHOSTTY_CELL_DATA_WIDE, &wide);
        if (wide == GHOSTTY_CELL_WIDE_SPACER_TAIL || wide == GHOSTTY_CELL_WIDE_SPACER_HEAD) {
            rec.skip = true;
            ++col;
            continue;
        }
        rec.span = (wide == GHOSTTY_CELL_WIDE_WIDE) ? 2 : 1;

        GhosttyCellContentTag contentTag = GHOSTTY_CELL_CONTENT_CODEPOINT;
        ghostty_cell_get(rawCell, GHOSTTY_CELL_DATA_CONTENT_TAG, &contentTag);

        uint32_t codepoint = 0;
        if (contentTag == GHOSTTY_CELL_CONTENT_CODEPOINT ||
            contentTag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME) {
            ghostty_cell_get(rawCell, GHOSTTY_CELL_DATA_CODEPOINT, &codepoint);
        }
        rec.codepoint = codepoint;

        uint32_t bgArgb = themeBgArgb;
        GhosttyColorRgb bgRgb{};
        if (ghostty_render_state_row_cells_get(
                cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &bgRgb) == GHOSTTY_SUCCESS) {
            bgArgb = rgbToArgb(bgRgb);
        }

        uint32_t fgArgb = themeFgArgb;
        GhosttyColorRgb fgRgb{};
        if (ghostty_render_state_row_cells_get(
                cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &fgRgb) == GHOSTTY_SUCCESS) {
            fgArgb = rgbToArgb(fgRgb);
        }

        bool hasStyling = false;
        ghostty_render_state_row_cells_get(
            cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &hasStyling);

        GhosttyStyle style{};
        if (hasStyling) {
            ghostty_render_state_row_cells_get(cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style);
        }

        rec.bold = (style.flags & GHOSTTY_STYLE_FLAG_BOLD) != 0;
        rec.italic = (style.flags & GHOSTTY_STYLE_FLAG_ITALIC) != 0;
        rec.faint = (style.flags & GHOSTTY_STYLE_FLAG_FAINT) != 0;
        rec.invisible = (style.flags & GHOSTTY_STYLE_FLAG_INVISIBLE) != 0;
        rec.strikethrough = (style.flags & GHOSTTY_STYLE_FLAG_STRIKETHROUGH) != 0;
        rec.overline = (style.flags & GHOSTTY_STYLE_FLAG_OVERLINE) != 0;
        rec.underlineStyle = GHOSTTY_STYLE_UNDERLINE(style);

        if ((style.flags & GHOSTTY_STYLE_FLAG_INVERSE) != 0) {
            std::swap(fgArgb, bgArgb);
        }
        if (rec.faint) {
            fgArgb = blendArgb(bgArgb, fgArgb, kFaintAlpha);
        }

        uint8_t searchKind = 0;
        for (const auto& sp : searchSpans) {
            if (col >= sp.startCol && col <= sp.endCol) {
                const uint8_t kind = sp.selected ? 2 : 1;
                if (kind > searchKind) {
                    searchKind = kind;
                }
            }
        }
        rec.searchKind = searchKind;
        if (searchKind == 2) {
            bgArgb = colorConfig_.searchSelectedBgArgb;
            if (colorConfig_.searchSelectedFgArgb != 0) {
                fgArgb = colorConfig_.searchSelectedFgArgb;
            }
        } else if (searchKind == 1) {
            bgArgb = colorConfig_.searchMatchBgArgb;
        }

        rec.selected = selection.active && col >= selection.startCol && col <= selection.endCol;
        if (rec.selected) {
            bgArgb = colorConfig_.selectionBgArgb ? colorConfig_.selectionBgArgb : blendArgb(bgArgb, fgArgb, 96);
            if (colorConfig_.selectionFgArgb != 0) {
                fgArgb = colorConfig_.selectionFgArgb;
            }
        }

        rec.bgArgb = bgArgb;
        rec.fgArgb = fgArgb;
        rec.underlineArgb = ResolveStyleColor(style.underline_color, rsColors.palette, fgArgb);

        bool hasText = false;
        ghostty_cell_get(rawCell, GHOSTTY_CELL_DATA_HAS_TEXT, &hasText);
        if (hasText &&
            (contentTag == GHOSTTY_CELL_CONTENT_CODEPOINT ||
             contentTag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME)) {
            uint8_t stackBuf[32];
            GhosttyBuffer gb{stackBuf, sizeof(stackBuf), 0};
            GhosttyResult gr = ghostty_render_state_row_cells_get(
                cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_UTF8, &gb);
            if (gr == GHOSTTY_SUCCESS && gb.len > 0) {
                rec.utf8.assign(reinterpret_cast<const char*>(stackBuf), gb.len);
                rec.hasText = !IsBlankUtf8(rec.utf8);
            } else if (gr == GHOSTTY_OUT_OF_SPACE && gb.len > 0) {
                utf8Scratch_.resize(gb.len);
                GhosttyBuffer retry{utf8Scratch_.data(), utf8Scratch_.size(), 0};
                if (ghostty_render_state_row_cells_get(
                        cellsHandle, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_UTF8, &retry) == GHOSTTY_SUCCESS &&
                    retry.len > 0) {
                    rec.utf8.assign(reinterpret_cast<const char*>(utf8Scratch_.data()), retry.len);
                    rec.hasText = !IsBlankUtf8(rec.utf8);
                }
            }
        }

        ++col;
    }
}

void NativeDrawingDirtyRenderer::paintRow(
    int32_t row,
    int32_t cols,
    float topPx,
    float stripHeightPx,
    bool clearStrip,
    bool drawCursor,
    int32_t cursorRow,
    int32_t cursorCol,
    GhosttyCursorStyle cursorStyle,
    uint32_t themeBgArgb,
    uint32_t cursorBgArgb,
    uint32_t cursorFgArgb) {
    if (clearStrip) {
        fillRect(0.0f, topPx, static_cast<float>(backingWidthPx_), stripHeightPx, themeBgArgb);
    }

    const bool cursorOnRow = drawCursor && row == cursorRow && cursorCol >= 0 && cursorCol < cols;
    const GhosttyCursorStyle effectiveCursorStyle = cursorConfig_.focused
        ? cursorStyle
        : GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW;

    // 1. Batched background runs (including selection highlights and solid block cursor).
    bool runOpen = false;
    uint32_t runBg = themeBgArgb;
    float runLeft = 0.0f;
    float runWidth = 0.0f;
    uint32_t trailingBg = themeBgArgb;

    for (int32_t col = 0; col < cols; ++col) {
        const CellRecord& cell = rowCellsScratch_[static_cast<size_t>(col)];
        if (cell.skip) {
            continue;
        }
        const float left = static_cast<float>(col) * cellWidthPx_;
        const float width = cellWidthPx_ * static_cast<float>(cell.span);
        uint32_t bg = cell.bgArgb;
        if (cursorOnRow && col == cursorCol && effectiveCursorStyle == GHOSTTY_CURSOR_STYLE_BLOCK) {
            bg = cursorBgArgb;
        }
        trailingBg = bg;
        if (bg != themeBgArgb) {
            if (runOpen && bg == runBg) {
                runWidth += width;
            } else {
                if (runOpen) {
                    fillRect(runLeft, topPx, runWidth, cellHeightPx_, runBg);
                }
                runOpen = true;
                runBg = bg;
                runLeft = left;
                runWidth = width;
            }
        } else if (runOpen) {
            fillRect(runLeft, topPx, runWidth, cellHeightPx_, runBg);
            runOpen = false;
        }
    }
    if (runOpen) {
        fillRect(runLeft, topPx, runWidth, cellHeightPx_, runBg);
    }

    const float paintedWidth = static_cast<float>(cols) * cellWidthPx_;
    if (trailingBg != themeBgArgb && paintedWidth < static_cast<float>(backingWidthPx_)) {
        fillRect(paintedWidth, topPx, static_cast<float>(backingWidthPx_) - paintedWidth, stripHeightPx, trailingBg);
    }

    // 2. Glyphs (ASCII TextBlob fast path + box/block geometry + Typography fallback for CJK/emoji).
    int32_t col = 0;
    while (col < cols) {
        const CellRecord& cell = rowCellsScratch_[static_cast<size_t>(col)];
        if (cell.skip) {
            ++col;
            continue;
        }

        const float left = static_cast<float>(col) * cellWidthPx_;
        const float width = cellWidthPx_ * static_cast<float>(cell.span);
        const bool isBlockCursorCell =
            cursorOnRow && col == cursorCol && effectiveCursorStyle == GHOSTTY_CURSOR_STYLE_BLOCK;
        const uint32_t fgArgb = isBlockCursorCell ? cursorFgArgb : cell.fgArgb;
        const uint32_t bgArgb = isBlockCursorCell ? cursorBgArgb : cell.bgArgb;

        if (!cell.invisible && cell.hasText) {
            if (IsBoxOrBlockCodepoint(cell.codepoint) &&
                paintBoxOrBlockGlyph(cell.codepoint, fgArgb, bgArgb, left, topPx, width, cellHeightPx_)) {
                paintDecorations(left, topPx, width, cellHeightPx_, cell);
                col += cell.span;
                continue;
            }

            const bool asciiEligible = monoFontRegular_ != nullptr &&
                                       monoMetricsValid_ &&
                                       cell.span == 1 &&
                                       !cell.italic &&
                                       IsPrintableAsciiCell(cell.utf8);
            if (asciiEligible) {
                std::string runText = cell.utf8;
                const int32_t startCol = col;
                int32_t nextCol = col + 1;
                while (nextCol < cols) {
                    const CellRecord& next = rowCellsScratch_[static_cast<size_t>(nextCol)];
                    if (next.skip || next.invisible || !next.hasText || next.span != 1 || next.italic ||
                        next.bold != cell.bold || next.underlineStyle != cell.underlineStyle ||
                        next.strikethrough != cell.strikethrough || next.overline != cell.overline ||
                        next.underlineArgb != cell.underlineArgb) {
                        break;
                    }
                    const bool nextBlockCursor =
                        cursorOnRow && nextCol == cursorCol && effectiveCursorStyle == GHOSTTY_CURSOR_STYLE_BLOCK;
                    const uint32_t nextFg = nextBlockCursor ? cursorFgArgb : next.fgArgb;
                    if (nextFg != fgArgb || !IsPrintableAsciiCell(next.utf8)) {
                        break;
                    }
                    runText.push_back(next.utf8[0]);
                    ++nextCol;
                }

                const size_t n = runText.size();
                asciiPosScratch_.resize(n);
                const float baseY = topPx + monoBaselineOffsetPx_;
                for (size_t i = 0; i < n; ++i) {
                    asciiPosScratch_[i].x = static_cast<float>(startCol + static_cast<int32_t>(i)) * cellWidthPx_;
                    asciiPosScratch_[i].y = baseY;
                }

                OH_Drawing_TextBlob* rawBlob = OH_Drawing_TextBlobCreateFromPosText(
                    runText.data(),
                    n,
                    asciiPosScratch_.data(),
                    cell.bold ? monoFontBold_.get() : monoFontRegular_.get(),
                    TEXT_ENCODING_UTF8);
                if (rawBlob != nullptr) {
                    OH_Drawing_BrushSetColor(brush_.get(), fgArgb);
                    OH_Drawing_CanvasAttachBrush(canvas_.get(), brush_.get());
                    OH_Drawing_CanvasDrawTextBlob(canvas_.get(), rawBlob, 0.0f, 0.0f);
                    OH_Drawing_CanvasDetachBrush(canvas_.get());
                    OH_Drawing_TextBlobDestroy(rawBlob);

                    const float runWidthPx = static_cast<float>(n) * cellWidthPx_;
                    paintDecorations(left, topPx, runWidthPx, cellHeightPx_, cell);
                    col = nextCol;
                    continue;
                }
            }

            CachedGlyph* glyph = getOrCreateGlyphLayout(cell.utf8, fgArgb, cell.bold, cell.italic, cell.span);
            if (glyph != nullptr && glyph->typography != nullptr) {
                const float x = left + std::max(0.0f, (width - glyph->width) * 0.5f);
                const float y = topPx + std::max(0.0f, (cellHeightPx_ - glyph->height) * 0.5f);
                OH_Drawing_CanvasSave(canvas_.get());
                OH_Drawing_RectSetLeft(scratchRect_.get(), left);
                OH_Drawing_RectSetTop(scratchRect_.get(), topPx);
                OH_Drawing_RectSetRight(scratchRect_.get(), left + width);
                OH_Drawing_RectSetBottom(scratchRect_.get(), topPx + cellHeightPx_);
                OH_Drawing_CanvasClipRect(canvas_.get(), scratchRect_.get(), INTERSECT, false);
                OH_Drawing_TypographyPaint(glyph->typography.get(), canvas_.get(), x, y);
                OH_Drawing_CanvasRestore(canvas_.get());
            }
        }

        paintDecorations(left, topPx, width, cellHeightPx_, cell);
        col += cell.span;
    }

    // 3. Non-block cursor overlay (bar, underline, or hollow block for unfocused panes).
    if (cursorOnRow && effectiveCursorStyle != GHOSTTY_CURSOR_STYLE_BLOCK) {
        const CellRecord& cell = rowCellsScratch_[static_cast<size_t>(cursorCol)];
        const float cursorLeft = static_cast<float>(cursorCol) * cellWidthPx_;
        const float cursorWidth = cellWidthPx_ * static_cast<float>(std::max<uint8_t>(1, cell.span));
        paintCursorShape(cursorLeft, topPx, cursorWidth, cellHeightPx_, effectiveCursorStyle,
                         cursorConfig_.focused, cursorBgArgb);
    }
}

void NativeDrawingDirtyRenderer::paintDecorations(
    float leftPx,
    float topPx,
    float widthPx,
    float cellHeightPx,
    const CellRecord& cell) {
    if (cell.underlineStyle != GHOSTTY_SGR_UNDERLINE_NONE) {
        paintUnderline(leftPx, topPx, widthPx, cellHeightPx, cell.underlineStyle, cell.underlineArgb);
    }
    if (cell.strikethrough) {
        const float thickness = std::max(1.0f, std::round(cellHeightPx * 0.06f));
        const float y = topPx + std::round(cellHeightPx * 0.48f);
        fillRect(leftPx, y, widthPx, thickness, cell.fgArgb);
    }
    if (cell.overline) {
        const float thickness = std::max(1.0f, std::round(cellHeightPx * 0.06f));
        fillRect(leftPx, topPx, widthPx, thickness, cell.fgArgb);
    }
}

void NativeDrawingDirtyRenderer::paintUnderline(
    float leftPx,
    float topPx,
    float widthPx,
    float cellHeightPx,
    int underlineStyle,
    uint32_t colorArgb) {
    const float thickness = std::max(1.0f, std::round(cellHeightPx * 0.07f));
    const float baseY = topPx + cellHeightPx - std::max(thickness * 1.5f, 2.0f);

    switch (underlineStyle) {
        case GHOSTTY_SGR_UNDERLINE_SINGLE:
            fillRect(leftPx, baseY, widthPx, thickness, colorArgb);
            break;
        case GHOSTTY_SGR_UNDERLINE_DOUBLE:
            fillRect(leftPx, baseY - thickness * 1.8f, widthPx, thickness, colorArgb);
            fillRect(leftPx, baseY, widthPx, thickness, colorArgb);
            break;
        case GHOSTTY_SGR_UNDERLINE_DOTTED: {
            const float step = std::max(2.0f, thickness * 2.5f);
            for (float x = leftPx; x < leftPx + widthPx; x += step) {
                fillRect(x, baseY, std::min(thickness, leftPx + widthPx - x), thickness, colorArgb);
            }
            break;
        }
        case GHOSTTY_SGR_UNDERLINE_DASHED: {
            const float dash = std::max(3.0f, cellWidthPx_ * 0.45f);
            const float gap = std::max(2.0f, cellWidthPx_ * 0.25f);
            for (float x = leftPx; x < leftPx + widthPx; x += dash + gap) {
                fillRect(x, baseY, std::min(dash, leftPx + widthPx - x), thickness, colorArgb);
            }
            break;
        }
        case GHOSTTY_SGR_UNDERLINE_CURLY: {
            const float amp = std::max(1.2f, thickness * 1.4f);
            const float waveLen = std::max(4.0f, cellWidthPx_ * 0.8f);
            OH_Drawing_PathReset(scratchPath_.get());
            const int steps = std::max(4, static_cast<int>(std::ceil(widthPx / 2.0f)));
            for (int i = 0; i <= steps; ++i) {
                const float x = leftPx + (widthPx * static_cast<float>(i)) / static_cast<float>(steps);
                const float phase = ((x - leftPx) / waveLen) * 6.2831853f;
                const float y = baseY - amp * 0.5f + std::sin(phase) * amp;
                if (i == 0) {
                    OH_Drawing_PathMoveTo(scratchPath_.get(), x, y);
                } else {
                    OH_Drawing_PathLineTo(scratchPath_.get(), x, y);
                }
            }
            OH_Drawing_PenSetAntiAlias(pen_.get(), true);
            OH_Drawing_PenSetColor(pen_.get(), colorArgb);
            OH_Drawing_PenSetWidth(pen_.get(), thickness);
            OH_Drawing_CanvasAttachPen(canvas_.get(), pen_.get());
            OH_Drawing_CanvasDrawPath(canvas_.get(), scratchPath_.get());
            OH_Drawing_CanvasDetachPen(canvas_.get());
            break;
        }
        default:
            break;
    }
}

void NativeDrawingDirtyRenderer::paintCursorShape(
    float leftPx,
    float topPx,
    float widthPx,
    float cellHeightPx,
    GhosttyCursorStyle style,
    bool /*focused*/,
    uint32_t colorArgb) {
    switch (style) {
        case GHOSTTY_CURSOR_STYLE_BAR: {
            const float barW = std::max(2.0f, std::round(cellWidthPx_ * 0.14f));
            fillRect(leftPx, topPx, barW, cellHeightPx, colorArgb);
            break;
        }
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: {
            const float barH = std::max(2.0f, std::round(cellHeightPx * 0.10f));
            fillRect(leftPx, topPx + cellHeightPx - barH, widthPx, barH, colorArgb);
            break;
        }
        case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: {
            const float stroke = std::max(1.0f, std::round(density_));
            fillRect(leftPx, topPx, widthPx, stroke, colorArgb);
            fillRect(leftPx, topPx + cellHeightPx - stroke, widthPx, stroke, colorArgb);
            fillRect(leftPx, topPx, stroke, cellHeightPx, colorArgb);
            fillRect(leftPx + widthPx - stroke, topPx, stroke, cellHeightPx, colorArgb);
            break;
        }
        case GHOSTTY_CURSOR_STYLE_BLOCK:
            fillRect(leftPx, topPx, widthPx, cellHeightPx, colorArgb);
            break;
        default:
            break;
    }
}

bool NativeDrawingDirtyRenderer::paintBoxOrBlockGlyph(
    uint32_t cp,
    uint32_t fgArgb,
    uint32_t bgArgb,
    float left,
    float top,
    float width,
    float height) {
    if (cp >= 0x2580 && cp <= 0x259F) {
        switch (cp) {
            case 0x2580: fillRect(left, top, width, height * 0.5f, fgArgb); return true;
            case 0x2581: fillRect(left, top + height * 0.875f, width, std::ceil(height * 0.125f), fgArgb); return true;
            case 0x2582: fillRect(left, top + height * 0.75f, width, std::ceil(height * 0.25f), fgArgb); return true;
            case 0x2583: fillRect(left, top + height * 0.625f, width, std::ceil(height * 0.375f), fgArgb); return true;
            case 0x2584: fillRect(left, top + height * 0.5f, width, std::ceil(height * 0.5f), fgArgb); return true;
            case 0x2585: fillRect(left, top + height * 0.375f, width, std::ceil(height * 0.625f), fgArgb); return true;
            case 0x2586: fillRect(left, top + height * 0.25f, width, std::ceil(height * 0.75f), fgArgb); return true;
            case 0x2587: fillRect(left, top + height * 0.125f, width, std::ceil(height * 0.875f), fgArgb); return true;
            case 0x2588: fillRect(left, top, width, height, fgArgb); return true;
            case 0x2589: fillRect(left, top, width * 0.875f, height, fgArgb); return true;
            case 0x258A: fillRect(left, top, width * 0.75f, height, fgArgb); return true;
            case 0x258B: fillRect(left, top, width * 0.625f, height, fgArgb); return true;
            case 0x258C: fillRect(left, top, width * 0.5f, height, fgArgb); return true;
            case 0x258D: fillRect(left, top, width * 0.375f, height, fgArgb); return true;
            case 0x258E: fillRect(left, top, width * 0.25f, height, fgArgb); return true;
            case 0x258F: fillRect(left, top, width * 0.125f, height, fgArgb); return true;
            case 0x2590: fillRect(left + width * 0.5f, top, width * 0.5f, height, fgArgb); return true;
            case 0x2591: fillRect(left, top, width, height, blendArgb(bgArgb, fgArgb, 64)); return true;
            case 0x2592: fillRect(left, top, width, height, blendArgb(bgArgb, fgArgb, 128)); return true;
            case 0x2593: fillRect(left, top, width, height, blendArgb(bgArgb, fgArgb, 192)); return true;
            case 0x2594: fillRect(left, top, width, std::ceil(height * 0.125f), fgArgb); return true;
            case 0x2595: fillRect(left + width * 0.875f, top, std::ceil(width * 0.125f), height, fgArgb); return true;
            case 0x2596: fillRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb); return true;
            case 0x2597: fillRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb); return true;
            case 0x2598: fillRect(left, top, width * 0.5f, height * 0.5f, fgArgb); return true;
            case 0x2599:
                fillRect(left, top, width * 0.5f, height, fgArgb);
                fillRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb);
                return true;
            case 0x259A:
                fillRect(left, top, width * 0.5f, height * 0.5f, fgArgb);
                fillRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb);
                return true;
            case 0x259B:
                fillRect(left, top, width, height * 0.5f, fgArgb);
                fillRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb);
                return true;
            case 0x259C:
                fillRect(left, top, width, height * 0.5f, fgArgb);
                fillRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb);
                return true;
            case 0x259D: fillRect(left + width * 0.5f, top, width * 0.5f, height * 0.5f, fgArgb); return true;
            case 0x259E:
                fillRect(left + width * 0.5f, top, width * 0.5f, height * 0.5f, fgArgb);
                fillRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb);
                return true;
            case 0x259F:
                fillRect(left + width * 0.5f, top, width * 0.5f, height, fgArgb);
                fillRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fgArgb);
                return true;
            default:
                break;
        }
    }

    if (cp == 0x2571 || cp == 0x2572 || cp == 0x2573) {
        OH_Drawing_PenSetAntiAlias(pen_.get(), true);
        OH_Drawing_PenSetColor(pen_.get(), fgArgb);
        OH_Drawing_PenSetWidth(pen_.get(), std::max(1.0f, std::round(std::min(width, height) * 0.08f)));
        OH_Drawing_CanvasAttachPen(canvas_.get(), pen_.get());
        if (cp == 0x2571 || cp == 0x2573) {
            OH_Drawing_CanvasDrawLine(canvas_.get(), left, top + height, left + width, top);
        }
        if (cp == 0x2572 || cp == 0x2573) {
            OH_Drawing_CanvasDrawLine(canvas_.get(), left, top, left + width, top + height);
        }
        OH_Drawing_CanvasDetachPen(canvas_.get());
        return true;
    }

    const BoxEdges edges = LookupBoxEdges(cp);
    if (edges.up == BoxLineKind::None && edges.right == BoxLineKind::None &&
        edges.down == BoxLineKind::None && edges.left == BoxLineKind::None) {
        return false;
    }

    const float lightH = std::max(1.0f, std::round(height * 0.08f));
    const float heavyH = std::max(lightH + 1.0f, std::round(height * 0.14f));
    const float lightW = std::max(1.0f, std::round(width * 0.08f));
    const float heavyW = std::max(lightW + 1.0f, std::round(width * 0.14f));

    auto drawH = [&](float x, float w, BoxLineKind kind) {
        if (kind == BoxLineKind::None) {
            return;
        }
        const float thick = (kind == BoxLineKind::Heavy) ? heavyH : lightH;
        const float cy = top + std::floor((height - thick) * 0.5f);
        if (kind == BoxLineKind::Double) {
            const float gap = std::max(1.0f, lightH);
            fillRect(x, cy - gap, w, lightH, fgArgb);
            fillRect(x, cy + gap, w, lightH, fgArgb);
        } else {
            fillRect(x, cy, w, thick, fgArgb);
        }
    };
    auto drawV = [&](float y, float h, BoxLineKind kind) {
        if (kind == BoxLineKind::None) {
            return;
        }
        const float thick = (kind == BoxLineKind::Heavy) ? heavyW : lightW;
        const float cx = left + std::floor((width - thick) * 0.5f);
        if (kind == BoxLineKind::Double) {
            const float gap = std::max(1.0f, lightW);
            fillRect(cx - gap, y, lightW, h, fgArgb);
            fillRect(cx + gap, y, lightW, h, fgArgb);
        } else {
            fillRect(cx, y, thick, h, fgArgb);
        }
    };

    drawH(left, width * 0.5f, edges.left);
    drawH(left + width * 0.5f, width * 0.5f, edges.right);
    drawV(top, height * 0.5f, edges.up);
    drawV(top + height * 0.5f, height * 0.5f, edges.down);
    return true;
}

void NativeDrawingDirtyRenderer::fillRect(
    float leftPx,
    float topPx,
    float widthPx,
    float heightPx,
    uint32_t colorArgb) {
    if (widthPx <= 0.0f || heightPx <= 0.0f) {
        return;
    }
    OH_Drawing_BrushSetColor(brush_.get(), colorArgb);
    OH_Drawing_CanvasAttachBrush(canvas_.get(), brush_.get());
    OH_Drawing_RectSetLeft(scratchRect_.get(), leftPx);
    OH_Drawing_RectSetTop(scratchRect_.get(), topPx);
    OH_Drawing_RectSetRight(scratchRect_.get(), leftPx + widthPx);
    OH_Drawing_RectSetBottom(scratchRect_.get(), topPx + heightPx);
    OH_Drawing_CanvasDrawRect(canvas_.get(), scratchRect_.get());
    OH_Drawing_CanvasDetachBrush(canvas_.get());
}

NativeDrawingDirtyRenderer::CachedGlyph* NativeDrawingDirtyRenderer::getOrCreateGlyphLayout(
    const std::string& text,
    uint32_t fgArgb,
    bool bold,
    bool italic,
    uint8_t span) {
    if (!fontCollection_) {
        return nullptr;
    }

    GlyphKey key;
    key.text = text;
    key.fgArgb = fgArgb;
    key.styleBits = static_cast<uint8_t>((bold ? 1 : 0) | (italic ? 2 : 0));
    key.span = span;

    auto existing = glyphCache_.find(key);
    if (existing != glyphCache_.end()) {
        existing->second.lastUsedFrame = frameCounter_;
        return &existing->second;
    }

    using TypoStylePtr =
        std::unique_ptr<OH_Drawing_TypographyStyle, HandleDeleter<OH_Drawing_TypographyStyle, OH_Drawing_DestroyTypographyStyle>>;
    using TextStylePtr =
        std::unique_ptr<OH_Drawing_TextStyle, HandleDeleter<OH_Drawing_TextStyle, OH_Drawing_DestroyTextStyle>>;
    using HandlerPtr =
        std::unique_ptr<OH_Drawing_TypographyCreate, HandleDeleter<OH_Drawing_TypographyCreate, OH_Drawing_DestroyTypographyHandler>>;

    TypoStylePtr typoStyle(OH_Drawing_CreateTypographyStyle());
    TextStylePtr textStyle(OH_Drawing_CreateTextStyle());
    if (!typoStyle || !textStyle) {
        return nullptr;
    }

    OH_Drawing_SetTypographyTextDirection(typoStyle.get(), TEXT_DIRECTION_LTR);
    OH_Drawing_SetTypographyTextAlign(typoStyle.get(), TEXT_ALIGN_START);
    OH_Drawing_SetTypographyTextMaxLines(typoStyle.get(), 1);

    OH_Drawing_SetTextStyleColor(textStyle.get(), fgArgb);
    OH_Drawing_SetTextStyleFontSize(textStyle.get(), std::max(1.0, static_cast<double>(fontSizePx_ * density_)));
    OH_Drawing_SetTextStyleFontWeight(textStyle.get(), bold ? FONT_WEIGHT_700 : FONT_WEIGHT_400);
    OH_Drawing_SetTextStyleFontStyle(textStyle.get(), italic ? FONT_STYLE_ITALIC : FONT_STYLE_NORMAL);
    OH_Drawing_SetTextStyleBaseLine(textStyle.get(), TEXT_BASELINE_ALPHABETIC);

    std::vector<const char*> families;
    families.reserve(fallbackFontFamilies_.size() + 5);
    families.push_back(primaryFontFamily_.c_str());
    for (const auto& f : fallbackFontFamilies_) {
        families.push_back(f.c_str());
    }
    families.push_back("monospace");
    families.push_back("HarmonyOS Sans SC");
    families.push_back("Noto Color Emoji");
    families.push_back("sans-serif");
    OH_Drawing_SetTextStyleFontFamilies(textStyle.get(), static_cast<int>(families.size()), families.data());
    OH_Drawing_SetTextStyleLocale(textStyle.get(), "zh-Hans");

    HandlerPtr handler(OH_Drawing_CreateTypographyHandler(typoStyle.get(), fontCollection_.get()));
    if (!handler) {
        return nullptr;
    }

    const std::string content = key.text.empty() ? std::string(" ") : key.text;
    OH_Drawing_TypographyHandlerPushTextStyle(handler.get(), textStyle.get());
    OH_Drawing_TypographyHandlerAddText(handler.get(), content.c_str());
    OH_Drawing_TypographyHandlerPopTextStyle(handler.get());

    TypographyPtr typography(OH_Drawing_CreateTypography(handler.get()));
    if (!typography) {
        return nullptr;
    }

    const double layoutWidth = std::max(1.0, static_cast<double>(cellWidthPx_ * static_cast<float>(span) * 1.5f));
    OH_Drawing_TypographyLayout(typography.get(), layoutWidth);

    CachedGlyph entry;
    entry.width = static_cast<float>(std::max(0.0, OH_Drawing_TypographyGetLongestLine(typography.get())));
    entry.height = static_cast<float>(std::max(0.0, OH_Drawing_TypographyGetHeight(typography.get())));
    entry.lastUsedFrame = frameCounter_;
    entry.typography = std::move(typography);

    auto [it, _] = glyphCache_.emplace(std::move(key), std::move(entry));
    return &it->second;
}

bool NativeDrawingDirtyRenderer::presentDirtyRegion(
    uint32_t minY,
    uint32_t maxY,
    bool forceFullBlit) {
    OHNativeWindowBuffer* rawBuffer = nullptr;
    int fenceFd = -1;
    if (OH_NativeWindow_NativeWindowRequestBuffer(window_, &rawBuffer, &fenceFd) != 0 || rawBuffer == nullptr) {
        OH_LOG_ERROR(LOG_APP, "NativeWindowRequestBuffer failed frame=%{public}llu",
                     static_cast<unsigned long long>(frameCounter_));
        return false;
    }
    NativeBufferGuard guard(window_, rawBuffer, fenceFd);

    OH_NativeBuffer* nativeBuffer = nullptr;
    if (OH_NativeBuffer_FromNativeWindowBuffer(rawBuffer, &nativeBuffer) != 0 || nativeBuffer == nullptr) {
        OH_LOG_ERROR(LOG_APP, "FromNativeWindowBuffer failed");
        return false;
    }
    guard.setNativeBuffer(nativeBuffer);

    OH_NativeBuffer_Config config{};
    OH_NativeBuffer_GetConfig(nativeBuffer, &config);
    const uint32_t bufWidth = static_cast<uint32_t>(std::max(0, config.width));
    const uint32_t bufHeight = static_cast<uint32_t>(std::max(0, config.height));
    if (config.format != backingFormat_ || bufWidth != backingWidthPx_ || bufHeight != backingHeightPx_) {
        OH_LOG_ERROR(LOG_APP,
                     "NativeBuffer mismatch: buf=%ux%u fmt=%d backing=%ux%u fmt=%d",
                     bufWidth, bufHeight, config.format,
                     backingWidthPx_, backingHeightPx_, backingFormat_);
        preferredFormat_ = config.format;
        widthPx_ = bufWidth > 0 ? bufWidth : widthPx_;
        heightPx_ = bufHeight > 0 ? bufHeight : heightPx_;
        clearBufferSyncState();
        fullRepaintPending_ = true;
        return false;
    }

    void* pixels = nullptr;
    if (OH_NativeBuffer_Map(nativeBuffer, &pixels) != 0 || pixels == nullptr) {
        OH_LOG_ERROR(LOG_APP, "OH_NativeBuffer_Map failed");
        return false;
    }
    guard.setMapped(true);

    const uint32_t seqNum = OH_NativeBuffer_GetSeqNum(nativeBuffer);
    uint32_t syncMinY = 0;
    uint32_t syncMaxY = bufHeight;
    bool partialBlit = false;

    const uint64_t lastGen = lookupBufferSyncedGen(seqNum);
    if (!forceFullBlit &&
        lastGen > 0 &&
        backingGen_ > lastGen &&
        (backingGen_ - lastGen) <= kDirtyHistoryCap) {
        uint32_t uMinY = bufHeight;
        uint32_t uMaxY = 0;
        bool needFull = false;
        size_t matched = 0;
        for (const auto& rec : dirtyHistory_) {
            if (rec.gen > lastGen && rec.gen <= backingGen_) {
                ++matched;
                if (rec.full) {
                    needFull = true;
                    break;
                }
                uMinY = std::min(uMinY, rec.minY);
                uMaxY = std::max(uMaxY, rec.maxY);
            }
        }
        if (!needFull && matched == (backingGen_ - lastGen) && uMinY < uMaxY && uMinY < bufHeight) {
            syncMinY = uMinY;
            syncMaxY = std::min(uMaxY, bufHeight);
            partialBlit = (syncMinY > 0 || syncMaxY < bufHeight);
        }
    } else if (!forceFullBlit && lastGen == backingGen_ && minY < maxY) {
        syncMinY = minY;
        syncMaxY = std::min(maxY, bufHeight);
        partialBlit = (syncMinY > 0 || syncMaxY < bufHeight);
    }

    const size_t srcRowBytes = static_cast<size_t>(backingWidthPx_) * sizeof(uint32_t);
    const size_t dstStride = static_cast<size_t>(std::max(0, config.stride));
    const uint8_t* srcBase = backingPixels_.data();
    auto* dstBase = static_cast<uint8_t*>(pixels);

    if (dstStride == srcRowBytes) {
        const uint32_t rowCount = syncMaxY - syncMinY;
        if (rowCount > 0) {
            std::memcpy(
                dstBase + static_cast<size_t>(syncMinY) * dstStride,
                srcBase + static_cast<size_t>(syncMinY) * srcRowBytes,
                static_cast<size_t>(rowCount) * srcRowBytes);
        }
    } else if (dstStride >= srcRowBytes) {
        for (uint32_t y = syncMinY; y < syncMaxY; ++y) {
            std::memcpy(
                dstBase + static_cast<size_t>(y) * dstStride,
                srcBase + static_cast<size_t>(y) * srcRowBytes,
                srcRowBytes);
        }
    }

    guard.unmapIfNeeded();

    Region::Rect dirtyRect{
        0,
        static_cast<int32_t>(syncMinY),
        backingWidthPx_,
        syncMaxY > syncMinY ? syncMaxY - syncMinY : bufHeight,
    };
    Region dirtyRegion{};
    if (partialBlit && dirtyRect.h > 0) {
        dirtyRegion.rects = &dirtyRect;
        dirtyRegion.rectNumber = 1;
    }

    const int32_t flushRet = OH_NativeWindow_NativeWindowFlushBuffer(
        window_, rawBuffer, guard.fenceFd(), dirtyRegion);
    if (flushRet != 0) {
        OH_LOG_ERROR(LOG_APP, "NativeWindowFlushBuffer failed ret=%d", flushRet);
        return false;
    }

    guard.releaseAfterFlush();
    recordBufferSyncedGen(seqNum, backingGen_);
    return true;
}

bool NativeDrawingDirtyRenderer::rowIdsEqual(const GhosttyRenderStateRowId& a, const GhosttyRenderStateRowId& b) {
    return a.bits[0] == b.bits[0] && a.bits[1] == b.bits[1];
}

uint32_t NativeDrawingDirtyRenderer::packArgb(uint8_t a, uint8_t r, uint8_t g, uint8_t b) {
    return (static_cast<uint32_t>(a) << 24) |
           (static_cast<uint32_t>(r) << 16) |
           (static_cast<uint32_t>(g) << 8) |
           static_cast<uint32_t>(b);
}

uint32_t NativeDrawingDirtyRenderer::rgbToArgb(const GhosttyColorRgb& rgb, uint8_t alpha) {
    return packArgb(alpha, rgb.r, rgb.g, rgb.b);
}

uint32_t NativeDrawingDirtyRenderer::blendArgb(uint32_t dstArgb, uint32_t srcArgb, uint8_t srcAlpha) {
    const uint32_t inv = 255u - srcAlpha;
    const uint32_t dr = (dstArgb >> 16) & 0xFFu;
    const uint32_t dg = (dstArgb >> 8) & 0xFFu;
    const uint32_t db = dstArgb & 0xFFu;
    const uint32_t sr = (srcArgb >> 16) & 0xFFu;
    const uint32_t sg = (srcArgb >> 8) & 0xFFu;
    const uint32_t sb = srcArgb & 0xFFu;
    const uint8_t r = static_cast<uint8_t>((dr * inv + sr * srcAlpha) / 255u);
    const uint8_t g = static_cast<uint8_t>((dg * inv + sg * srcAlpha) / 255u);
    const uint8_t b = static_cast<uint8_t>((db * inv + sb * srcAlpha) / 255u);
    return packArgb(0xFFu, r, g, b);
}

uint32_t NativeDrawingDirtyRenderer::pickContrastingFg(uint32_t bgArgb) {
    const uint32_t r = (bgArgb >> 16) & 0xFFu;
    const uint32_t g = (bgArgb >> 8) & 0xFFu;
    const uint32_t b = bgArgb & 0xFFu;
    const uint32_t luma = (299u * r + 587u * g + 114u * b) / 1000u;
    return luma >= 128u ? 0xFF1A1B26u : 0xFFC0CAF5u;
}

}  // namespace podpilot::ghostty
