export type PodPilotIconId =
  | 'pulse'
  | 'workspace'
  | 'code'
  | 'devices'
  | 'proto_orca'
  | 'proto_herdr'
  | 'proto_tmux'
  | 'proto_rex'
  | 'proto_ssh'
  | 'proto_tailscale'
  | 'agent_working'
  | 'need_permission'
  | 'need_question'
  | 'need_input'
  | 'need_auth'
  | 'git_branch'
  | 'git_diff'
  | 'git_commit'
  | 'git_pr'
  | 'git_issue'
  | 'worktree'
  | 'terminal'
  | 'ghostty'
  | 'bot_ext';

export type PodPilotIconCategory = 'nav' | 'protocol' | 'agent' | 'code' | 'terminal';

export interface PodPilotIconEntry {
  readonly id: PodPilotIconId;
  readonly category: PodPilotIconCategory;
  readonly media: Resource;
  readonly mediaName: string;
  readonly glassMedia?: Resource;
  readonly glassMediaName?: string;
  readonly symbol: Resource;
  readonly selectedSymbol: Resource;
}

const ICON_ENTRIES: PodPilotIconEntry[] = [
  {
    id: 'pulse',
    category: 'nav',
    media: $r('app.media.ic_pp_pulse'),
    mediaName: 'ic_pp_pulse.svg',
    symbol: $r('sys.symbol.dot_radiowaves_message'),
    selectedSymbol: $r('sys.symbol.dot_radiowaves_message_fill')
  },
  {
    id: 'workspace',
    category: 'nav',
    media: $r('app.media.ic_pp_workspace'),
    mediaName: 'ic_pp_workspace.svg',
    glassMedia: $r('app.media.ic_glass_workspace'),
    glassMediaName: 'ic_glass_workspace.webp',
    symbol: $r('sys.symbol.square_grid_2x2'),
    selectedSymbol: $r('sys.symbol.square_grid_2x2')
  },
  {
    id: 'code',
    category: 'nav',
    media: $r('app.media.ic_pp_code'),
    mediaName: 'ic_pp_code.svg',
    symbol: $r('sys.symbol.code_square'),
    selectedSymbol: $r('sys.symbol.code_square')
  },
  {
    id: 'devices',
    category: 'nav',
    media: $r('app.media.ic_pp_devices'),
    mediaName: 'ic_pp_devices.svg',
    symbol: $r('sys.symbol.computer_host_fill'),
    selectedSymbol: $r('sys.symbol.computer_host_fill')
  },
  {
    id: 'proto_orca',
    category: 'protocol',
    media: $r('app.media.ic_pp_proto_orca'),
    mediaName: 'ic_pp_proto_orca.svg',
    glassMedia: $r('app.media.ic_glass_proto_orca'),
    glassMediaName: 'ic_glass_proto_orca.webp',
    symbol: $r('sys.symbol.computer_host_fill'),
    selectedSymbol: $r('sys.symbol.computer_host_fill')
  },
  {
    id: 'proto_herdr',
    category: 'protocol',
    media: $r('app.media.ic_pp_proto_herdr'),
    mediaName: 'ic_pp_proto_herdr.svg',
    glassMedia: $r('app.media.ic_glass_proto_herdr'),
    glassMediaName: 'ic_glass_proto_herdr.webp',
    symbol: $r('sys.symbol.code_square'),
    selectedSymbol: $r('sys.symbol.code_square')
  },
  {
    id: 'proto_tmux',
    category: 'protocol',
    media: $r('app.media.ic_pp_proto_tmux'),
    mediaName: 'ic_pp_proto_tmux.svg',
    glassMedia: $r('app.media.ic_glass_proto_tmux'),
    glassMediaName: 'ic_glass_proto_tmux.webp',
    symbol: $r('sys.symbol.rectangle_split_2x1'),
    selectedSymbol: $r('sys.symbol.rectangle_split_2x1')
  },
  {
    id: 'proto_rex',
    category: 'protocol',
    media: $r('app.media.ic_pp_proto_rex'),
    mediaName: 'ic_pp_proto_rex.svg',
    glassMedia: $r('app.media.ic_glass_proto_rex'),
    glassMediaName: 'ic_glass_proto_rex.webp',
    symbol: $r('sys.symbol.slider_horizontal_2_square_fill'),
    selectedSymbol: $r('sys.symbol.slider_horizontal_2_square_fill')
  },
  {
    id: 'proto_ssh',
    category: 'protocol',
    media: $r('app.media.ic_pp_proto_ssh'),
    mediaName: 'ic_pp_proto_ssh.svg',
    glassMedia: $r('app.media.ic_glass_proto_ssh'),
    glassMediaName: 'ic_glass_proto_ssh.webp',
    symbol: $r('sys.symbol.key_shield_fill'),
    selectedSymbol: $r('sys.symbol.key_shield_fill')
  },
  {
    id: 'proto_tailscale',
    category: 'protocol',
    media: $r('app.media.ic_pp_proto_tailscale'),
    mediaName: 'ic_pp_proto_tailscale.svg',
    glassMedia: $r('app.media.ic_glass_proto_tailscale'),
    glassMediaName: 'ic_glass_proto_tailscale.webp',
    symbol: $r('sys.symbol.link'),
    selectedSymbol: $r('sys.symbol.link')
  },
  {
    id: 'agent_working',
    category: 'agent',
    media: $r('app.media.ic_pp_agent_working'),
    mediaName: 'ic_pp_agent_working.svg',
    glassMedia: $r('app.media.ic_glass_agent'),
    glassMediaName: 'ic_glass_agent.webp',
    symbol: $r('sys.symbol.star_hexagon'),
    selectedSymbol: $r('sys.symbol.star_hexagon_fill')
  },
  {
    id: 'need_permission',
    category: 'agent',
    media: $r('app.media.ic_pp_need_permission'),
    mediaName: 'ic_pp_need_permission.svg',
    symbol: $r('sys.symbol.checkmark_shield_fill'),
    selectedSymbol: $r('sys.symbol.checkmark_shield_fill')
  },
  {
    id: 'need_question',
    category: 'agent',
    media: $r('app.media.ic_pp_need_question'),
    mediaName: 'ic_pp_need_question.svg',
    symbol: $r('sys.symbol.questionmark_circle_fill'),
    selectedSymbol: $r('sys.symbol.questionmark_circle_fill')
  },
  {
    id: 'need_input',
    category: 'agent',
    media: $r('app.media.ic_pp_need_input'),
    mediaName: 'ic_pp_need_input.svg',
    symbol: $r('sys.symbol.ellipsis_bubble'),
    selectedSymbol: $r('sys.symbol.ellipsis_bubble')
  },
  {
    id: 'need_auth',
    category: 'agent',
    media: $r('app.media.ic_pp_need_auth'),
    mediaName: 'ic_pp_need_auth.svg',
    symbol: $r('sys.symbol.key_shield_fill'),
    selectedSymbol: $r('sys.symbol.key_shield_fill')
  },
  {
    id: 'git_branch',
    category: 'code',
    media: $r('app.media.ic_pp_git_branch'),
    mediaName: 'ic_pp_git_branch.svg',
    symbol: $r('sys.symbol.arrow_triangle_merge'),
    selectedSymbol: $r('sys.symbol.arrow_triangle_merge')
  },
  {
    id: 'git_diff',
    category: 'code',
    media: $r('app.media.ic_pp_git_diff'),
    mediaName: 'ic_pp_git_diff.svg',
    symbol: $r('sys.symbol.doc_text'),
    selectedSymbol: $r('sys.symbol.doc_text_fill')
  },
  {
    id: 'git_commit',
    category: 'code',
    media: $r('app.media.ic_pp_git_commit'),
    mediaName: 'ic_pp_git_commit.svg',
    symbol: $r('sys.symbol.clock'),
    selectedSymbol: $r('sys.symbol.clock')
  },
  {
    id: 'git_pr',
    category: 'code',
    media: $r('app.media.ic_pp_git_pr'),
    mediaName: 'ic_pp_git_pr.svg',
    symbol: $r('sys.symbol.arrow_triangle_merge'),
    selectedSymbol: $r('sys.symbol.arrow_triangle_merge')
  },
  {
    id: 'git_issue',
    category: 'code',
    media: $r('app.media.ic_pp_git_issue'),
    mediaName: 'ic_pp_git_issue.svg',
    symbol: $r('sys.symbol.circle'),
    selectedSymbol: $r('sys.symbol.circle')
  },
  {
    id: 'worktree',
    category: 'code',
    media: $r('app.media.ic_pp_worktree'),
    mediaName: 'ic_pp_worktree.svg',
    symbol: $r('sys.symbol.folder'),
    selectedSymbol: $r('sys.symbol.folder_fill')
  },
  {
    id: 'terminal',
    category: 'terminal',
    media: $r('app.media.ic_pp_terminal'),
    mediaName: 'ic_pp_terminal.svg',
    glassMedia: $r('app.media.ic_glass_terminal'),
    glassMediaName: 'ic_glass_terminal.webp',
    symbol: $r('sys.symbol.rectangle_split_2x1'),
    selectedSymbol: $r('sys.symbol.rectangle_split_2x1')
  },
  {
    id: 'ghostty',
    category: 'terminal',
    media: $r('app.media.ic_pp_ghostty'),
    mediaName: 'ic_pp_ghostty.svg',
    symbol: $r('sys.symbol.bolt'),
    selectedSymbol: $r('sys.symbol.bolt_fill')
  },
  {
    id: 'bot_ext',
    category: 'terminal',
    media: $r('app.media.ic_pp_bot_ext'),
    mediaName: 'ic_pp_bot_ext.svg',
    glassMedia: $r('app.media.ic_glass_bot'),
    glassMediaName: 'ic_glass_bot.webp',
    symbol: $r('sys.symbol.robots_fill'),
    selectedSymbol: $r('sys.symbol.robots_fill')
  }
];

