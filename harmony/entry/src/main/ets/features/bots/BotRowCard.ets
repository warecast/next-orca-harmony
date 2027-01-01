import { sanitizeActivityDetail } from '../../backends/orca/services/activity-ranking';
import {
  CardMetaSlotsConfig,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS
} from '../../application/card-meta-slots';
import { formatBotCountBadge } from '../../backends/orca/services/bot-management-service';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AgentStatusRingWrapper } from '../../ui/AgentStatusAvatar';
import { AppStatusPill } from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  responsiveRowTitleLine,
  responsiveRowTitleSize,
  responsiveSecondaryLine,
  responsiveSecondarySize
} from '../../ui/AppTheme';
import { CardMetaSlotRow } from '../../ui/CardMetaSlotRow';
import { BotAvatarView } from './BotAvatarView';
import { appAccent } from '../../ui/AppAccentTheme';

const EMPTY_BOT_ROW: HomeRow = {
  title: '',
  detail: '',
  workspace: '',
  pane: ''
};

@ComponentV2
export struct BotRowCard {
  @Param row: HomeRow = EMPTY_BOT_ROW;
  @Param showComputerSubtitle: boolean = false;
  @Param computerSubtitleOverride: string = '';
  @Param first: boolean = false;
  @Param last: boolean = false;
  @Param embedded: boolean = false;
  @Param dimmed: boolean = false;
  @Param useHostOffline: boolean = false;
  @Param hostOffline: boolean = false;
  @Param isSelected: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';
  @Param expandable: boolean = false;
  @Param expanded: boolean = false;
  @Param expandLoading: boolean = false;
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Param metaValues: CardMetaValues | null = null;
  @Event onSelect: () => void = () => {};
  @Event onToggleExpand: () => void = () => {};
  @Local private hovered: boolean = false;

  private isRowOffline(): boolean {
    return this.useHostOffline ? this.hostOffline : (this.dimmed || this.row.offline === true);
  }

  private isRowDimmed(): boolean {
    return this.isRowOffline() || this.row.paused === true;
  }

  private resolvedDotState(): string {
    const raw = this.row.dot || this.row.state || '';
    if (!raw || raw === 'active' || raw === 'done' || raw === 'idle' || raw === 'inactive') {
      return '';
    }
    return raw;
  }

  private isActiveRunning(): boolean {
    if (this.isRowOffline() || this.row.paused) {
      return false;
    }
    const raw = (this.row.state || this.row.dot || '').toLowerCase();
    return raw === 'working' || raw === 'monitoring' || raw === 'running';
  }

  private computerSubtitle(): string {
    if (!this.showComputerSubtitle) {
      return '';
    }
    return this.computerSubtitleOverride || this.row.desktopName || this.row.place || '';
  }

  private resolvedBotAgent(): string {
    return (this.row.botAgent || this.row.agentType || '').trim();
  }

  private metadataLine(): string {
    const parts: string[] = [];
    const agent = this.resolvedBotAgent();
    if (agent) {
      parts.push(agent);
    }
    const hostLabel = this.computerSubtitle();
    if (hostLabel) {
      parts.push(hostLabel);
    }
    return parts.join(' · ');
  }

  private visibleStateWord(): string {
    const word = (this.row.stateWord || '').trim();
    if (!word) {
      return '';
    }
    if (!this.isRowOffline() &&
      (word === 'Offline' || word === t('bots.harmony.row.offline'))) {
      return '';
    }
    const lower = word.toLowerCase();
    if (!this.isRowOffline() && (lower === 'waiting' || lower === 'waiting...' || lower === '等待' || lower === '等待中')) {
      return '';
    }
    return word;
  }

  private isIdleFallback(): boolean {
    return !this.isActiveRunning() &&
      !(this.row.detail && this.row.detail.trim().length > 0) &&
      !this.row.paused &&
      !this.isRowOffline() &&
      this.visibleStateWord().length === 0;
  }

  private previewText(): string {
    const rowOffline = this.isRowOffline();
    const pausedPillShown = this.row.paused === true && !((this.row.needsYou ?? 0) > 0 && !rowOffline);
    const runningPillShown = this.isActiveRunning() && (this.row.needsYou ?? 0) <= 0;
    const pillLabel = runningPillShown ? (this.row.stateWord || t('common.status.working')) : '';
    const detail = sanitizeActivityDetail(this.row.detail, pillLabel, runningPillShown);
    if (detail.length > 0) {
      if (pausedPillShown) {
        const lower = detail.trim().toLowerCase();
        if (lower === 'paused' || lower === t('bots.harmony.row.paused').trim().toLowerCase()) {
          return '';
        }
      }
      return detail;
    }
    if (this.row.paused) {
      return pausedPillShown ? '' : t('bots.harmony.row.paused');
    }
    if (rowOffline) {
      return t('bots.harmony.row.offline');
    }
    if (runningPillShown) {
      return '';
    }
    const stateWord = this.visibleStateWord();
    if (stateWord.length > 0) {
      return stateWord;
    }
    return t('common.status.idle');
  }

