// SPDX-License-Identifier: Apache-2.0
// Copyright (c) PodPilot Contributors. All rights reserved.

#pragma once

#include <cstdint>
#include <vector>

struct NativeWindow;
typedef struct NativeWindow OHNativeWindow;

namespace podpilot::ghostty {

struct RendererColorConfig {
    uint32_t bgArgb = 0xFF1A1B26;
    uint32_t fgArgb = 0xFFC0CAF5;
    uint32_t selectionBgArgb = 0xFF33467C;
    uint32_t selectionFgArgb = 0x00000000;  // 0 preserves cell foreground color.
    uint32_t searchMatchBgArgb = 0xFF5C4B1B;
    uint32_t searchSelectedBgArgb = 0xFFD9822B;
    uint32_t searchSelectedFgArgb = 0xFF1A1B26;
};

struct RendererSearchMatch {
    int32_t startRow = 0;
    int32_t startCol = 0;
    int32_t endRow = 0;
    int32_t endCol = 0;
    bool selected = false;

    bool operator==(const RendererSearchMatch& other) const {
        return startRow == other.startRow &&
               startCol == other.startCol &&
               endRow == other.endRow &&
               endCol == other.endCol &&
               selected == other.selected;
    }
    bool operator!=(const RendererSearchMatch& other) const {
        return !(*this == other);
    }
};

struct RendererCursorConfig {
    uint32_t cursorBgArgb = 0xFFC0CAF5;
    uint32_t cursorFgArgb = 0xFF1A1B26;
    bool focused = true;
    bool blinkEnabled = true;
    bool blinkPhaseVisible = true;
};

struct RendererSelectionRange {
    bool active = false;
    int32_t startRow = 0;
    int32_t startCol = 0;
    int32_t endRow = 0;
    int32_t endCol = 0;
};

struct RendererCursorRect {
    float leftPx = 0.0f;
    float topPx = 0.0f;
    float widthPx = 0.0f;
    float heightPx = 0.0f;
    bool valid = false;
};

/**
 * Pluggable rendering backend contract for Route C:
 * - Wave C2a: NativeDrawingDirtyRenderer (dirty-row OH_Drawing updates)
 * - Wave C2b: GlesAtlasRenderer (GLES 3.0 glyph atlas for 120Hz / 2in1)
 */
class ISurfaceRenderer {
public:
    virtual ~ISurfaceRenderer() = default;

    virtual bool init(OHNativeWindow* window, uint32_t widthPx, uint32_t heightPx) = 0;
    virtual void resize(uint32_t widthPx, uint32_t heightPx) = 0;
    virtual void setFontSize(float fontSizePx) = 0;
    virtual void setDensity(float density) = 0;
    virtual void setColors(const RendererColorConfig& colors) = 0;
    virtual void renderDirtyFrame() = 0;
    virtual void destroy() = 0;
    virtual float cellWidthPx() const = 0;
    virtual float cellHeightPx() const = 0;

    virtual void setCursorConfig(const RendererCursorConfig& config) { (void)config; }
    virtual void setSelection(const RendererSelectionRange& selection) { (void)selection; }
    virtual void setSearchMatches(const std::vector<RendererSearchMatch>& matches) { (void)matches; }
    virtual void setFocused(bool focused) { (void)focused; }
    virtual void setSubpixelScrollOffset(float offsetPx) { (void)offsetPx; }
    virtual void invalidate() {}
    virtual RendererCursorRect getLastCursorRect() const { return {}; }
    virtual bool hasPendingDamage() const { return false; }
};

}  // namespace podpilot::ghostty
