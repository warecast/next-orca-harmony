import { common } from '@kit.AbilityKit';
import { LengthMetrics, window } from '@kit.ArkUI';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { deviceInfo } from '@kit.BasicServicesKit';
import {
  CollaborationServiceStateDialog,
  createCollaborationServiceMenuItems
} from '@kit.ServiceCollaborationKit';
import {
  ComposerToolbarActionId,
  ComposerToolbarConfig,
  DEFAULT_COMPOSER_TOOLBAR_CONFIG,
  getComposerToolbarActionZone
} from '../../application/composer-toolbar-config';
import { getHarmonyLocale, I18nParams, t } from '../../i18n/harmony-i18n';
import { resolveActiveModelEfforts } from '../../application/model-effort-options';
import {
  ComposerModelBadgeDisplay,
  computeEffortMeterState,
  EffortMeterState,
  formatComposerModelDisplay
} from './model-pill-display';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { CrossHostBotMentionCandidate } from '../../mobile/orca-mobile';
import { PickedAttachment } from '../../platform/contracts';
import {
  defaultCollaborationReceiveLimit,
  defaultCollaborationServiceFilters
} from '../../platform/service-collaboration-service';
import { systemKits } from '../../platform/system-kits-facade';
import { SessionOptionItem, SessionOptionsState } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import {
  CARD_APPEAR_TRANSITION,
  CONTROL_SWAP_TRANSITION,
  DURATION_PANEL,
  FLUID_CURVE,
  INLINE_SWAP_TRANSITION,
  SPRING_SMOOTH
} from '../../ui/AppMotion';
import { AppTextField } from '../../ui/AppPrimitives';
import { appSheetOptions } from '../../ui/AppSheet';
import { AppActivityGlyph } from '../../ui/AppStatusIndicator';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { ComposerBarBudget, computeComposerBarBudget } from './composer-bar-budget';
import { AttachmentStrip } from './AttachmentStrip';
import {
  AddToMessageSheet,
  ContextUsageSheet,
  EffortPickerSheet,
  ModelEffortSheet,
  PermissionModeSheet
} from './ComposerOptionSheets';
import { ComposerQuote } from './quote-state';
import { appAccent } from '../../ui/AppAccentTheme';

export interface QuickSlashCommand {
  id: string;
  command: string;
  label: string;
  description?: string;
}

function defaultSlashCommands(): QuickSlashCommand[] {
  return [
    {
      id: 'help',
      command: '/help',
      label: t('session.slashCommands.helpLabel'),
      description: t('session.slashCommands.helpDescription')
    },
    {
      id: 'clear',
      command: '/clear',
      label: t('session.slashCommands.clearLabel'),
      description: t('session.slashCommands.clearDescription')
    },
    {
      id: 'compact',
      command: '/compact',
      label: t('session.slashCommands.compactLabel'),
      description: t('session.slashCommands.compactDescription')
    },
    {
      id: 'status',
      command: '/status',
      label: t('session.slashCommands.statusLabel'),
      description: t('session.slashCommands.statusDescription')
    },
    {
      id: 'diff',
      command: '/diff',
      label: t('session.slashCommands.diffLabel'),
      description: t('session.slashCommands.diffDescription')
    }
  ];
}

@ComponentV2
export struct RichComposer {
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param attachments: PickedAttachment[] = [];
  @Param sending: boolean = false;
  @Param canStop: boolean = false;
  @Param stopping: boolean = false;
  @Param composerEnabled: boolean = true;
  @Param isDictating: boolean = false;
  @Param supportsDictation: boolean = true;
  @Param dictationEngine: 'local' | 'desktop' = 'local';
  @Param desktopDictationAvailable: boolean = false;
  @Param isDictationTranscribing: boolean = false;
  @Param supportsAttachments: boolean = true;
  @Param showRawSend: boolean = false;
  @Param quickCommands: QuickSlashCommand[] = [];
  @Param composerId: string = 'orca-composer';
  @Param sessionOptions: SessionOptionsState | null = null;
  @Param optionsLoading: boolean = false;
  @Param mentionCandidates: string[] = [];
  @Param crossHostBotMentions: CrossHostBotMentionCandidate[] = [];
  @Param planFirst: boolean = false;
  @Param supportsInteractionMode: boolean = false;
  @Param resolvedThumbnails: Record<string, string> = {};
  @Param loadingThumbnailKeys: string[] = [];
  @Param paneCompact: boolean = false;
  @Param pendingQuote: ComposerQuote | null = null;
  @Param agentId: string = '';
  @Param toolbarConfig: ComposerToolbarConfig = DEFAULT_COMPOSER_TOOLBAR_CONFIG;

  @Event onChange: (text: string) => void = () => {};
  @Event onSend: (text: string, attachments: PickedAttachment[], enter: boolean) => void = () => {};
  @Event onStop: () => void = () => {};
  @Event onPickFile: () => void = () => {};
  @Event onPickImage: () => void = () => {};
  @Event onCollaborationAttachment: (item: PickedAttachment) => void = () => {};
  @Event onCollaborationError: (message: string) => void = () => {};
  @Event onRemoveAttachment: (uri: string) => void = () => {};
  @Event onRequestThumbnailRestore: (item: PickedAttachment) => void = () => {};
  @Event onToggleDictation: () => void = () => {};
  @Event onToggleDictationEngine: () => void = () => {};
  @Event onTriggerQuickCommand: (command: QuickSlashCommand) => void = () => {};
  @Event onOpenQuickCommandsSheet: () => void = () => {};
  @Event onSelectionChange: (start: number, end: number) => void = () => {};
  @Event onSelectModel: (modelId: string, effort?: string) => void = () => {};
  @Event onSelectPermission: (modeId: string) => void = () => {};
  @Event onTogglePlanFirst: (next: boolean) => void = () => {};
  @Event onCompact: () => void = () => {};
  @Event onRequestMentions: () => void = () => {};
  @Event onRefreshOptions: () => void = () => {};
  @Event onClearQuote: () => void = () => {};
  @Event onKeyboardHeightChange: (heightVp: number) => void = () => {};

  @Local private slashMenuForced: boolean = false;
  @Local private mentionTrayOpen: boolean = false;
  @Local private mentionFilter: string = '';
  @Local private optionSheetOpen: boolean = false;
  @Local private optionSheetKind: 'model' | 'effort' | 'permission' | 'context' | 'add' = 'model';
  @Local private dragOver: boolean = false;
  @Local private sendBounceTrigger: number = 0;
  @Local private keyboardHeightVp: number = 0;
  @Local private toolbarWidthVp: number = 0;
  @Local private composerFocused: boolean = false;
  private readonly textController: TextAreaController = new TextAreaController();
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

