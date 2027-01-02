// SPDX-License-Identifier: Apache-2.0
// Copyright (c) PodPilot Contributors. All rights reserved.

#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

#include <ghostty/vt/color.h>
#include <ghostty/vt/render.h>
#include <ghostty/vt/sgr.h>
#include <ghostty/vt/style.h>
#include <native_buffer/native_buffer.h>
#include <native_drawing/drawing_bitmap.h>
#include <native_drawing/drawing_brush.h>
#include <native_drawing/drawing_canvas.h>
#include <native_drawing/drawing_font.h>
#include <native_drawing/drawing_font_collection.h>
#include <native_drawing/drawing_path.h>
#include <native_drawing/drawing_pen.h>
#include <native_drawing/drawing_rect.h>
#include <native_drawing/drawing_text_typography.h>
#include <native_drawing/drawing_typeface.h>
#include <native_window/external_window.h>

#include "surface_renderer.h"

namespace podpilot::ghostty {

/**
 * First-party dirty-row CPU/OH_Drawing surface renderer over libghostty-vt (vt-1.1.0).
 *
 * Threading contract:
 * - Call all methods from the render thread (or while externally serialized).
 * - Never performs IME or clipboard operations.
 * - The bound GhosttyRenderState is non-owning; the caller must ensure it is not
 *   mutated by ghostty_render_state_update() concurrently with renderState()/renderDirtyFrame().
 */
class NativeDrawingDirtyRenderer final : public ISurfaceRenderer {
public:
    explicit NativeDrawingDirtyRenderer(GhosttyRenderState renderState = nullptr);
    ~NativeDrawingDirtyRenderer() override;

    NativeDrawingDirtyRenderer(const NativeDrawingDirtyRenderer&) = delete;
    NativeDrawingDirtyRenderer& operator=(const NativeDrawingDirtyRenderer&) = delete;
    NativeDrawingDirtyRenderer(NativeDrawingDirtyRenderer&&) = delete;
    NativeDrawingDirtyRenderer& operator=(NativeDrawingDirtyRenderer&&) = delete;

    // ISurfaceRenderer overrides
    bool init(OHNativeWindow* window, uint32_t widthPx, uint32_t heightPx) override;
    void resize(uint32_t widthPx, uint32_t heightPx) override;
    void setFontSize(float fontSizePx) override;
    void setDensity(float density) override;
    void setColors(const RendererColorConfig& colors) override;
    void renderDirtyFrame() override;
    void destroy() override;
    float cellWidthPx() const override { return cellWidthPx_; }
    float cellHeightPx() const override { return cellHeightPx_; }

    void setCursorConfig(const RendererCursorConfig& config) override;
    void setSelection(const RendererSelectionRange& selection) override;
    void setSearchMatches(const std::vector<RendererSearchMatch>& matches) override;
    void setFocused(bool focused) override;
    void setSubpixelScrollOffset(float offsetPx) override;
    void invalidate() override;
    RendererCursorRect getLastCursorRect() const override { return lastCursorRect_; }
    bool hasPendingDamage() const override { return fullRepaintPending_; }

    // vt-1.1.0 integration helpers
    void setRenderState(GhosttyRenderState renderState);
    bool renderState(GhosttyRenderState state);

    bool setPrimaryFont(const char* familyName, const char* filePath);
    bool registerFallbackFont(const char* familyName, const char* filePath);

    // Lightweight counters for benchmarking / diagnostics
    uint64_t framesPresented() const { return framesPresented_; }
    uint64_t lastDirtyRowCount() const { return lastDirtyRowCount_; }
    uint64_t lastFullRepaintCount() const { return fullRepaintCount_; }
    bool lastRenderNeededFullRepaint() const { return lastRenderFull_; }

private:
    template <typename T, void (*DestroyFn)(T*)>
    struct HandleDeleter {
        void operator()(T* ptr) const noexcept {
            if (ptr != nullptr) {
                DestroyFn(ptr);
            }
        }
    };