  private combinedAccessibilityText(): string {
    const rowOffline = this.isRowOffline();
    const parts: string[] = [];
    if (this.row.title) {
      parts.push(this.row.title);
    }
    const meta = this.metadataLine();
    if (meta) {
      parts.push(meta);
    }
    if (this.row.paused) {
      parts.push(t('bots.harmony.row.paused'));
    } else if (rowOffline) {
      parts.push(t('bots.harmony.row.offline'));
    }
    if ((this.row.needsYou ?? 0) > 0 && !rowOffline) {
      const p: I18nParams = {};
      p['count'] = this.row.needsYou ?? 0;
      parts.push(t('bots.harmony.row.needsYouCount', p));
    }
    if (this.row.unread) {
      parts.push(t('bots.harmony.row.unread'));
    }
    const preview = this.previewText();
    if (preview) {
      parts.push(preview);
    }
    if (this.row.age) {
      parts.push(this.row.age);
    }
    return parts.join(', ');
  }

  private resolvedAvatarState(): string {
    if (this.isRowOffline()) {
      return 'offline';
    }
    if (this.row.paused) {
      return 'idle';
    }
    if ((this.row.needsYou ?? 0) > 0) {
      return 'needs_you';
    }
    const raw = (this.row.state || this.row.dot || '').toLowerCase();
    if (raw === 'failed' || raw === 'error') {
      return 'error';
    }
    if (raw === 'working' || raw === 'monitoring' || raw === 'running') {
      return raw;
    }
    if (raw === 'done' || raw === 'completed' || raw === 'active') {
      return 'completed';
    }
    return 'idle';
  }

  private resolvedStatusLabel(): string {
    if (this.isRowOffline()) {
      return t('bots.harmony.row.offline');
    }
    if (this.row.paused) {
      return t('bots.harmony.row.paused');
    }
    if ((this.row.needsYou ?? 0) > 0) {
      return `${t('common.status.needsYou')} ${formatBotCountBadge(this.row.needsYou ?? 0)}`;
    }
    if (this.isActiveRunning()) {
      return this.row.stateWord || t('common.status.working');
    }
    const word = this.visibleStateWord();
    if (word.length > 0) {
      return word;
    }
    const state = this.resolvedAvatarState();
    if (state === 'completed') {
      return t('common.status.done');
    }
    if (state === 'error') {
      return t('common.status.error');
    }
    return '';
  }

  private resolvedMetaValues(): CardMetaValues {
    const base = this.metaValues;
    return {
      host: base?.host ?? (this.computerSubtitleOverride || this.row.desktopName || ''),
      cwd: base?.cwd ?? (this.row.place || this.resolvedBotAgent()),
      statusLabel: base?.statusLabel ?? this.resolvedStatusLabel(),
      statusState: base?.statusState ?? this.resolvedAvatarState(),
      statusSolid: base?.statusSolid ?? ((this.row.needsYou ?? 0) > 0 || this.resolvedAvatarState() === 'error'),
      worktree: base?.worktree ?? '',
      diffCount: base?.diffCount,
      pr: base?.pr ?? '',
      workspace: base?.workspace,
      repo: base?.repo,
      directory: base?.directory,
      path: base?.path,
      tab: base?.tab,
      pane: base?.pane,
      agent: base?.agent ?? this.resolvedBotAgent(),
      terminalTitle: base?.terminalTitle ?? this.row.title,
      backend: base?.backend ?? 'Orca',
      preset: base?.preset,
      additions: base?.additions,
      deletions: base?.deletions,
      tags: base?.tags,
      avatarShowsAgentIcon: base?.avatarShowsAgentIcon ?? false
    };
  }

  @Builder
  private botAvatarInner() {
    BotAvatarView({
      avatarUri: this.row.avatarUri ?? '',
      hostId: this.row.hostId ?? '',
      executionHostId: this.row.executionHostId ?? '',
      uploadBotId: this.row.uploadBotId ?? '',
      avatarVersion: this.row.avatarVersion ?? '',
      mascot: this.row.mascot ?? '',
      avatarColor: this.row.avatarColor ?? '',
      avatarText: this.row.avatarText ?? '',
      avatarSize: 32
    })
  }

