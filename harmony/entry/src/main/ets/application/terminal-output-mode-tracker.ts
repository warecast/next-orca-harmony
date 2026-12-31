export type GhosttyMouseTrackingMode = 'none' | 'x10' | 'vt200' | 'drag' | 'any'

export type GhosttyTerminalModesSnapshot = {
  bracketedPasteMode: boolean
  altScreen: boolean
  mouseTrackingMode: GhosttyMouseTrackingMode
  kittyKeyboardFlags: number
  applicationCursorKeysMode: boolean
  modifyOtherKeys: number
}

const MAX_CSI_BUFFER_LEN = 128
const MAX_KITTY_STACK_DEPTH = 16

function parseNonNegativeInt(raw: string, fallback: number): number {
  if (raw.length === 0) {
    return fallback
  }
  const value = Number.parseInt(raw, 10)
  if (!Number.isFinite(value) || value < 0) {
    return fallback
  }
  return value
}

export class TerminalOutputModeTracker {
  private bracketedPasteMode: boolean = false
  private altScreen: boolean = false
  private mouseTrackingMode: GhosttyMouseTrackingMode = 'none'
  private kittyKeyboardFlags: number = 0
  private kittyStack: number[] = []
  private applicationCursorKeysMode: boolean = false
  private modifyOtherKeys: number = 0
  private state: 'ground' | 'esc' | 'csi' = 'ground'
  private csiBuffer: string = ''

  reset(): GhosttyTerminalModesSnapshot {
    this.bracketedPasteMode = false
    this.altScreen = false
    this.mouseTrackingMode = 'none'
    this.kittyKeyboardFlags = 0
    this.kittyStack = []
    this.applicationCursorKeysMode = false
    this.modifyOtherKeys = 0
    this.state = 'ground'
    this.csiBuffer = ''
    return this.getSnapshot()
  }

  getSnapshot(): GhosttyTerminalModesSnapshot {
    return {
      bracketedPasteMode: this.bracketedPasteMode,
      altScreen: this.altScreen,
      mouseTrackingMode: this.mouseTrackingMode,
      kittyKeyboardFlags: this.kittyKeyboardFlags,
      applicationCursorKeysMode: this.applicationCursorKeysMode,
      modifyOtherKeys: this.modifyOtherKeys
    }
  }

  feed(chunk: string): boolean {
    if (chunk.length === 0) {
      return false
    }
    const prevBracketed = this.bracketedPasteMode
    const prevAlt = this.altScreen
    const prevMouse = this.mouseTrackingMode
    const prevKitty = this.kittyKeyboardFlags
    const prevAppCursor = this.applicationCursorKeysMode
    const prevModify = this.modifyOtherKeys

    for (let i = 0; i < chunk.length; i += 1) {
      const code = chunk.charCodeAt(i)
      if (this.state === 'ground') {
        if (code === 0x1b) {
          this.state = 'esc'
        } else if (code === 0x9b) {
          this.state = 'csi'
          this.csiBuffer = ''
        }
        continue
      }

      if (this.state === 'esc') {
        if (code === 0x5b) {
          this.state = 'csi'
          this.csiBuffer = ''
        } else if (code === 0x63) {
          this.resetStateFields()
          this.state = 'ground'
        } else if (code !== 0x1b) {
          this.state = 'ground'
        }
        continue
      }

      if (code === 0x1b) {
        this.state = 'esc'
        this.csiBuffer = ''
        continue
      }
      if (code >= 0x40 && code <= 0x7e) {
        this.handleCsi(this.csiBuffer, chunk[i])
        this.csiBuffer = ''
        this.state = 'ground'
        continue
      }
      if (this.csiBuffer.length < MAX_CSI_BUFFER_LEN) {
        this.csiBuffer += chunk[i]
      } else {
        this.csiBuffer = ''
        this.state = 'ground'
      }
    }

    return (
      prevBracketed !== this.bracketedPasteMode ||
      prevAlt !== this.altScreen ||
      prevMouse !== this.mouseTrackingMode ||
      prevKitty !== this.kittyKeyboardFlags ||
      prevAppCursor !== this.applicationCursorKeysMode ||
      prevModify !== this.modifyOtherKeys
    )
  }