    using CanvasPtr = std::unique_ptr<OH_Drawing_Canvas, HandleDeleter<OH_Drawing_Canvas, OH_Drawing_CanvasDestroy>>;
    using BrushPtr = std::unique_ptr<OH_Drawing_Brush, HandleDeleter<OH_Drawing_Brush, OH_Drawing_BrushDestroy>>;
    using PenPtr = std::unique_ptr<OH_Drawing_Pen, HandleDeleter<OH_Drawing_Pen, OH_Drawing_PenDestroy>>;
    using RectPtr = std::unique_ptr<OH_Drawing_Rect, HandleDeleter<OH_Drawing_Rect, OH_Drawing_RectDestroy>>;
    using PathPtr = std::unique_ptr<OH_Drawing_Path, HandleDeleter<OH_Drawing_Path, OH_Drawing_PathDestroy>>;
    using BitmapPtr = std::unique_ptr<OH_Drawing_Bitmap, HandleDeleter<OH_Drawing_Bitmap, OH_Drawing_BitmapDestroy>>;
    using FontCollectionPtr = std::unique_ptr<OH_Drawing_FontCollection, HandleDeleter<OH_Drawing_FontCollection, OH_Drawing_DestroyFontCollection>>;
    using TypefacePtr = std::unique_ptr<OH_Drawing_Typeface, HandleDeleter<OH_Drawing_Typeface, OH_Drawing_TypefaceDestroy>>;
    using FontPtr = std::unique_ptr<OH_Drawing_Font, HandleDeleter<OH_Drawing_Font, OH_Drawing_FontDestroy>>;
    using TypographyPtr = std::unique_ptr<OH_Drawing_Typography, HandleDeleter<OH_Drawing_Typography, OH_Drawing_DestroyTypography>>;

    struct RowIteratorDeleter {
        void operator()(GhosttyRenderStateRowIterator ptr) const noexcept {
            if (ptr != nullptr) {
                ghostty_render_state_row_iterator_free(ptr);
            }
        }
    };

    struct RowCellsDeleter {
        void operator()(GhosttyRenderStateRowCells ptr) const noexcept {
            if (ptr != nullptr) {
                ghostty_render_state_row_cells_free(ptr);
            }
        }
    };

    using RowIteratorPtr = std::unique_ptr<GhosttyRenderStateRowIteratorImpl, RowIteratorDeleter>;
    using RowCellsPtr = std::unique_ptr<GhosttyRenderStateRowCellsImpl, RowCellsDeleter>;

    struct RowSelectionSpan {
        bool active = false;
        int32_t startCol = 0;
        int32_t endCol = -1;

        bool operator==(const RowSelectionSpan& other) const {
            return active == other.active &&
                   startCol == other.startCol &&
                   endCol == other.endCol;
        }
        bool operator!=(const RowSelectionSpan& other) const {
            return !(*this == other);
        }
    };

    struct RowSearchSpan {
        int32_t startCol = 0;
        int32_t endCol = -1;
        bool selected = false;

        bool operator==(const RowSearchSpan& other) const {
            return startCol == other.startCol &&
                   endCol == other.endCol &&
                   selected == other.selected;
        }
    };

    struct CellRecord {
        std::string utf8;
        uint32_t codepoint = 0;
        uint32_t fgArgb = 0xFFFFFFFF;
        uint32_t bgArgb = 0xFF000000;
        uint32_t underlineArgb = 0xFFFFFFFF;
        uint8_t span = 1;
        bool skip = false;
        bool hasText = false;
        bool bold = false;
        bool italic = false;
        bool faint = false;
        bool invisible = false;
        bool strikethrough = false;
        bool overline = false;
        bool selected = false;
        uint8_t searchKind = 0;  // 0 = none, 1 = match, 2 = active selected match
        int underlineStyle = GHOSTTY_SGR_UNDERLINE_NONE;
    };

    struct GlyphKey {
        std::string text;
        uint32_t fgArgb = 0;
        uint8_t styleBits = 0;
        uint8_t span = 1;

        bool operator==(const GlyphKey& other) const {
            return fgArgb == other.fgArgb &&
                   styleBits == other.styleBits &&
                   span == other.span &&
                   text == other.text;
        }
    };

