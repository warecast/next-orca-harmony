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
} from '../../application/bot-group-service';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { resolveMarkdownFileLinkTarget } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PickedAttachment } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaIconButton,
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaSkeletonCard,
  OrcaStatusPill,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  horizontalInset,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  contentMaxWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { BotAvatarView, EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { MarkdownMessageView } from '../markdown/MarkdownMessageView';
import { UniversalFilePreviewSheet } from '../preview/UniversalFilePreviewSheet';
import {
  ResolvedTerminalPreviewTarget,
  resolveTerminalLinkDetailed
} from '../preview/preview-cache-service';
import {
  InAppLinkNavigationOptions,
  linkFileNameFromPath,
  NonFileLinkResult,
  openBotChatLinkAsync,
  openBotItemLinkAsync,
  openConversationLinkAsync,
  openOrcaDeepLinkAsync,
  openResolvedDirectoryRoute,
  resolveWorktreeAnchorForHost,
  resolveWorktreeAnchorForHostAsync,
  tryOpenBotProtocolLink,
  tryOpenWorktreeLink
} from '../preview/preview-link-router';
import {
  classifyFilePreviewKind,
  classifyOpenLinkUrl,
  formatByteSize,
  normalizeWorktreeSelector,
  PreviewSourceKind,
  stripFileSchemeAndLocation
} from '../preview/preview-types';
import { BotGroupSettingsSheet } from './BotGroupSettingsSheet';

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
  @Param store: AppStore = new AppStore();
  @Param hostId: string = '';
  @Param executionHostId: string = '';
  @Param isDark: boolean = false;
  @Param turn: BotGroupTurnRecord = EMPTY_GROUP_TURN;
  @Event onOpenLink: (url: string, botId: string) => void = () => {};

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
    Column({ space: OrcaSpacing.SM }) {
      Row({ space: OrcaSpacing.SM }) {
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
          OrcaStatusPill({
            label: t('bots.groups.revoked'),
            tone: 'muted'
          })
        } else if (this.turn.error) {
          OrcaStatusPill({
            label: t('common.errorDetailsTitle'),
            tone: 'destructive'
          })
        } else if (isTurnActive(this.turn)) {
          OrcaStatusPill({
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
            : null,
          onOpenLink: (url: string) => {
            this.onOpenLink(url, this.turn.botId);
          }
        })
      }
    }
    .width('100%')
    .padding(OrcaSpacing.MD)
    .backgroundColor($r('app.color.orca_card'))
    .borderRadius(OrcaRadius.CARD)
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
    Row({ space: OrcaSpacing.SM }) {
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
    .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
    .backgroundColor($r('app.color.orca_card'))
    .borderRadius(OrcaRadius.CONTROL)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
  }
}

@ComponentV2
struct BotGroupMessageBlock {
  @Param store: AppStore = new AppStore();
  @Param hostId: string = '';
  @Param executionHostId: string = '';
  @Param isDark: boolean = false;
  @Param windowBreakpoint: BreakpointType = 'sm';
  @Param message: BotGroupMessageRecord = EMPTY_GROUP_MESSAGE;
  @Event onOpenLink: (url: string, botId: string) => void = () => {};
  @Event onPreviewAttachment: (img: BotGroupMessageImageRecord) => void = () => {};

  private attachmentIcon(name: string): Resource {
    const kind = classifyFilePreviewKind(name);
    if (kind === 'image' || kind === 'svg') {
      return $r('sys.symbol.picture');
    }
    if (kind === 'video') {
      return $r('sys.symbol.play_circle');
    }
    if (kind === 'audio') {
      return $r('sys.symbol.waveform');
    }
    return $r('sys.symbol.doc_text');
  }