  private effectivePlaceholder(): string {
    if (this.placeholder) {
      return this.placeholder;
    }
    if (this.isDictationTranscribing) {
      return t('session.composer.transcribingPlaceholder');
    }
    if (this.isDictating) {
      return this.dictationEngine === 'desktop'
        ? t('session.composer.listeningDesktopPlaceholder')
        : t('session.composer.listeningPlaceholder');
    }
    return t('session.composer.askPlaceholder');
  }

  private activeSlashCommands(): QuickSlashCommand[] {
    const defaults = defaultSlashCommands();
    let source: QuickSlashCommand[];
    if (this.quickCommands.length > 0) {
      source = this.quickCommands;
    } else if (this.supportsInteractionMode) {
      const planCmd: QuickSlashCommand = {
        id: 'mode:/plan',
        command: '/plan',
        label: 'Plan',
        description: 'Plan before making changes'
      };
      source = [planCmd].concat(defaults);
    } else {
      source = defaults;
    }
    const trimmed = this.value.trimStart();
    if (!this.slashMenuForced && !trimmed.startsWith('/')) {
      return [];
    }
    if (!trimmed.startsWith('/')) {
      return source;
    }
    const query = trimmed.toLowerCase();
    return source.filter((cmd: QuickSlashCommand) =>
      cmd.command.toLowerCase().startsWith(query) ||
      cmd.label.toLowerCase().includes(query.slice(1))
    );
  }

  private canSend(): boolean {
    return this.composerEnabled && !this.sending && (this.value.trim().length > 0 || this.attachments.length > 0);
  }

  private replyingToLabel(source: string): string {
    const p: I18nParams = {};
    p['source'] = source;
    return t('session.composer.replyingToSource', p);
  }

  private showsStopButton(): boolean {
    return this.canStop && !this.sending && !this.canSend();
  }

  private setSlashMenu(open: boolean): void {
    try {
      this.getUIContext().animateTo({ curve: SPRING_SMOOTH }, () => {
        this.slashMenuForced = open;
      });
    } catch {
      this.slashMenuForced = open;
    }
  }

  private selectSlashCommand(cmd: QuickSlashCommand): void {
    systemKits.haptics.impact('selection');
    this.setSlashMenu(false);
    this.onTriggerQuickCommand(cmd);
    if (!this.value.trim() || this.value.trimStart().startsWith('/')) {
      this.onChange(cmd.command + ' ');
    }
  }

  private setMentionTray(open: boolean): void {
    if (open) {
      this.onRequestMentions();
    }
    try {
      this.getUIContext().animateTo({ curve: SPRING_SMOOTH }, () => {
        this.mentionTrayOpen = open;
        if (!open) {
          this.mentionFilter = '';
        }
      });
    } catch {
      this.mentionTrayOpen = open;
      if (!open) {
        this.mentionFilter = '';
      }
    }
  }

  private filteredMentions(): string[] {
    const q = this.mentionFilter.trim().toLowerCase();
    const list = this.mentionCandidates;
    if (!q) {
      return list.slice(0, 24);
    }
    return list.filter((item: string) => item.toLowerCase().includes(q)).slice(0, 24);
  }

  private filteredCrossHostBotMentions(): CrossHostBotMentionCandidate[] {
    const q = this.mentionFilter.trim().toLowerCase();
    const list = this.crossHostBotMentions;
    if (!q) {
      return list.slice(0, 12);
    }
    return list
      .filter((item: CrossHostBotMentionCandidate) =>
        item.label.toLowerCase().includes(q) ||
        item.botName.toLowerCase().includes(q) ||
        item.hostName.toLowerCase().includes(q)
      )
      .slice(0, 12);
  }

  private insertMention(token: string): void {
    systemKits.haptics.impact('selection');
    const current = this.value;
    const needsSpace = current.length > 0 && !current.endsWith(' ') && !current.endsWith('\n');
    this.onChange(`${current}${needsSpace ? ' ' : ''}${token} `);
    this.setMentionTray(false);
  }

  private isToolbarActionEnabled(id: ComposerToolbarActionId): boolean {
    return getComposerToolbarActionZone(this.toolbarConfig, id) !== 'hidden';
  }

  private toolbarBudget(): ComposerBarBudget {
    const hasPerm = Boolean(
      this.sessionOptions &&
        (this.sessionOptions.permissionModes.length > 0 || this.sessionOptions.currentPermissionMode.length > 0)
    );
    const hasModel = this.isToolbarActionEnabled('model') && this.hasOptionsPill();
    let labelLen = 0;
    if (hasModel) {
      const display = this.composerModelDisplay();
      labelLen = display.label.length + (display.badge.length > 0 ? display.badge.length + 1 : 0);
    }
    return computeComposerBarBudget({
      barWidthVp: this.toolbarWidthVp,
      paneCompact: this.paneCompact,
      hasCamera: this.isToolbarActionEnabled('add') && this.canUseServiceCollaboration(),
      hasPermission: hasPerm,
      hasModelPill: hasModel,
      modelLabelChars: labelLen,
      hasEffortPill: this.isToolbarActionEnabled('effort') && this.effortMeterState() !== null,
      hasContextRing: Boolean(this.sessionOptions?.contextUsage),
      hasPlanPill: this.planFirst,
      hasRawSend: this.showRawSend,
      hasDictation: this.isToolbarActionEnabled('voice') && this.supportsDictation
    });
  }

  private currentModelLabel(): string {
    const opts = this.sessionOptions;
    if (!opts) {
      return '';
    }
    const found = opts.models.find((m: SessionOptionItem) => m.id === opts.currentModel);
    const base = found?.label || opts.currentModel || '';
    if (!base) {
      return '';
    }
    return opts.currentEffort ? `${base} · ${opts.currentEffort}` : base;
  }

  private currentPermissionLabel(): string {
    const opts = this.sessionOptions;
    if (!opts) {
      return '';
    }
    const found = opts.permissionModes.find((m: SessionOptionItem) => m.id === opts.currentPermissionMode);
    return found?.label || opts.currentPermissionMode || '';
  }

  private activeModelEfforts(): string[] {
    const opts = this.sessionOptions;
    if (!opts) {
      return [];
    }
    return resolveActiveModelEfforts(opts.models, opts.currentModel);
  }