    struct GlyphKeyHash {
        size_t operator()(const GlyphKey& key) const noexcept;
    };

    struct CachedGlyph {
        TypographyPtr typography;
        float width = 0.0f;
        float height = 0.0f;
        uint64_t lastUsedFrame = 0;
    };

    struct DirtyBandRecord {
        uint64_t gen = 0;
        uint32_t minY = 0;
        uint32_t maxY = 0;
        bool full = false;
    };

    struct BufferSyncSlot {
        uint32_t seqNum = 0;
        uint64_t gen = 0;
        bool valid = false;
    };

    bool configureWindow();
    bool ensureDrawingObjects();
    bool ensureFontCollection();
    bool ensureRenderIterators();
    bool ensureBackingBuffer(uint32_t widthPx, uint32_t heightPx, int32_t format);
    void destroyBackingBuffer();
    void destroyFonts();
    void destroyGlyphCache();
    void trimGlyphCache();
    void updateCellMetrics();
    void loadDefaultSystemFonts();
    void clearBufferSyncState();
    uint64_t lookupBufferSyncedGen(uint32_t seqNum) const;
    void recordBufferSyncedGen(uint32_t seqNum, uint64_t gen);

    void resolveThemeColors(const GhosttyRenderStateColors& rsColors,
                            uint32_t& themeBgArgb,
                            uint32_t& themeFgArgb,
                            uint32_t& cursorBgArgb,
                            uint32_t& cursorFgArgb);
    RowSelectionSpan computeExternalRowSelection(int32_t row, int32_t cols) const;
    void computeRowSearchSpans(int32_t row, int32_t cols, std::vector<RowSearchSpan>& out) const;
    int32_t detectCleanScrollShift(const std::vector<GhosttyRenderStateRowId>& currentIds, int32_t rows) const;
    bool blitScrollBackingPixels(int32_t shiftRows, int32_t rows);
    void decodeRow(GhosttyRenderStateRowIterator rowIt,
                   GhosttyRenderStateRowCells cellsHandle,
                   int32_t row,
                   int32_t cols,
                   const GhosttyRenderStateColors& rsColors,
                   uint32_t themeBgArgb,
                   uint32_t themeFgArgb,
                   const RowSelectionSpan& selection,
                   const std::vector<RowSearchSpan>& searchSpans);
    void paintRow(int32_t row,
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
                  uint32_t cursorFgArgb);
    void paintDecorations(float leftPx, float topPx, float widthPx, float cellHeightPx,
                          const CellRecord& cell);
    void paintUnderline(float leftPx, float topPx, float widthPx, float cellHeightPx,
                        int underlineStyle, uint32_t colorArgb);
    void paintCursorShape(float leftPx, float topPx, float widthPx, float cellHeightPx,
                          GhosttyCursorStyle style, bool focused, uint32_t colorArgb);
    bool paintBoxOrBlockGlyph(uint32_t codepoint, uint32_t fgArgb, uint32_t bgArgb,
                              float leftPx, float topPx, float widthPx, float cellHeightPx);
    void fillRect(float leftPx, float topPx, float widthPx, float heightPx, uint32_t colorArgb);
    CachedGlyph* getOrCreateGlyphLayout(const std::string& text,
                                        uint32_t fgArgb,
                                        bool bold,
                                        bool italic,
                                        uint8_t span);
    bool presentDirtyRegion(uint32_t minY, uint32_t maxY, bool forceFullBlit);

    static bool rowIdsEqual(const GhosttyRenderStateRowId& a, const GhosttyRenderStateRowId& b);
    static uint32_t packArgb(uint8_t a, uint8_t r, uint8_t g, uint8_t b);
    static uint32_t rgbToArgb(const GhosttyColorRgb& rgb, uint8_t alpha = 0xFF);
    static uint32_t blendArgb(uint32_t dstArgb, uint32_t srcArgb, uint8_t srcAlpha);
    static uint32_t pickContrastingFg(uint32_t bgArgb);

    OHNativeWindow* window_ = nullptr;
    GhosttyRenderState boundRenderState_ = nullptr;