  @Builder
  private ownerBubble() {
    Row() {
      Blank()
      Column({ space: OrcaSpacing.XS }) {
        if (this.message.images.length > 0) {
          Column({ space: OrcaSpacing.XS }) {
            Text(groupImagesAttachedLabel(this.message.images))
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_muted'))

            ForEach(this.message.images, (img: BotGroupMessageImageRecord) => {
              Row({ space: OrcaSpacing.XS }) {
                SymbolGlyph(this.attachmentIcon(img.name || img.path))
                  .fontSize(OrcaIconSize.SM)
                  .fontColor([$r('app.color.orca_blue')])
                Text(img.name || img.path)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 180 })
                if (img.bytes > 0) {
                  Text(formatByteSize(img.bytes))
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_text_tertiary'))
                }
              }
              .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 6, bottom: 6 })
              .borderRadius(OrcaRadius.CONTROL)
              .backgroundColor($r('app.color.orca_card'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.onPreviewAttachment(img);
              })
            }, (img: BotGroupMessageImageRecord, idx: number) => `${idx}:${img.path}:${img.name}`)
          }
          .alignItems(HorizontalAlign.Start)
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
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
      .backgroundColor($r('app.color.orca_chat_user_surface'))
      .borderRadius(OrcaRadius.CARD)
      .border({ width: 0.5, color: $r('app.color.orca_chat_user_border') })
    }
    .width('100%')
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      if (this.message.text.trim().length > 0 || this.message.images.length > 0) {
        if (this.message.authorKind === 'owner') {
          this.ownerBubble()
        } else {
          Column({ space: OrcaSpacing.XS }) {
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
              showBubble: false,
              onOpenLink: (url: string) => {
                this.onOpenLink(url, this.message.authorId);
              }
            })
          }
          .width('100%')
          .padding(OrcaSpacing.MD)
          .backgroundColor($r('app.color.orca_card'))
          .borderRadius(OrcaRadius.CARD)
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
            turn: itemWrap.item,
            onOpenLink: (url: string, botId: string) => {
              this.onOpenLink(url, botId);
            }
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
  @Param store: AppStore = new AppStore();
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
    Column({ space: OrcaSpacing.XS }) {
      if (this.mentionCandidates().length > 0) {
        Scroll() {
          Row({ space: OrcaSpacing.XS }) {
            ForEach(
              this.mentionCandidates(),
              (name: string) => {
                Button({ type: ButtonType.Capsule }) {
                  Text(`@${name}`)
                    .fontSize($r('app.float.orca_buttoncompact_size'))
                    .lineHeight($r('app.float.orca_buttoncompact_line'))
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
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
            top: OrcaSpacing.XS
          })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      if (this.store.botGroupStore.pendingImages.length > 0) {
        Scroll() {
          Row({ space: OrcaSpacing.XS }) {
            ForEach(
              this.store.botGroupStore.pendingImages,
              (img: PickedAttachment) => {
                Row({ space: OrcaSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.picture'))
                    .fontSize(OrcaIconSize.XS)
                    .fontColor([$r('app.color.orca_blue')])
                  Text(img.name)
                    .fontSize($r('app.float.orca_buttoncompact_size'))
                    .lineHeight($r('app.float.orca_buttoncompact_line'))
                    .fontColor($r('app.color.orca_foreground'))
                    .constraintSize({ maxWidth: 140 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  SymbolGlyph(OrcaIcons.CLOSE)
                    .fontSize(OrcaIconSize.XS)
                    .fontColor([$r('app.color.orca_muted')])
                    .onClick(() => {
                      this.store.botGroupStore.removePendingImage(img.uri);
                    })
                }
                .height(28)
                .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
                .backgroundColor($r('app.color.orca_card'))
                .borderRadius(OrcaRadius.PILL)
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .alignItems(VerticalAlign.Center)
              },
              (img: PickedAttachment) => `pending-group-img:${img.uri}`
            )
          }
          .padding({
            left: horizontalInset(this.windowBreakpoint),
            right: horizontalInset(this.windowBreakpoint),
            top: OrcaSpacing.XS
          })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      Row({ space: OrcaSpacing.SM }) {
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
              .fontSize(OrcaIconSize.MD)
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
          .borderRadius(OrcaRadius.CONTROL)
          .onChange((val: string) => {
            this.store.botGroupStore.composerDraft = val;
          })
          .onSubmit(() => {
            this.triggerSend();
          })

        if (this.store.botGroupStore.isRoomRunning()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph(OrcaIcons.VOICE_STOP)
              .fontSize(OrcaIconSize.SM)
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
            .fontSize(OrcaIconSize.MD)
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
      .constraintSize({ maxWidth: contentMaxWidth(this.windowBreakpoint), minHeight: OrcaTouch.MIN_TARGET })
      .alignItems(VerticalAlign.Bottom)
      .padding({
        left: horizontalInset(this.windowBreakpoint),
        right: horizontalInset(this.windowBreakpoint),
        top: OrcaSpacing.XS,
        bottom: this.keyboardHeightVp > 0 ? OrcaSpacing.XS : safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.SM)
      })
    }
    .width('100%')
    .backgroundColor($r('app.color.orca_composer_surface'))
    .border({ width: { top: 0.5 }, color: $r('app.color.orca_composer_border') })
  }
}

@ComponentV2
export struct BotGroupRoomScreen {
  @Param store: AppStore = new AppStore();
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
  @Local private previewOpen: boolean = false;
  @Local private previewName: string = '';
  @Local private previewPath: string = '';
  @Local private previewWorktreeSelector: string = '';
  @Local private previewSourceKind: PreviewSourceKind = 'worktree';
  @Local private previewGrantId: string = '';
  @Local private previewAttachmentPath: string = '';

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

  private resolveBotWorkspaceSelector(botId: string): string {
    const hId = this.resolvedHostId();
    if (botId) {
      const row = this.store.botGroupStore.findBotRow(hId, botId);
      const fromRow = normalizeWorktreeSelector(row?.workspace ?? '');
      if (fromRow) {
        return fromRow;
      }
    }
    const members = this.resolvedGroup()?.members ?? [];
    for (let i = 0; i < members.length; i++) {
      const row = this.store.botGroupStore.findBotRow(hId, members[i].botId);
      const fromMember = normalizeWorktreeSelector(row?.workspace ?? '');
      if (fromMember) {
        return fromMember;
      }
    }
    return resolveWorktreeAnchorForHost(this.store, hId, '', '', botId, null, true);
  }

  private async resolveBotWorkspaceSelectorAsync(botId: string): Promise<string> {
    const syncSelector = this.resolveBotWorkspaceSelector(botId);
    if (syncSelector) {
      return syncSelector;
    }
    const hId = this.resolvedHostId();
    const targetBotId = botId || (this.resolvedGroup()?.members[0]?.botId ?? '');
    return await resolveWorktreeAnchorForHostAsync(this.store, hId, '', '', targetBotId, null, true);
  }

  private applyGroupPreviewTarget(target: ResolvedTerminalPreviewTarget): void {
    this.previewName = target.displayName;
    this.previewWorktreeSelector = target.worktreeSelector;
    this.previewSourceKind = target.sourceKind;
    this.previewPath = target.sourceKind === 'terminal-artifact' ? target.absolutePath : target.relativePath;
    this.previewGrantId = target.grantId;
    this.previewAttachmentPath = '';
    this.previewOpen = true;
  }

  private openGroupAttachmentPreview(img: BotGroupMessageImageRecord): void {
    if (!img.path) {
      return;
    }
    this.previewName = img.name || img.path;
    this.previewPath = img.name || img.path;
    this.previewWorktreeSelector = this.resolveBotWorkspaceSelector('');
    this.previewSourceKind = 'attachment';
    this.previewGrantId = '';
    this.previewAttachmentPath = img.path;
    this.previewOpen = true;
  }

  private async resolveAndOpenGroupLink(rawPathText: string, botId: string, fallbackRelative: boolean): Promise<void> {
    const hId = this.resolvedHostId();
    const selector = await this.resolveBotWorkspaceSelectorAsync(botId);
    if (!hId || !selector || !this.store.service) {
      this.store.setBanner(t('files.harmony.missingWorkspace'), true);
      return;
    }
    const execHost = this.resolvedGroup()?.executionHostId ?? this.executionHostId;
    const client = this.store.service.scopedClient(hId, execHost);
    const outcome = await resolveTerminalLinkDetailed(client, selector, rawPathText);
    if (outcome.status === 'file' && outcome.target) {
      this.applyGroupPreviewTarget(outcome.target);
      return;
    }
    if (outcome.status === 'directory') {
      if (openResolvedDirectoryRoute(this.store, hId, outcome)) {
        return;
      }
    }
    if (outcome.status === 'unsupported' && fallbackRelative) {
      const parts = rawPathText.split('/');
      this.previewName = parts[parts.length - 1] || rawPathText;
      this.previewPath = rawPathText;
      this.previewWorktreeSelector = selector;
      this.previewSourceKind = 'worktree';
      this.previewGrantId = '';
      this.previewAttachmentPath = '';
      this.previewOpen = true;
      return;
    }
    if (outcome.status === 'not_found') {
      this.store.setBanner(
        t('files.harmony.fileNotFound', buildI18nParams('name', linkFileNameFromPath(rawPathText))),
        true
      );
      return;
    }
    this.store.setBanner(outcome.errorMessage || t('files.harmony.unableToOpenFile'), true);
  }

  private groupLinkNavOptions(botId: string): InAppLinkNavigationOptions {
    return {
      activeBotId: botId || this.store.activeBotId,
      openSessionRouteOnSwitch: true
    };
  }

  private applyGroupNonFileLinkResult(res: NonFileLinkResult): void {
    if (res.bannerMessage) {
      this.store.setBanner(res.bannerMessage, res.isError);
    }
  }

  private handleGroupOpenLink(url: string, botId: string): void {
    const hId = this.resolvedHostId();
    const classified = classifyOpenLinkUrl(url);
    if (classified.kind === 'anchor') {
      return;
    }
    if (classified.kind === 'http') {
      this.store.openRoute({ kind: 'browser', initialUrl: classified.normalizedUrl });
      return;
    }
    if (classified.kind === 'orca') {
      void openOrcaDeepLinkAsync(this.store, hId, classified.normalizedUrl, this.groupLinkNavOptions(botId))
        .then((res: NonFileLinkResult) => this.applyGroupNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'bot-item') {
      void openBotItemLinkAsync(this.store, hId, classified.targetId, this.groupLinkNavOptions(botId))
        .then((res: NonFileLinkResult) => this.applyGroupNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'bot-chat') {
      void openBotChatLinkAsync(
        this.store,
        hId,
        classified.targetId || botId,
        classified.secondaryId,
        this.groupLinkNavOptions(botId)
      ).then((res: NonFileLinkResult) => this.applyGroupNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'conversation') {
      void openConversationLinkAsync(
        this.store,
        hId,
        classified.targetId,
        classified.secondaryId,
        this.groupLinkNavOptions(botId)
      ).then((res: NonFileLinkResult) => this.applyGroupNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'bot') {
      this.applyGroupNonFileLinkResult(tryOpenBotProtocolLink(this.store, hId, classified.targetId));
      return;
    }
    if (classified.kind === 'worktree') {
      this.applyGroupNonFileLinkResult(tryOpenWorktreeLink(this.store, hId, classified.targetId));
      return;
    }
    if (classified.kind === 'external-scheme') {
      if (this.store.context) {
        void this.store.context.openLink(classified.normalizedUrl, { appLinkingOnly: false }).catch(() => {
          this.store.setBanner(t('files.harmony.unsupportedLinkScheme'), true);
        });
      } else {
        this.store.setBanner(t('files.harmony.unsupportedLinkScheme'), true);
      }
      return;
    }

    const mdTarget = resolveMarkdownFileLinkTarget(url, '', true);
    if (mdTarget) {
      void this.resolveAndOpenGroupLink(mdTarget.relativePath, botId, true);
      return;
    }
    if (classified.kind === 'local-file') {
      const cleaned = stripFileSchemeAndLocation(url);
      if (cleaned) {
        void this.resolveAndOpenGroupLink(cleaned, botId, false);
        return;
      }
    }
    this.store.setBanner(t('files.harmony.unsupportedLinkScheme'), true);
  }

  @Builder
  private groupFilePreviewSheetBuilder() {
    UniversalFilePreviewSheet({
      store: this.store,
      hostId: this.resolvedHostId(),
      worktreeSelector: this.previewWorktreeSelector,
      filePath: this.previewPath,
      fileName: this.previewName,
      sourceKind: this.previewSourceKind,
      grantId: this.previewGrantId,
      attachmentPath: this.previewAttachmentPath,
      isDark: this.isDarkTheme(),
      fromChatAttachment: this.previewSourceKind === 'attachment',
      onClose: () => {
        this.previewOpen = false;
      },
      onNavigateFile: (relativePath: string, displayName: string) => {
        this.previewSourceKind = 'worktree';
        this.previewPath = relativePath;
        this.previewName = displayName;
        this.previewGrantId = '';
        this.previewAttachmentPath = '';
      },
      onNavigateTarget: (target: ResolvedTerminalPreviewTarget) => {
        this.applyGroupPreviewTarget(target);
      }
    })
  }

  @Builder
  private headerTrailing() {
    Row({ space: OrcaSpacing.XS }) {
      if (this.store.botGroupStore.activeThreadId.length > 0) {
        OrcaIconButton({
          symbol: $r('sys.symbol.square_and_pencil'),
          iconSize: OrcaIconSize.LG,
          a11yLabel: t('bots.groups.renameThread'),
          onTap: () => {
            this.openRenameThreadSheet();
          }
        })
      }

      OrcaIconButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        iconSize: OrcaIconSize.LG,
        a11yLabel: t('common.refresh'),
        onTap: () => {
          void this.store.botGroupStore.refreshActiveRoom(false);
        }
      })

      if (this.resolvedGroup() !== null) {
        OrcaIconButton({
          symbol: OrcaIcons.SETTINGS,
          iconSize: OrcaIconSize.LG,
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
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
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

      Column({ space: OrcaSpacing.MD }) {
        OrcaTextField({
          value: this.renameThreadDraft,
          placeholder: t('bots.groups.threadNamePlaceholder'),
          onChange: (val: string) => {
            this.renameThreadDraft = val;
          },
          onSubmit: () => {
            void this.submitRenameThread();
          }
        })

        OrcaPrimaryButton({
          label: t('bots.groups.save'),
          isEnabled: !this.store.botGroupStore.mutatingGroup && this.renameThreadDraft.trim().length > 0,
          onTap: () => {
            void this.submitRenameThread();
          }
        })
      }
      .width('100%')
      .padding({
        left: OrcaSpacing.LG,
        right: OrcaSpacing.LG,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.LG)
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
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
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
      Row({ space: OrcaSpacing.SM }) {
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
              .fontSize(OrcaIconSize.XS)
              .fontColor([$r('app.color.orca_foreground')])
            Text(t('bots.groups.newThread'))
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .lineHeight($r('app.float.orca_buttoncompact_line'))
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
          }
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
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
        top: OrcaSpacing.XS,
        bottom: OrcaSpacing.XS
      })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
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
          OrcaInlineBanner({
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
          bottom: OrcaSpacing.XS
        })
      }

      Column() {
        if (this.store.botGroupStore.loadingRoom && this.store.botGroupStore.messages.length === 0) {
          Column({ space: OrcaSpacing.MD }) {
            OrcaSkeletonCard({ rowCount: 4 })
          }
          .width('100%')
          .padding({
            left: horizontalInset(this.metrics.windowBreakpoint),
            right: horizontalInset(this.metrics.windowBreakpoint),
            top: OrcaSpacing.MD
          })
        } else if (this.store.botGroupStore.messages.length === 0) {
          Column() {
            EmptyStateView({
              symbolIcon: OrcaIcons.CHAT,
              title: this.resolvedGroup()?.name || t('bots.groups.sectionTitle'),
              subtitle: t('bots.groups.emptyRoom')
            })
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
        } else {
          List({ scroller: this.listScroller, space: OrcaSpacing.MD }) {
            if (this.store.botGroupStore.hasEarlier) {
              ListItem() {
                Row() {
                  OrcaSecondaryButton({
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
                .padding({ top: OrcaSpacing.SM })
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
                    message: itemWrap.item,
                    onOpenLink: (url: string, botId: string) => {
                      this.handleGroupOpenLink(url, botId);
                    },
                    onPreviewAttachment: (img: BotGroupMessageImageRecord) => {
                      this.openGroupAttachmentPreview(img);
                    }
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
            top: OrcaSpacing.SM,
            bottom: OrcaSpacing.SM
          })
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
          orcaSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
        )
      Column().width(0).height(0)
        .bindSheet(
          this.showRenameThreadSheet!!,
          this.renameThreadSheetBuilder(),
          orcaSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
        )
      Column().width(0).height(0)
        .bindSheet(
          this.previewOpen!!,
          this.groupFilePreviewSheetBuilder(),
          orcaSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_chat_canvas'))
  }
}
