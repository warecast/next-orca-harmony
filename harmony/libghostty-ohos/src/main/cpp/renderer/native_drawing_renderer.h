#pragma once

#include <native_window/external_window.h>
#include <native_buffer/native_buffer.h>
#include <native_drawing/drawing_bitmap.h>
#include <native_drawing/drawing_brush.h>
#include <native_drawing/drawing_canvas.h>
#include <native_drawing/drawing_font.h>
#include <native_drawing/drawing_font_collection.h>
#include <native_drawing/drawing_rect.h>
#include <native_drawing/drawing_register_font.h>
#include <native_drawing/drawing_text_blob.h>
#include <native_drawing/drawing_text_typography.h>
#include <native_drawing/drawing_typeface.h>
#include <array>
#include <atomic>
#include <unordered_map>
#include <string>
#include <cstdint>
#include "renderer.h"

class NativeDrawingRenderer : public Renderer {
public:
    NativeDrawingRenderer();
    ~NativeDrawingRenderer() override;

    bool init(OHNativeWindow* window, uint32_t width, uint32_t height) override;
    void cleanup() override;
    void resize(uint32_t width, uint32_t height) override;

    bool loadFontAtlas(NativeResourceManager* resourceManager, const std::string& filesDir) override;

    void beginFrame() override;
    void renderGrid(const std::vector<Cell>& cells, int cols, int rows,
                    int cursorRow, int cursorCol, bool cursorVisible) override;
    void endFrame() override;
    void invalidateFrameCache() override;
    void setSubpixelScroll(
        float offsetPx,
        const std::vector<Cell>* topOverscan,
        const std::vector<Cell>* bottomOverscan) override;

protected:
    void updateCellDimensions() override;

private:
    enum class LineStyle : uint8_t {
        None,
        Light,
        Heavy,
        Double,
    };

    struct BoxGlyphEdges {
        LineStyle up = LineStyle::None;
        LineStyle right = LineStyle::None;
        LineStyle down = LineStyle::None;
        LineStyle left = LineStyle::None;
    };

    struct GlyphKey {
        std::string text;
        uint32_t fg = 0;
        uint8_t styleBits = 0;
        uint8_t span = 1;

        bool operator==(const GlyphKey& other) const {
            return text == other.text &&
                   fg == other.fg &&
                   styleBits == other.styleBits &&
                   span == other.span;
        }
    };

    struct GlyphKeyHash {
        size_t operator()(const GlyphKey& key) const;
    };

    struct GlyphLayout {
        OH_Drawing_Typography* typography = nullptr;
        float width = 0.0f;
        float height = 0.0f;
        uint64_t lastUsedFrame = 0;
    };

    bool configureWindow();
    bool ensureDrawingObjects();
    bool ensureBackingBuffer(uint32_t width, uint32_t height, int32_t format, int rows);
    void clearBufferSyncedGen();
    uint64_t lookupBufferSyncedGen(uint32_t seqNum) const;
    void recordBufferSyncedGen(uint32_t seqNum, uint64_t gen);
    void applyPendingInvalidation();
    void destroyBackingBuffer();
    void destroyMonoFonts();
    void destroyGlyphCache();
    void trimGlyphCache();
    uint64_t hashRow(const std::vector<Cell>& cells, int row, int cols,
                     bool drawCursor, int cursorRow, int cursorCol, bool& isBlank) const;
    void paintRowContent(const Cell* rowCells, int cols, int rowIndex, float top,
                         float cellWidth, float cellHeight,
                         bool drawCursor, int cursorRow, int cursorCol,
                         bool clearStrip, float stripHeight,
                         std::vector<uint8_t>& geometryMask);
    GlyphLayout* getGlyphLayout(const std::string& text, const CellAttributes& attrs, uint8_t span);
    bool paintBuiltinGlyph(const Cell& cell, const CellAttributes& attrs, float left, float top, float width, float height);
    void paintCellBackground(float left, float top, float width, float height, uint32_t color);
    void paintCursor(float left, float top, float width, float height, uint32_t color);
    void paintBuiltinRect(float left, float top, float width, float height, uint32_t color);
    void paintBuiltinLineHorizontal(float left, float top, float width, float cellHeight, LineStyle style, bool upperHalf, bool lowerHalf, uint32_t color);
    void paintBuiltinLineVertical(float left, float top, float cellWidth, float height, LineStyle style, bool leftHalf, bool rightHalf, uint32_t color);
    void paintBuiltinDiagonal(float left, float top, float width, float height, bool forwardSlash, uint32_t color);
    static BoxGlyphEdges getBoxGlyphEdges(uint32_t codepoint);
    static uint32_t blendColor(uint32_t bg, uint32_t fg, uint8_t alpha);
    static uint8_t makeStyleBits(const CellAttributes& attrs);
    static std::string cellText(const Cell& cell);