    uint32_t widthPx_ = 0;
    uint32_t heightPx_ = 0;
    float fontSizePx_ = 14.0f;
    float density_ = 1.0f;
    float cellWidthPx_ = 8.4f;
    float cellHeightPx_ = 16.8f;
    float monoBaselineOffsetPx_ = 12.0f;
    float subpixelScrollOffsetPx_ = 0.0f;

    RendererColorConfig colorConfig_{};
    RendererCursorConfig cursorConfig_{};
    RendererSelectionRange externalSelection_{};
    std::vector<RendererSearchMatch> searchMatches_;
    bool searchMatchesDirty_ = false;
    bool hasColorConfigOverride_ = false;
    bool hasLastTerminalDefaults_ = false;
    GhosttyColorRgb lastTerminalBg_{};
    GhosttyColorRgb lastTerminalFg_{};

    CanvasPtr canvas_;
    BrushPtr brush_;
    PenPtr pen_;
    RectPtr scratchRect_;
    PathPtr scratchPath_;
    FontCollectionPtr fontCollection_;
    TypefacePtr monoTypeface_;
    FontPtr monoFontRegular_;
    FontPtr monoFontBold_;
    RowIteratorPtr rowIterator_;
    RowCellsPtr rowCells_;

    std::string primaryFontFamily_ = "PodPilotMono";
    std::vector<std::string> fallbackFontFamilies_;
    bool systemFontsLoaded_ = false;
    bool monoMetricsValid_ = false;

    std::unordered_map<GlyphKey, CachedGlyph, GlyphKeyHash> glyphCache_;
    std::vector<CellRecord> rowCellsScratch_;
    std::vector<OH_Drawing_Point2D> asciiPosScratch_;
    std::vector<uint8_t> utf8Scratch_;

    std::vector<uint8_t> backingPixels_;
    BitmapPtr backingBitmap_;
    uint32_t backingWidthPx_ = 0;
    uint32_t backingHeightPx_ = 0;
    int32_t backingFormat_ = NATIVEBUFFER_PIXEL_FMT_RGBA_8888;
    int32_t preferredFormat_ = NATIVEBUFFER_PIXEL_FMT_RGBA_8888;

    static constexpr size_t kDirtyHistoryCap = 16;
    static constexpr size_t kSyncedGenCap = 16;
    uint64_t backingGen_ = 0;
    std::array<DirtyBandRecord, kDirtyHistoryCap> dirtyHistory_{};
    size_t dirtyHistoryHead_ = 0;
    std::array<BufferSyncSlot, kSyncedGenCap> syncedBuffers_{};
    size_t syncedBufferCursor_ = 0;

    std::vector<uint8_t> rowDirtyBits_;
    std::vector<GhosttyRenderStateRowId> prevRowIds_;
    std::vector<RowSelectionSpan> prevRowSelections_;
    std::vector<std::vector<RowSearchSpan>> prevRowSearchSpans_;
    int32_t prevCols_ = 0;
    int32_t prevRows_ = 0;
    int32_t prevCursorRow_ = -1;
    int32_t prevCursorCol_ = -1;
    bool prevCursorVisible_ = false;
    bool prevFocused_ = true;
    GhosttyCursorStyle prevCursorStyle_ = GHOSTTY_CURSOR_STYLE_BLOCK;
    RendererColorConfig prevColorConfig_{};
    RendererSelectionRange prevExternalSelection_{};
    uint32_t prevResolvedBgArgb_ = 0;
    uint32_t prevResolvedFgArgb_ = 0;
    uint32_t prevResolvedCursorBgArgb_ = 0;
    uint32_t prevResolvedCursorFgArgb_ = 0;
    float prevFontSizePx_ = 0.0f;
    float prevDensity_ = 0.0f;

    bool fullRepaintPending_ = true;
    bool lastRenderFull_ = false;
    RendererCursorRect lastCursorRect_{};
    uint64_t frameCounter_ = 0;
    uint64_t framesPresented_ = 0;
    uint64_t lastDirtyRowCount_ = 0;
    uint64_t fullRepaintCount_ = 0;
};

}  // namespace podpilot::ghostty
