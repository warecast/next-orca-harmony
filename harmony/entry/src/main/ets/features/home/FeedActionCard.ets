import { LengthMetrics } from '@kit.ArkUI';
import { sanitizeActivityDetail } from '../../backends/orca/services/activity-ranking';
import {
  CardMetaSlotsConfig,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS
} from '../../application/card-meta-slots';
import { isFeedContextLong } from '../../application/feed-context-text';
import { stripMarkdownPreview } from '../../application/markdown-preview';
import {
  FeedItemModel,
  FEED_BOT_SNOOZE_OPTION_ID
} from '../../backends/orca/services/feed-action-service';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentAvatarIcon } from '../../mobile/agent-icons';
import { resolveAgentCardPlateBg, resolveAgentIconPolicy } from '../../mobile/agent-icon-surface';
import { HomeRow } from '../../mobile/orca-mobile';
import {
  FeedCardActionStrip,
  FeedQuickActionOption
} from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { buildI18nParams } from '../../state/SettingsState';
import { AgentStatusAvatar, AgentStatusRingWrapper } from '../../ui/AgentStatusAvatar';
import { AppInlineBanner, AppLoadingBanner } from '../../ui/AppFormRows';
import { AppIcons } from '../../ui/AppIcons';
import {
  normalizeAppLiveState,
  AppLiveState
} from '../../ui/AppStatusIndicator';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { CardMetaSlotRow } from '../../ui/CardMetaSlotRow';
import { resolveProtocolIconId } from '../../ui/icons/AppIconRegistry';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { BotAvatarView } from '../bots/BotAvatarView';
import { appAccent } from '../../ui/AppAccentTheme';

export const FEED_SUBMIT_MULTI_OPTION_ID: string = '__submit_multi__';
export const FEED_CUSTOM_REPLY_OPTION_ID: string = '__custom_reply__';
export { stripMarkdownPreview } from '../../application/markdown-preview';

const EMPTY_HOME_ROW: HomeRow = {
  title: '',
  detail: '',
  workspace: '',
  pane: ''
};

const EMPTY_FEED_ITEM: FeedItemModel = {
  id: '',
  sourceKind: 'agent',
  category: 'running',
  hostId: '',
  hostName: '',
  title: '',
  subtitle: '',
  detail: '',
  state: '',
  stateWord: '',
  age: '',
  activityAt: 0,
  needsYou: 0,
  unread: false,
  offline: false,
  paused: false,
  workspace: '',
  pane: '',
  botId: '',
  botSession: '',
  botAgent: '',
  agentType: '',
  avatarUri: '',
  mascot: '',
  avatarColor: '',
  avatarText: '',
  questionMultiSelect: false,
  row: EMPTY_HOME_ROW,
  actionStrip: null
};

@ComponentV2
export struct FeedActionCard {
  @Param item: FeedItemModel = EMPTY_FEED_ITEM;
  @Param embedded: boolean = false;
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Param metaValues: CardMetaValues | null = null;
  @Event onOpenBody: () => void = () => {};
  @Event onSelectOption: (option: FeedQuickActionOption) => void = () => {};
  @Event onToggleOption: (optionId: string) => void = () => {};
  @Event onOpenCustomReply: (option: FeedQuickActionOption) => void = () => {};
  @Local private hovered: boolean = false;
  @Local private contextExpanded: boolean = false;

  private strip(): FeedCardActionStrip | null {
    return this.item.actionStrip;
  }

  private hasQuickActions(): boolean {
    const s = this.strip();
    if (!s) {
      return false;
    }
    return s.options.length > 0 || s.supportsOtherInput || s.supportsOpenChat || s.busy || s.errorText.length > 0;
  }

  private isNeedsYou(): boolean {
    return this.item.category === 'needs-you';
  }

  private isUnreadCompleted(): boolean {
    return this.item.category === 'unread';
  }

  private isFailedState(): boolean {
    return this.item.state === 'failed' || this.item.state === 'error';
  }