    OHNativeWindow* m_window = nullptr;
    OHNativeWindowBuffer* m_currentBuffer = nullptr;
    OH_NativeBuffer* m_currentNativeBuffer = nullptr;
    void* m_currentPixels = nullptr;
    OH_NativeBuffer_Config m_currentConfig {};
    int m_currentFenceFd = -1;
    uint64_t m_currentFrameId = 0;

    OH_Drawing_Canvas* m_canvas = nullptr;
    OH_Drawing_Brush* m_brush = nullptr;
    OH_Drawing_Rect* m_rect = nullptr;
    OH_Drawing_FontCollection* m_fontCollection = nullptr;
    OH_Drawing_Typeface* m_monoTypeface = nullptr;
    OH_Drawing_Font* m_monoFontRegular = nullptr;
    OH_Drawing_Font* m_monoFontBold = nullptr;
    float m_monoBaselineOffset = 0.0f;
    std::vector<OH_Drawing_Point2D> m_asciiPosScratch;

    std::unordered_map<GlyphKey, GlyphLayout, GlyphKeyHash> m_glyphCache;
    std::string m_primaryFontFamily = "libghostty Mono";
    std::string m_symbolFontFamily = "libghostty Nerd Symbols";
    bool m_fontsConfigured = false;

    static constexpr size_t kDirtyHistoryCap = 16;
    struct DirtyRecord {
        uint64_t gen = 0;
        uint32_t minY = 0;
        uint32_t maxY = 0;
        bool full = false;
    };

    std::vector<uint32_t> m_backingPixels;
    OH_Drawing_Bitmap* m_backingBitmap = nullptr;
    uint32_t m_backingWidth = 0;
    uint32_t m_backingHeight = 0;
    uint32_t m_backingTotalHeight = 0;
    uint32_t m_overscanRowPx = 0;
    int32_t m_backingFormat = -1;
    int32_t m_preferredFormat = NATIVEBUFFER_PIXEL_FMT_RGBA_8888;
    std::vector<uint64_t> m_prevRowHashes;
    std::vector<uint8_t> m_prevRowBlank;
    uint64_t m_prevTopOverscanHash = 0;
    uint64_t m_prevBottomOverscanHash = 0;
    const std::vector<Cell>* m_pendingTopOverscan = nullptr;
    const std::vector<Cell>* m_pendingBottomOverscan = nullptr;
    std::vector<uint8_t> m_rowGeometryMask;
    int m_prevCols = 0;
    int m_prevRows = 0;
    uint32_t m_prevDefaultBgColor = 0;
    float m_prevFontSize = 0.0f;
    float m_prevDensity = 0.0f;
    int m_prevBlitShiftPx = 0;
    bool m_fullRedrawNeeded = true;
    std::atomic<bool> m_cacheInvalidated {true};
    bool m_frameDirty = false;
    bool m_forceFullBlit = false;
    uint32_t m_dirtyMinY = 0;
    uint32_t m_dirtyMaxY = 0;
    uint64_t m_backingGen = 0;
    std::array<DirtyRecord, kDirtyHistoryCap> m_dirtyHistory {};
    size_t m_dirtyHistoryHead = 0;
    static constexpr size_t kSyncedGenCap = 16;
    struct SyncedGenSlot {
        uint32_t seqNum = 0;
        uint64_t gen = 0;
        bool valid = false;
    };
    std::array<SyncedGenSlot, kSyncedGenCap> m_bufferSyncedGen {};
    size_t m_bufferSyncedGenCursor = 0;
};
