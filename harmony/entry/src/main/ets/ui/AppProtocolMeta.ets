import { AppIcons } from './AppIcons';

export interface ProtocolVisualMeta {
  label: string;
  symbol: Resource;
}

/**
 * Pure UI mapping from backend identifier string to display label and symbol.
 * Accepts plain strings so ui/ stays decoupled from backends/.
 */
export function resolveProtocolVisualMeta(backend: string): ProtocolVisualMeta {
  const normalized = backend.trim().toLowerCase();
  if (normalized === 'orca') {
    return { label: 'Orca', symbol: $r('sys.symbol.computer_host_fill') };
  }
  if (normalized === 'herdr') {
    return { label: 'Herdr', symbol: AppIcons.TUI };
  }
  if (normalized === 'rex') {
    return { label: 'Rex', symbol: $r('sys.symbol.slider_horizontal_2_square_fill') };
  }
  if (normalized === 'tmux') {
    return { label: 'tmux', symbol: AppIcons.TERMINAL };
  }
  if (normalized === 'ssh') {
    return { label: 'SSH', symbol: $r('sys.symbol.key_shield_fill') };
  }
  return {
    label: normalized.length > 0 ? normalized.toUpperCase() : 'SSH',
    symbol: AppIcons.TERMINAL
  };
}