export function listPodPilotIcons(): PodPilotIconEntry[] {
  return ICON_ENTRIES;
}

export function resolvePodPilotIcon(id: PodPilotIconId): PodPilotIconEntry {
  for (let i = 0; i < ICON_ENTRIES.length; i++) {
    if (ICON_ENTRIES[i].id === id) {
      return ICON_ENTRIES[i];
    }
  }
  return ICON_ENTRIES[0];
}

export function resolvePodPilotGlassMedia(id: PodPilotIconId): Resource | null {
  const entry = resolvePodPilotIcon(id);
  // Protocol badges keep one theme-tinted silhouette, even in large empty states.
  return entry.category === 'protocol' ? null : (entry.glassMedia ?? null);
}

export function resolveKnownProtocolIconId(backend: string): PodPilotIconId | null {
  const normalized = backend.trim().toLowerCase();
  if (normalized === 'orca') {
    return 'proto_orca';
  }
  if (normalized === 'herdr') {
    return 'proto_herdr';
  }
  if (normalized === 'tmux') {
    return 'proto_tmux';
  }
  if (normalized === 'rex') {
    return 'proto_rex';
  }
  if (normalized === 'ssh') {
    return 'proto_ssh';
  }
  if (normalized === 'tailscale') {
    return 'proto_tailscale';
  }
  return null;
}

export function resolveProtocolIconId(backend: string): PodPilotIconId {
  return resolveKnownProtocolIconId(backend) ?? 'proto_ssh';
}

export function resolveNeedYouIconId(kind: string): PodPilotIconId {
  const normalized = kind.trim().toLowerCase();
  if (normalized === 'permission') {
    return 'need_permission';
  }
  if (normalized === 'question') {
    return 'need_question';
  }
  if (normalized === 'auth') {
    return 'need_auth';
  }
  if (normalized === 'input') {
    return 'need_input';
  }
  return 'agent_working';
}