  build() {
    Column({ space: AppSpacing.XS }) {
      Row({ space: AppSpacing.MD }) {
        AgentStatusRingWrapper({
          state: this.resolvedAvatarState(),
          avatarSize: 32,
          cutoutColor: appAccent.cardBg,
          dimmed: this.isRowDimmed()
        }) {
          this.botAvatarInner()
        }

        Column({ space: 3 }) {
          Row({ space: AppSpacing.XSM }) {
            if (this.row.unread && !this.isRowDimmed()) {
              Row()
                .width(7)
                .height(7)
                .borderRadius(99)
                .backgroundColor(appAccent.accent)
            }

            Text(this.row.title)
              .layoutWeight(1)
              .fontSize(responsiveRowTitleSize(this.breakpoint))
              .lineHeight(responsiveRowTitleLine(this.breakpoint))
              .fontWeight(this.row.unread ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.isRowDimmed() ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
              .opacity(this.isRowDimmed() ? 0.78 : 1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (this.row.age && this.row.age.length > 0) {
              Text(this.row.age)
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_text_tertiary'))
                .maxLines(1)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .opacity(this.isRowDimmed() ? 0.7 : 1)
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 22 })
          .alignItems(VerticalAlign.Center)

          CardMetaSlotRow({
            config: this.cardMetaSlots,
            values: this.resolvedMetaValues(),
            compact: true
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.expandable) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.expandLoading) {
              LoadingProgress()
                .width(AppIconSize.SM)
                .height(AppIconSize.SM)
                .color($r('app.color.orca_muted'))
            } else {
              SymbolGlyph(this.expanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
                .fontSize(AppIconSize.SM)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([$r('app.color.orca_muted')])
            }
          }
          .width(28)
          .height(28)
          .borderRadius(AppRadius.PILL)
          .backgroundColor(this.expanded ? $r('app.color.orca_accent') : Color.Transparent)
          .responseRegion({ x: -8, y: -8, width: 44, height: 44 })
          .accessibilityText(this.expanded ? t('bots.harmony.row.collapseChats') : t('bots.harmony.row.expandChats'))
          .onClick(() => {
            systemKits.haptics.impact('selection');
            this.onToggleExpand();
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.previewText().length > 0) {
        Text(this.previewText())
          .width('100%')
          .fontSize(responsiveSecondarySize(this.breakpoint))
          .lineHeight(responsiveSecondaryLine(this.breakpoint))
          .fontColor(
            this.row.asking && !this.isRowDimmed()
              ? $r('app.color.orca_question_text')
              : (this.row.unread && !this.isRowDimmed()
                ? $r('app.color.orca_foreground')
                : (this.isIdleFallback()
                  ? $r('app.color.orca_text_tertiary')
                  : $r('app.color.orca_muted')))
          )
          .fontWeight(
            (this.row.asking || this.row.unread) && !this.isRowDimmed()
              ? FontWeight.Medium
              : FontWeight.Normal
          )
          .opacity(this.isRowDimmed() ? 0.7 : 1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.breakpoint === 'sm' ? 56 : 62 })
    .padding({
      left: this.breakpoint === 'sm' ? AppSpacing.MD : AppSpacing.LG,
      right: this.breakpoint === 'sm' ? AppSpacing.MD : AppSpacing.LG,
      top: this.breakpoint === 'sm' ? AppSpacing.SM : 10,
      bottom: this.breakpoint === 'sm' ? AppSpacing.SM : 10
    })
    .backgroundColor(
      this.isSelected
        ? appAccent.selectedBg
        : (this.hovered ? $r('app.color.orca_accent') : (this.embedded ? Color.Transparent : appAccent.cardBg))
    )
    .borderRadius(this.embedded ? 0 : {
      topLeft: this.first ? AppRadius.CARD : 0,
      topRight: this.first ? AppRadius.CARD : 0,
      bottomLeft: this.last ? AppRadius.CARD : 0,
      bottomRight: this.last ? AppRadius.CARD : 0
    })
    .alignItems(HorizontalAlign.Start)
    .stateStyles({
      normal: {
        .backgroundColor(
          this.isSelected
            ? appAccent.selectedBg
            : (this.hovered ? $r('app.color.orca_accent') : (this.embedded ? Color.Transparent : appAccent.cardBg))
        )
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((isHover: boolean) => {
      this.hovered = isHover;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.combinedAccessibilityText())
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onSelect();
    })
  }
}
