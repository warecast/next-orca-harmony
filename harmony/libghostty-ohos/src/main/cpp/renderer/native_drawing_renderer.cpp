#include "native_drawing_renderer.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <hilog/log.h>
#include <inttypes.h>
#include <native_buffer/buffer_common.h>
#include <native_buffer/native_buffer.h>
#include <rawfile/raw_file_manager.h>
#include <sstream>
#include <sys/stat.h>
#include <unistd.h>

#undef LOG_TAG
#define LOG_TAG "NativeDrawingRenderer"

namespace {
constexpr uint64_t kBufferUsage =
    NATIVEBUFFER_USAGE_CPU_WRITE;

constexpr size_t kMaxGlyphCacheEntries = 4096;
constexpr size_t kGlyphCacheHighWater = 3072;
constexpr size_t kGlyphCacheTarget = 2048;
constexpr uint64_t kGlyphCacheIdleFrames = 120;
std::atomic<uint64_t> g_frameCounter {0};

inline void HashMixBytes(uint64_t& h, const void* data, size_t len)
{
    const auto* bytes = static_cast<const uint8_t*>(data);
    for (size_t i = 0; i < len; ++i) {
        h ^= static_cast<uint64_t>(bytes[i]);
        h *= 1099511628211ULL;
    }
}

template <typename T>
inline void HashMixValue(uint64_t& h, const T& value)
{
    HashMixBytes(h, &value, sizeof(T));
}

bool IsSuspiciousCodepoint(uint32_t codepoint)
{
    return codepoint > 0x10FFFF || (codepoint >= 0xD800 && codepoint <= 0xDFFF);
}

std::string HexPreview(const std::string& text, size_t maxBytes = 24)
{
    std::ostringstream out;
    out << "len=" << text.size() << " hex=";
    const size_t limit = std::min(text.size(), maxBytes);
    for (size_t i = 0; i < limit; ++i) {
        char buf[4];
        std::snprintf(buf, sizeof(buf), "%02X", static_cast<unsigned char>(text[i]));
        if (i > 0) {
            out << ' ';
        }
        out << buf;
    }
    if (text.size() > limit) {
        out << " ...";
    }
    return out.str();
}

std::string Utf8FromCodepoint(uint32_t codepoint)
{
    std::string out;
    if (codepoint <= 0x7F) {
        out.push_back(static_cast<char>(codepoint));
    } else if (codepoint <= 0x7FF) {
        out.push_back(static_cast<char>(0xC0 | (codepoint >> 6)));
        out.push_back(static_cast<char>(0x80 | (codepoint & 0x3F)));
    } else if (codepoint <= 0xFFFF) {
        out.push_back(static_cast<char>(0xE0 | (codepoint >> 12)));
        out.push_back(static_cast<char>(0x80 | ((codepoint >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (codepoint & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (codepoint >> 18)));
        out.push_back(static_cast<char>(0x80 | ((codepoint >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((codepoint >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (codepoint & 0x3F)));
    }
    return out;
}

bool IsBlankText(const std::string& text)
{
    return text.empty() || (text.size() == 1 && text[0] == ' ');
}

bool IsBuiltinGeometryCodepoint(uint32_t codepoint)
{
    return (codepoint >= 0x2500 && codepoint <= 0x259F);
}

bool SameVisualTextStyle(const CellAttributes& lhs, const CellAttributes& rhs)
{
    return lhs.fg == rhs.fg &&
        lhs.bg == rhs.bg &&
        lhs.bold == rhs.bold &&
        lhs.italic == rhs.italic &&
        lhs.underline == rhs.underline &&
        lhs.strikethrough == rhs.strikethrough &&
        lhs.hidden == rhs.hidden &&
        lhs.blink == rhs.blink;
}

bool IsFastAsciiCell(const Cell& cell, const CellAttributes& attrs, const std::string& text)
{
    if (cell.width == 2 || attrs.italic || attrs.underline || attrs.strikethrough) {
        return false;
    }
    if (text.size() != 1) {
        return false;
    }
    const unsigned char ch = static_cast<unsigned char>(text[0]);
    return ch >= 0x21 && ch <= 0x7E;
}

bool EnsureDirectory(const std::string& path)
{
    struct stat st {};
    if (stat(path.c_str(), &st) == 0) {
        return S_ISDIR(st.st_mode);
    }
    return mkdir(path.c_str(), 0755) == 0;
}

bool ExtractRawFileToPath(
    NativeResourceManager* resourceManager,
    const std::string& rawPath,
    const std::string& outputPath)
{
    if (!resourceManager || rawPath.empty() || outputPath.empty()) {
        return false;
    }

    RawFile* file = OH_ResourceManager_OpenRawFile(resourceManager, rawPath.c_str());
    if (!file) {
        return false;
    }

    const size_t fileSize = OH_ResourceManager_GetRawFileSize(file);
    if (fileSize == 0) {
        OH_ResourceManager_CloseRawFile(file);
        return false;
    }

    std::vector<uint8_t> data(fileSize);
    const int readSize = OH_ResourceManager_ReadRawFile(file, data.data(), fileSize);
    OH_ResourceManager_CloseRawFile(file);
    if (readSize <= 0 || static_cast<size_t>(readSize) != fileSize) {
        return false;
    }

    FILE* out = fopen(outputPath.c_str(), "wb");
    if (!out) {
        return false;
    }
    const size_t written = fwrite(data.data(), 1, data.size(), out);
    fclose(out);
    return written == data.size();
}
}

NativeDrawingRenderer::NativeDrawingRenderer() = default;

NativeDrawingRenderer::~NativeDrawingRenderer()
{
    cleanup();
}

size_t NativeDrawingRenderer::GlyphKeyHash::operator()(const GlyphKey& key) const
{
    size_t h = std::hash<std::string>{}(key.text);
    h = (h * 1315423911u) ^ static_cast<size_t>(key.fg);
    h = (h * 1315423911u) ^ static_cast<size_t>(key.styleBits);
    h = (h * 1315423911u) ^ static_cast<size_t>(key.span);
    return h;
}

bool NativeDrawingRenderer::init(OHNativeWindow* window, uint32_t width, uint32_t height)
{
    m_window = window;
    m_width = width;
    m_height = height;

    if (!m_window) {
        OH_LOG_ERROR(LOG_APP, "init failed: window is null");
        return false;
    }

    if (!configureWindow()) {
        return false;
    }

    if (!ensureDrawingObjects()) {
        return false;
    }

    if (!m_fontCollection) {
        m_fontCollection = OH_Drawing_CreateSharedFontCollection();
        if (!m_fontCollection) {
            m_fontCollection = OH_Drawing_CreateFontCollection();
        }
    }

    updateCellDimensions();
    OH_LOG_INFO(LOG_APP, "Native drawing renderer ready: %ux%u", m_width, m_height);
    return true;
}

void NativeDrawingRenderer::cleanup()
{
    if (m_currentBuffer && m_window) {
        if (m_currentNativeBuffer) {
            OH_NativeBuffer_Unmap(m_currentNativeBuffer);
        }
        OH_NativeWindow_NativeWindowAbortBuffer(m_window, m_currentBuffer);
    }
    if (m_currentFenceFd >= 0) {
        close(m_currentFenceFd);
    }
    m_currentFenceFd = -1;
    m_currentBuffer = nullptr;
    m_currentNativeBuffer = nullptr;
    m_currentPixels = nullptr;
    m_currentConfig = {};

    destroyGlyphCache();
    destroyMonoFonts();
    destroyBackingBuffer();

    if (m_rect) {
        OH_Drawing_RectDestroy(m_rect);
        m_rect = nullptr;
    }
    if (m_brush) {
        OH_Drawing_BrushDestroy(m_brush);
        m_brush = nullptr;
    }
    if (m_canvas) {
        OH_Drawing_CanvasDestroy(m_canvas);
        m_canvas = nullptr;
    }
    if (m_fontCollection) {
        OH_Drawing_DestroyFontCollection(m_fontCollection);
        m_fontCollection = nullptr;
    }

    m_lastCursorRectValid = false;
    m_window = nullptr;
    m_fontsConfigured = false;
}

void NativeDrawingRenderer::resize(uint32_t width, uint32_t height)
{
    m_width = width;
    m_height = height;
    invalidateFrameCache();
    configureWindow();
}

void NativeDrawingRenderer::invalidateFrameCache()
{
    m_cacheInvalidated.store(true, std::memory_order_release);
}

void NativeDrawingRenderer::clearBufferSyncedGen()
{
    m_bufferSyncedGen = {};
    m_bufferSyncedGenCursor = 0;
}

uint64_t NativeDrawingRenderer::lookupBufferSyncedGen(uint32_t seqNum) const
{
    for (const auto& slot : m_bufferSyncedGen) {
        if (slot.valid && slot.seqNum == seqNum) {
            return slot.gen;
        }
    }
    return 0;
}

void NativeDrawingRenderer::recordBufferSyncedGen(uint32_t seqNum, uint64_t gen)
{
    for (auto& slot : m_bufferSyncedGen) {
        if (slot.valid && slot.seqNum == seqNum) {
            slot.gen = gen;
            return;
        }
    }
    m_bufferSyncedGen[m_bufferSyncedGenCursor] = { seqNum, gen, true };
    m_bufferSyncedGenCursor = (m_bufferSyncedGenCursor + 1) % kSyncedGenCap;
}

void NativeDrawingRenderer::applyPendingInvalidation()
{
    if (!m_cacheInvalidated.exchange(false, std::memory_order_acq_rel)) {
        return;
    }
    m_prevRowHashes.clear();
    m_prevRowBlank.clear();
    m_prevTopOverscanHash = 0;
    m_prevBottomOverscanHash = 0;
    m_prevBlitShiftPx = 0;
    clearBufferSyncedGen();
    m_dirtyHistory = {};
    m_fullRedrawNeeded = true;
}

void NativeDrawingRenderer::setSubpixelScroll(
    float offsetPx,
    const std::vector<Cell>* topOverscan,
    const std::vector<Cell>* bottomOverscan)
{
    m_subpixelScrollOffsetPx = offsetPx;
    m_pendingTopOverscan = topOverscan;
    m_pendingBottomOverscan = bottomOverscan;
}

void NativeDrawingRenderer::destroyMonoFonts()
{
    if (m_monoFontRegular) {
        OH_Drawing_FontDestroy(m_monoFontRegular);
        m_monoFontRegular = nullptr;
    }
    if (m_monoFontBold) {
        OH_Drawing_FontDestroy(m_monoFontBold);
        m_monoFontBold = nullptr;
    }
    if (m_monoTypeface) {
        OH_Drawing_TypefaceDestroy(m_monoTypeface);
        m_monoTypeface = nullptr;
    }
    m_monoBaselineOffset = 0.0f;
}

void NativeDrawingRenderer::destroyBackingBuffer()
{
    if (m_backingBitmap) {
        OH_Drawing_BitmapDestroy(m_backingBitmap);
        m_backingBitmap = nullptr;
    }
    m_backingPixels.clear();
    m_backingWidth = 0;
    m_backingHeight = 0;
    m_backingTotalHeight = 0;
    m_overscanRowPx = 0;
    m_backingFormat = -1;
    invalidateFrameCache();
}

bool NativeDrawingRenderer::ensureBackingBuffer(uint32_t width, uint32_t height, int32_t format, int rows)
{
    if (!m_canvas || width == 0 || height == 0) {
        return false;
    }
    const uint32_t cellH = std::max<uint32_t>(1u, static_cast<uint32_t>(std::lround(std::max(1.0f, getCellHeight()))));
    const uint32_t totalH = std::max(
        height + 2u * cellH,
        static_cast<uint32_t>(std::max(rows, 1) + 2) * cellH);
    if (m_backingBitmap &&
        m_backingWidth == width &&
        m_backingHeight == height &&
        m_backingTotalHeight == totalH &&
        m_overscanRowPx == cellH &&
        m_backingFormat == format) {
        return true;
    }

    destroyBackingBuffer();
    const size_t pixelCount = static_cast<size_t>(width) * static_cast<size_t>(totalH);
    m_backingPixels.assign(pixelCount, m_defaultBgColor);

    OH_Drawing_Image_Info info;
    info.width = static_cast<int32_t>(width);
    info.height = static_cast<int32_t>(totalH);
    info.colorType = format == NATIVEBUFFER_PIXEL_FMT_BGRA_8888
        ? COLOR_FORMAT_BGRA_8888
        : COLOR_FORMAT_RGBA_8888;
    info.alphaType = ALPHA_FORMAT_PREMUL;

    OH_Drawing_Bitmap* bitmap = OH_Drawing_BitmapCreateFromPixels(
        &info,
        m_backingPixels.data(),
        width * static_cast<uint32_t>(sizeof(uint32_t)));
    if (!bitmap) {
        OH_LOG_ERROR(LOG_APP, "Backing BitmapCreateFromPixels failed %ux%u fmt=%d", width, totalH, format);
        m_backingPixels.clear();
        return false;
    }

    m_backingBitmap = bitmap;
    m_backingWidth = width;
    m_backingHeight = height;
    m_backingTotalHeight = totalH;
    m_overscanRowPx = cellH;
    m_backingFormat = format;
    OH_Drawing_CanvasBind(m_canvas, m_backingBitmap);
    m_fullRedrawNeeded = true;
    return true;
}

uint64_t NativeDrawingRenderer::hashRow(
    const std::vector<Cell>& cells,
    int row,
    int cols,
    bool drawCursor,
    int cursorRow,
    int cursorCol,
    bool& isBlank) const
{
    uint64_t h = 1469598103934665603ULL;
    bool blank = true;
    const bool cursorOnRow = drawCursor && row == cursorRow && cursorCol >= 0 && cursorCol < cols;
    HashMixValue(h, cursorOnRow);
    if (cursorOnRow) {
        blank = false;
        HashMixValue(h, cursorCol);
        HashMixValue(h, m_cursorStyle);
        HashMixValue(h, m_cursorBgColor);
        HashMixValue(h, m_cursorFgColor);
    }

    const int rowBase = row * cols;
    for (int col = 0; col < cols; ++col) {
        const Cell& cell = cells[static_cast<size_t>(rowBase + col)];
        HashMixValue(h, cell.codepoint);
        HashMixValue(h, cell.width);
        const uint8_t styleBits = makeStyleBits(cell.attrs);
        const uint32_t fg = cell.attrs.inverse ? cell.attrs.bg : cell.attrs.fg;
        const uint32_t bg = cell.attrs.inverse ? cell.attrs.fg : cell.attrs.bg;
        HashMixValue(h, fg);
        HashMixValue(h, bg);
        HashMixValue(h, styleBits);
        HashMixValue(h, cell.attrs.hidden);
        HashMixValue(h, cell.selected);
        HashMixValue(h, cell.textLen);
        if (cell.textLen > 0) {
            HashMixBytes(h, cell.text, cell.textLen);
        }
        if (blank) {
            const bool emptyGlyph =
                cell.codepoint == 0 ||
                cell.codepoint == ' ' ||
                cell.width == 3 ||
                cell.width == 4 ||
                cell.attrs.hidden;
            if (!emptyGlyph || bg != m_defaultBgColor || cell.selected ||
                cell.attrs.underline || cell.attrs.strikethrough) {
                blank = false;
            }
        }
    }
    isBlank = blank;
    return h;
}

bool NativeDrawingRenderer::loadFontAtlas(NativeResourceManager* resourceManager, const std::string& filesDir)
{
    if (!m_fontCollection) {
        return false;
    }
    if (m_fontsConfigured) {
        return true;
    }

    const char* monoFontPath = "/system/fonts/NotoSansMono[wdth,wght].ttf";
    if (access(monoFontPath, R_OK) == 0) {
        uint32_t rc = OH_Drawing_RegisterFont(m_fontCollection, m_primaryFontFamily.c_str(), monoFontPath);
        OH_LOG_INFO(LOG_APP, "Registered mono font rc=%u path=%{public}s", rc, monoFontPath);
        destroyMonoFonts();
        m_monoTypeface = OH_Drawing_TypefaceCreateFromFile(monoFontPath, 0);
        if (m_monoTypeface) {
            m_monoFontRegular = OH_Drawing_FontCreate();
            m_monoFontBold = OH_Drawing_FontCreate();
            if (m_monoFontRegular && m_monoFontBold) {
                OH_Drawing_FontSetTypeface(m_monoFontRegular, m_monoTypeface);
                OH_Drawing_FontSetEdging(m_monoFontRegular, FONT_EDGING_SUBPIXEL_ANTI_ALIAS);
                OH_Drawing_FontSetHinting(m_monoFontRegular, FONT_HINTING_SLIGHT);
                OH_Drawing_FontSetTypeface(m_monoFontBold, m_monoTypeface);
                OH_Drawing_FontSetEdging(m_monoFontBold, FONT_EDGING_SUBPIXEL_ANTI_ALIAS);
                OH_Drawing_FontSetHinting(m_monoFontBold, FONT_HINTING_SLIGHT);
                OH_Drawing_FontSetFakeBoldText(m_monoFontBold, true);
            } else {
                destroyMonoFonts();
            }
        }
    } else {
        OH_LOG_WARN(LOG_APP, "Mono font path unavailable: %{public}s", monoFontPath);
    }

    if (resourceManager && !filesDir.empty()) {
        const std::string fontDir = filesDir + "/fonts";
        const std::string symbolFontPath = fontDir + "/SymbolsNerdFontMono-Regular.ttf";
        if (EnsureDirectory(fontDir) &&
            ExtractRawFileToPath(resourceManager, "fonts/SymbolsNerdFontMono-Regular.ttf", symbolFontPath)) {
            uint32_t rc = OH_Drawing_RegisterFont(m_fontCollection, m_symbolFontFamily.c_str(), symbolFontPath.c_str());
            OH_LOG_INFO(LOG_APP, "Registered symbol font rc=%u path=%{public}s", rc, symbolFontPath.c_str());
        } else {
            OH_LOG_WARN(LOG_APP, "Failed to extract bundled symbol font");
        }
    }

    m_fontsConfigured = true;
    updateCellDimensions();
    return true;
}

void NativeDrawingRenderer::beginFrame()
{
    m_currentFrameId = ++g_frameCounter;
    m_frameDirty = false;
    m_forceFullBlit = false;
    m_dirtyMinY = UINT32_MAX;
    m_dirtyMaxY = 0;
}

void NativeDrawingRenderer::paintRowContent(
    const Cell* rowCells,
    int cols,
    int rowIndex,
    float top,
    float cellWidth,
    float cellHeight,
    bool drawCursor,
    int cursorRow,
    int cursorCol,
    bool clearStrip,
    float stripHeight,
    std::vector<uint8_t>& geometryMask)
{
    if (clearStrip) {
        paintCellBackground(0.0f, top, static_cast<float>(m_backingWidth), stripHeight, m_defaultBgColor);
    }

    geometryMask.assign(static_cast<size_t>(cols), 0);
    uint32_t rowBg = m_defaultBgColor;
    bool runOpen = false;
    uint32_t runBg = m_defaultBgColor;
    float runLeft = 0.0f;
    float runWidth = 0.0f;

    for (int col = 0; col < cols; ++col) {
        const Cell& cell = rowCells[col];
        if (cell.width == 3 || cell.width == 4) {
            continue;
        }
        const uint8_t span = cell.width == 2 ? 2 : 1;
        uint32_t bg = cell.attrs.inverse ? cell.attrs.fg : cell.attrs.bg;
        const bool cursorHere = drawCursor && rowIndex == cursorRow && col == cursorCol;
        if (cursorHere && m_cursorStyle == 0) {
            bg = m_cursorBgColor;
        }
        const float left = static_cast<float>(col) * cellWidth;
        const float width = cellWidth * static_cast<float>(span);
        rowBg = bg;

        if (bg != m_defaultBgColor) {
            if (runOpen && bg == runBg) {
                runWidth += width;
            } else {
                if (runOpen) {
                    paintCellBackground(runLeft, top, runWidth, cellHeight, runBg);
                }
                runOpen = true;
                runBg = bg;
                runLeft = left;
                runWidth = width;
            }
        } else if (runOpen) {
            paintCellBackground(runLeft, top, runWidth, cellHeight, runBg);
            runOpen = false;
        }

        if (span == 2) {
            ++col;
        }
    }
    if (runOpen) {
        paintCellBackground(runLeft, top, runWidth, cellHeight, runBg);
    }

    const float paintedWidth = static_cast<float>(cols) * cellWidth;
    if (rowBg != m_defaultBgColor && paintedWidth < static_cast<float>(m_backingWidth)) {
        paintCellBackground(
            paintedWidth,
            top,
            static_cast<float>(m_backingWidth) - paintedWidth,
            cellHeight,
            rowBg);
    }

    for (int col = 0; col < cols; ++col) {
        const Cell& cell = rowCells[col];
        if (cell.width == 3 || cell.width == 4) {
            continue;
        }
        const uint8_t span = cell.width == 2 ? 2 : 1;
        uint32_t fg = cell.attrs.inverse ? cell.attrs.bg : cell.attrs.fg;
        uint32_t bg = cell.attrs.inverse ? cell.attrs.fg : cell.attrs.bg;
        const bool cursorHere = drawCursor && rowIndex == cursorRow && col == cursorCol;
        if (cursorHere && m_cursorStyle == 0) {
            fg = m_cursorFgColor;
            bg = m_cursorBgColor;
        }
        const float left = static_cast<float>(col) * cellWidth;
        const float width = cellWidth * static_cast<float>(span);
        CellAttributes visualAttrs = cell.attrs;
        visualAttrs.fg = fg;
        visualAttrs.bg = bg;
        visualAttrs.inverse = false;
        if (paintBuiltinGlyph(cell, visualAttrs, left, top, width, cellHeight)) {
            geometryMask[static_cast<size_t>(col)] = 1;
        }
        if (cursorHere && m_cursorStyle != 0) {
            const uint32_t cursorColor = m_cursorBgColor ? m_cursorBgColor : m_defaultFgColor;
            if (m_cursorStyle == 1) {
                paintCursor(left, top + cellHeight - std::max(2.0f, cellHeight * 0.08f),
                            width, std::max(2.0f, cellHeight * 0.08f), cursorColor);
            } else {
                paintCursor(left, top, std::max(2.0f, width * 0.12f), cellHeight, cursorColor);
            }
        }
        if (span == 2) {
            ++col;
        }
    }

    int col = 0;
    while (col < cols) {
        const Cell& cell = rowCells[col];
        if (cell.width == 3 || cell.width == 4) {
            ++col;
            continue;
        }
        if (geometryMask[static_cast<size_t>(col)] != 0) {
            col += (cell.width == 2 ? 2 : 1);
            continue;
        }

        const uint8_t span = cell.width == 2 ? 2 : 1;
        CellAttributes visualAttrs = cell.attrs;
        visualAttrs.fg = cell.attrs.inverse ? cell.attrs.bg : cell.attrs.fg;
        visualAttrs.bg = cell.attrs.inverse ? cell.attrs.fg : cell.attrs.bg;
        visualAttrs.inverse = false;
        const bool cursorHere = drawCursor && rowIndex == cursorRow && col == cursorCol;
        if (cursorHere && m_cursorStyle == 0) {
            visualAttrs.fg = m_cursorFgColor;
            visualAttrs.bg = m_cursorBgColor;
        }

        const std::string firstText = cellText(cell);
        if (visualAttrs.hidden || IsBlankText(firstText)) {
            col += span;
            continue;
        }

        const int startCol = col;
        if (m_monoFontRegular != nullptr && IsFastAsciiCell(cell, visualAttrs, firstText)) {
            std::string runText = firstText;
            int nextCol = col + span;
            while (nextCol < cols) {
                const Cell& nextCell = rowCells[nextCol];
                if (nextCell.width == 3 || nextCell.width == 4) {
                    break;
                }
                if (geometryMask[static_cast<size_t>(nextCol)] != 0) {
                    break;
                }
                CellAttributes nextAttrs = nextCell.attrs;
                nextAttrs.fg = nextCell.attrs.inverse ? nextCell.attrs.bg : nextCell.attrs.fg;
                nextAttrs.bg = nextCell.attrs.inverse ? nextCell.attrs.fg : nextCell.attrs.bg;
                nextAttrs.inverse = false;
                const bool nextCursorHere = drawCursor && rowIndex == cursorRow && nextCol == cursorCol;
                if (nextCursorHere && m_cursorStyle == 0) {
                    nextAttrs.fg = m_cursorFgColor;
                    nextAttrs.bg = m_cursorBgColor;
                }
                const std::string nextText = cellText(nextCell);
                if (nextAttrs.hidden || IsBlankText(nextText) ||
                    !SameVisualTextStyle(visualAttrs, nextAttrs) ||
                    !IsFastAsciiCell(nextCell, nextAttrs, nextText)) {
                    break;
                }
                runText += nextText;
                nextCol += 1;
            }
            const size_t n = runText.size();
            m_asciiPosScratch.resize(n);
            const float baseY = top + m_monoBaselineOffset;
            for (size_t i = 0; i < n; ++i) {
                m_asciiPosScratch[i].x = static_cast<float>(startCol + static_cast<int>(i)) * cellWidth;
                m_asciiPosScratch[i].y = baseY;
            }
            OH_Drawing_TextBlob* blob = OH_Drawing_TextBlobCreateFromPosText(
                runText.data(),
                n,
                m_asciiPosScratch.data(),
                visualAttrs.bold ? m_monoFontBold : m_monoFontRegular,
                TEXT_ENCODING_UTF8);
            if (blob) {
                OH_Drawing_BrushSetColor(m_brush, visualAttrs.fg);
                OH_Drawing_CanvasAttachBrush(m_canvas, m_brush);
                OH_Drawing_CanvasDrawTextBlob(m_canvas, blob, 0.0f, 0.0f);
                OH_Drawing_CanvasDetachBrush(m_canvas);
                OH_Drawing_TextBlobDestroy(blob);
                col = nextCol;
                continue;
            }
        }

        // Render non-ASCII, wide, styled, symbol, and emoji cells individually inside their cell box.
        GlyphLayout* layout = getGlyphLayout(firstText, visualAttrs, span);
        if (layout && layout->typography) {
            const float boxWidth = cellWidth * static_cast<float>(span);
            const float left = static_cast<float>(startCol) * cellWidth;
            const float x = left + std::max(0.0f, (boxWidth - layout->width) * 0.5f);
            const float y = top + std::max(0.0f, (cellHeight - layout->height) * 0.5f);
            OH_Drawing_TypographyPaint(layout->typography, m_canvas, x, y);
        }

        col += span;
    }
}

void NativeDrawingRenderer::renderGrid(const std::vector<Cell>& cells, int cols, int rows,
                                       int cursorRow, int cursorCol, bool cursorVisible)
{
    if (!m_window || !m_canvas || cols <= 0 || rows <= 0 ||
        static_cast<int>(cells.size()) < cols * rows) {
        return;
    }

    if (!ensureBackingBuffer(m_width, m_height, m_preferredFormat, rows)) {
        return;
    }
    applyPendingInvalidation();

    const bool drawCursor = shouldRenderCursor(cursorVisible);
    const float cellWidth = getCellWidth();
    const float cellHeight = getCellHeight();
    m_lastCursorRectValid = false;
    if (drawCursor && cursorRow >= 0 && cursorRow < rows && cursorCol >= 0 && cursorCol < cols) {
        m_lastCursorLeft = static_cast<float>(cursorCol) * cellWidth;
        m_lastCursorTop = static_cast<float>(cursorRow) * cellHeight - m_subpixelScrollOffsetPx;
        m_lastCursorWidth = cellWidth;
        m_lastCursorHeight = cellHeight;
        m_lastCursorRectValid = true;
    }

    if (cols != m_prevCols || rows != m_prevRows ||
        m_defaultBgColor != m_prevDefaultBgColor ||
        m_fontSize != m_prevFontSize ||
        m_density != m_prevDensity) {
        m_fullRedrawNeeded = true;
    }

    std::vector<uint64_t> rowHashes(static_cast<size_t>(rows), 0);
    std::vector<uint8_t> rowBlank(static_cast<size_t>(rows), 0);
    for (int row = 0; row < rows; ++row) {
        bool isBlank = false;
        rowHashes[static_cast<size_t>(row)] = hashRow(cells, row, cols, drawCursor, cursorRow, cursorCol, isBlank);
        rowBlank[static_cast<size_t>(row)] = isBlank ? 1 : 0;
    }

    int bestDelta = 0;
    // Detect uniform vertical scroll and reuse existing viewport pixels via memmove.
    const bool cellHeightAligned = std::fabs(cellHeight - std::round(cellHeight)) < 0.01f;
    if (!m_fullRedrawNeeded &&
        static_cast<int>(m_prevRowHashes.size()) == rows &&
        static_cast<int>(m_prevRowBlank.size()) == rows &&
        rows >= 4 && cellHeightAligned) {
        const int maxShift = std::min(rows / 2, 16);
        int zeroNonBlank = 0;
        for (int r = 0; r < rows; ++r) {
            if (!rowBlank[static_cast<size_t>(r)] && !m_prevRowBlank[static_cast<size_t>(r)] &&
                rowHashes[static_cast<size_t>(r)] == m_prevRowHashes[static_cast<size_t>(r)]) {
                ++zeroNonBlank;
            }
        }

        int bestNonBlank = zeroNonBlank;
        for (int mag = 1; mag <= maxShift; ++mag) {
            for (const int delta : {mag, -mag}) {
                const int overlap = rows - mag;
                int totalMatches = 0;
                int nonBlankMatches = 0;
                for (int r = 0; r < rows; ++r) {
                    const int src = r + delta;
                    if (src < 0 || src >= rows) {
                        continue;
                    }
                    if (rowHashes[static_cast<size_t>(r)] == m_prevRowHashes[static_cast<size_t>(src)]) {
                        ++totalMatches;
                        if (!rowBlank[static_cast<size_t>(r)] && !m_prevRowBlank[static_cast<size_t>(src)]) {
                            ++nonBlankMatches;
                        }
                    }
                }
                if (nonBlankMatches >= 2 &&
                    nonBlankMatches > bestNonBlank &&
                    totalMatches * 4 >= overlap * 3) {
                    bestNonBlank = nonBlankMatches;
                    bestDelta = delta;
                }
            }
        }

        if (bestDelta != 0) {
            const int cellH = static_cast<int>(std::round(cellHeight));
            const int shiftPx = std::abs(bestDelta) * cellH;
            const int bandRows = rows - std::abs(bestDelta);
            const int copyHeightPx = std::min<int>(
                bandRows * cellH,
                static_cast<int>(m_backingHeight) - shiftPx);
            if (copyHeightPx > 0 && cellH > 0) {
                const size_t rowBytes = static_cast<size_t>(m_backingWidth) * sizeof(uint32_t);
                auto* base = reinterpret_cast<uint8_t*>(m_backingPixels.data()) +
                    static_cast<size_t>(m_overscanRowPx) * rowBytes;
                if (bestDelta > 0) {
                    std::memmove(
                        base,
                        base + static_cast<size_t>(shiftPx) * rowBytes,
                        static_cast<size_t>(copyHeightPx) * rowBytes);
                    for (int r = 0; r < rows; ++r) {
                        const int src = r + bestDelta;
                        if (src < rows) {
                            m_prevRowHashes[static_cast<size_t>(r)] = m_prevRowHashes[static_cast<size_t>(src)];
                            m_prevRowBlank[static_cast<size_t>(r)] = m_prevRowBlank[static_cast<size_t>(src)];
                        } else {
                            m_prevRowHashes[static_cast<size_t>(r)] = 0;
                            m_prevRowBlank[static_cast<size_t>(r)] = 0;
                        }
                    }
                } else {
                    std::memmove(
                        base + static_cast<size_t>(shiftPx) * rowBytes,
                        base,
                        static_cast<size_t>(copyHeightPx) * rowBytes);
                    for (int r = rows - 1; r >= 0; --r) {
                        const int src = r + bestDelta;
                        if (src >= 0) {
                            m_prevRowHashes[static_cast<size_t>(r)] = m_prevRowHashes[static_cast<size_t>(src)];
                            m_prevRowBlank[static_cast<size_t>(r)] = m_prevRowBlank[static_cast<size_t>(src)];
                        } else {
                            m_prevRowHashes[static_cast<size_t>(r)] = 0;
                            m_prevRowBlank[static_cast<size_t>(r)] = 0;
                        }
                    }
                }
                m_prevTopOverscanHash = 0;
                m_prevBottomOverscanHash = 0;
            }
        }
    }

    if (m_fullRedrawNeeded) {
        OH_Drawing_CanvasClear(m_canvas, m_defaultBgColor);
        m_prevTopOverscanHash = 0;
        m_prevBottomOverscanHash = 0;
    }

    const float overscanF = static_cast<float>(m_overscanRowPx);
    const bool hasPrev = !m_fullRedrawNeeded && static_cast<int>(m_prevRowHashes.size()) == rows;
    bool anyRowRedrawn = false;

    for (int row = 0; row < rows; ++row) {
        if (hasPrev &&
            rowHashes[static_cast<size_t>(row)] == m_prevRowHashes[static_cast<size_t>(row)] &&
            rowBlank[static_cast<size_t>(row)] == m_prevRowBlank[static_cast<size_t>(row)]) {
            continue;
        }

        anyRowRedrawn = true;
        const float vpTop = static_cast<float>(row) * cellHeight;
        const float backingTop = overscanF + vpTop;
        const float stripHeight = (row == rows - 1)
            ? std::max(cellHeight, static_cast<float>(m_backingHeight) - vpTop)
            : cellHeight;

        paintRowContent(
            cells.data() + static_cast<size_t>(row * cols),
            cols,
            row,
            backingTop,
            cellWidth,
            cellHeight,
            drawCursor,
            cursorRow,
            cursorCol,
            !m_fullRedrawNeeded,
            stripHeight,
            m_rowGeometryMask);

        const uint32_t rowY0 = static_cast<uint32_t>(std::max(0.0f, std::floor(vpTop)));
        const uint32_t rowY1 = std::min(
            m_backingHeight,
            static_cast<uint32_t>(std::ceil(vpTop + stripHeight)));
        if (rowY0 < m_dirtyMinY) {
            m_dirtyMinY = rowY0;
        }
        if (rowY1 > m_dirtyMaxY) {
            m_dirtyMaxY = rowY1;
        }
    }

    // Paint 1-row top/bottom overscan only when sub-pixel scroll needs them and content changed.
    if (m_subpixelScrollOffsetPx < -0.25f && m_pendingTopOverscan &&
        static_cast<int>(m_pendingTopOverscan->size()) >= cols) {
        bool blank = false;
        const uint64_t h = hashRow(*m_pendingTopOverscan, 0, cols, false, -1, -1, blank);
        if (h != m_prevTopOverscanHash) {
            paintRowContent(
                m_pendingTopOverscan->data(),
                cols,
                -1,
                0.0f,
                cellWidth,
                cellHeight,
                false,
                -1,
                -1,
                true,
                overscanF,
                m_rowGeometryMask);
            m_prevTopOverscanHash = h;
        }
    }
    if (m_subpixelScrollOffsetPx > 0.25f && m_pendingBottomOverscan &&
        static_cast<int>(m_pendingBottomOverscan->size()) >= cols) {
        bool blank = false;
        const uint64_t h = hashRow(*m_pendingBottomOverscan, 0, cols, false, -1, -1, blank);
        if (h != m_prevBottomOverscanHash) {
            const float bottomTop = overscanF + static_cast<float>(rows) * cellHeight;
            const float availH = std::max(0.0f, static_cast<float>(m_backingTotalHeight) - bottomTop);
            if (availH >= cellHeight - 1.0f) {
                paintRowContent(
                    m_pendingBottomOverscan->data(),
                    cols,
                    rows,
                    bottomTop,
                    cellWidth,
                    cellHeight,
                    false,
                    -1,
                    -1,
                    true,
                    std::min(overscanF, availH),
                    m_rowGeometryMask);
                m_prevBottomOverscanHash = h;
            }
        }
    }

    m_prevRowHashes = std::move(rowHashes);
    m_prevRowBlank = std::move(rowBlank);
    m_prevCols = cols;
    m_prevRows = rows;
    m_prevDefaultBgColor = m_defaultBgColor;
    m_prevFontSize = m_fontSize;
    m_prevDensity = m_density;

    const int maxShift = m_overscanRowPx > 1 ? static_cast<int>(m_overscanRowPx) - 1 : 0;
    const int shiftPx = std::clamp(static_cast<int>(std::lround(m_subpixelScrollOffsetPx)), -maxShift, maxShift);
    const bool shiftChanged = shiftPx != m_prevBlitShiftPx;
    const bool needFullBlit = m_fullRedrawNeeded || bestDelta != 0 || shiftChanged;
    m_fullRedrawNeeded = false;

    if (!anyRowRedrawn && !needFullBlit) {
        m_frameDirty = false;
        return;
    }

    m_frameDirty = true;
    m_forceFullBlit = needFullBlit;
    if (needFullBlit) {
        m_dirtyMinY = 0;
        m_dirtyMaxY = m_backingHeight;
    }
    ++m_backingGen;
    m_dirtyHistory[m_dirtyHistoryHead] = {
        m_backingGen,
        m_dirtyMinY,
        m_dirtyMaxY,
        needFullBlit || shiftPx != 0
    };
    m_dirtyHistoryHead = (m_dirtyHistoryHead + 1) % kDirtyHistoryCap;
    m_prevBlitShiftPx = shiftPx;
}

void NativeDrawingRenderer::endFrame()
{
    if (!m_frameDirty || !m_window || m_backingPixels.empty()) {
        return;
    }

    if (m_currentFenceFd >= 0) {
        close(m_currentFenceFd);
        m_currentFenceFd = -1;
    }

    m_currentBuffer = nullptr;
    m_currentNativeBuffer = nullptr;
    m_currentPixels = nullptr;
    m_currentConfig = {};
    int fenceFd = -1;
    if (OH_NativeWindow_NativeWindowRequestBuffer(m_window, &m_currentBuffer, &fenceFd) != 0 || !m_currentBuffer) {
        OH_LOG_ERROR(LOG_APP, "RequestBuffer failed frame=%{public}" PRIu64 " window=%{public}p",
            m_currentFrameId, m_window);
        return;
    }
    m_currentFenceFd = fenceFd;

    if (OH_NativeBuffer_FromNativeWindowBuffer(m_currentBuffer, &m_currentNativeBuffer) != 0 || !m_currentNativeBuffer) {
        OH_LOG_ERROR(LOG_APP, "FromNativeWindowBuffer failed frame=%{public}" PRIu64, m_currentFrameId);
        OH_NativeWindow_NativeWindowAbortBuffer(m_window, m_currentBuffer);
        if (m_currentFenceFd >= 0) {
            close(m_currentFenceFd);
        }
        m_currentFenceFd = -1;
        m_currentBuffer = nullptr;
        m_currentNativeBuffer = nullptr;
        return;
    }

    OH_NativeBuffer_GetConfig(m_currentNativeBuffer, &m_currentConfig);
    const uint32_t seqNum = OH_NativeBuffer_GetSeqNum(m_currentNativeBuffer);
    if (m_currentConfig.format != m_backingFormat ||
        static_cast<uint32_t>(std::max(0, m_currentConfig.width)) != m_backingWidth ||
        static_cast<uint32_t>(std::max(0, m_currentConfig.height)) != m_backingHeight) {
        m_preferredFormat = m_currentConfig.format;
        m_width = static_cast<uint32_t>(std::max(0, m_currentConfig.width));
        m_height = static_cast<uint32_t>(std::max(0, m_currentConfig.height));
        m_fullRedrawNeeded = true;
        clearBufferSyncedGen();
        OH_NativeWindow_NativeWindowAbortBuffer(m_window, m_currentBuffer);
        if (m_currentFenceFd >= 0) {
            close(m_currentFenceFd);
        }
        m_currentFenceFd = -1;
        m_currentBuffer = nullptr;
        m_currentNativeBuffer = nullptr;
        return;
    }

    if (OH_NativeBuffer_Map(m_currentNativeBuffer, &m_currentPixels) != 0 || !m_currentPixels) {
        OH_LOG_ERROR(LOG_APP, "NativeBuffer map failed frame=%{public}" PRIu64 " seq=%{public}u",
            m_currentFrameId, seqNum);
        OH_NativeWindow_NativeWindowAbortBuffer(m_window, m_currentBuffer);
        if (m_currentFenceFd >= 0) {
            close(m_currentFenceFd);
        }
        m_currentFenceFd = -1;
        m_currentBuffer = nullptr;
        m_currentNativeBuffer = nullptr;
        m_currentPixels = nullptr;
        m_currentConfig = {};
        return;
    }

    const int shiftPx = m_prevBlitShiftPx;
    const uint32_t copyRows = std::min(m_backingHeight, static_cast<uint32_t>(std::max(0, m_currentConfig.height)));
    uint32_t syncMinY = 0;
    uint32_t syncMaxY = copyRows;
    bool partialBlit = false;

    const uint64_t lastGen = lookupBufferSyncedGen(seqNum);
    if (lastGen > 0 &&
        !m_forceFullBlit &&
        shiftPx == 0 &&
        m_backingGen > lastGen &&
        (m_backingGen - lastGen) <= kDirtyHistoryCap) {
        uint32_t uMinY = UINT32_MAX;
        uint32_t uMaxY = 0;
        bool needFull = false;
        size_t matched = 0;
        for (const auto& rec : m_dirtyHistory) {
            if (rec.gen > lastGen && rec.gen <= m_backingGen) {
                ++matched;
                if (rec.full) {
                    needFull = true;
                    break;
                }
                uMinY = std::min(uMinY, rec.minY);
                uMaxY = std::max(uMaxY, rec.maxY);
            }
        }
        if (!needFull && matched == (m_backingGen - lastGen) && uMinY < uMaxY && uMinY < copyRows) {
            syncMinY = uMinY;
            syncMaxY = std::min(uMaxY, copyRows);
            partialBlit = (syncMinY > 0 || syncMaxY < copyRows);
        }
    }

    const size_t srcRowBytes = static_cast<size_t>(m_backingWidth) * sizeof(uint32_t);
    const size_t dstStride = static_cast<size_t>(std::max(0, m_currentConfig.stride));
    const auto* srcBase = reinterpret_cast<const uint8_t*>(m_backingPixels.data());
    auto* dstBase = static_cast<uint8_t*>(m_currentPixels);
    const int srcStartY = std::clamp(
        static_cast<int>(m_overscanRowPx) + shiftPx,
        0,
        static_cast<int>(m_backingTotalHeight > copyRows ? m_backingTotalHeight - copyRows : 0));

    if (dstStride == srcRowBytes) {
        const uint32_t rowCount = syncMaxY - syncMinY;
        if (rowCount > 0) {
            std::memcpy(
                dstBase + static_cast<size_t>(syncMinY) * dstStride,
                srcBase + static_cast<size_t>(srcStartY + static_cast<int>(syncMinY)) * srcRowBytes,
                static_cast<size_t>(rowCount) * srcRowBytes);
        }
    } else if (dstStride >= srcRowBytes) {
        for (uint32_t y = syncMinY; y < syncMaxY; ++y) {
            std::memcpy(
                dstBase + static_cast<size_t>(y) * dstStride,
                srcBase + static_cast<size_t>(srcStartY + static_cast<int>(y)) * srcRowBytes,
                srcRowBytes);
        }
    }

    recordBufferSyncedGen(seqNum, m_backingGen);

    Region::Rect dirtyRect {
        0,
        static_cast<int32_t>(syncMinY),
        m_backingWidth,
        syncMaxY > syncMinY ? syncMaxY - syncMinY : copyRows
    };
    Region dirtyRegion {};
    if (partialBlit && dirtyRect.h > 0) {
        dirtyRegion.rects = &dirtyRect;
        dirtyRegion.rectNumber = 1;
    }

    OH_NativeBuffer_Unmap(m_currentNativeBuffer);
    m_currentPixels = nullptr;

    const int32_t flushRet =
        OH_NativeWindow_NativeWindowFlushBuffer(m_window, m_currentBuffer, m_currentFenceFd, dirtyRegion);
    if (flushRet != 0) {
        OH_LOG_ERROR(LOG_APP, "FlushBuffer failed frame=%{public}" PRIu64 " seq=%{public}u ret=%{public}d fence=%{public}d",
            m_currentFrameId, seqNum, flushRet, m_currentFenceFd);
        OH_NativeWindow_NativeWindowAbortBuffer(m_window, m_currentBuffer);
        if (m_currentFenceFd >= 0) {
            close(m_currentFenceFd);
        }
    }

    m_currentFenceFd = -1;
    m_currentBuffer = nullptr;
    m_currentNativeBuffer = nullptr;
    m_currentPixels = nullptr;
    m_currentConfig = {};
}

void NativeDrawingRenderer::updateCellDimensions()
{
    Renderer::updateCellDimensions();

    if (!m_fontCollection || !m_fontsConfigured) {
        return;
    }

    Cell probeCell;
    probeCell.codepoint = 'M';
    const char probe[] = "M";
    std::memcpy(probeCell.text, probe, sizeof(probe));
    probeCell.textLen = 1;
    probeCell.attrs.fg = m_defaultFgColor;
    GlyphLayout* layout = getGlyphLayout("M", probeCell.attrs, 1);
    if (layout && layout->width > 0.0f && layout->height > 0.0f) {
        m_cellWidth = std::ceil(std::max(layout->width, 1.0f));
        m_cellHeight = std::ceil(std::max(layout->height * 1.05f, 1.0f));
    }
    if (m_monoFontRegular && m_monoFontBold) {
        const float pxSize = std::max(1.0f, m_fontSize * m_density);
        OH_Drawing_FontSetTextSize(m_monoFontRegular, pxSize);
        OH_Drawing_FontSetTextSize(m_monoFontBold, pxSize);
        OH_Drawing_Font_Metrics metrics {};
        OH_Drawing_FontGetMetrics(m_monoFontRegular, &metrics);
        const float textH = std::max(1.0f, metrics.descent - metrics.ascent);
        m_monoBaselineOffset = std::max(0.0f, (m_cellHeight - textH) * 0.5f) - metrics.ascent;
    }
}

bool NativeDrawingRenderer::configureWindow()
{
    if (!m_window) {
        return false;
    }

    if (OH_NativeWindow_NativeWindowHandleOpt(m_window, SET_BUFFER_GEOMETRY,
                                              static_cast<int32_t>(m_width),
                                              static_cast<int32_t>(m_height)) != 0) {
        OH_LOG_ERROR(LOG_APP, "SET_BUFFER_GEOMETRY failed");
        return false;
    }
    if (OH_NativeWindow_NativeWindowHandleOpt(m_window, SET_FORMAT,
                                              static_cast<int32_t>(NATIVEBUFFER_PIXEL_FMT_RGBA_8888)) != 0) {
        OH_LOG_ERROR(LOG_APP, "SET_FORMAT failed");
        return false;
    }
    if (OH_NativeWindow_NativeWindowHandleOpt(m_window, SET_USAGE, static_cast<uint64_t>(kBufferUsage)) != 0) {
        OH_LOG_ERROR(LOG_APP, "SET_USAGE failed");
        return false;
    }
    return true;
}

bool NativeDrawingRenderer::ensureDrawingObjects()
{
    if (!m_canvas) {
        m_canvas = OH_Drawing_CanvasCreate();
    }
    if (!m_brush) {
        m_brush = OH_Drawing_BrushCreate();
    }
    if (!m_rect) {
        m_rect = OH_Drawing_RectCreate(0.0f, 0.0f, 0.0f, 0.0f);
    }
    return m_canvas && m_brush && m_rect;
}

void NativeDrawingRenderer::destroyGlyphCache()
{
    for (auto& entry : m_glyphCache) {
        if (entry.second.typography) {
            OH_Drawing_DestroyTypography(entry.second.typography);
        }
    }
    m_glyphCache.clear();
}

void NativeDrawingRenderer::trimGlyphCache()
{
    if (m_glyphCache.size() <= kMaxGlyphCacheEntries) {
        return;
    }

    const uint64_t nowFrame = m_currentFrameId;
    for (auto it = m_glyphCache.begin(); it != m_glyphCache.end(); ) {
        if (nowFrame > it->second.lastUsedFrame + kGlyphCacheIdleFrames) {
            if (it->second.typography) {
                OH_Drawing_DestroyTypography(it->second.typography);
            }
            it = m_glyphCache.erase(it);
        } else {
            ++it;
        }
    }

    if (m_glyphCache.size() <= kGlyphCacheHighWater) {
        return;
    }

    std::vector<std::unordered_map<GlyphKey, GlyphLayout, GlyphKeyHash>::iterator> entries;
    entries.reserve(m_glyphCache.size());
    for (auto it = m_glyphCache.begin(); it != m_glyphCache.end(); ++it) {
        entries.push_back(it);
    }
    std::sort(entries.begin(), entries.end(), [](const auto& a, const auto& b) {
        return a->second.lastUsedFrame < b->second.lastUsedFrame;
    });
    const size_t evictCount = entries.size() > kGlyphCacheTarget ? entries.size() - kGlyphCacheTarget : 0;
    for (size_t i = 0; i < evictCount; ++i) {
        if (entries[i]->second.typography) {
            OH_Drawing_DestroyTypography(entries[i]->second.typography);
        }
        m_glyphCache.erase(entries[i]);
    }
}

NativeDrawingRenderer::GlyphLayout* NativeDrawingRenderer::getGlyphLayout(
    const std::string& text,
    const CellAttributes& attrs,
    uint8_t span)
{
    if (!m_fontCollection) {
        return nullptr;
    }

    GlyphKey key;
    key.text = text;
    key.fg = attrs.fg;
    key.styleBits = makeStyleBits(attrs);
    key.span = span;

    auto it = m_glyphCache.find(key);
    if (it != m_glyphCache.end()) {
        it->second.lastUsedFrame = m_currentFrameId;
        return &it->second;
    }

    OH_Drawing_TypographyStyle* typographyStyle = OH_Drawing_CreateTypographyStyle();
    OH_Drawing_TextStyle* textStyle = OH_Drawing_CreateTextStyle();
    if (!typographyStyle || !textStyle) {
        if (typographyStyle) {
            OH_Drawing_DestroyTypographyStyle(typographyStyle);
        }
        if (textStyle) {
            OH_Drawing_DestroyTextStyle(textStyle);
        }
        return nullptr;
    }

    OH_Drawing_SetTypographyTextDirection(typographyStyle, TEXT_DIRECTION_LTR);
    OH_Drawing_SetTypographyTextAlign(typographyStyle, TEXT_ALIGN_START);
    OH_Drawing_SetTypographyTextMaxLines(typographyStyle, 1);

    OH_Drawing_SetTextStyleColor(textStyle, attrs.fg);
    OH_Drawing_SetTextStyleFontSize(textStyle, std::max(1.0, static_cast<double>(m_fontSize * m_density)));
    OH_Drawing_SetTextStyleFontWeight(textStyle, attrs.bold ? FONT_WEIGHT_700 : FONT_WEIGHT_400);
    OH_Drawing_SetTextStyleFontStyle(textStyle, attrs.italic ? FONT_STYLE_ITALIC : FONT_STYLE_NORMAL);
    OH_Drawing_SetTextStyleBaseLine(textStyle, TEXT_BASELINE_ALPHABETIC);
    if (attrs.underline) {
        OH_Drawing_AddTextStyleDecoration(textStyle, TEXT_DECORATION_UNDERLINE);
    }
    if (attrs.strikethrough) {
        OH_Drawing_AddTextStyleDecoration(textStyle, TEXT_DECORATION_LINE_THROUGH);
    }
    OH_Drawing_SetTextStyleDecorationColor(textStyle, attrs.fg);
    OH_Drawing_TextStyleAddFontFeature(textStyle, "liga", 1);
    OH_Drawing_TextStyleAddFontFeature(textStyle, "clig", 1);
    OH_Drawing_TextStyleAddFontFeature(textStyle, "calt", 1);
    const std::array<const char*, 4> fontFamilies = {
        m_primaryFontFamily.c_str(),
        m_symbolFontFamily.c_str(),
        "monospace",
        "sans-serif"
    };
    const char* families[fontFamilies.size()];
    for (size_t i = 0; i < fontFamilies.size(); ++i) {
        families[i] = fontFamilies[i];
    }
    OH_Drawing_SetTextStyleFontFamilies(textStyle,
                                        static_cast<int>(fontFamilies.size()),
                                        families);
    OH_Drawing_SetTextStyleLocale(textStyle, "zh-Hans");

    OH_Drawing_TypographyCreate* handler = OH_Drawing_CreateTypographyHandler(typographyStyle, m_fontCollection);
    if (!handler) {
        OH_Drawing_DestroyTextStyle(textStyle);
        OH_Drawing_DestroyTypographyStyle(typographyStyle);
        return nullptr;
    }

    const std::string glyph = key.text.empty() ? std::string(" ") : key.text;
    OH_Drawing_TypographyHandlerPushTextStyle(handler, textStyle);
    OH_Drawing_TypographyHandlerAddText(handler, glyph.c_str());
    OH_Drawing_TypographyHandlerPopTextStyle(handler);

    OH_Drawing_Typography* typography = OH_Drawing_CreateTypography(handler);
    OH_Drawing_DestroyTypographyHandler(handler);
    OH_Drawing_DestroyTextStyle(textStyle);
    OH_Drawing_DestroyTypographyStyle(typographyStyle);
    if (!typography) {
        return nullptr;
    }

    const double maxWidth = std::max(1.0, static_cast<double>(m_cellWidth * span) * 1.5);
    OH_Drawing_TypographyLayout(typography, maxWidth);
    const size_t unresolvedCount = OH_Drawing_TypographyGetUnresolvedGlyphsCount(typography);
    if (unresolvedCount > 0) {
        const std::string preview = HexPreview(glyph);
        OH_LOG_ERROR(LOG_APP,
            "Unresolved glyphs frame=%{public}" PRIu64 " count=%{public}zu cp=0x%{public}X span=%{public}u text=%{public}s preview=%{public}s",
            m_currentFrameId,
            unresolvedCount,
            0u,
            span,
            glyph.c_str(),
            preview.c_str());
    }
    if (glyph.size() == 1 && IsSuspiciousCodepoint(static_cast<uint8_t>(glyph[0]))) {
        const std::string preview = HexPreview(glyph);
        OH_LOG_ERROR(LOG_APP,
            "Suspicious cell frame=%{public}" PRIu64 " cp=0x%{public}X span=%{public}u preview=%{public}s",
            m_currentFrameId,
            static_cast<unsigned int>(static_cast<uint8_t>(glyph[0])),
            span,
            preview.c_str());
    }

    GlyphLayout layout;
    layout.typography = typography;
    layout.width = static_cast<float>(std::max(0.0, OH_Drawing_TypographyGetLongestLine(typography)));
    layout.height = static_cast<float>(std::max(0.0, OH_Drawing_TypographyGetHeight(typography)));
    layout.lastUsedFrame = m_currentFrameId;

    auto [inserted, _] = m_glyphCache.emplace(key, layout);
    trimGlyphCache();
    return &inserted->second;
}

void NativeDrawingRenderer::paintCellBackground(float left, float top, float width, float height, uint32_t color)
{
    OH_Drawing_BrushSetColor(m_brush, color);
    OH_Drawing_CanvasAttachBrush(m_canvas, m_brush);
    OH_Drawing_RectSetLeft(m_rect, left);
    OH_Drawing_RectSetTop(m_rect, top);
    OH_Drawing_RectSetRight(m_rect, left + width);
    OH_Drawing_RectSetBottom(m_rect, top + height);
    OH_Drawing_CanvasDrawRect(m_canvas, m_rect);
    OH_Drawing_CanvasDetachBrush(m_canvas);
}

void NativeDrawingRenderer::paintCursor(float left, float top, float width, float height, uint32_t color)
{
    paintCellBackground(left, top, width, height, color);
}

void NativeDrawingRenderer::paintBuiltinRect(float left, float top, float width, float height, uint32_t color)
{
    if (width <= 0.0f || height <= 0.0f) {
        return;
    }
    paintCellBackground(left, top, width, height, color);
}

uint32_t NativeDrawingRenderer::blendColor(uint32_t bg, uint32_t fg, uint8_t alpha)
{
    const uint32_t inv = 255 - alpha;
    const uint32_t br = (bg >> 16) & 0xFF;
    const uint32_t bgc = (bg >> 8) & 0xFF;
    const uint32_t bb = bg & 0xFF;
    const uint32_t fr = (fg >> 16) & 0xFF;
    const uint32_t fgc = (fg >> 8) & 0xFF;
    const uint32_t fb = fg & 0xFF;
    const uint32_t r = (br * inv + fr * alpha) / 255;
    const uint32_t g = (bgc * inv + fgc * alpha) / 255;
    const uint32_t b = (bb * inv + fb * alpha) / 255;
    return 0xFF000000u | (r << 16) | (g << 8) | b;
}

void NativeDrawingRenderer::paintBuiltinLineHorizontal(
    float left, float top, float width, float cellHeight, LineStyle style,
    bool upperHalf, bool lowerHalf, uint32_t color)
{
    if (style == LineStyle::None) {
        return;
    }
    const float light = std::max(1.0f, std::round(cellHeight * 0.08f));
    const float heavy = std::max(light + 1.0f, std::round(cellHeight * 0.14f));
    const float thick = style == LineStyle::Heavy ? heavy : light;
    const float centerY = top + std::floor((cellHeight - thick) * 0.5f);
    if (style == LineStyle::Double) {
        const float gap = std::max(1.0f, light);
        paintBuiltinRect(left, centerY - gap, width, light, color);
        paintBuiltinRect(left, centerY + gap, width, light, color);
        return;
    }
    if (upperHalf || lowerHalf) {
        const float lineTop = upperHalf ? centerY : (centerY + thick * 0.5f);
        const float lineHeight = upperHalf && lowerHalf ? thick : std::max(1.0f, thick * 0.5f);
        paintBuiltinRect(left, lineTop, width, lineHeight, color);
        return;
    }
    paintBuiltinRect(left, centerY, width, thick, color);
}

void NativeDrawingRenderer::paintBuiltinLineVertical(
    float left, float top, float cellWidth, float height, LineStyle style,
    bool leftHalf, bool rightHalf, uint32_t color)
{
    if (style == LineStyle::None) {
        return;
    }
    const float light = std::max(1.0f, std::round(cellWidth * 0.08f));
    const float heavy = std::max(light + 1.0f, std::round(cellWidth * 0.14f));
    const float thick = style == LineStyle::Heavy ? heavy : light;
    const float centerX = left + std::floor((cellWidth - thick) * 0.5f);
    if (style == LineStyle::Double) {
        const float gap = std::max(1.0f, light);
        paintBuiltinRect(centerX - gap, top, light, height, color);
        paintBuiltinRect(centerX + gap, top, light, height, color);
        return;
    }
    if (leftHalf || rightHalf) {
        const float lineLeft = leftHalf ? centerX : (centerX + thick * 0.5f);
        const float lineWidth = leftHalf && rightHalf ? thick : std::max(1.0f, thick * 0.5f);
        paintBuiltinRect(lineLeft, top, lineWidth, height, color);
        return;
    }
    paintBuiltinRect(centerX, top, thick, height, color);
}

void NativeDrawingRenderer::paintBuiltinDiagonal(
    float left, float top, float width, float height, bool forwardSlash, uint32_t color)
{
    const float thickness = std::max(1.0f, std::round(std::min(width, height) * 0.08f));
    const int steps = std::max(1, static_cast<int>(std::ceil(std::max(width, height))));
    for (int i = 0; i < steps; ++i) {
        const float t = steps == 1 ? 0.0f : static_cast<float>(i) / static_cast<float>(steps - 1);
        const float x = left + t * (width - thickness);
        const float y = forwardSlash
            ? top + (1.0f - t) * (height - thickness)
            : top + t * (height - thickness);
        paintBuiltinRect(x, y, thickness, thickness, color);
    }
}

NativeDrawingRenderer::BoxGlyphEdges NativeDrawingRenderer::getBoxGlyphEdges(uint32_t codepoint)
{
    using S = LineStyle;
    switch (codepoint) {
        case 0x2500: return { S::None, S::Light, S::None, S::Light };
        case 0x2501: return { S::None, S::Heavy, S::None, S::Heavy };
        case 0x2502: return { S::Light, S::None, S::Light, S::None };
        case 0x2503: return { S::Heavy, S::None, S::Heavy, S::None };
        case 0x250C: return { S::None, S::Light, S::Light, S::None };
        case 0x2510: return { S::None, S::None, S::Light, S::Light };
        case 0x2514: return { S::Light, S::Light, S::None, S::None };
        case 0x2518: return { S::Light, S::None, S::None, S::Light };
        case 0x251C: return { S::Light, S::Light, S::Light, S::None };
        case 0x2524: return { S::Light, S::None, S::Light, S::Light };
        case 0x252C: return { S::None, S::Light, S::Light, S::Light };
        case 0x2534: return { S::Light, S::Light, S::None, S::Light };
        case 0x253C: return { S::Light, S::Light, S::Light, S::Light };
        case 0x2550: return { S::None, S::Double, S::None, S::Double };
        case 0x2551: return { S::Double, S::None, S::Double, S::None };
        case 0x2554: return { S::None, S::Double, S::Double, S::None };
        case 0x2557: return { S::None, S::None, S::Double, S::Double };
        case 0x255A: return { S::Double, S::Double, S::None, S::None };
        case 0x255D: return { S::Double, S::None, S::None, S::Double };
        case 0x2560: return { S::Double, S::Double, S::Double, S::None };
        case 0x2563: return { S::Double, S::None, S::Double, S::Double };
        case 0x2566: return { S::None, S::Double, S::Double, S::Double };
        case 0x2569: return { S::Double, S::Double, S::None, S::Double };
        case 0x256C: return { S::Double, S::Double, S::Double, S::Double };
        case 0x2574: return { S::None, S::None, S::None, S::Light };
        case 0x2575: return { S::Light, S::None, S::None, S::None };
        case 0x2576: return { S::None, S::Light, S::None, S::None };
        case 0x2577: return { S::None, S::None, S::Light, S::None };
        case 0x2578: return { S::None, S::None, S::None, S::Heavy };
        case 0x2579: return { S::Heavy, S::None, S::None, S::None };
        case 0x257A: return { S::None, S::Heavy, S::None, S::None };
        case 0x257B: return { S::None, S::None, S::Heavy, S::None };
        case 0x257C: return { S::None, S::Heavy, S::None, S::Light };
        case 0x257D: return { S::Light, S::None, S::Heavy, S::None };
        case 0x257E: return { S::None, S::Light, S::None, S::Heavy };
        case 0x257F: return { S::Heavy, S::None, S::Light, S::None };
        default: return {};
    }
}

bool NativeDrawingRenderer::paintBuiltinGlyph(
    const Cell& cell,
    const CellAttributes& attrs,
    float left,
    float top,
    float width,
    float height)
{
    if (cell.selected || cell.attrs.hidden || !IsBuiltinGeometryCodepoint(cell.codepoint)) {
        return false;
    }

    const uint32_t fg = attrs.fg;
    const uint32_t bg = attrs.bg;
    const uint32_t cp = cell.codepoint;

    if (cp >= 0x2580 && cp <= 0x259F) {
        switch (cp) {
            case 0x2580: paintBuiltinRect(left, top, width, height * 0.5f, fg); return true;
            case 0x2581: paintBuiltinRect(left, top + height * 0.875f, width, std::ceil(height * 0.125f), fg); return true;
            case 0x2582: paintBuiltinRect(left, top + height * 0.75f, width, std::ceil(height * 0.25f), fg); return true;
            case 0x2583: paintBuiltinRect(left, top + height * 0.625f, width, std::ceil(height * 0.375f), fg); return true;
            case 0x2584: paintBuiltinRect(left, top + height * 0.5f, width, std::ceil(height * 0.5f), fg); return true;
            case 0x2585: paintBuiltinRect(left, top + height * 0.375f, width, std::ceil(height * 0.625f), fg); return true;
            case 0x2586: paintBuiltinRect(left, top + height * 0.25f, width, std::ceil(height * 0.75f), fg); return true;
            case 0x2587: paintBuiltinRect(left, top + height * 0.125f, width, std::ceil(height * 0.875f), fg); return true;
            case 0x2588: paintBuiltinRect(left, top, width, height, fg); return true;
            case 0x2589: paintBuiltinRect(left, top, width * 0.875f, height, fg); return true;
            case 0x258A: paintBuiltinRect(left, top, width * 0.75f, height, fg); return true;
            case 0x258B: paintBuiltinRect(left, top, width * 0.625f, height, fg); return true;
            case 0x258C: paintBuiltinRect(left, top, width * 0.5f, height, fg); return true;
            case 0x258D: paintBuiltinRect(left, top, width * 0.375f, height, fg); return true;
            case 0x258E: paintBuiltinRect(left, top, width * 0.25f, height, fg); return true;
            case 0x258F: paintBuiltinRect(left, top, width * 0.125f, height, fg); return true;
            case 0x2590: paintBuiltinRect(left + width * 0.5f, top, width * 0.5f, height, fg); return true;
            case 0x2591: paintBuiltinRect(left, top, width, height, blendColor(bg, fg, 64)); return true;
            case 0x2592: paintBuiltinRect(left, top, width, height, blendColor(bg, fg, 128)); return true;
            case 0x2593: paintBuiltinRect(left, top, width, height, blendColor(bg, fg, 192)); return true;
            case 0x2594: paintBuiltinRect(left, top, width, std::ceil(height * 0.125f), fg); return true;
            case 0x2595: paintBuiltinRect(left + width * 0.875f, top, std::ceil(width * 0.125f), height, fg); return true;
            case 0x2596: paintBuiltinRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fg); return true;
            case 0x2597: paintBuiltinRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fg); return true;
            case 0x2598: paintBuiltinRect(left, top, width * 0.5f, height * 0.5f, fg); return true;
            case 0x2599:
                paintBuiltinRect(left, top, width * 0.5f, height, fg);
                paintBuiltinRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fg);
                return true;
            case 0x259A:
                paintBuiltinRect(left, top, width * 0.5f, height * 0.5f, fg);
                paintBuiltinRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fg);
                return true;
            case 0x259B:
                paintBuiltinRect(left, top, width, height * 0.5f, fg);
                paintBuiltinRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fg);
                return true;
            case 0x259C:
                paintBuiltinRect(left, top, width, height * 0.5f, fg);
                paintBuiltinRect(left + width * 0.5f, top + height * 0.5f, width * 0.5f, height * 0.5f, fg);
                return true;
            case 0x259D: paintBuiltinRect(left + width * 0.5f, top, width * 0.5f, height * 0.5f, fg); return true;
            case 0x259E:
                paintBuiltinRect(left + width * 0.5f, top, width * 0.5f, height * 0.5f, fg);
                paintBuiltinRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fg);
                return true;
            case 0x259F:
                paintBuiltinRect(left + width * 0.5f, top, width * 0.5f, height, fg);
                paintBuiltinRect(left, top + height * 0.5f, width * 0.5f, height * 0.5f, fg);
                return true;
            default:
                break;
        }
    }

    if (cp == 0x2571 || cp == 0x2572 || cp == 0x2573) {
        if (cp == 0x2571 || cp == 0x2573) {
            paintBuiltinDiagonal(left, top, width, height, true, fg);
        }
        if (cp == 0x2572 || cp == 0x2573) {
            paintBuiltinDiagonal(left, top, width, height, false, fg);
        }
        return true;
    }

    BoxGlyphEdges edges = getBoxGlyphEdges(cp);
    if (edges.up != LineStyle::None || edges.right != LineStyle::None ||
        edges.down != LineStyle::None || edges.left != LineStyle::None) {
        if (edges.left != LineStyle::None) {
            paintBuiltinLineHorizontal(left, top, width * 0.5f, height, edges.left, false, false, fg);
        }
        if (edges.right != LineStyle::None) {
            paintBuiltinLineHorizontal(left + width * 0.5f, top, width * 0.5f, height, edges.right, false, false, fg);
        }
        if (edges.up != LineStyle::None) {
            paintBuiltinLineVertical(left, top, width, height * 0.5f, edges.up, false, false, fg);
        }
        if (edges.down != LineStyle::None) {
            paintBuiltinLineVertical(left, top + height * 0.5f, width, height * 0.5f, edges.down, false, false, fg);
        }
        return true;
    }

    if (cp >= 0x2500 && cp <= 0x257F) {
        switch (cp) {
            case 0x256D:
                paintBuiltinLineHorizontal(left + width * 0.5f, top, width * 0.5f, height, LineStyle::Light, false, false, fg);
                paintBuiltinLineVertical(left, top + height * 0.5f, width, height * 0.5f, LineStyle::Light, false, false, fg);
                return true;
            case 0x256E:
                paintBuiltinLineHorizontal(left, top, width * 0.5f, height, LineStyle::Light, false, false, fg);
                paintBuiltinLineVertical(left, top + height * 0.5f, width, height * 0.5f, LineStyle::Light, false, false, fg);
                return true;
            case 0x256F:
                paintBuiltinLineHorizontal(left, top, width * 0.5f, height, LineStyle::Light, false, false, fg);
                paintBuiltinLineVertical(left, top, width, height * 0.5f, LineStyle::Light, false, false, fg);
                return true;
            case 0x2570:
                paintBuiltinLineHorizontal(left + width * 0.5f, top, width * 0.5f, height, LineStyle::Light, false, false, fg);
                paintBuiltinLineVertical(left, top, width, height * 0.5f, LineStyle::Light, false, false, fg);
                return true;
            default:
                break;
        }
    }

    return false;
}

uint8_t NativeDrawingRenderer::makeStyleBits(const CellAttributes& attrs)
{
    return static_cast<uint8_t>((attrs.bold ? 1 : 0) |
                                (attrs.italic ? 2 : 0) |
                                (attrs.underline ? 4 : 0) |
                                (attrs.strikethrough ? 8 : 0));
}

std::string NativeDrawingRenderer::cellText(const Cell& cell)
{
    if (cell.textLen > 0) {
        return std::string(cell.text, cell.text + cell.textLen);
    }
    if (cell.codepoint != 0) {
        return Utf8FromCodepoint(cell.codepoint);
    }
    return {};
}