  private showStatusPill(): boolean {
    if (this.isFailedState() || this.item.offline || this.item.paused) {
      return true;
    }
    const s = this.strip();
    if (!s) {
      return false;
    }
    return s.kind === 'agent-approval'
      || s.kind === 'agent-question'
      || s.kind === 'bot-access-request';
  }

  private statusPillState(): AppLiveState {
    if (this.isFailedState()) {
      return 'error';
    }
    if (this.item.offline) {
      return 'offline';
    }
    if (this.item.paused) {
      return 'idle';
    }
    if (this.isNeedsYou()) {
      return 'needs_you';
    }
    return normalizeAppLiveState(this.resolvedDotState());
  }

  private statusPillLabel(): string {
    if (this.isFailedState()) {
      return this.item.stateWord || t('common.status.error');
    }
    if (this.item.offline) {
      return this.item.stateWord || t('common.status.offline');
    }
    if (this.item.paused) {
      return this.item.stateWord || t('common.status.idle');
    }
    const s = this.strip();
    if (s) {
      if (s.kind === 'agent-approval') {
        return t('home.feed.approval');
      }
      if (s.kind === 'agent-question') {
        return t('home.feed.question');
      }
      if (s.kind === 'bot-access-request') {
        return t('home.feed.access');
      }
    }
    if (this.item.stateWord) {
      const lower = this.item.stateWord.trim().toLowerCase();
      if (!(this.isNeedsYou() && (lower === 'waiting' || lower === 'waiting...' || lower === '等待' || lower === '等待中'))) {
        return this.item.stateWord;
      }
    }
    if (this.isNeedsYou()) {
      return t('home.feed.needsYou');
    }
    if (this.isUnreadCompleted()) {
      return t('home.feed.completedUnread');
    }
    return t('home.feed.working');
  }

  private resolvedDotState(): string {
    if (this.item.state === 'failed' || this.item.state === 'error') {
      return this.item.state;
    }
    if (this.isUnreadCompleted()) {
      return 'completed';
    }
    if (this.item.state) {
      return this.item.state;
    }
    return this.isNeedsYou() ? 'waiting' : 'working';
  }

  private visibleDetailText(): string {
    const pillLabel = this.showStatusPill() ? this.statusPillLabel() : '';
    const detail = stripMarkdownPreview(
      sanitizeActivityDetail(
        this.item.detail,
        pillLabel,
        this.item.category === 'running'
      )
    );
    const ctx = this.visibleContextText();
    if (detail && ctx) {
      const collapsedDetail = detail.replace(/\s+/g, ' ').trim();
      const collapsedCtx = ctx.replace(/\s+/g, ' ').trim();
      if (collapsedCtx === collapsedDetail || collapsedCtx.includes(collapsedDetail)) {
        return '';
      }
    }
    return detail;
  }

  private secondaryPromptText(): string {
    const s = this.strip();
    if (!s) {
      return '';
    }
    const p = stripMarkdownPreview(
      sanitizeActivityDetail(
        s.promptText,
        this.showStatusPill() ? this.statusPillLabel() : '',
        this.item.category === 'running'
      )
    );
    const d = this.visibleDetailText();
    if (!p) {
      return '';
    }
    if (!d || (p !== d && !d.includes(p))) {
      return p;
    }
    return '';
  }

  private visibleContextText(): string {
    const raw = (this.strip()?.contextText ?? '').trim();
    if (!raw) {
      return '';
    }
    const prompt = (this.strip()?.promptText ?? '').trim();
    if (prompt) {
      const collapsedRaw = raw.replace(/\s+/g, ' ').trim();
      const collapsedPrompt = prompt.replace(/\s+/g, ' ').trim();
      if (collapsedRaw === collapsedPrompt || collapsedPrompt.includes(collapsedRaw)) {
        return '';
      }
    }
    return raw;
  }

  private isApprovalContext(): boolean {
    return this.strip()?.kind === 'agent-approval';
  }

  private selectedOptionCount(): number {
    const s = this.strip();
    if (!s) {
      return 0;
    }
    let count = 0;
    for (const opt of s.options) {
      if (opt.selected) {
        count++;
      }
    }
    return count;
  }

