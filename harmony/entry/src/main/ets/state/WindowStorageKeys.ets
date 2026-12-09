import { BreakpointType } from '../navigation/Routes';

export class WINDOW_STORAGE_KEYS {
  static readonly STATUS_BAR_HEIGHT_VP: string = 'statusBarHeightVp';
  static readonly NAV_INDICATOR_HEIGHT_VP: string = 'navIndicatorHeightVp';
  static readonly CUTOUT_LEFT_VP: string = 'cutoutLeftVp';
  static readonly CUTOUT_RIGHT_VP: string = 'cutoutRightVp';
  static readonly WINDOW_WIDTH_VP: string = 'windowWidthVp';
  static readonly WINDOW_HEIGHT_VP: string = 'windowHeightVp';
  static readonly WINDOW_HEIGHT_COMPACT: string = 'windowHeightCompact';
  static readonly WINDOW_BREAKPOINT: string = 'windowBreakpoint';
  static readonly IS_FOLDABLE: string = 'isFoldable';
  static readonly FOLD_STATUS: string = 'foldStatus';
  static readonly IS_DARK_MODE: string = 'isDarkMode';
  static readonly APP_FOREGROUND: string = 'appForeground';
  static readonly PENDING_TAB: string = 'orca_pending_tab';
  static readonly CONTINUE_ACTIVE_TAB: string = 'orca_active_tab';
  static readonly CONTINUE_HOST_ID: string = 'orca_continue_host_id';
  static readonly CONTINUE_WORKTREE_ID: string = 'orca_continue_worktree_id';
  static readonly CONTINUE_PANE_KEY: string = 'orca_continue_pane_key';
  static readonly SYSTEM_LOCALE: string = 'orca_system_locale';
}

export function setWindowStorageNumber(key: string, value: number): void {
  AppStorage.setOrCreate(key, value);
}

export function setWindowStorageBoolean(key: string, value: boolean): void {
  AppStorage.setOrCreate(key, value);
}

export function getWindowStorageBoolean(key: string): boolean | undefined {
  return AppStorage.get<boolean>(key);
}

export function setWindowStorageString(key: string, value: string): void {
  AppStorage.setOrCreate(key, value);
}

export function getWindowStorageString(key: string): string | undefined {
  return AppStorage.get<string>(key);
}

export function setWindowBreakpointStorage(breakpoint: BreakpointType): void {
  AppStorage.setOrCreate(WINDOW_STORAGE_KEYS.WINDOW_BREAKPOINT, breakpoint);
}
