import { UnifiedHostStatus, UnifiedHostSummary } from '../../backends/core/backend-plugin';
import {
  CardMetaSlotsConfig,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS
} from '../../application/card-meta-slots';
import {
  formatUnifiedAge,
  UNIFIED_RECENT_DONE_WINDOW_MS,
  UnifiedInboxItem
} from '../../application/unified-inbox';
import { t, getHarmonyLocale } from '../../i18n/harmony-i18n';
import { localizeBlockedKind } from '../../notifications/notification-content-builder';
import { resolveAgentAvatarIcon } from '../../mobile/agent-icons';
import { resolveAgentCardPlateBg, resolveAgentIconPolicy } from '../../mobile/agent-icon-surface';
import { systemKits } from '../../platform/system-kits-facade';
import { AgentStatusAvatar } from '../../ui/AgentStatusAvatar';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppMotion } from '../../ui/AppMotion';
import { AppGroupedCard, AppStatusPill } from '../../ui/AppPrimitives';
import { AppActivityPill, AppLiveState } from '../../ui/AppStatusIndicator';
import { AppIconSize, AppRadius, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { CardMetaSlotRow } from '../../ui/CardMetaSlotRow';
import { PodPilotIconId, resolveKnownProtocolIconId, resolveProtocolIconId } from '../../ui/icons/AppIconRegistry';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { StatusDot } from '../../ui/StatusViews';

const EMPTY_UNIFIED_ITEM: UnifiedInboxItem = {
  key: '',
  backend: '',
  hostId: '',
  hostName: '',
  title: '',
  subtitle: '',
  preview: '',
  attention: 'idle',
  blockedKind: '',
  activityAt: 0,
  isFinished: false,
  workspace: '',
  pane: '',
  terminalAddress: '',
  orcaFeedId: ''
};

const EMPTY_HOST_SUMMARY: UnifiedHostSummary = {
  backend: '',
  hostId: '',
  name: '',
  subtitle: '',
  endpoint: '',
  status: 'idle',
  connected: false,
  error: '',
  needsYouCount: 0,
  workingCount: 0,
  lastOpenedAt: 0
};

function attentionDotState(attention: string): string {
  if (attention === 'needs_you') {
    return 'waiting';
  }
  if (attention === 'error') {
    return 'error';
  }
  if (attention === 'working') {
    return 'working';
  }
  if (attention === 'done') {
    return 'completed';
  }
  return 'inactive';
}

function attentionLiveState(attention: string): AppLiveState {
  if (attention === 'needs_you') {
    return 'needs_you';
  }
  if (attention === 'error') {
    return 'error';
  }
  if (attention === 'working') {
    return 'working';
  }
  if (attention === 'done') {
    return 'completed';
  }
  return 'idle';
}

function blockedBadgeLabel(item: UnifiedInboxItem): string {
  if (item.blockedKind.length > 0) {
    const isZh = getHarmonyLocale().toLowerCase().startsWith('zh');
    return `${t('herdr.host.badgeNeedsYou')} · ${localizeBlockedKind(item.blockedKind, isZh)}`;
  }
  return t('herdr.host.badgeNeedsYou');
}

function hostDotState(status: UnifiedHostStatus): string {
  if (status === 'ready') {
    return 'connected';
  }
  if (status === 'connecting' || status === 'reconnecting') {
    return 'waiting';
  }
  if (status === 'auth-failed') {
    return 'auth-failed';
  }
  return 'inactive';
}

function hostStatusSummary(host: UnifiedHostSummary): string {
  const prefix = resolveProtocolVisualMeta(host.backend).label;
  if (host.status === 'ready') {
    return `${prefix} · ${t('herdr.host.statusOnline')}`;
  }
  if (host.status === 'connecting') {
    return `${prefix} · ${t('herdr.host.statusConnecting')}`;
  }
  if (host.status === 'reconnecting') {
    return `${prefix} · ${t('herdr.host.statusReconnecting')}`;
  }
  if (host.status === 'auth-failed') {
    return `${prefix} · ${t('herdr.host.statusAuthFailed')}`;
  }
  if (host.status === 'error') {
    return `${prefix} · ${t('herdr.host.statusError')}`;
  }
  return `${prefix} · ${t('herdr.host.statusOffline')}`;
}

function unifiedStatusLabel(item: UnifiedInboxItem): string {
  if (item.attention === 'needs_you') {
    return blockedBadgeLabel(item);
  }
  if (item.attention === 'error') {
    return t('herdr.host.badgeError');
  }
  if (item.attention === 'working') {
    return t('herdr.host.badgeWorking');
  }
  if (item.attention === 'done') {
    return t('herdr.host.badgeDone');
  }
  return '';
}

function unifiedMetaValues(item: UnifiedInboxItem): CardMetaValues {
  const backendLabel = resolveProtocolVisualMeta(item.backend).label;
  const hostText = item.hostName
    ? `${backendLabel} · ${item.hostName}`
    : backendLabel;
  return {
    host: hostText,
    cwd: item.cwd || item.subtitle || '',
    statusLabel: unifiedStatusLabel(item),
    statusState: attentionLiveState(item.attention),
    statusSolid: item.attention === 'needs_you' || item.attention === 'error',
    worktree: item.worktree ?? '',
    diffCount: item.diffCount,
    pr: item.prNumber ?? '',
    workspace: item.groupName ?? item.workspace ?? '',
    repo: item.repo ?? item.groupName ?? '',
    directory: item.directory ?? '',
    path: item.cwd ?? item.workspace ?? '',
    tab: item.tabTitle ?? '',
    pane: item.paneTitle ?? item.pane ?? '',
    agent: item.agentType ?? '',
    terminalTitle: item.terminalTitle ?? item.title ?? '',
    backend: backendLabel,
    preset: item.preset ?? '',
    additions: item.additions,
    deletions: item.deletions,
    tags: item.tags,
    avatarShowsAgentIcon: unifiedAvatarIcon(item) !== undefined
  };
}

function unifiedAvatarIcon(item: UnifiedInboxItem): Resource | undefined {
  if (!item.agentType) {
    return undefined;
  }
  return resolveAgentAvatarIcon(item.agentType);
}

function unifiedAvatarSurfaceBg(item: UnifiedInboxItem): ResourceColor | null {
  if (!item.agentType) {
    return null;
  }
  if (resolveAgentIconPolicy(item.agentType) === 'trial') {
    return appAccent.cardBg;
  }
  const bg = resolveAgentCardPlateBg(item.agentType, appAccent.isDark);
  return bg.length > 0 ? bg : null;
}

function unifiedFallbackIconId(item: UnifiedInboxItem): PodPilotIconId | null {
  if (item.agentType && item.agentType.trim().length > 0) {
    return 'agent_working';
  }
  return resolveKnownProtocolIconId(item.backend);
}

@ComponentV2
export struct UnifiedFeedRow {
  @Param item: UnifiedInboxItem = EMPTY_UNIFIED_ITEM;
  @Param embedded: boolean = false;
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Event onOpen: () => void = () => {};

  @Local private hovered: boolean = false;

  private metaLine(): string {
    if (this.item.subtitle.length > 0) {
      return `${this.item.hostName} · ${this.item.subtitle}`;
    }
    return this.item.hostName;
  }

  private ageLabel(): string {
    return formatUnifiedAge(this.item.activityAt);
  }

  private isFreshDone(): boolean {
    if (this.item.attention !== 'done') {
      return false;
    }
    if (this.item.activityAt <= 0) {
      return true;
    }
    return Date.now() - this.item.activityAt <= UNIFIED_RECENT_DONE_WINDOW_MS;
  }

  private feedMetaValues(): CardMetaValues {
    const values = unifiedMetaValues(this.item);
    values.host = this.item.hostName || resolveProtocolVisualMeta(this.item.backend).label;
    return values;
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.MD }) {
        AgentStatusAvatar({
          state: attentionLiveState(this.item.attention),
          agentIcon: unifiedAvatarIcon(this.item),
          tintAgentIcon: false,
          agentSurfaceBg: unifiedAvatarSurfaceBg(this.item),
          fallbackIconId: unifiedFallbackIconId(this.item),
          fallbackSymbol: $r('sys.symbol.connection'),
          allowFallbackGlass: false,
          avatarSize: 34,
          cutoutColor: appAccent.cardBg
        })

        Column({ space: AppSpacing.XS }) {
          Row({ space: AppSpacing.SM }) {
            Text(this.item.title)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .lineHeight($r('app.float.orca_rowtitle_line'))
              .fontWeight((this.item.attention === 'needs_you' || this.item.attention === 'error')
                ? FontWeight.Bold
                : FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.ageLabel().length > 0) {
              Text(this.ageLabel())
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor(this.isFreshDone() ? $r('app.color.orca_done') : $r('app.color.orca_muted'))
                .maxLines(1)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .flexShrink(0)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: AppSpacing.XS }) {
            PodPilotIcon({
              iconId: resolveProtocolIconId(this.item.backend),
              iconSize: 13,
              iconColor: $r('app.color.orca_muted')
            })
              .margin({ top: 2 })
              .flexShrink(0)
              .accessibilityLevel('no')

            Column() {
              CardMetaSlotRow({
                config: this.cardMetaSlots,
                values: this.feedMetaValues(),
                compact: true
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.item.preview.length > 0) {
        Text(this.item.preview)
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .lineHeight($r('app.float.orca_rowsubtitle_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: AppSpacing.XXS })
          .width('100%')
      }
    }
    .width('100%')
    .padding(
      this.embedded
        ? { left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD }
        : AppSpacing.MD
    )
    .alignItems(HorizontalAlign.Start)
    .borderRadius(this.embedded ? 0 : AppRadius.CARD)
    .backgroundColor(
      this.embedded
        ? (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
        : (this.hovered ? $r('app.color.orca_accent') : appAccent.cardBg)
    )
    .border(
      this.embedded
        ? { width: 0, color: Color.Transparent }
        : {
          width: this.item.attention === 'needs_you' ? 1 : 0.5,
          color: this.item.attention === 'needs_you'
            ? $r('app.color.orca_question')
            : appAccent.cardBorder
        }
    )
    .stateStyles({
      normal: {
        .backgroundColor(
          this.embedded
            ? (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
            : (this.hovered ? $r('app.color.orca_accent') : appAccent.cardBg)
        )
      },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .accessibilityText(`${this.item.title} ${this.metaLine()}`)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpen();
    })
  }
}

@ComponentV2
export struct UnifiedAgentRow {
  @Param item: UnifiedInboxItem = EMPTY_UNIFIED_ITEM;
  @Param grouped: boolean = true;
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Event onOpen: () => void = () => {};

  @Local private hovered: boolean = false;

  private ageLabel(): string {
    return formatUnifiedAge(this.item.activityAt);
  }

  private isStaleDone(): boolean {
    return (
      this.item.attention === 'done' &&
      this.item.activityAt > 0 &&
      Date.now() - this.item.activityAt > UNIFIED_RECENT_DONE_WINDOW_MS
    );
  }

  private agentMetaValues(): CardMetaValues {
    const base = unifiedMetaValues(this.item);
    if (this.isStaleDone()) {
      base.statusState = 'idle';
      base.statusSolid = false;
    }
    return base;
  }

  build() {
    Column({ space: AppSpacing.XS }) {
      Row({ space: AppSpacing.MD }) {
        AgentStatusAvatar({
          state: this.isStaleDone() ? 'idle' : attentionLiveState(this.item.attention),
          agentIcon: unifiedAvatarIcon(this.item),
          tintAgentIcon: false,
          agentSurfaceBg: unifiedAvatarSurfaceBg(this.item),
          fallbackIconId: unifiedFallbackIconId(this.item),
          fallbackSymbol: $r('sys.symbol.connection'),
          allowFallbackGlass: false,
          avatarSize: 32,
          cutoutColor: appAccent.cardBg
        })

        Column({ space: 3 }) {
          Row({ space: AppSpacing.SM }) {
            Text(this.item.title)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.ageLabel().length > 0) {
              Text(this.ageLabel())
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor(
                  this.item.attention === 'done' && !this.isStaleDone()
                    ? $r('app.color.orca_done')
                    : $r('app.color.orca_muted')
                )
                .maxLines(1)
                .flexShrink(0)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          CardMetaSlotRow({
            config: this.cardMetaSlots,
            values: this.agentMetaValues(),
            compact: true
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.item.preview.length > 0) {
        Text(this.item.preview)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .constraintSize({ minHeight: AppTouch.MIN_TARGET })
    .padding({
      left: AppSpacing.MD,
      right: AppSpacing.MD,
      top: AppSpacing.SM,
      bottom: AppSpacing.SM
    })
    .alignItems(HorizontalAlign.Start)
    .borderRadius(this.grouped ? 0 : AppRadius.CARD)
    .backgroundColor(
      this.hovered
        ? $r('app.color.orca_accent')
        : (this.grouped ? Color.Transparent : appAccent.cardBg)
    )
    .stateStyles({
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpen();
    })
  }
}

@ComponentV2
export struct UnifiedSidebarHostRow {
  @Param host: UnifiedHostSummary = EMPTY_HOST_SUMMARY;
  @Event onSelect: () => void = () => {};

  @Local private hovered: boolean = false;

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        StatusDot({
          state: hostDotState(this.host.status),
          dotSize: 8
        })
      }
      .width(18)
      .height(20)

      Column({ space: AppSpacing.XXS }) {
        Text(this.host.name)
          .fontSize($r('app.float.orca_code_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(hostStatusSummary(this.host))
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.host.needsYouCount > 0) {
        AppStatusPill({
          label: String(this.host.needsYouCount),
          tone: 'question',
          solid: true
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({
      left: AppSpacing.MD,
      right: AppSpacing.MD,
      top: AppSpacing.SM,
      bottom: AppSpacing.SM
    })
    .borderRadius(AppRadius.SURFACE)
    .backgroundColor(this.hovered ? $r('app.color.orca_pressed') : Color.Transparent)
    .stateStyles({
      normal: { .backgroundColor(this.hovered ? $r('app.color.orca_pressed') : Color.Transparent) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.host.name)
    .onClick(() => this.onSelect())
  }
}

@ComponentV2
export struct UnifiedHostSectionCard {
  @Param title: string = '';
  @Param backend: string = '';
  @Param hostName: string = '';
  @Param subtitle: string = '';
  @Param needsYouCount: number = 0;
  @Param workingCount: number = 0;
  @Param items: UnifiedInboxItem[] = [];
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Param bottomSpacing: number = 0;
  @Param collapsible: boolean = false;
  @Param collapsed: boolean = false;
  @Event onToggle: () => void = () => {};
  @Event onOpenItem: (item: UnifiedInboxItem) => void = () => {};

  @Local private headerHovered: boolean = false;

  private metaLine(): string {
    const parts: string[] = [];
    if (this.backend.length > 0) {
      parts.push(resolveProtocolVisualMeta(this.backend).label);
    }
    if (this.hostName.length > 0) {
      parts.push(this.hostName);
    }
    if (this.subtitle.length > 0) {
      parts.push(this.subtitle);
    }
    return parts.join(' · ');
  }

  build() {
    Column() {
      AppGroupedCard({ cardPadding: 0 }) {
        Column({ space: 0 }) {
        Row({ space: AppSpacing.SM }) {
          PodPilotGlassIcon({
            iconId: this.backend.length > 0 ? resolveProtocolIconId(this.backend) : null,
            symbol: this.backend.length > 0 ? null : $r('sys.symbol.folder_fill'),
            badgeSize: 36,
            glyphSize: AppIconSize.MD,
            variant: this.needsYouCount > 0 ? 'vivid' : 'tinted',
            showGlow: this.needsYouCount > 0,
            preferGlassArt: true
          })

          Column({ space: 2 }) {
            Row({ space: AppSpacing.XS }) {
              Text(this.title)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (this.needsYouCount > 0) {
                AppStatusPill({
                  label: String(this.needsYouCount),
                  tone: 'question',
                  solid: true
                })
              } else if (this.workingCount > 0) {
                AppActivityPill({
                  state: 'working',
                  label: String(this.workingCount),
                  compact: true
                })
              } else {
                Text(String(this.items.length))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                  .borderRadius(AppRadius.PILL)
                  .backgroundColor($r('app.color.orca_accent'))
                  .flexShrink(0)
              }

              if (this.collapsible) {
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .flexShrink(0)
                  .rotate({ angle: this.collapsed ? -90 : 0 })
                  .animation({ duration: AppMotion.DURATION_FAST, curve: AppMotion.FLUID_CURVE })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.metaLine().length > 0) {
              Text(this.metaLine())
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({
          left: AppSpacing.MD,
          right: AppSpacing.MD,
          top: AppSpacing.SM,
          bottom: AppSpacing.SM
        })
        .backgroundColor(
          this.collapsible && this.headerHovered ? $r('app.color.orca_accent') : Color.Transparent
        )
        .stateStyles({
          normal: {
            .backgroundColor(
              this.collapsible && this.headerHovered ? $r('app.color.orca_accent') : Color.Transparent
            )
          },
          pressed: {
            .backgroundColor(this.collapsible ? $r('app.color.orca_pressed') : Color.Transparent)
          }
        })
        .hoverEffect(this.collapsible ? HoverEffect.Highlight : HoverEffect.None)
        .onHover((hovered: boolean) => {
          this.headerHovered = hovered;
        })
        .alignItems(VerticalAlign.Center)
        .accessibilityGroup(this.collapsible)
        .accessibilityText(
          this.collapsible
            ? `${this.title}, ${this.collapsed ? t('home.groups.expand') : t('home.groups.collapse')}`
            : this.title
        )
        .onClick(() => {
          if (!this.collapsible) {
            return;
          }
          this.onToggle();
        })

        if (!this.collapsed) {
          Column({ space: 0 }) {
            Repeat(this.items)
              .each((ri: RepeatItem<UnifiedInboxItem>) => {
                Column() {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: 44 })
                  UnifiedAgentRow({
                    item: ri.item,
                    grouped: true,
                    cardMetaSlots: this.cardMetaSlots,
                    onOpen: () => this.onOpenItem(ri.item)
                  })
                }
                .width('100%')
              })
              .key((item: UnifiedInboxItem) => item.key)
          }
          .width('100%')
          .transition(AppMotion.INLINE_SWAP_TRANSITION)
        }
      }
      .width('100%')
      }
    }
    .width('100%')
    .margin({ bottom: this.bottomSpacing })
  }
}