  private isBusy(): boolean {
    return this.strip()?.busy === true;
  }

  private buildCustomReplyOption(): FeedQuickActionOption {
    return {
      id: FEED_CUSTOM_REPLY_OPTION_ID,
      label: t('home.feed.other'),
      detail: '',
      tone: 'neutral',
      recommended: false,
      selected: false
    };
  }

  private buildSubmitMultiOption(): FeedQuickActionOption {
    return {
      id: FEED_SUBMIT_MULTI_OPTION_ID,
      label: t('home.feed.submit'),
      detail: '',
      tone: 'primary',
      recommended: false,
      selected: false
    };
  }

  private buildOpenChatOption(): FeedQuickActionOption {
    return {
      id: 'open-chat',
      label: this.item.sourceKind === 'agent'
        ? t('home.harmony.viewChat')
        : t('home.harmony.openChat'),
      detail: '',
      tone: 'primary',
      recommended: false,
      selected: false
    };
  }

  private isPrimaryOption(opt: FeedQuickActionOption): boolean {
    return (this.item.questionMultiSelect && opt.selected) || opt.tone === 'primary';
  }

  private optionPillBg(opt: FeedQuickActionOption): ResourceColor {
    if (this.isPrimaryOption(opt)) {
      return appAccent.primaryBg;
    }
    return $r('app.color.orca_button_secondary_bg');
  }

  private optionPillTextColor(opt: FeedQuickActionOption): ResourceColor {
    if (this.isPrimaryOption(opt)) {
      return $r('app.color.orca_button_primary_fg');
    }
    if (opt.tone === 'danger') {
      return $r('app.color.orca_destructive');
    }
    return $r('app.color.orca_button_secondary_fg');
  }

  private optionBorderColor(opt: FeedQuickActionOption): ResourceColor {
    if (this.item.questionMultiSelect && opt.selected) {
      return appAccent.accent;
    }
    if (opt.tone === 'danger') {
      return $r('app.color.orca_destructive');
    }
    if (opt.recommended || opt.tone === 'recommended') {
      return appAccent.accent;
    }
    return appAccent.cardBorder;
  }

  private accessibilitySummary(): string {
    const parts: string[] = [this.item.title, this.statusPillLabel()];
    if (this.item.subtitle) {
      parts.push(this.item.subtitle);
    }
    const detail = this.visibleDetailText();
    if (detail) {
      parts.push(detail);
    }
    if (this.item.age) {
      parts.push(this.item.age);
    }
    return parts.join(', ');
  }

  private shouldShowBotOpenChat(s: FeedCardActionStrip): boolean {
    return s.kind === 'bot-item-options'
      && s.options.some((o: FeedQuickActionOption) => o.id === FEED_BOT_SNOOZE_OPTION_ID)
      && s.supportsOpenChat;
  }

  private hasExtraTrailingControls(s: FeedCardActionStrip): boolean {
    return s.supportsOtherInput
      || (this.item.questionMultiSelect && (s.kind === 'agent-question' || s.kind === 'bot-item-options'))
      || this.shouldShowBotOpenChat(s);
  }

  private detailedOptions(s: FeedCardActionStrip): FeedQuickActionOption[] {
    return s.options.filter((o: FeedQuickActionOption) => o.detail.trim().length > 0);
  }

  private compactOptions(s: FeedCardActionStrip): FeedQuickActionOption[] {
    return s.options.filter((o: FeedQuickActionOption) => o.detail.trim().length === 0);
  }