  private hasOptionsPill(): boolean {
    const opts = this.sessionOptions;
    if (!opts) {
      return false;
    }
    return (
      opts.models.length > 0 ||
      opts.currentModel.length > 0 ||
      opts.efforts.length > 0 ||
      opts.currentEffort.length > 0
    );
  }

  private composerModelDisplay(): ComposerModelBadgeDisplay {
    const opts = this.sessionOptions;
    if (!opts) {
      return { badge: '', label: t('session.composer.model') };
    }
    const found = opts.models.find((m: SessionOptionItem) => m.id === opts.currentModel);
    const base = found?.label || opts.currentModel || '';
    if (!base) {
      return { badge: '', label: t('session.composer.model') };
    }
    return formatComposerModelDisplay(opts.currentModel, base);
  }

  private effortMeterState(): EffortMeterState | null {
    const opts = this.sessionOptions;
    if (!opts) {
      return null;
    }
    return computeEffortMeterState(this.activeModelEfforts(), opts.currentEffort || '');
  }

  private effortBarHeight(index: number, total: number): number {
    if (total <= 1) {
      return 11;
    }
    return 5 + index * (9 / (total - 1));
  }

  private effortBarLit(index: number): boolean {
    const state = this.effortMeterState();
    return state !== null && index < state.activeBars;
  }

  private effortBarFill(index: number): ResourceColor {
    const state = this.effortMeterState();
    if (state !== null && index < state.activeBars) {
      return state.isMaxTier ? $r('app.color.orca_green') : appAccent.accent;
    }
    return $r('app.color.orca_muted');
  }

  private optionsPillLabel(): string {
    const model = this.currentModelLabel();
    if (model) {
      return model;
    }
    const effort = this.sessionOptions?.currentEffort || '';
    const fallback = t('session.composer.model');
    return effort ? `${fallback} · ${effort}` : fallback;
  }

  private isElevatedPermissionMode(): boolean {
    const mode = (this.sessionOptions?.currentPermissionMode || '').toLowerCase();
    return (
      mode.includes('full') ||
      mode.includes('bypass') ||
      mode.includes('danger') ||
      mode.includes('yolo')
    );
  }

  private contextUsageLabel(percent: number): string {
    const params: I18nParams = {};
    params['percent'] = Math.round(percent);
    return t('session.composer.contextUsage', params);
  }

  private canUseServiceCollaboration(): boolean {
    return this.supportsAttachments && systemKits.serviceCollaboration.isSupported();
  }

  private collaborationCaptureAccessibilityLabel(): string {
    return getHarmonyLocale().toLowerCase().startsWith('zh')
      ? '跨设备拍照或扫描文档'
      : 'Capture photo or scan from nearby device';
  }

  private handleCollaborationState(stateCode: number, bufferType: string, buffer: ArrayBuffer): void {
    const result = systemKits.serviceCollaboration.handleStateCallback(stateCode, bufferType, buffer);
    if (result.kind === 'attachment' && result.attachment) {
      systemKits.haptics.impact('selection');
      this.onCollaborationAttachment(result.attachment);
    } else if (result.kind === 'error' && result.message) {
      this.onCollaborationError(result.message);
    }
  }

  @Builder
  private collaborationCaptureMenu() {
    Menu() {
      if (deviceInfo.apiAvailable(23)) {
        createCollaborationServiceMenuItems(
          defaultCollaborationServiceFilters(),
          defaultCollaborationReceiveLimit()
        )
      }
    }
  }

  private openOptionSheet(
    kind: 'model' | 'effort' | 'permission' | 'context' | 'add',
    refreshOptions: boolean = false
  ): void {
    systemKits.haptics.impact('light');
    try {
      this.textController.stopEditing();
    } catch {
      // Ignore if TextArea is not mounted (e.g. minimal resting bar)
    }
    if (refreshOptions) {
      this.onRefreshOptions();
    }
    this.optionSheetKind = kind;
    this.optionSheetOpen = true;
  }

  private currentAgentIcon(): Resource | undefined {
    return this.agentId.length > 0 ? resolveAgentIcon(this.agentId) : undefined;
  }

  @Builder
  private modelIcon(size: number, fallbackColor: Resource) {
    if (this.currentAgentIcon() !== undefined) {
      AgentBrandIcon({
        agentId: this.agentId,
        iconSize: size,
        iconRadius: 3
      })
        .flexShrink(0)
    } else {
      SymbolGlyph(AppIcons.MODEL)
        .fontSize(size)
        .fontColor([fallbackColor])
        .flexShrink(0)
    }
  }

  @Builder
  private optionPickerSheet() {
    if (this.optionSheetKind === 'add') {
      AddToMessageSheet({
        supportsAttachments: this.supportsAttachments,
        planFirst: this.planFirst,
        onClose: () => {
          this.optionSheetOpen = false;
        },
        onPickImage: () => this.onPickImage(),
        onPickFile: () => this.onPickFile(),
        onOpenMentions: () => this.setMentionTray(true),
        onOpenSlashMenu: () => this.setSlashMenu(true),
        onTogglePlanFirst: (next: boolean) => this.onTogglePlanFirst(next)
      })
    } else if (this.optionSheetKind === 'effort') {
      EffortPickerSheet({
        sessionOptions: this.sessionOptions,
        optionsLoading: this.optionsLoading,
        onClose: () => {
          this.optionSheetOpen = false;
        },
        onSelectEffort: (effort: string) => {
          this.onSelectModel(this.sessionOptions?.currentModel || '', effort);
        }
      })
    } else if (this.optionSheetKind === 'permission') {
      PermissionModeSheet({
        sessionOptions: this.sessionOptions,
        optionsLoading: this.optionsLoading,
        onClose: () => {
          this.optionSheetOpen = false;
        },
        onSelectPermission: (modeId: string) => this.onSelectPermission(modeId)
      })
    } else if (this.optionSheetKind === 'context') {
      ContextUsageSheet({
        sessionOptions: this.sessionOptions,
        onClose: () => {
          this.optionSheetOpen = false;
        },
        onCompact: () => this.onCompact()
      })
    } else {
      ModelEffortSheet({
        sessionOptions: this.sessionOptions,
        optionsLoading: this.optionsLoading,
        agentId: this.agentId,
        currentModelLabel: this.currentModelLabel(),
        onClose: () => {
          this.optionSheetOpen = false;
        },
        onSelectModel: (modelId: string, effort?: string) => this.onSelectModel(modelId, effort)
      })
    }
  }

