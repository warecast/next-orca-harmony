export interface CursorPosition {
  row: number;
  col: number;
}

export interface CellMetrics {
  width: number;
  height: number;
}

export interface TerminalSize {
  cols: number;
  rows: number;
}

export interface TerminalSearchStatus {
  active: boolean;
  total: number;
  selected: number;
  query: string;
}

export interface TerminalScrollbarState {
  total: number;
  offset: number;
  len: number;
  atBottom: boolean;
  promptRows?: number[];
}

export interface TerminalSelectionState {
  active: boolean;
  textLength: number;
  startX: number;
  startY: number;
  endX: number;
  endY: number;
  rowHeight: number;
}

export type TerminalTouchMode = 'auto' | 'select';
export type TerminalExportFormat = 'plain' | 'html';
export type TerminalExportScope = 'viewport' | 'screen' | 'selection';
export type TerminalSelectionHandle = 'start' | 'end';

export interface GhosttyNativeModesSnapshot {
  bracketedPasteMode: boolean;
  altScreen: boolean;
  mouseTrackingMode: 'none' | 'x10' | 'vt200' | 'drag' | 'any';
  kittyKeyboardFlags: number;
  applicationCursorKeysMode: boolean;
  modifyOtherKeys: number;
  focusEvents: boolean;
}

export type TerminalInputListener = (data: string) => void;
export type TerminalAttachmentListener = (attached: boolean) => void;
export type TerminalLinkListener = (url: string) => void;
export type TerminalTitleListener = (title: string) => void;
export type TerminalClipboardWriteListener = (text: string) => void;
export type TerminalScrollStateListener = (state: TerminalScrollbarState) => void;
export type TerminalSelectionListener = (state: TerminalSelectionState) => void;
export type TerminalContextMenuListener = (x: number, y: number) => void;

export interface TerminalConfig {
  fontSize: number;
  scrollbackLines: number;
  bgColor: number;
  fgColor: number;
  cursorStyle: number;
  cursorBlink: boolean;
}

export interface TerminalConfigPatch {
  fontSize?: number;
  scrollbackLines?: number;
  bgColor?: number;
  fgColor?: number;
  cursorStyle?: number;
  cursorBlink?: boolean;
}

export const DEFAULT_THEME_NAME: string = 'Aizen_Dark';

export const DEFAULT_TERMINAL_CONFIG: TerminalConfig = {
  fontSize: 14,
  scrollbackLines: 10000,
  bgColor: 0xFF1A1B26,
  fgColor: 0xFFC0CAF5,
  cursorStyle: 0,
  cursorBlink: true
};

export function cloneTerminalConfig(config: TerminalConfig): TerminalConfig {
  return {
    fontSize: config.fontSize,
    scrollbackLines: config.scrollbackLines,
    bgColor: config.bgColor,
    fgColor: config.fgColor,
    cursorStyle: config.cursorStyle,
    cursorBlink: config.cursorBlink
  };
}