  private resolvedMetaValues(): CardMetaValues {
    const base = this.metaValues;
    return {
      host: base?.host ?? this.item.hostName,
      cwd: base?.cwd ?? this.item.subtitle,
      statusLabel: base?.statusLabel ?? this.statusPillLabel(),
      statusState: base?.statusState ?? this.statusPillState(),
      statusSolid: base?.statusSolid ?? (this.isNeedsYou() || this.isFailedState()),
      worktree: base?.worktree ?? '',
      diffCount: base?.diffCount,
      pr: base?.pr ?? '',
      workspace: base?.workspace,
      repo: base?.repo,
      directory: base?.directory,
      path: base?.path ?? base?.cwd ?? this.item.subtitle,
      tab: base?.tab,
      pane: base?.pane,
      agent: base?.agent ?? this.item.agentType,
      terminalTitle: base?.terminalTitle ?? this.item.title,
      backend: base?.backend ?? 'Orca',
      preset: base?.preset,
      additions: base?.additions,
      deletions: base?.deletions,
      tags: base?.tags,
      avatarShowsAgentIcon: base?.avatarShowsAgentIcon ?? (!this.isBotItem() && !!this.item.agentType)
    };
  }

  private isBotItem(): boolean {
    return (
      this.item.sourceKind === 'bot' ||
      this.item.sourceKind === 'bot-access' ||
      this.item.botId.length > 0 ||
      this.item.mascot.length > 0 ||
      this.item.avatarUri.length > 0
    );
  }

  private resolvedAvatarState(): string {
    if (this.item.offline) {
      return 'offline';
    }
    if (this.item.paused) {
      return 'idle';
    }
    if (this.isFailedState()) {
      return 'error';
    }
    if (this.isNeedsYou()) {
      return 'needs_you';
    }
    return this.resolvedDotState();
  }

  @Builder
  private botAvatarInner() {
    BotAvatarView({
      avatarUri: this.item.avatarUri || this.item.row.avatarUri || '',
      hostId: this.item.row.hostId || this.item.hostId || '',
      executionHostId: this.item.row.executionHostId ?? '',
      uploadBotId: this.item.row.uploadBotId ?? '',
      avatarVersion: this.item.row.avatarVersion ?? '',
      mascot: this.item.mascot || this.item.row.mascot || '',
      avatarColor: this.item.avatarColor || this.item.row.avatarColor || '',
      avatarText: this.item.avatarText || this.item.row.avatarText || '',
      avatarSize: 34
    })
  }

  @Builder
  private leadingAvatar() {
    if (this.isBotItem()) {
      AgentStatusRingWrapper({
        state: this.resolvedAvatarState(),
        avatarSize: 34,
        cutoutColor: appAccent.cardBg,
        dimmed: this.item.offline || this.item.paused
      }) {
        this.botAvatarInner()
      }
    } else {
      AgentStatusAvatar({
        state: this.resolvedAvatarState(),
        agentIcon: this.item.agentType ? resolveAgentAvatarIcon(this.item.agentType) : undefined,
        tintAgentIcon: false,
        agentSurfaceBg: this.item.agentType
          ? (resolveAgentIconPolicy(this.item.agentType) === 'trial'
            ? appAccent.cardBg
            : (resolveAgentCardPlateBg(this.item.agentType, appAccent.isDark) || null))
          : null,
        fallbackIconId: 'agent_working',
        allowFallbackGlass: !(this.item.agentType && this.item.agentType.trim().length > 0),
        avatarSize: 34,
        cutoutColor: appAccent.cardBg,
        dimmed: this.item.offline
      })
    }
  }

