import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import {
  BotGroupMessageImageRecord,
  BotGroupMessageRecord,
  BotGroupRecord,
  BotGroupRemoteAskRecord,
  BotGroupThreadRecord,
  BotGroupTurnRecord,
  collectGroupMemberNames,
  extractGroupMentionCandidates,
  insertGroupMention,
  isTurnActive
} from '../../backends/orca/services/bot-group-service';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PickedAttachment } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppIconButton,
  AppPrimaryButton,
  AppSecondaryButton,
  AppSkeletonCard,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import {
  horizontalInset,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  contentMaxWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { BotAvatarView } from './BotAvatarView';
import { MarkdownMessageView } from '../markdown/MarkdownMessageView';
import { BotGroupSettingsSheet } from './BotGroupSettingsSheet';
import { appAccent } from '../../ui/AppAccentTheme';

function trailingMentionQuery(draft: string): string {
  const match = /(?:^|\s)@([^\s@]*)$/.exec(draft);
  return match ? match[1] : '';
}

function hasTrailingAtToken(draft: string): boolean {
  return /(?:^|\s)@[^\s@]*$/.test(draft);
}

const EMPTY_GROUP_TURN: BotGroupTurnRecord = {
  operationId: '',
  botId: '',
  botName: '',
  avatar: '',
  avatarColor: '',
  agent: '',
  sessionId: '',
  error: '',
  revoked: false,
  answer: '',
  liveRunning: false
};

const EMPTY_GROUP_ASK: BotGroupRemoteAskRecord = {
  requestId: '',
  botId: '',
  name: '',
  computer: '',
  state: 'unknown',
  error: '',
  stopped: false,
  answerText: ''
};

const EMPTY_GROUP_MESSAGE: BotGroupMessageRecord = {
  id: '',
  groupId: '',
  threadId: '',
  sequence: 0,
  authorKind: 'owner',
  authorId: '',
  authorName: '',
  text: '',
  images: [],
  createdAt: 0,
  turns: [],
  remoteAsks: []
};

function groupImagesAttachedLabel(images: BotGroupMessageImageRecord[]): string {
  const p: I18nParams = {};
  p['count'] = images.length;
  const prefix = t(
    images.length === 1 ? 'bots.groups.imagesAttached_one' : 'bots.groups.imagesAttached_other',
    p
  );
  const names = images.map((img: BotGroupMessageImageRecord) => img.name).join(', ');
  return names ? `${prefix}: ${names}` : prefix;
}

// Isolate each bot turn so streaming replies never rebuild sibling turn cards or markdown views.
@ComponentV2
struct BotGroupTurnCard {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param hostId: string = '';
  @Param executionHostId: string = '';
  @Param isDark: boolean = false;
  @Param turn: BotGroupTurnRecord = EMPTY_GROUP_TURN;

  private turnDisplayName(): string {
    if (this.turn.botName) {
      return this.turn.botName;
    }
    const names = this.store.botGroupStore.botNamesByIdForHost(this.hostId);
    return names.get(this.turn.botId) || this.turn.botId;
  }

  private turnMarkdownText(): string {
    if (this.turn.reply && this.turn.reply.length > 0) {
      return this.turn.reply;
    }
    return this.turn.answer;
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        BotAvatarView({
          avatarUri: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.avatarUri ?? '',
          hostId: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.hostId || this.hostId,
          executionHostId: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.executionHostId ?? '',
          uploadBotId: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.uploadBotId ?? '',
          avatarVersion: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.avatarVersion ?? '',
          mascot: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.mascot ?? this.turn.avatar,
          avatarColor: this.store.botGroupStore.findBotRow(this.hostId, this.turn.botId)?.avatarColor ?? this.turn.avatarColor,
          avatarText: this.turnDisplayName().slice(0, 1),
          avatarSize: 24
        })

        Text(this.turnDisplayName())
          .fontSize($r('app.float.orca_chatauthor_size'))
          .lineHeight($r('app.float.orca_chatauthor_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.turn.revoked) {
          AppStatusPill({
            label: t('bots.groups.revoked'),
            tone: 'muted'
          })
        } else if (this.turn.error) {
          AppStatusPill({
            label: t('common.errorDetailsTitle'),
            tone: 'destructive'
          })
        } else if (isTurnActive(this.turn)) {
          AppStatusPill({
            label: t('bots.groups.running'),
            tone: 'working'
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.turn.error) {
        Text(this.turn.error)
          .width('100%')
          .fontSize($r('app.float.orca_body_size'))
          .lineHeight($r('app.float.orca_body_line'))
          .fontColor($r('app.color.orca_destructive'))
      }

      if (this.turnMarkdownText().length > 0 && !this.turn.revoked) {
        MarkdownMessageView({
          content: this.turnMarkdownText(),
          isDark: this.isDark,
          fontSize: 15,
          role: 'assistant',
          isBot: true,
          showBubble: false,
          enableVisuals: this.turn.sessionId.length > 0,
          visualScopeKey: `${this.hostId}::${this.executionHostId}::${this.turn.sessionId}`,
          loadVisual: this.turn.sessionId.length > 0
            ? (file: string, forceRefresh?: boolean) => {
                return this.store.readSessionVisual(
                  file,
                  forceRefresh === true,
                  this.turn.sessionId,
                  this.hostId,
                  this.executionHostId
                );
              }
            : null,
          peekVisual: this.turn.sessionId.length > 0
            ? (file: string) => {
                return this.store.peekSessionVisual(
                  file,
                  this.turn.sessionId,
                  this.hostId,
                  this.executionHostId
                );
              }
            : null
        })
      }
    }
    .width('100%')
    .padding(AppSpacing.MD)
    .backgroundColor($r('app.color.orca_card'))
    .borderRadius(AppRadius.CARD)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
  }
}

@ComponentV2
struct BotGroupRemoteAskCard {
  @Param ask: BotGroupRemoteAskRecord = EMPTY_GROUP_ASK;

  private statusText(): string {
    if (this.ask.stopped) {
      return t('bots.groups.remoteAskStopped');
    }
    if (this.ask.state === 'failed') {
      return this.ask.error || t('bots.groups.remoteAskFailed');
    }
    if (this.ask.state === 'sending') {
      return t('bots.groups.remoteAskSending');
    }
    return this.ask.answerText || this.ask.error || '';
  }

  build() {
    Row({ space: AppSpacing.SM }) {
      Column({ space: 2 }) {
        Text(this.ask.computer ? `${this.ask.name} (${this.ask.computer})` : this.ask.name)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .lineHeight($r('app.float.orca_rowtitle_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
        if (this.statusText().length > 0) {
          Text(this.statusText())
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor(this.ask.state === 'failed' ? $r('app.color.orca_destructive') : $r('app.color.orca_muted'))
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor($r('app.color.orca_card'))
    .borderRadius(AppRadius.CONTROL)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
  }
}

@ComponentV2
struct BotGroupMessageBlock {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param hostId: string = '';
  @Param executionHostId: string = '';
  @Param isDark: boolean = false;
  @Param windowBreakpoint: BreakpointType = 'sm';
  @Param message: BotGroupMessageRecord = EMPTY_GROUP_MESSAGE;

  @Builder
  private ownerBubble() {
    Row() {
      Blank()
      Column({ space: AppSpacing.XS }) {
        if (this.message.images.length > 0) {
          Text(groupImagesAttachedLabel(this.message.images))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
        }
        if (this.message.text.trim().length > 0) {
          Text(this.message.text)
            .fontSize($r('app.float.orca_chatbody_size'))
            .lineHeight($r('app.float.orca_chatbody_line'))
            .fontColor($r('app.color.orca_foreground'))
            .copyOption(CopyOptions.LocalDevice)
        }
      }
      .constraintSize({ maxWidth: '82%' })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor($r('app.color.orca_chat_user_surface'))
      .borderRadius(AppRadius.CARD)
      .border({ width: 0.5, color: $r('app.color.orca_chat_user_border') })
    }
    .width('100%')
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      if (this.message.text.trim().length > 0 || this.message.images.length > 0) {
        if (this.message.authorKind === 'owner') {
          this.ownerBubble()
        } else {
          Column({ space: AppSpacing.XS }) {
            Text(this.message.authorName)
              .fontSize($r('app.float.orca_chatauthor_size'))
              .lineHeight($r('app.float.orca_chatauthor_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
            MarkdownMessageView({
              content: this.message.text,
              isDark: this.isDark,
              fontSize: 15,
              role: 'assistant',
              isBot: true,
              showBubble: false
            })
          }
          .width('100%')
          .padding(AppSpacing.MD)
          .backgroundColor($r('app.color.orca_card'))
          .borderRadius(AppRadius.CARD)
          .border({ width: 0.5, color: $r('app.color.orca_border') })
        }
      }

      Repeat<BotGroupTurnRecord>(this.message.turns)
        .each((itemWrap: RepeatItem<BotGroupTurnRecord>) => {
          BotGroupTurnCard({
            store: this.store,
            hostId: this.hostId,
            executionHostId: this.executionHostId,
            isDark: this.isDark,
            turn: itemWrap.item
          })
        })
        .key((turn: BotGroupTurnRecord) => `${this.message.id}:turn:${turn.operationId}`)

      Repeat<BotGroupRemoteAskRecord>(this.message.remoteAsks)
        .each((itemWrap: RepeatItem<BotGroupRemoteAskRecord>) => {
          BotGroupRemoteAskCard({ ask: itemWrap.item })
        })
        .key((ask: BotGroupRemoteAskRecord) => `${this.message.id}:ask:${ask.requestId}`)
    }
    .width('100%')
    .constraintSize({ maxWidth: contentMaxWidth(this.windowBreakpoint) })
  }
}

// Keep composerDraft reads inside its own component so typing never re-renders message history.
@ComponentV2
struct BotGroupComposerBar {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param hostId: string = '';
  @Param group: BotGroupRecord | null = null;
  @Param windowBreakpoint: BreakpointType = 'sm';
  @Param navIndicatorHeightVp: number = 0;
  @Event onSent: () => void = () => {};
  @Event onKeyboardHeightChange: (heightVp: number) => void = () => {};

  @Local private showAllMembersForMention: boolean = false;
  @Local private keyboardHeightVp: number = 0;
  private trackedWindow: window.Window | null = null;
  private readonly handleWindowKeyboardHeightChange = (heightPx: number): void => {
    let nextHeightVp = 0;
    if (heightPx > 0) {
      try {
        nextHeightVp = this.getUIContext().px2vp(heightPx);
      } catch {
        nextHeightVp = heightPx;
      }
    }
    if (nextHeightVp === this.keyboardHeightVp) {
      return;
    }
    this.keyboardHeightVp = nextHeightVp;
    this.onKeyboardHeightChange(nextHeightVp);
  };

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      void window.getLastWindow(ctx).then((win: window.Window) => {
        this.trackedWindow = win;
        win.on('keyboardHeightChange', this.handleWindowKeyboardHeightChange);
      }).catch(() => {});
    } catch {
      // Ignore if host context is unavailable
    }
  }

  aboutToDisappear(): void {
    if (this.trackedWindow) {
      try {
        this.trackedWindow.off('keyboardHeightChange', this.handleWindowKeyboardHeightChange);
      } catch {
        // Ignore if window is already destroyed
      }
      this.trackedWindow = null;
    }
  }

  private mentionCandidates(): string[] {
    if (!this.group) {
      return [];
    }
    const names = this.store.botGroupStore.botNamesByIdForHost(this.hostId);
    const draft = this.store.botGroupStore.composerDraft;
    if (hasTrailingAtToken(draft)) {
      return extractGroupMentionCandidates(this.group, trailingMentionQuery(draft), names);
    }
    if (this.showAllMembersForMention) {
      const list = collectGroupMemberNames(this.group, names);
      if (!list.includes('everyone')) {
        list.push('everyone');
      }
      return list;
    }
    return [];
  }

  private pickMention(memberName: string): void {
    systemKits.haptics.impact('selection');
    this.store.botGroupStore.composerDraft = insertGroupMention(
      this.store.botGroupStore.composerDraft,
      memberName
    );
    this.showAllMembersForMention = false;
  }

  private canSend(): boolean {
    if (this.store.botGroupStore.sending || this.store.botGroupStore.uploadingImages) {
      return false;
    }
    return this.store.botGroupStore.composerDraft.trim().length > 0 ||
      this.store.botGroupStore.pendingImages.length > 0;
  }

  private canAttachImages(): boolean {
    return this.store.botGroupStore.supportsGroupAttachments(this.hostId) &&
      (this.group?.members.length ?? 0) > 0;
  }

  private triggerSend(): void {
    if (!this.canSend()) {
      return;
    }
    const text = this.store.botGroupStore.composerDraft.trim();
    systemKits.haptics.impact('light');
    this.showAllMembersForMention = false;
    void this.store.botGroupStore.sendMessage(text).then((ok: boolean) => {
      if (ok) {
        this.onSent();
      }
    });
  }

  build() {
    Column({ space: AppSpacing.XS }) {
      if (this.mentionCandidates().length > 0) {
        Scroll() {
          Row({ space: AppSpacing.XS }) {
            ForEach(
              this.mentionCandidates(),
              (name: string) => {
                Button({ type: ButtonType.Capsule }) {
                  Text(`@${name}`)
                    .fontSize($r('app.float.orca_buttoncompact_size'))
                    .lineHeight($r('app.float.orca_buttoncompact_line'))
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
                }
                .height(28)
                .backgroundColor($r('app.color.orca_card'))
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .onClick(() => this.pickMention(name))
              },
              (name: string) => `mention:${name}`
            )
          }
          .padding({
            left: horizontalInset(this.windowBreakpoint),
            right: horizontalInset(this.windowBreakpoint),
            top: AppSpacing.XS
          })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
          .edgeEffect(EdgeEffect.Spring)
      }

      if (this.store.botGroupStore.pendingImages.length > 0) {
        Scroll() {
          Row({ space: AppSpacing.XS }) {
            ForEach(
              this.store.botGroupStore.pendingImages,
              (img: PickedAttachment) => {
                Row({ space: AppSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.picture'))
                    .fontSize(AppIconSize.XS)
                    .fontColor([appAccent.accent])
                  Text(img.name)
                    .fontSize($r('app.float.orca_buttoncompact_size'))
                    .lineHeight($r('app.float.orca_buttoncompact_line'))
                    .fontColor($r('app.color.orca_foreground'))
                    .constraintSize({ maxWidth: 140 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  SymbolGlyph(AppIcons.CLOSE)
                    .fontSize(AppIconSize.XS)
                    .fontColor([$r('app.color.orca_muted')])
                    .onClick(() => {
                      this.store.botGroupStore.removePendingImage(img.uri);
                    })
                }
                .height(28)
                .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
                .backgroundColor($r('app.color.orca_card'))
                .borderRadius(AppRadius.PILL)
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .alignItems(VerticalAlign.Center)
              },
              (img: PickedAttachment) => `pending-group-img:${img.uri}`
            )
          }
          .padding({
            left: horizontalInset(this.windowBreakpoint),
            right: horizontalInset(this.windowBreakpoint),
            top: AppSpacing.XS
          })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
          .edgeEffect(EdgeEffect.Spring)
      }

      Row({ space: AppSpacing.SM }) {
        Button({ type: ButtonType.Circle }) {
          Text('@')
            .fontSize($r('app.float.orca_body_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
        }
        .width(36)
        .height(36)
        .backgroundColor($r('app.color.orca_composer_control'))
        .onClick(() => {
          systemKits.haptics.impact('selection');
          this.showAllMembersForMention = !this.showAllMembersForMention;
        })

        if (this.canAttachImages()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.picture'))
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_foreground')])
          }
          .width(36)
          .height(36)
          .enabled(!this.store.botGroupStore.sending && !this.store.botGroupStore.uploadingImages)
          .backgroundColor($r('app.color.orca_composer_control'))
          .accessibilityText(t('bots.groups.attachImage'))
          .onClick(() => {
            systemKits.haptics.impact('selection');
            void this.store.botGroupStore.pickGroupImages();
          })
        }

        TextArea({
          placeholder: t('bots.groups.composerPlaceholder'),
          text: this.store.botGroupStore.composerDraft
        })
          .layoutWeight(1)
          .constraintSize({ minHeight: 40, maxHeight: 120 })
          .fontSize($r('app.float.orca_field_size'))
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_muted'))
          .backgroundColor($r('app.color.orca_composer_control'))
          .borderRadius(AppRadius.CONTROL)
          .onChange((val: string) => {
            this.store.botGroupStore.composerDraft = val;
          })
          .onSubmit(() => {
            this.triggerSend();
          })

        if (this.store.botGroupStore.isRoomRunning()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph(AppIcons.VOICE_STOP)
              .fontSize(AppIconSize.SM)
              .fontColor([$r('app.color.orca_primary_foreground')])
          }
          .width(36)
          .height(36)
          .enabled(!this.store.botGroupStore.stopping)
          .backgroundColor($r('app.color.orca_destructive'))
          .accessibilityText(t('bots.groups.stop'))
          .onClick(() => {
            systemKits.haptics.impact('light');
            void this.store.botGroupStore.stopRoom();
          })
        }

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_up'))
            .fontSize(AppIconSize.MD)
            .fontColor([$r('app.color.orca_primary_foreground')])
        }
        .width(36)
        .height(36)
        .enabled(this.canSend())
        .opacity(this.canSend() ? 1 : 0.45)
        .backgroundColor($r('app.color.orca_primary'))
        .accessibilityText(t('bots.groups.send'))
        .onClick(() => {
          this.triggerSend();
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.windowBreakpoint), minHeight: AppTouch.MIN_TARGET })
      .alignItems(VerticalAlign.Bottom)
      .padding({
        left: horizontalInset(this.windowBreakpoint),
        right: horizontalInset(this.windowBreakpoint),
        top: AppSpacing.XS,
        bottom: this.keyboardHeightVp > 0 ? AppSpacing.XS : safeBottomInset(this.navIndicatorHeightVp, AppSpacing.SM)
      })
    }
    .width('100%')
    .backgroundColor($r('app.color.orca_composer_surface'))
    .border({ width: { top: 0.5 }, color: $r('app.color.orca_composer_border') })
  }
}

@ComponentV2
export struct BotGroupRoomScreen {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param hostId: string = '';
  @Param groupId: string = '';
  @Param executionHostId: string = '';
  @Param threadId: string = '';
  @Event onBack: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();
  @Local private showGroupSettingsSheet: boolean = false;
  @Local private showRenameThreadSheet: boolean = false;
  @Local private renameThreadDraft: string = '';

  aboutToAppear(): void {
    const targetHostId = this.hostId || this.store.botGroupStore.activeHostId;
    const targetGroupId = this.groupId || this.store.botGroupStore.activeGroupId;
    if (targetHostId && targetGroupId) {
      void this.store.botGroupStore.openGroup(
        targetHostId,
        targetGroupId,
        this.executionHostId,
        this.threadId
      );
    }
  }

  aboutToDisappear(): void {
    this.store.botGroupStore.closeGroup();
  }

  private isDarkTheme(): boolean {
    if (this.store.themeIndex === 2) {
      return true;
    }
    if (this.store.themeIndex === 1) {
      return false;
    }
    return this.store.context?.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  private resolvedGroup(): BotGroupRecord | null {
    return this.store.botGroupStore.activeGroup;
  }

  private resolvedHostId(): string {
    return this.store.botGroupStore.activeHostId || this.hostId;
  }

  private memberCount(): number {
    const group = this.resolvedGroup();
    if (!group) {
      return 0;
    }
    return group.members.length + group.remoteMembers.length;
  }

  private headerSubtitle(): string {
    const group = this.resolvedGroup();
    if (!group) {
      return '';
    }
    const count = this.memberCount();
    const p: I18nParams = {};
    p['count'] = count;
    const countText = t(count === 1 ? 'bots.groups.memberAgents_one' : 'bots.groups.memberAgents_other', p);
    let modeLabel = t('bots.groups.allBots');
    if (group.replyModeKind === 'mentions') {
      modeLabel = t('bots.groups.onlyWhenMentioned');
    } else if (group.replyModeKind === 'bot' && group.replyModeBotId) {
      const targetName =
        this.store.botGroupStore.botNamesByIdForHost(this.resolvedHostId()).get(group.replyModeBotId) ??
        group.replyModeBotId;
      modeLabel = `@${targetName}`;
    }
    return `${countText} · ${modeLabel}`;
  }

  private openRenameThreadSheet(): void {
    const activeId = this.store.botGroupStore.activeThreadId;
    if (!activeId) {
      return;
    }
    const found = (this.resolvedGroup()?.threads ?? []).find((th: BotGroupThreadRecord) => th.id === activeId);
    this.renameThreadDraft = found?.title ?? '';
    this.showRenameThreadSheet = true;
  }

  private async submitRenameThread(): Promise<void> {
    const activeId = this.store.botGroupStore.activeThreadId;
    const title = this.renameThreadDraft.trim();
    if (!activeId || !title) {
      return;
    }
    const ok = await this.store.botGroupStore.renameThread(activeId, title);
    if (ok) {
      this.showRenameThreadSheet = false;
    }
  }

  @Builder
  private headerTrailing() {
    Row({ space: AppSpacing.XS }) {
      if (this.store.botGroupStore.activeThreadId.length > 0) {
        AppIconButton({
          symbol: $r('sys.symbol.square_and_pencil'),
          iconSize: AppIconSize.LG,
          a11yLabel: t('bots.groups.renameThread'),
          onTap: () => {
            this.openRenameThreadSheet();
          }
        })
      }

      AppIconButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        iconSize: AppIconSize.LG,
        a11yLabel: t('common.refresh'),
        onTap: () => {
          void this.store.botGroupStore.refreshActiveRoom(false);
        }
      })

      if (this.resolvedGroup() !== null) {
        AppIconButton({
          symbol: AppIcons.SETTINGS,
          iconSize: AppIconSize.LG,
          a11yLabel: t('bots.groups.editGroup'),
          onTap: () => {
            this.showGroupSettingsSheet = true;
          }
        })
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private groupSettingsSheetBuilder() {
    BotGroupSettingsSheet({
      store: this.store,
      mode: 'edit',
      hostId: this.resolvedHostId(),
      executionHostId: this.executionHostId || this.store.botGroupStore.activeExecutionHostId,
      group: this.resolvedGroup(),
      onClose: () => {
        this.showGroupSettingsSheet = false;
      },
      onDeleted: () => {
        this.onBack();
      }
    })
  }

  @Builder
  private renameThreadSheetBuilder() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('bots.groups.renameThread'),
        cancelLabel: t('common.cancel'),
        actionLabel: t('bots.groups.save'),
        actionEnabled: !this.store.botGroupStore.mutatingGroup && this.renameThreadDraft.trim().length > 0,
        onCancel: () => {
          this.showRenameThreadSheet = false;
        },
        onAction: () => {
          void this.submitRenameThread();
        }
      })

      Column({ space: AppSpacing.MD }) {
        AppTextField({
          value: this.renameThreadDraft,
          placeholder: t('bots.groups.threadNamePlaceholder'),
          onChange: (val: string) => {
            this.renameThreadDraft = val;
          },
          onSubmit: () => {
            void this.submitRenameThread();
          }
        })

        AppPrimaryButton({
          label: t('bots.groups.save'),
          isEnabled: !this.store.botGroupStore.mutatingGroup && this.renameThreadDraft.trim().length > 0,
          onTap: () => {
            void this.submitRenameThread();
          }
        })
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.LG)
      })
    }
    .width('100%')
    .backgroundColor($r('app.color.orca_sheet_surface'))
  }

  @Builder
  private threadChip(label: string, targetThreadId: string, selected: boolean) {
    Button({ type: ButtonType.Capsule }) {
      Text(label)
        .fontSize($r('app.float.orca_buttoncompact_size'))
        .lineHeight($r('app.float.orca_buttoncompact_line'))
        .fontWeight(selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(selected ? $r('app.color.orca_primary_foreground') : $r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
    }
    .height(30)
    .backgroundColor(selected ? $r('app.color.orca_primary') : $r('app.color.orca_card'))
    .border({
      width: selected ? 0 : 0.5,
      color: $r('app.color.orca_border')
    })
    .onClick(() => {
      systemKits.haptics.impact('selection');
      void this.store.botGroupStore.switchThread(targetThreadId);
    })
  }

  @Builder
  private threadBar() {
    Scroll() {
      Row({ space: AppSpacing.SM }) {
        this.threadChip(
          t('bots.groups.mainRoom'),
          '',
          this.store.botGroupStore.activeThreadId === ''
        )

        ForEach(
          this.resolvedGroup()?.threads ?? [],
          (thread: BotGroupThreadRecord) => {
            this.threadChip(
              thread.title || t('bots.groups.threadTitleFallback'),
              thread.id,
              this.store.botGroupStore.activeThreadId === thread.id
            )
          },
          (thread: BotGroupThreadRecord) => `${thread.id}:${thread.title}`
        )

        Button({ type: ButtonType.Capsule }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(AppIconSize.XS)
              .fontColor([$r('app.color.orca_foreground')])
            Text(t('bots.groups.newThread'))
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .lineHeight($r('app.float.orca_buttoncompact_line'))
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
          }
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
        }
        .height(30)
        .enabled(!this.store.botGroupStore.creatingThread)
        .backgroundColor($r('app.color.orca_card'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .onClick(() => {
          systemKits.haptics.impact('light');
          void this.store.botGroupStore.startNewThread();
        })
      }
      .padding({
        left: horizontalInset(this.metrics.windowBreakpoint),
        right: horizontalInset(this.metrics.windowBreakpoint),
        top: AppSpacing.XS,
        bottom: AppSpacing.XS
      })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
      .edgeEffect(EdgeEffect.Spring)
  }

  build() {
    Column() {
      PageHeaderBar({
        title: this.resolvedGroup()?.name || t('bots.groups.sectionTitle'),
        subtitle: this.headerSubtitle(),
        showBack: true,
        onBack: () => {
          this.onBack();
        },
        trailing: () => {
          this.headerTrailing();
        }
      })

      this.threadBar()

      if (this.store.botGroupStore.roomError.length > 0) {
        Column() {
          AppInlineBanner({
            message: this.store.botGroupStore.roomError,
            tone: 'error',
            actionLabel: t('common.retry'),
            onAction: () => {
              void this.store.botGroupStore.refreshActiveRoom(false);
            }
          })
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.metrics.windowBreakpoint),
          right: horizontalInset(this.metrics.windowBreakpoint),
          bottom: AppSpacing.XS
        })
      }

      Column() {
        if (this.store.botGroupStore.loadingRoom && this.store.botGroupStore.messages.length === 0) {
          Column({ space: AppSpacing.MD }) {
            AppSkeletonCard({ rowCount: 4 })
          }
          .width('100%')
          .padding({
            left: horizontalInset(this.metrics.windowBreakpoint),
            right: horizontalInset(this.metrics.windowBreakpoint),
            top: AppSpacing.MD
          })
        } else if (this.store.botGroupStore.messages.length === 0) {
          Column() {
            EmptyStateView({
              symbolIcon: AppIcons.CHAT,
              title: this.resolvedGroup()?.name || t('bots.groups.sectionTitle'),
              subtitle: t('bots.groups.emptyRoom')
            })
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
        } else {
          List({ scroller: this.listScroller, space: AppSpacing.MD }) {
            if (this.store.botGroupStore.hasEarlier) {
              ListItem() {
                Row() {
                  AppSecondaryButton({
                    label: t('bots.groups.loadEarlier'),
                    fullWidth: false,
                    isEnabled: !this.store.botGroupStore.loadingEarlier,
                    onTap: () => {
                      void this.store.botGroupStore.loadEarlierMessages();
                    }
                  })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: AppSpacing.SM })
              }
            }

            Repeat<BotGroupMessageRecord>(this.store.botGroupStore.messages)
              .each((itemWrap: RepeatItem<BotGroupMessageRecord>) => {
                ListItem() {
                  BotGroupMessageBlock({
                    store: this.store,
                    hostId: this.resolvedGroup()?.hostId || this.hostId || this.store.botGroupStore.activeHostId,
                    executionHostId: this.resolvedGroup()?.executionHostId ?? this.executionHostId,
                    isDark: this.isDarkTheme(),
                    windowBreakpoint: this.metrics.windowBreakpoint,
                    message: itemWrap.item
                  })
                }
                .width('100%')
              })
              .key((msg: BotGroupMessageRecord) => `${msg.id}:${msg.sequence}`)
          }
          .alignListItem(ListItemAlign.Center)
          .width('100%')
          .height('100%')
          .padding({
            left: horizontalInset(this.metrics.windowBreakpoint),
            right: horizontalInset(this.metrics.windowBreakpoint),
            top: AppSpacing.SM,
            bottom: AppSpacing.SM
          })
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .layoutWeight(1)

      BotGroupComposerBar({
        store: this.store,
        hostId: this.resolvedHostId(),
        group: this.resolvedGroup(),
        windowBreakpoint: this.metrics.windowBreakpoint,
        navIndicatorHeightVp: this.metrics.navIndicatorHeightVp,
        onKeyboardHeightChange: (heightVp: number) => {
          if (heightVp > 0 && this.store.botGroupStore.messages.length > 0) {
            setTimeout(() => {
              if (this.store.botGroupStore.messages.length > 0) {
                this.listScroller.scrollEdge(Edge.Bottom);
              }
            }, 80);
          }
        },
        onSent: () => {
          if (this.store.botGroupStore.messages.length > 0) {
            this.listScroller.scrollToIndex(this.store.botGroupStore.messages.length - 1, true, ScrollAlign.END);
          }
        }
      })

      Column().width(0).height(0)
        .bindSheet(
          this.showGroupSettingsSheet!!,
          this.groupSettingsSheetBuilder(),
          appSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
        )
      Column().width(0).height(0)
        .bindSheet(
          this.showRenameThreadSheet!!,
          this.renameThreadSheetBuilder(),
          appSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_chat_canvas'))
  }
}