  private canUseMinimalRestingBar(): boolean {
    return (
      this.paneCompact &&
      !this.composerFocused &&
      this.value.length === 0 &&
      this.attachments.length === 0 &&
      this.pendingQuote === null &&
      this.keyboardHeightVp === 0 &&
      !this.planFirst &&
      !this.slashMenuForced &&
      !this.mentionTrayOpen &&
      !this.optionSheetOpen &&
      !this.showRawSend &&
      !this.isDictating &&
      !this.isDictationTranscribing &&
      !this.showsStopButton()
    );
  }

  private setComposerFocusedAnimated(focused: boolean): void {
    if (this.composerFocused === focused) {
      return;
    }
    try {
      this.getUIContext().animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }, () => {
        this.composerFocused = focused;
      });
    } catch {
      this.composerFocused = focused;
    }
  }

  private focusComposerTextArea(): void {
    this.setComposerFocusedAnimated(true);
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus(this.composerId);
      } catch {
        // Ignore transient focus unavailability
      }
    }, 30);
  }

  private handleDropText(event: DragEvent): void {
    this.dragOver = false;
    if (!this.composerEnabled || this.sending) {
      return;
    }
    try {
      const data = event.getData();
      if (!data) {
        return;
      }
      const records = data.getRecords();
      const chunks: string[] = [];
      for (const record of records) {
        if (record.getType() === uniformTypeDescriptor.UniformDataType.PLAIN_TEXT) {
          const plain = record as unifiedDataChannel.PlainText;
          const text = plain.textContent;
          if (typeof text === 'string' && text.length > 0) {
            chunks.push(text);
          }
        }
      }
      if (chunks.length > 0) {
        const dropped = chunks.join('\n');
        const nextValue = this.value.length > 0 && !this.value.endsWith('\n') && !this.value.endsWith(' ')
          ? `${this.value} ${dropped}`
          : `${this.value}${dropped}`;
        this.onChange(nextValue);
        systemKits.haptics.impact('light');
        event.setResult(DragResult.DRAG_SUCCESSFUL);
      }
    } catch {
      // Ignore malformed drop payload
    }
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      if (this.activeSlashCommands().length > 0) {
        Column({ space: AppSpacing.XSM }) {
          Row() {
            Text(t('session.composer.quickCommands'))
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_text_tertiary'))
            Blank()
            Button(t('session.composer.close'), { type: ButtonType.Capsule })
              .height(28)
              .padding({ left: 10, right: 10 })
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .backgroundColor($r('app.color.orca_composer_control'))
              .fontColor($r('app.color.orca_muted'))
              .responseRegion({ x: -4, y: -8, width: '115%', height: AppTouch.ICON_BUTTON })
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.setSlashMenu(false);
              })
          }
          .width('100%')

          Scroll() {
            Row({ space: AppSpacing.SM }) {
              ForEach(this.activeSlashCommands(), (cmd: QuickSlashCommand) => {
                Column({ space: AppSpacing.XXS }) {
                  Text(cmd.command)
                    .fontFamily(AppTypography.MONO_FAMILY)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(appAccent.token)
                  Text(cmd.label)
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .alignItems(HorizontalAlign.Start)
                .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                .borderRadius(AppRadius.SURFACE)
                .backgroundColor($r('app.color.orca_composer_control'))
                .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
                .stateStyles({
                  normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                  pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .hoverEffect(HoverEffect.Highlight)
                .accessibilityGroup(true)
                .onClick(() => this.selectSlashCommand(cmd))
              }, (cmd: QuickSlashCommand) => cmd.id + ':' + cmd.command)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .fadingEdge(true)
          .width('100%')
            .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 10, bottom: 10 })
        .borderRadius(AppRadius.CARD)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.RAISED)
        .transition(CARD_APPEAR_TRANSITION)
      }

      if (this.mentionTrayOpen) {
        Column({ space: AppSpacing.XSM }) {
          Row({ space: AppSpacing.SM }) {
            Text(t('session.composer.mentionTrayTitle'))
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_text_tertiary'))
            Blank()
            Button(t('session.composer.close'), { type: ButtonType.Capsule })
              .height(28)
              .padding({ left: 10, right: 10 })
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .backgroundColor($r('app.color.orca_composer_control'))
              .fontColor($r('app.color.orca_muted'))
              .responseRegion({ x: -4, y: -8, width: '115%', height: AppTouch.ICON_BUTTON })
              .stateEffect(false)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                this.setMentionTray(false);
              })
          }
          .width('100%')

          AppTextField({
            value: this.mentionFilter,
            placeholder: t('session.composer.filterMentions'),
            fieldHeight: 38,
            fieldRadius: AppRadius.CONTROL,
            showClearButton: true,
            onChange: (val: string) => {
              this.mentionFilter = val;
            }
          })

          Scroll() {
            Row({ space: AppSpacing.SM }) {
              ForEach(this.filteredCrossHostBotMentions(), (bot: CrossHostBotMentionCandidate) => {
                Button(bot.label, { type: ButtonType.Capsule })
                  .height(32)
                  .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.accent)
                  .backgroundColor($r('app.color.orca_composer_control'))
                  .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
                  .responseRegion({ x: 0, y: -6, width: '100%', height: AppTouch.ICON_BUTTON })
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  .stateEffect(false)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => this.insertMention(bot.token))
              }, (bot: CrossHostBotMentionCandidate) => `${bot.hostId}:${bot.botId}`)
              ForEach(this.filteredMentions(), (token: string) => {
                Button(token, { type: ButtonType.Capsule })
                  .height(32)
                  .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor(appAccent.token)
                  .backgroundColor($r('app.color.orca_composer_control'))
                  .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
                  .responseRegion({ x: 0, y: -6, width: '100%', height: AppTouch.ICON_BUTTON })
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  .stateEffect(false)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => this.insertMention(token))
              }, (token: string) => token)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .fadingEdge(true)
          .width('100%')
            .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 10, bottom: 10 })
        .borderRadius(AppRadius.CARD)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.RAISED)
        .transition(CARD_APPEAR_TRANSITION)
      }

      if (this.canUseMinimalRestingBar()) {
        Row({ space: AppSpacing.SM }) {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(AppIconSize.LG)
                .fontWeight(FontWeight.Medium)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width('100%')
            .height('100%')
          }
          .width(36)
          .height(36)
          .padding(0)
          .flexShrink(0)
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
          .enabled(this.composerEnabled && !this.sending)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .accessibilityText(t('session.composer.addToMessage'))
          .onClick(() => {
            this.openOptionSheet('add');
          })

          Text(this.effectivePlaceholder())
            .fontSize($r('app.float.orca_field_size'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.focusComposerTextArea();
            })

          if (this.isToolbarActionEnabled('model') && this.hasOptionsPill()) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                this.modelIcon(AppIconSize.MD, $r('app.color.orca_muted'))
              }
              .width('100%')
              .height('100%')
            }
            .width(34)
            .height(34)
            .padding(0)
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .accessibilityText(this.optionsPillLabel())
            .onClick(() => {
              this.openOptionSheet('model', true);
            })
          }

          if (this.effortMeterState() !== null) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: 2.5 }) {
                Column()
                  .width(3)
                  .height(this.effortBarHeight(0, this.effortMeterState()?.totalBars ?? 1))
                  .borderRadius(1.5)
                  .backgroundColor(this.effortBarFill(0))
                  .opacity(this.effortBarLit(0) ? 1 : 0.32)
                if ((this.effortMeterState()?.totalBars ?? 0) >= 2) {
                  Column()
                    .width(3)
                    .height(this.effortBarHeight(1, this.effortMeterState()?.totalBars ?? 2))
                    .borderRadius(1.5)
                    .backgroundColor(this.effortBarFill(1))
                    .opacity(this.effortBarLit(1) ? 1 : 0.32)
                }
                if ((this.effortMeterState()?.totalBars ?? 0) >= 3) {
                  Column()
                    .width(3)
                    .height(this.effortBarHeight(2, this.effortMeterState()?.totalBars ?? 3))
                    .borderRadius(1.5)
                    .backgroundColor(this.effortBarFill(2))
                    .opacity(this.effortBarLit(2) ? 1 : 0.32)
                }
                if ((this.effortMeterState()?.totalBars ?? 0) >= 4) {
                  Column()
                    .width(3)
                    .height(this.effortBarHeight(3, this.effortMeterState()?.totalBars ?? 4))
                    .borderRadius(1.5)
                    .backgroundColor(this.effortBarFill(3))
                    .opacity(this.effortBarLit(3) ? 1 : 0.32)
                }
              }
              .alignItems(VerticalAlign.Bottom)
              .height(14)
            }
            .height(34)
            .padding({ left: 8, right: 8 })
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_composer_control')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .accessibilityText(
              `${t('session.composer.reasoningEffort')}, ${this.effortMeterState()?.shortLabel || t('session.composer.options')}`
            )
            .onClick(() => {
              this.openOptionSheet('effort', true);
            })
          }

          if (this.supportsDictation && this.isToolbarActionEnabled('voice')) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(AppIcons.VOICE)
                  .fontSize(AppIconSize.LG)
                  .fontColor([$r('app.color.orca_foreground')])
              }
              .width('100%')
              .height('100%')
            }
            .width(36)
            .height(36)
            .padding(0)
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .accessibilityText(t('session.composer.startDictation'))
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onToggleDictation();
            })
          }
        }
        .width('100%')
        .padding({ left: 6, right: 6, top: 6, bottom: 6 })
        .borderRadius(AppRadius.FLOATING)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
        .shadow(AppShadow.HAIRLINE)
        .alignItems(VerticalAlign.Center)
        .transition(INLINE_SWAP_TRANSITION)
      } else {
        Column({ space: AppSpacing.SM }) {
        if (this.sessionOptions?.contextUsage && this.sessionOptions.contextUsage.percent >= 80) {
          Row({ space: AppSpacing.XSM }) {
            SymbolGlyph(AppIcons.COMPACT)
              .fontSize(AppIconSize.XS)
              .fontColor([
                this.sessionOptions.contextUsage.percent >= 80
                  ? $r('app.color.orca_question_text')
                  : $r('app.color.orca_text_tertiary')
              ])
            Text(this.contextUsageLabel(this.sessionOptions.contextUsage.percent))
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor(
                this.sessionOptions.contextUsage.percent >= 80
                  ? $r('app.color.orca_question_text')
                  : $r('app.color.orca_text_tertiary')
              )
              .flexShrink(1)
              .constraintSize({ minWidth: 0 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            Blank()
            Button(t('session.composer.compact'), { type: ButtonType.Capsule })
              .height(24)
              .padding({ left: 10, right: 10 })
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor(appAccent.accent)
              .backgroundColor($r('app.color.orca_composer_control'))
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .responseRegion({ x: -4, y: -10, width: '115%', height: AppTouch.ICON_BUTTON })
              .stateEffect(false)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.onCompact();
              })
          }
          .width('100%')
          .padding({ left: AppSpacing.SM, right: AppSpacing.XSM, top: AppSpacing.XXS })
          .alignItems(VerticalAlign.Center)
        }

        if (this.pendingQuote !== null) {
          Row({ space: AppSpacing.SM }) {
            Column()
              .width(3)
              .constraintSize({ minHeight: 32 })
              .borderRadius(2)
              .backgroundColor(appAccent.accent)
            Column({ space: 2 }) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.arrowshape_turn_up_left'))
                  .fontSize(AppIconSize.XS)
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .fontColor([appAccent.accent])
                Text(this.replyingToLabel(this.pendingQuote.sourceLabel))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.accent)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text(this.pendingQuote.text)
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight(17)
                .fontColor($r('app.color.orca_muted'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .alignItems(HorizontalAlign.Start)

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph(AppIcons.CLOSE)
                .fontSize(AppIconSize.SM)
                .fontColor([$r('app.color.orca_muted')])
            }
            .width(26)
            .height(26)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -6, y: -6, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(t('session.composer.clearQuote'))
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onClearQuote();
            })
          }
          .width('100%')
          .padding({ left: AppSpacing.SM, right: AppSpacing.XSM, top: AppSpacing.XS, bottom: AppSpacing.XS })
          .margin({ bottom: AppSpacing.XS })
          .backgroundColor($r('app.color.orca_chat_panel'))
          .borderRadius(AppRadius.SURFACE)
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .alignItems(VerticalAlign.Center)
          .transition(CARD_APPEAR_TRANSITION)
        }

        AttachmentStrip({
          attachments: this.attachments,
          disabled: this.sending || !this.composerEnabled,
          resolvedThumbnails: this.resolvedThumbnails,
          loadingThumbnailKeys: this.loadingThumbnailKeys,
          onRemove: this.onRemoveAttachment,
          onRequestThumbnailRestore: this.onRequestThumbnailRestore
        })

        TextArea({
          text: this.value,
          placeholder: this.effectivePlaceholder(),
          controller: this.textController
        })
          .id(this.composerId)
          .width('100%')
          .constraintSize({
            minHeight: AppTouch.ICON_BUTTON,
            maxHeight: this.paneCompact && this.keyboardHeightVp > 0 ? 96 : 140
          })
          .fontSize($r('app.float.orca_field_size'))
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_text_tertiary'))
          .backgroundColor(Color.Transparent)
          .borderRadius(AppRadius.SURFACE)
          .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XSM, bottom: AppSpacing.XS })
          .enabled(this.composerEnabled)
          .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
            this.onSelectionChange(selectionStart, selectionEnd);
          })
          .onChange((text: string) => {
            this.onChange(text);
            if (!text.startsWith('/') && this.slashMenuForced) {
              this.setSlashMenu(false);
            }
          })
          .onEditChange((isEditing: boolean) => {
            if (!isEditing && this.value.length === 0) {
              this.setComposerFocusedAnimated(false);
            } else if (isEditing) {
              this.setComposerFocusedAnimated(true);
            }
          })

        if (this.paneCompact && (this.planFirst || this.showRawSend)) {
          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(AppSpacing.XSM), cross: LengthMetrics.vp(AppSpacing.XSM) }
          }) {
            if (this.planFirst) {
              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XS }) {
                  SymbolGlyph(AppIcons.PLAN)
                    .fontSize(AppIconSize.XS)
                    .fontColor([appAccent.token])
                  Text(t('session.composer.plan'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(appAccent.token)
                    .maxLines(1)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  SymbolGlyph(AppIcons.CLOSE)
                    .fontSize(AppIconSize.XS)
                    .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                    .fontColor([appAccent.token])
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(30)
              .padding({ left: 10, right: 10 })
              .backgroundColor(appAccent.tokenBg)
              .border({ width: 0.5, color: appAccent.accent })
              .responseRegion({ x: -2, y: -7, width: '108%', height: AppTouch.ICON_BUTTON })
              .stateEffect(false)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.onTogglePlanFirst(false);
              })
            }
            if (this.showRawSend) {
              Button(t('session.composer.rawSend'), { type: ButtonType.Capsule })
                .height(30)
                .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .backgroundColor($r('app.color.orca_composer_control'))
                .fontColor($r('app.color.orca_foreground'))
                .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
                .responseRegion({ x: 0, y: -7, width: '100%', height: AppTouch.ICON_BUTTON })
                .enabled(this.canSend())
                .opacity(this.canSend() ? 1 : AppFeedback.DISABLED_OPACITY)
                .stateEffect(false)
                .stateStyles({
                  normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                  pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .onClick(() => {
                  systemKits.haptics.impact('light');
                  this.onSend(this.value, this.attachments, false);
                })
            }
          }
          .width('100%')
          .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
        }

        Row({ space: this.toolbarBudget().gapVp }) {
          if (this.isToolbarActionEnabled('add')) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(AppIconSize.LG)
                  .fontWeight(FontWeight.Medium)
                  .fontColor([$r('app.color.orca_foreground')])
              }
              .width('100%')
              .height('100%')
            }
            .width(38)
            .height(38)
            .padding(0)
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .enabled(this.composerEnabled && !this.sending)
            .opacity(this.composerEnabled && !this.sending ? 1 : AppFeedback.DISABLED_OPACITY)
            .responseRegion({ x: -3, y: -3, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_composer_control')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(t('session.composer.addToMessage'))
            .onClick(() => {
              this.openOptionSheet('add');
            })
          }

          if (this.toolbarBudget().showCameraInline) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.camera'))
                  .fontSize(AppIconSize.MD)
                  .fontColor([$r('app.color.orca_foreground')])
              }
              .width('100%')
              .height('100%')
            }
            .width(34)
            .height(34)
            .padding(0)
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .enabled(this.composerEnabled && !this.sending)
            .opacity(this.composerEnabled && !this.sending ? 1 : AppFeedback.DISABLED_OPACITY)
            .responseRegion({ x: -5, y: -5, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_composer_control')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(this.collaborationCaptureAccessibilityLabel())
            .bindMenu(this.collaborationCaptureMenu())
          }

          if (this.sessionOptions && (this.sessionOptions.permissionModes.length > 0 || this.sessionOptions.currentPermissionMode.length > 0)) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(AppIcons.PERMISSION)
                  .fontSize(AppIconSize.MD)
                  .fontColor([
                    this.isElevatedPermissionMode()
                      ? $r('app.color.orca_question_text')
                      : this.sessionOptions.currentPermissionMode &&
                        this.sessionOptions.currentPermissionMode !== 'default'
                        ? appAccent.accent
                        : $r('app.color.orca_muted')
                  ])
              }
              .width('100%')
              .height('100%')
            }
            .width(34)
            .height(34)
            .padding(0)
            .flexShrink(0)
            .backgroundColor(
              this.isElevatedPermissionMode()
                ? $r('app.color.orca_question_tint')
                : $r('app.color.orca_composer_control')
            )
            .border({
              width: 0.5,
              color: this.isElevatedPermissionMode()
                ? $r('app.color.orca_question')
                : $r('app.color.orca_composer_border')
            })
            .responseRegion({ x: -5, y: -5, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: {
                .backgroundColor(
                  this.isElevatedPermissionMode()
                    ? $r('app.color.orca_question_tint')
                    : $r('app.color.orca_composer_control')
                )
              },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(this.currentPermissionLabel() || t('session.composer.permissionMode'))
            .onClick(() => {
              this.openOptionSheet('permission', true);
            })
          }

          if (this.isToolbarActionEnabled('model') && this.hasOptionsPill()) {
            if (this.toolbarBudget().modelPillMode === 'icon') {
              Button({ type: ButtonType.Circle }) {
                Stack({ alignContent: Alignment.Center }) {
                  this.modelIcon(AppIconSize.MD, $r('app.color.orca_foreground'))
                }
                .width('100%')
                .height('100%')
              }
              .width(34)
              .height(34)
              .padding(0)
              .flexShrink(0)
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
              .responseRegion({ x: -5, y: -5, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .hoverEffect(HoverEffect.Scale)
              .accessibilityText(this.optionsPillLabel())
              .onClick(() => {
                this.openOptionSheet('model', true);
              })
            } else {
              Button({ type: ButtonType.Capsule }) {
                Flex({
                  direction: FlexDirection.Row,
                  alignItems: ItemAlign.Center,
                  space: { main: LengthMetrics.vp(AppSpacing.XS) }
                }) {
                  this.modelIcon(AppIconSize.SM, $r('app.color.orca_muted'))
                  if (this.composerModelDisplay().badge.length > 0) {
                    Text(this.composerModelDisplay().badge)
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(appAccent.accent)
                      .backgroundColor(appAccent.tokenBg)
                      .borderRadius(4)
                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  Text(this.composerModelDisplay().label)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ minWidth: 0, maxWidth: this.toolbarBudget().modelMaxWidthVp })
                    .flexShrink(1)
                }
                .width('auto')
                .clip(true)
              }
              .height(34)
              .padding({ left: 10, right: 10 })
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
              .accessibilityText(this.composerModelDisplay().label)
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
              .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                this.openOptionSheet('model', true);
              })
            }
          }

          if (this.effortMeterState() !== null && this.toolbarBudget().effortPillMode !== 'hidden') {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: 5 }) {
                Row({ space: 2.5 }) {
                  Column()
                    .width(3)
                    .height(this.effortBarHeight(0, this.effortMeterState()?.totalBars ?? 1))
                    .borderRadius(1.5)
                    .backgroundColor(this.effortBarFill(0))
                    .opacity(this.effortBarLit(0) ? 1 : 0.32)
                  if ((this.effortMeterState()?.totalBars ?? 0) >= 2) {
                    Column()
                      .width(3)
                      .height(this.effortBarHeight(1, this.effortMeterState()?.totalBars ?? 2))
                      .borderRadius(1.5)
                      .backgroundColor(this.effortBarFill(1))
                      .opacity(this.effortBarLit(1) ? 1 : 0.32)
                  }
                  if ((this.effortMeterState()?.totalBars ?? 0) >= 3) {
                    Column()
                      .width(3)
                      .height(this.effortBarHeight(2, this.effortMeterState()?.totalBars ?? 3))
                      .borderRadius(1.5)
                      .backgroundColor(this.effortBarFill(2))
                      .opacity(this.effortBarLit(2) ? 1 : 0.32)
                  }
                  if ((this.effortMeterState()?.totalBars ?? 0) >= 4) {
                    Column()
                      .width(3)
                      .height(this.effortBarHeight(3, this.effortMeterState()?.totalBars ?? 4))
                      .borderRadius(1.5)
                      .backgroundColor(this.effortBarFill(3))
                      .opacity(this.effortBarLit(3) ? 1 : 0.32)
                  }
                }
                .alignItems(VerticalAlign.Bottom)
                .height(14)
                .flexShrink(0)

                if (
                  this.toolbarBudget().effortPillMode === 'full' &&
                  (this.effortMeterState()?.shortLabel.length ?? 0) > 0
                ) {
                  Text(this.effortMeterState()?.shortLabel ?? '')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(
                      this.effortMeterState()?.isMaxTier
                        ? $r('app.color.orca_green')
                        : $r('app.color.orca_muted')
                    )
                    .maxLines(1)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    .flexShrink(0)
                }
              }
              .alignItems(VerticalAlign.Center)
            }
            .height(34)
            .padding({ left: 9, right: 9 })
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_composer_control')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .hoverEffect(HoverEffect.Highlight)
            .accessibilityText(
              `${t('session.composer.reasoningEffort')}, ${this.effortMeterState()?.shortLabel || t('session.composer.options')}`
            )
            .onClick(() => {
              this.openOptionSheet('effort', true);
            })
          }

          if (this.sessionOptions?.contextUsage) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                Progress({
                  value: Math.max(2, Math.min(100, Math.round(this.sessionOptions.contextUsage.percent))),
                  total: 100,
                  type: ProgressType.Ring
                })
                  .width(AppIconSize.LG)
                  .height(AppIconSize.LG)
                  .color(
                    this.sessionOptions.contextUsage.percent >= 80
                      ? $r('app.color.orca_question')
                      : appAccent.accent
                  )
                  .backgroundColor($r('app.color.orca_separator'))
                  .style({ strokeWidth: 2.5 })
              }
              .width('100%')
              .height('100%')
            }
            .width(34)
            .height(34)
            .padding(0)
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .responseRegion({ x: -5, y: -5, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_composer_control')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(this.contextUsageLabel(this.sessionOptions.contextUsage.percent))
            .onClick(() => {
              this.openOptionSheet('context', true);
            })
          }

          if (this.toolbarBudget().planPillMode === 'full') {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: AppSpacing.XS }) {
                SymbolGlyph(AppIcons.PLAN)
                  .fontSize(AppIconSize.XS)
                  .fontColor([appAccent.token])
                Text(t('session.composer.plan'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.token)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                SymbolGlyph(AppIcons.CLOSE)
                  .fontSize(AppIconSize.XS)
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .fontColor([appAccent.token])
              }
              .alignItems(VerticalAlign.Center)
            }
            .height(34)
            .padding({ left: 10, right: 10 })
            .flexShrink(0)
            .backgroundColor(appAccent.tokenBg)
            .border({ width: 0.5, color: appAccent.accent })
            .responseRegion({ x: -2, y: -5, width: '108%', height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onTogglePlanFirst(false);
            })
          } else if (this.toolbarBudget().planPillMode === 'icon') {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(AppIcons.PLAN)
                  .fontSize(AppIconSize.MD)
                  .fontColor([appAccent.token])
              }
              .width('100%')
              .height('100%')
            }
            .width(34)
            .height(34)
            .padding(0)
            .flexShrink(0)
            .backgroundColor(appAccent.tokenBg)
            .border({ width: 0.5, color: appAccent.accent })
            .responseRegion({ x: -5, y: -5, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .accessibilityText(t('session.composer.plan'))
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onTogglePlanFirst(false);
            })
          }

          Blank()

          if (this.toolbarBudget().showRawSend) {
            Button(t('session.composer.rawSend'), { type: ButtonType.Capsule })
              .height(36)
              .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
              .flexShrink(0)
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.orca_composer_control'))
              .fontColor($r('app.color.orca_foreground'))
              .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
              .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.ICON_BUTTON })
              .enabled(this.canSend())
              .opacity(this.canSend() ? 1 : AppFeedback.DISABLED_OPACITY)
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .hoverEffect(HoverEffect.Highlight)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.onSend(this.value, this.attachments, false);
              })
          }

          if (this.supportsDictation && this.isToolbarActionEnabled('voice')) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.isDictationTranscribing) {
                  AppActivityGlyph({
                    state: 'working',
                    glyphSize: AppIconSize.SM,
                    accentColor: $r('app.color.orca_foreground')
                  })
                } else {
                  SymbolGlyph(this.isDictating ? AppIcons.VOICE_STOP : AppIcons.VOICE)
                    .fontSize(this.isDictating ? AppIconSize.SM : AppIconSize.LG)
                    .fontColor([
                      this.isDictating
                        ? $r('app.color.orca_on_destructive')
                        : $r('app.color.orca_foreground')
                    ])
                    .symbolEffect(new PulseSymbolEffect(), this.isDictating)
                }
              }
              .width('100%')
              .height('100%')
            }
            .width(38)
            .height(38)
            .padding(0)
            .flexShrink(0)
            .backgroundColor(
              this.isDictating
                ? $r('app.color.orca_destructive')
                : $r('app.color.orca_composer_control')
            )
            .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
            .enabled(this.composerEnabled && !this.sending && !this.isDictationTranscribing)
            .opacity(this.composerEnabled && !this.sending && !this.isDictationTranscribing ? 1 : AppFeedback.DISABLED_OPACITY)
            .responseRegion({ x: -3, y: -3, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: {
                .backgroundColor(
                  this.isDictating
                    ? $r('app.color.orca_destructive')
                    : $r('app.color.orca_composer_control')
                )
              },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(
              this.isDictationTranscribing
                ? t('session.composer.transcribingPlaceholder')
                : (this.isDictating
                  ? t('session.composer.stopDictation')
                  : (this.dictationEngine === 'desktop'
                    ? t('session.composer.startDesktopDictation')
                    : t('session.composer.startDictation')))
            )
            .gesture(
              LongPressGesture({ repeat: false }).onAction(() => {
                if (!this.isDictating && !this.isDictationTranscribing) {
                  systemKits.haptics.impact('selection');
                  this.onToggleDictationEngine();
                }
              })
            )
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onToggleDictation();
            })
          }

          if (this.showsStopButton()) {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.stopping) {
                  AppActivityGlyph({
                    state: 'working',
                    glyphSize: AppIconSize.MD,
                    accentColor: $r('app.color.orca_button_primary_fg')
                  })
                    .transition(CONTROL_SWAP_TRANSITION)
                } else {
                  SymbolGlyph(AppIcons.VOICE_STOP)
                    .fontSize(AppIconSize.MD)
                    .fontColor([
                      this.stopping
                        ? $r('app.color.orca_button_disabled_fg')
                        : $r('app.color.orca_button_primary_fg')
                    ])
                    .transition(CONTROL_SWAP_TRANSITION)
                }
              }
              .width('100%')
              .height('100%')
            }
            .width(38)
            .height(38)
            .padding(0)
            .flexShrink(0)
            .backgroundColor(this.stopping ? $r('app.color.orca_button_disabled_bg') : appAccent.primaryBg)
            .enabled(!this.stopping)
            .opacity(1)
            .responseRegion({ x: -3, y: -3, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(this.stopping ? 1 : 0.84) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(
              this.stopping ? t('chat.stopButton.stoppingState') : t('chat.stopButton.stopAgent')
            )
            .onClick(() => {
              if (!this.stopping) {
                systemKits.haptics.impact('light');
                this.onStop();
              }
            })
          } else {
            Button({ type: ButtonType.Circle }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.sending) {
                  AppActivityGlyph({
                    state: 'working',
                    glyphSize: AppIconSize.MD,
                    accentColor: $r('app.color.orca_button_primary_fg')
                  })
                    .transition(CONTROL_SWAP_TRANSITION)
                } else {
                  SymbolGlyph($r('sys.symbol.arrow_up'))
                    .fontSize(AppIconSize.LG)
                    .fontWeight(FontWeight.Bold)
                    .fontColor([
                      this.canSend()
                        ? $r('app.color.orca_button_primary_fg')
                        : $r('app.color.orca_button_disabled_fg')
                    ])
                    .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.sendBounceTrigger)
                    .transition(CONTROL_SWAP_TRANSITION)
                }
              }
              .width('100%')
              .height('100%')
            }
            .width(38)
            .height(38)
            .padding(0)
            .flexShrink(0)
            .backgroundColor(this.canSend() ? appAccent.primaryBg : $r('app.color.orca_button_disabled_bg'))
            .enabled(this.canSend())
            .opacity(1)
            .responseRegion({ x: -3, y: -3, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(this.canSend() ? 0.84 : 1) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(this.sending ? t('session.composer.sending') : t('session.composer.sendMessage'))
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.sendBounceTrigger++;
              this.setSlashMenu(false);
              this.onSend(this.value, this.attachments, true);
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          if (typeof newArea.width === 'number' && Number.isFinite(newArea.width) && newArea.width > 0) {
            if (Math.abs(this.toolbarWidthVp - newArea.width) >= 1) {
              this.toolbarWidthVp = newArea.width;
            }
          }
        })
      }
      .width('100%')
      .padding({
        left: this.paneCompact ? AppSpacing.XSM : 10,
        right: this.paneCompact ? AppSpacing.XSM : 10,
        top: AppSpacing.XSM,
        bottom: AppSpacing.SM
      })
      .borderRadius(AppRadius.FLOATING)
      .backgroundColor($r('app.color.orca_composer_surface'))
      .border({
        width: this.dragOver ? 1.5 : 0.5,
        color: this.dragOver ? appAccent.accent : $r('app.color.orca_composer_border')
      })
      .shadow(AppShadow.HAIRLINE)
      .allowDrop([uniformTypeDescriptor.UniformDataType.PLAIN_TEXT])
      .onDragEnter(() => {
        this.dragOver = true;
      })
      .onDragLeave(() => {
        this.dragOver = false;
      })
      .onDrop((event: DragEvent) => {
        this.handleDropText(event);
      })
      .transition(INLINE_SWAP_TRANSITION)
      }

      if (this.canUseServiceCollaboration()) {
        CollaborationServiceStateDialog({
          onState: (stateCode: number, bufferType: string, buffer: ArrayBuffer) => {
            this.handleCollaborationState(stateCode, bufferType, buffer);
          }
        })
      }
    }
    .width('100%')
    .padding({
      left: 10,
      right: 10,
      top: AppSpacing.XS,
      bottom: this.keyboardHeightVp > 0 ? AppSpacing.XS : AppSpacing.SM
    })
    .backgroundColor($r('app.color.orca_chat_canvas'))
    .keyboardShortcut('\n', [ModifierKey.CTRL], () => {
      if (this.canSend()) {
        systemKits.haptics.impact('light');
        this.setSlashMenu(false);
        this.onSend(this.value, this.attachments, true);
      }
    })
    .bindSheet(
      this.optionSheetOpen!!,
      this.optionPickerSheet(),
      appSheetOptions(getWindowMetrics().windowBreakpoint, SheetSize.MEDIUM)
    )
  }
}