  @Builder
  private recommendedBadge(inverted: boolean = false) {
    Text(t('home.feed.recommended'))
      .fontSize($r('app.float.orca_badge_size'))
      .lineHeight($r('app.float.orca_badge_line'))
      .fontWeight(FontWeight.Medium)
      .fontColor(inverted ? $r('app.color.orca_button_primary_fg') : appAccent.accent)
      .backgroundColor(inverted ? $r('app.color.orca_translucent_fill') : appAccent.cardBg)
      .borderRadius(AppRadius.PILL)
      .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
      .maxLines(1)
      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  private optionCapsuleContent(opt: FeedQuickActionOption) {
    Row({ space: AppSpacing.XSM }) {
      if (this.item.questionMultiSelect && opt.selected) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(AppIconSize.SM)
          .fontColor([$r('app.color.orca_button_primary_fg')])
      }
      Text(opt.label)
        .fontSize($r('app.float.orca_buttoncompact_size'))
        .lineHeight($r('app.float.orca_buttoncompact_line'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.optionPillTextColor(opt))
        .flexShrink(1)
        .constraintSize({ minWidth: 0 })
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      if (opt.recommended) {
        this.recommendedBadge(this.isPrimaryOption(opt))
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private optionCapsuleButton(opt: FeedQuickActionOption) {
    Button({ type: ButtonType.Capsule }) {
      this.optionCapsuleContent(opt)
    }
    .constraintSize({ minHeight: AppTouch.COMPACT_CHIP, maxWidth: '100%' })
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor(this.optionPillBg(opt))
    .border(this.isPrimaryOption(opt)
      ? { width: 0 }
      : { width: 0.6, color: this.optionBorderColor(opt) })
    .enabled(!this.isBusy())
    .opacity(this.isBusy() ? 0.6 : 1)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .backgroundColor(this.optionPillBg(opt))
        .opacity(this.isBusy() ? 0.6 : 1)
      },
      pressed: {
        .backgroundColor(this.isPrimaryOption(opt)
          ? appAccent.primaryBg
          : $r('app.color.orca_pressed'))
        .opacity(this.isBusy() ? 0.6 : (this.isPrimaryOption(opt) ? 0.88 : 1))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      systemKits.haptics.impact('selection');
      if (opt.id === 'open-chat') {
        this.onOpenBody();
        return;
      }
      if (this.item.questionMultiSelect) {
        this.onToggleOption(opt.id);
      } else {
        this.onSelectOption(opt);
      }
    })
  }

  @Builder
  private optionDetailedPill(opt: FeedQuickActionOption) {
    Row({ space: AppSpacing.MD }) {
      if (this.item.questionMultiSelect) {
        Stack({ alignContent: Alignment.Center }) {
          if (opt.selected) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(AppIconSize.XS)
              .fontColor([$r('app.color.orca_button_primary_fg')])
          }
        }
        .width(20)
        .height(20)
        .borderRadius(AppRadius.TILE)
        .backgroundColor(opt.selected ? appAccent.primaryBg : appAccent.cardBg)
        .border({
          width: opt.selected ? 0 : 1,
          color: appAccent.cardBorder
        })
      }

      Column({ space: AppSpacing.XXS }) {
        Row({ space: AppSpacing.XSM }) {
          Text(opt.label)
            .fontSize($r('app.float.orca_buttoncompact_size'))
            .lineHeight($r('app.float.orca_buttoncompact_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_button_secondary_fg'))
            .layoutWeight(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          if (opt.recommended) {
            this.recommendedBadge(false)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (opt.detail.trim().length > 0) {
          Text(opt.detail)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.item.questionMultiSelect) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: AppTouch.ICON_BUTTON })
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .borderRadius(AppRadius.CONTROL)
    .backgroundColor($r('app.color.orca_button_secondary_bg'))
    .border({
      width: (opt.selected || opt.recommended) ? 1 : 0.5,
      color: (opt.selected || opt.recommended) ? appAccent.accent : appAccent.cardBorder
    })
    .enabled(!this.isBusy())
    .opacity(this.isBusy() ? 0.6 : 1)
    .stateStyles({
      normal: {
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      systemKits.haptics.impact('selection');
      if (opt.id === 'open-chat') {
        this.onOpenBody();
        return;
      }
      if (this.item.questionMultiSelect) {
        this.onToggleOption(opt.id);
      } else {
        this.onSelectOption(opt);
      }
    })
  }

  @Builder
  private otherReplyPill() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: AppSpacing.XSM }) {
        SymbolGlyph($r('sys.symbol.square_and_pencil'))
          .fontSize(AppIconSize.SM)
          .fontColor([$r('app.color.orca_button_secondary_fg')])
        Text(t('home.feed.other'))
          .fontSize($r('app.float.orca_buttoncompact_size'))
          .lineHeight($r('app.float.orca_buttoncompact_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_button_secondary_fg'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(VerticalAlign.Center)
    }
    .constraintSize({ minHeight: AppTouch.COMPACT_CHIP, maxWidth: '100%' })
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor($r('app.color.orca_button_secondary_bg'))
    .border({ width: 0.6, color: appAccent.cardBorder })
    .enabled(!this.isBusy())
    .opacity(this.isBusy() ? 0.6 : 1)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpenCustomReply(this.buildCustomReplyOption());
    })
  }

  @Builder
  private multiSubmitPill() {
    Button({ type: ButtonType.Capsule }) {
      Text(
        this.selectedOptionCount() > 0
          ? t('home.feed.submitCount', buildI18nParams('count', this.selectedOptionCount()))
          : t('home.feed.submit')
      )
        .fontSize($r('app.float.orca_buttoncompact_size'))
        .lineHeight($r('app.float.orca_buttoncompact_line'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_button_primary_fg'))
        .maxLines(1)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .constraintSize({ minHeight: AppTouch.COMPACT_CHIP, maxWidth: '100%' })
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor(appAccent.primaryBg)
    .enabled(!this.isBusy() && this.selectedOptionCount() > 0)
    .opacity((this.isBusy() || this.selectedOptionCount() === 0) ? 0.5 : 1)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .opacity((this.isBusy() || this.selectedOptionCount() === 0) ? 0.5 : 1)
      },
      pressed: {
        .opacity((this.isBusy() || this.selectedOptionCount() === 0) ? 0.5 : 0.88)
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      systemKits.haptics.impact('medium');
      this.onSelectOption(this.buildSubmitMultiOption());
    })
  }

  @Builder
  private quickActionPills(s: FeedCardActionStrip | null) {
    if (s !== null) {
      Column({ space: AppSpacing.SM }) {
        if (s.busy) {
          AppLoadingBanner({
            message: t('home.feed.sending'),
            compact: true,
            inline: true
          })
        }

        if (s.errorText.trim().length > 0) {
          AppInlineBanner({
            message: s.errorText,
            tone: 'error',
            cardRadius: AppRadius.SURFACE
          })
        }

        if (s.kind === 'running-controls' && s.options.length === 0 && s.supportsOpenChat) {
          Row() {
            this.optionCapsuleButton(this.buildOpenChatOption())
          }
          .width('100%')
        } else {
          if (this.detailedOptions(s).length > 0) {
            Column({ space: AppSpacing.SM }) {
              ForEach(this.detailedOptions(s), (opt: FeedQuickActionOption, idx: number) => {
                this.optionDetailedPill(opt)
              }, (opt: FeedQuickActionOption, idx: number) => `detail-opt:${idx}:${opt.id}:${opt.selected ? 1 : 0}:${opt.recommended ? 1 : 0}`)
            }
            .width('100%')
          }

          if (this.compactOptions(s).length > 0 || this.hasExtraTrailingControls(s)) {
            Flex({
              wrap: FlexWrap.Wrap,
              space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) }
            }) {
              ForEach(this.compactOptions(s), (opt: FeedQuickActionOption, idx: number) => {
                this.optionCapsuleButton(opt)
              }, (opt: FeedQuickActionOption, idx: number) => `strip-opt:${idx}:${opt.id}:${opt.selected ? 1 : 0}:${opt.recommended ? 1 : 0}`)

              if (s.supportsOtherInput) {
                this.otherReplyPill()
              }
              if (this.item.questionMultiSelect && (s.kind === 'agent-question' || s.kind === 'bot-item-options')) {
                this.multiSubmitPill()
              }
              if (this.shouldShowBotOpenChat(s)) {
                this.optionCapsuleButton(this.buildOpenChatOption())
              }
            }
            .width('100%')
          }
        }
      }
      .width('100%')
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XXS, bottom: AppSpacing.MD })
      .onClick(() => {
        // Isolated handler: keep quick-action whitespace taps from triggering onOpenBody
      })
    }
  }

  build() {
    Column() {
      // Message Body Area - tapping opens/inspects item
      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.MD }) {
          this.leadingAvatar()

          Column({ space: AppSpacing.XS }) {
            Row({ space: AppSpacing.SM }) {
              Text(this.item.title)
                .layoutWeight(1)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .lineHeight($r('app.float.orca_rowtitle_line'))
                .fontWeight((this.item.unread || this.isNeedsYou()) ? FontWeight.Bold : FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (this.item.age) {
                Text(this.item.age)
                  .fontSize($r('app.float.orca_meta_size'))
                  .lineHeight($r('app.float.orca_meta_line'))
                  .fontColor($r('app.color.orca_text_tertiary'))
                  .maxLines(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: AppSpacing.XS }) {
              PodPilotIcon({
                iconId: resolveProtocolIconId('orca'),
                iconSize: 13,
                iconColor: $r('app.color.orca_muted')
              })
                .margin({ top: 2 })
                .flexShrink(0)
                .accessibilityLevel('no')

              Column() {
                CardMetaSlotRow({
                  config: this.cardMetaSlots,
                  values: this.resolvedMetaValues(),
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

        if (this.visibleDetailText().length > 0) {
          Text(this.visibleDetailText())
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: AppSpacing.XXS })
            .width('100%')
        }

        if (this.secondaryPromptText().length > 0) {
          Text(this.secondaryPromptText())
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: this.visibleDetailText().length > 0 ? AppSpacing.XS : AppSpacing.XXS })
            .width('100%')
        }
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: (this.hasQuickActions() || this.visibleContextText().length > 0) ? AppSpacing.SM : AppSpacing.MD
      })
      .alignItems(HorizontalAlign.Start)
      .stateStyles({
        normal: {
          .backgroundColor(this.hovered ? $r('app.color.orca_accent') : (this.embedded ? Color.Transparent : appAccent.cardBg))
        },
        pressed: {
          .backgroundColor($r('app.color.orca_pressed'))
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .onHover((isHover: boolean) => {
        this.hovered = isHover;
      })
      .accessibilityGroup(true)
      .accessibilityText(this.accessibilitySummary())
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.onOpenBody();
      })

      if (this.visibleContextText().length > 0) {
        Column({ space: AppSpacing.XS }) {
          if (this.isApprovalContext()) {
            Text(this.visibleContextText())
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontSize($r('app.float.orca_codedense_size'))
              .lineHeight($r('app.float.orca_codedense_line'))
              .fontColor($r('app.color.orca_answer_card_text_secondary'))
              .maxLines(this.contextExpanded ? 200 : 4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
          } else {
            Text(this.visibleContextText())
              .fontSize($r('app.float.orca_footnote_size'))
              .lineHeight($r('app.float.orca_footnote_line'))
              .fontColor($r('app.color.orca_answer_card_text_secondary'))
              .maxLines(this.contextExpanded ? 200 : 4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
          }

          if (isFeedContextLong(this.visibleContextText())) {
            Row({ space: AppSpacing.XXS }) {
              Text(
                this.contextExpanded
                  ? t('home.feed.collapseContext')
                  : t('home.feed.expandContext')
              )
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontWeight(FontWeight.Medium)
                .fontColor(appAccent.accent)
              SymbolGlyph(this.contextExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(AppIconSize.XS)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([appAccent.accent])
            }
            .padding({ top: AppSpacing.XXS, bottom: AppSpacing.XXS })
            .responseRegion({ x: -8, y: -10, width: '120%', height: AppTouch.ICON_BUTTON })
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.contextExpanded = !this.contextExpanded;
            })
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .margin({
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          bottom: this.hasQuickActions() ? AppSpacing.SM : AppSpacing.MD
        })
        .backgroundColor($r('app.color.orca_answer_card_inset'))
        .borderRadius(AppRadius.CONTROL)
        .alignItems(HorizontalAlign.Start)
      }

      // Seamless quick-action pills inside the same continuous rounded card
      if (this.hasQuickActions() && this.item.actionStrip !== null) {
        this.quickActionPills(this.item.actionStrip)
      }
    }
    .width('100%')
    .backgroundColor(this.embedded ? Color.Transparent : appAccent.cardBg)
    .borderRadius(this.embedded ? 0 : $r('app.float.orca_radius_card'))
    .border(this.embedded ? { width: 0 } : { width: 0.5, color: appAccent.cardBorder })
    .clip(!this.embedded)
  }
}