  private resetStateFields(): void {
    this.bracketedPasteMode = false
    this.altScreen = false
    this.mouseTrackingMode = 'none'
    this.kittyKeyboardFlags = 0
    this.kittyStack = []
    this.applicationCursorKeysMode = false
    this.modifyOtherKeys = 0
  }

  private handleCsi(rawBody: string, finalChar: string): void {
    if (rawBody.length === 0) {
      return
    }
    const prefix = rawBody[0]
    if (prefix === '?' && (finalChar === 'h' || finalChar === 'l')) {
      this.applyDecPrivateMode(rawBody.slice(1), finalChar === 'h')
      return
    }
    if (finalChar === 'u') {
      if (prefix === '>' || prefix === '<' || prefix === '=') {
        this.applyKittyKeyboard(prefix, rawBody.slice(1))
      }
      return
    }
    if (finalChar === 'm' && prefix === '>') {
      this.applyModifyOtherKeys(rawBody.slice(1))
    }
  }

  private applyDecPrivateMode(paramsText: string, enabled: boolean): void {
    const parts = paramsText.split(';')
    for (let i = 0; i < parts.length; i += 1) {
      const code = Number.parseInt(parts[i], 10)
      if (!Number.isFinite(code)) {
        continue
      }
      if (code === 1) {
        this.applicationCursorKeysMode = enabled
      } else if (code === 47 || code === 1047 || code === 1049) {
        this.altScreen = enabled
      } else if (code === 2004) {
        this.bracketedPasteMode = enabled
      } else if (code === 9) {
        this.applyMouseMode('x10', enabled)
      } else if (code === 1000) {
        this.applyMouseMode('vt200', enabled)
      } else if (code === 1002) {
        this.applyMouseMode('drag', enabled)
      } else if (code === 1003) {
        this.applyMouseMode('any', enabled)
      }
    }
  }

  private applyMouseMode(mode: GhosttyMouseTrackingMode, enabled: boolean): void {
    if (enabled) {
      this.mouseTrackingMode = mode
      return
    }
    if (this.mouseTrackingMode === mode) {
      this.mouseTrackingMode = 'none'
    }
  }

  private applyKittyKeyboard(prefix: string, paramsText: string): void {
    const parts = paramsText.split(';')
    if (prefix === '>') {
      const flags = parseNonNegativeInt(parts[0] ?? '', 0)
      this.kittyStack.push(this.kittyKeyboardFlags)
      if (this.kittyStack.length > MAX_KITTY_STACK_DEPTH) {
        this.kittyStack.shift()
      }
      this.kittyKeyboardFlags = flags
      return
    }
    if (prefix === '<') {
      const count = Math.max(1, parseNonNegativeInt(parts[0] ?? '', 1))
      for (let i = 0; i < count; i += 1) {
        if (this.kittyStack.length === 0) {
          this.kittyKeyboardFlags = 0
          return
        }
        const popped = this.kittyStack.pop()
        this.kittyKeyboardFlags = popped === undefined ? 0 : popped
      }
      return
    }
    const flags = parseNonNegativeInt(parts[0] ?? '', 0)
    const mode = parseNonNegativeInt(parts[1] ?? '', 1)
    if (mode === 1) {
      this.kittyKeyboardFlags = flags
    } else if (mode === 2) {
      this.kittyKeyboardFlags = this.kittyKeyboardFlags | flags
    } else if (mode === 3) {
      this.kittyKeyboardFlags = this.kittyKeyboardFlags & ~flags
    }
  }

  private applyModifyOtherKeys(paramsText: string): void {
    const parts = paramsText.split(';')
    const key = parseNonNegativeInt(parts[0] ?? '', -1)
    if (key !== 4) {
      return
    }
    if (parts.length < 2 || parts[1].length === 0) {
      this.modifyOtherKeys = 0
      return
    }
    this.modifyOtherKeys = parseNonNegativeInt(parts[1], 0)
  }
}
