import { PodPilotIconId, resolvePodPilotIcon } from './icons/AppIconRegistry';

export class AppIcons {
  // Canonical PodPilot vector icon IDs (single source of truth for PodPilotIcon / PodPilotGlassIcon).
  static readonly BOT_ICON_ID: PodPilotIconId = 'bot_ext';
  static readonly AGENT_ICON_ID: PodPilotIconId = 'agent_working';
  static readonly WORKSPACE_ICON_ID: PodPilotIconId = 'workspace';
  static readonly TERMINAL_ICON_ID: PodPilotIconId = 'terminal';
  static readonly TAILSCALE_ICON_ID: PodPilotIconId = 'proto_tailscale';

  // Canonical PodPilot vector media resources (for Image / PodPilotIcon tinting).
  static readonly PULSE: Resource = resolvePodPilotIcon('pulse').media;
  static readonly CODE: Resource = resolvePodPilotIcon('code').media;
  static readonly DEVICES: Resource = resolvePodPilotIcon('devices').media;
  static readonly WORKTREE: Resource = resolvePodPilotIcon('worktree').media;
  static readonly GIT_BRANCH: Resource = resolvePodPilotIcon('git_branch').media;
  static readonly GIT_DIFF: Resource = resolvePodPilotIcon('git_diff').media;
  static readonly GIT_COMMIT: Resource = resolvePodPilotIcon('git_commit').media;
  static readonly GIT_PR: Resource = resolvePodPilotIcon('git_pr').media;
  static readonly GIT_ISSUE: Resource = resolvePodPilotIcon('git_issue').media;
  static readonly GHOSTTY: Resource = resolvePodPilotIcon('ghostty').media;
  static readonly BOT_MEDIA: Resource = resolvePodPilotIcon('bot_ext').media;
  static readonly AGENT_MEDIA: Resource = resolvePodPilotIcon('agent_working').media;
  static readonly WORKSPACE_MEDIA: Resource = resolvePodPilotIcon('workspace').media;
  static readonly TERMINAL_MEDIA: Resource = resolvePodPilotIcon('terminal').media;
  static readonly PROTO_ORCA: Resource = resolvePodPilotIcon('proto_orca').media;
  static readonly PROTO_HERDR: Resource = resolvePodPilotIcon('proto_herdr').media;
  static readonly PROTO_REX: Resource = resolvePodPilotIcon('proto_rex').media;
  static readonly PROTO_TMUX: Resource = resolvePodPilotIcon('proto_tmux').media;
  static readonly PROTO_SSH: Resource = resolvePodPilotIcon('proto_ssh').media;
  static readonly PROTO_TAILSCALE: Resource = resolvePodPilotIcon('proto_tailscale').media;

  static mediaFor(id: PodPilotIconId): Resource {
    return resolvePodPilotIcon(id).media;
  }

  static readonly CHAT: Resource = $r('sys.symbol.ellipsis_bubble');
  static readonly TUI: Resource = $r('sys.symbol.code_square');
  static readonly TERMINAL: Resource = $r('sys.symbol.rectangle_split_2x1');
  static readonly BOT: Resource = $r('sys.symbol.robots_fill');
  static readonly AGENT: Resource = $r('sys.symbol.star_hexagon');
  static readonly WORKSPACE: Resource = $r('sys.symbol.square_grid_2x2');
  static readonly HISTORY: Resource = $r('sys.symbol.clock');
  static readonly TABS: Resource = $r('sys.symbol.rectangle_stack');
  static readonly QUICK_COMMANDS: Resource = $r('sys.symbol.bolt');
  static readonly FILES: Resource = $r('sys.symbol.folder');
  static readonly AUTOMATIONS: Resource = $r('sys.symbol.timer');
  static readonly ITEMS: Resource = $r('sys.symbol.list_bullet_square');
  static readonly BROWSER: Resource = $r('sys.symbol.worldclock');
  static readonly MD_NOTE: Resource = $r('sys.symbol.doc_text');
  static readonly SETTINGS: Resource = $r('sys.symbol.gearshape');
  static readonly CLOSE: Resource = $r('sys.symbol.xmark');
  static readonly VOICE: Resource = $r('sys.symbol.mic');
  static readonly VOICE_STOP: Resource = $r('sys.symbol.square_fill');
  static readonly PLAN: Resource = $r('sys.symbol.list_bullet');
  static readonly MODEL: Resource = $r('sys.symbol.slider_horizontal_2');
  static readonly PERMISSION: Resource = $r('sys.symbol.checkmark_shield_fill');
  static readonly COMPACT: Resource = $r('sys.symbol.arrow_down_right_and_arrow_up_left');
  static readonly CLOCK: Resource = $r('sys.symbol.clock');
  static readonly CHEVRON_DOWN: Resource = $r('sys.symbol.chevron_down');
  static readonly CHEVRON_RIGHT: Resource = $r('sys.symbol.chevron_right');
  static readonly USAGE: Resource = $r('sys.symbol.histogram');
}
