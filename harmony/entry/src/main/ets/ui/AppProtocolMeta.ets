import { AppIcons } from './AppIcons';
import { PodPilotIconId, resolvePodPilotIcon, resolveProtocolIconId } from './icons/AppIconRegistry';

export interface ProtocolVisualMeta {
  label: string;
  iconId: PodPilotIconId;
  symbol: Resource;
  image: Resource;
}

export const TAILSCALE_ICON_IMAGE: Resource = AppIcons.PROTO_TAILSCALE;

/**
 * Pure UI mapping from backend identifier string to display label and canonical vector icon.
 * Accepts plain strings so ui/ stays decoupled from backends/.
 */
export function resolveProtocolVisualMeta(backend: string): ProtocolVisualMeta {
  const normalized = backend.trim().toLowerCase();
  if (normalized === 'orca') {
    return {
      label: 'Orca',
      iconId: 'proto_orca',
      symbol: $r('sys.symbol.computer_host_fill'),
      image: resolvePodPilotIcon('proto_orca').media
    };
  }
  if (normalized === 'herdr') {
    return {
      label: 'Herdr',
      iconId: 'proto_herdr',
      symbol: AppIcons.TUI,
      image: resolvePodPilotIcon('proto_herdr').media
    };
  }
  if (normalized === 'rex') {
    return {
      label: 'Rex',
      iconId: 'proto_rex',
      symbol: $r('sys.symbol.slider_horizontal_2_square_fill'),
      image: resolvePodPilotIcon('proto_rex').media
    };
  }
  if (normalized === 'tmux') {
    return {
      label: 'tmux',
      iconId: 'proto_tmux',
      symbol: AppIcons.TERMINAL,
      image: resolvePodPilotIcon('proto_tmux').media
    };
  }
  if (normalized === 'ssh') {
    return {
      label: 'SSH',
      iconId: 'proto_ssh',
      symbol: $r('sys.symbol.key_shield_fill'),
      image: resolvePodPilotIcon('proto_ssh').media
    };
  }
  if (normalized === 'tailscale') {
    return {
      label: 'Tailscale',
      iconId: 'proto_tailscale',
      symbol: $r('sys.symbol.link'),
      image: resolvePodPilotIcon('proto_tailscale').media
    };
  }
  const fallbackIconId: PodPilotIconId = resolveProtocolIconId(normalized);
  return {
    label: normalized.length > 0 ? normalized.toUpperCase() : 'Connection',
    iconId: fallbackIconId,
    symbol: $r('sys.symbol.connection'),
    image: resolvePodPilotIcon(fallbackIconId).media
  };
}
