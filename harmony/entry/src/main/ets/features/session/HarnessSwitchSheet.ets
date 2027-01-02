import { I18nParams, tDynamic } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

export interface HarnessSwitchModelOption {
  id: string;
  label: string;
  isDefault?: boolean;
}

export interface HarnessSwitchAgentOption {
  agentId: string;
  label: string;
  models?: HarnessSwitchModelOption[];
}

export interface HarnessSwitchTarget {
  agentId: string;
  agentLabel: string;
  modelId: string;
  modelLabel: string;
  changedVia?: string;
}

export type HarnessSwitchUnavailableReason =
  | ''
  | 'host-outdated'
  | 'host-unsupported'
  | 'host-unreachable';

@ComponentV2
export struct HarnessSwitchSheet {
  @Param agents: HarnessSwitchAgentOption[] = [];
  @Param currentAgentId: string = '';
  @Param currentAgentLabel: string = '';
  @Param currentModelId: string = '';
  @Param currentModelLabel: string = '';
  @Param stagedTarget: HarnessSwitchTarget | null = null;
  @Param hostName: string = '';
  @Param busy: boolean = false;
  @Param unavailableReason: HarnessSwitchUnavailableReason = '';
  @Param inventoryFailed: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onConfirm: (target: HarnessSwitchTarget) => void = () => {};
  @Event onCancel: () => void = () => {};
  @Event onClearStaged: () => void = () => {};
  @Event onRetryInventory: () => void = () => {};

  @Local private selectedAgentId: string = '';
  @Local private selectedModelId: string = '';
  @Local private modelQuery: string = '';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  aboutToAppear(): void {
    this.syncDraftFromProps();
  }

  @Monitor('currentAgentId', 'currentModelId', 'stagedTarget')
  private onTargetPropsChanged(): void {
    this.syncDraftFromProps();
  }

  private syncDraftFromProps(): void {
    if (this.stagedTarget !== null && this.stagedTarget.agentId.length > 0) {
      this.selectedAgentId = this.stagedTarget.agentId;
      this.selectedModelId = this.stagedTarget.modelId;
    } else {
      this.selectedAgentId = this.currentAgentId;
      this.selectedModelId = this.currentModelId;
    }
    this.modelQuery = '';
  }

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private displayAgentList(): HarnessSwitchAgentOption[] {
    if (this.agents.length > 0) {
      return this.agents;
    }
    if (this.currentAgentId.length > 0) {
      return [{
        agentId: this.currentAgentId,
        label: this.currentAgentLabel || this.currentAgentId
      }];
    }
    return [];
  }

  private selectedAgentOption(): HarnessSwitchAgentOption | null {
    const list = this.displayAgentList();
    for (let i = 0; i < list.length; i++) {
      if (list[i].agentId === this.selectedAgentId) {
        return list[i];
      }
    }
    return list.length > 0 ? list[0] : null;
  }

  private modelsForSelectedAgent(): HarnessSwitchModelOption[] {
    const agent = this.selectedAgentOption();
    if (!agent || !agent.models || agent.models.length === 0) {
      return [];
    }
    return agent.models;
  }

  private filteredModels(): HarnessSwitchModelOption[] {
    const models = this.modelsForSelectedAgent();
    const query = this.modelQuery.trim().toLowerCase();
    if (query.length === 0) {
      return models;
    }
    return models.filter((m: HarnessSwitchModelOption) =>
      m.label.toLowerCase().includes(query) || m.id.toLowerCase().includes(query)
    );
  }

  private resolveModelLabel(models: HarnessSwitchModelOption[], modelId: string): string {
    if (modelId.length === 0) {
      return '';
    }
    for (let i = 0; i < models.length; i++) {
      if (models[i].id === modelId) {
        return models[i].label;
      }
    }
    if (this.stagedTarget !== null && this.stagedTarget.modelId === modelId) {
      return this.stagedTarget.modelLabel || modelId;
    }
    if (this.currentModelId === modelId) {
      return this.currentModelLabel || modelId;
    }
    return modelId;
  }

  private pickAgent(entry: HarnessSwitchAgentOption): void {
    if (this.busy || this.unavailableReason === 'host-unreachable') {
      return;
    }
    if (this.unavailableReason.length > 0 && entry.agentId !== this.currentAgentId) {
      return;
    }
    systemKits.haptics.impact('selection');
    this.selectedAgentId = entry.agentId;
    this.modelQuery = '';
    if (entry.agentId === this.currentAgentId) {
      this.selectedModelId = this.currentModelId;
    } else if (this.stagedTarget !== null && entry.agentId === this.stagedTarget.agentId) {
      this.selectedModelId = this.stagedTarget.modelId;
    } else if (entry.models && entry.models.length > 0) {
      let defaultId = '';
      for (let i = 0; i < entry.models.length; i++) {
        if (entry.models[i].isDefault) {
          defaultId = entry.models[i].id;
          break;
        }
      }
      this.selectedModelId = defaultId || entry.models[0].id;
    } else {
      this.selectedModelId = '';
    }
  }

  private pickModel(model: HarnessSwitchModelOption): void {
    if (this.busy || this.unavailableReason === 'host-unreachable') {
      return;
    }
    systemKits.haptics.impact('selection');
    this.selectedModelId = model.id;
  }

  private hasStagedTarget(): boolean {
    return this.stagedTarget !== null && this.stagedTarget.agentId.length > 0;
  }

  private currentSummaryText(): string {
    const agent = this.currentAgentLabel || this.currentAgentId;
    if (this.currentModelLabel.length > 0) {
      return `${agent} · ${this.currentModelLabel}`;
    }
    if (this.currentModelId.length > 0) {
      return `${agent} · ${this.currentModelId}`;
    }
    return agent;
  }

  private stagedSummaryText(): string {
    if (!this.stagedTarget) {
      return '';
    }
    const agent = this.stagedTarget.agentLabel || this.stagedTarget.agentId;
    const model = this.stagedTarget.modelLabel || this.stagedTarget.modelId;
    const base = model.length > 0 ? `${agent} · ${model}` : agent;
    if (this.stagedTarget.changedVia === 'cli') {
      return `${base} · ${tDynamic('session.harnessSwitch.viaCli', undefined, 'via CLI')}`;
    }
    return base;
  }

  private lockBannerText(): string {
    const host = this.hostName || tDynamic('session.harnessSwitch.thisServer', undefined, 'this server');
    if (this.unavailableReason === 'host-outdated') {
      const params: I18nParams = {};
      params['host'] = host;
      return tDynamic(
        'session.harnessSwitch.hostOutdated',
        params,
        'Switching needs a newer version on {{host}}'
      );
    }
    if (this.unavailableReason === 'host-unsupported') {
      if (this.hostName.length > 0) {
        const params: I18nParams = {};
        params['host'] = this.hostName;
        return tDynamic(
          'session.harnessSwitch.hostUnsupported',
          params,
          "{{host}} can't switch agents yet"
        );
      }
      return tDynamic(
        'session.harnessSwitch.serverUnsupported',
        undefined,
        "This server can't switch agents yet"
      );
    }
    if (this.unavailableReason === 'host-unreachable') {
      const params: I18nParams = {};
      params['host'] = host;
      return tDynamic(
        'session.harnessSwitch.hostUnreachable',
        params,
        "Can't reach {{host}}"
      );
    }
    return '';
  }

  private noModelsMatchText(): string {
    const params: I18nParams = {};
    params['query'] = this.modelQuery.trim();
    return tDynamic(
      'session.harnessSwitch.noModelsMatch',
      params,
      'No models match “{{query}}”'
    );
  }

  private isAgentRowDisabled(entry: HarnessSwitchAgentOption): boolean {
    if (this.busy || this.unavailableReason === 'host-unreachable') {
      return true;
    }
    return this.unavailableReason.length > 0 && entry.agentId !== this.currentAgentId;
  }

  private canConfirm(): boolean {
    if (this.busy || this.selectedAgentId.length === 0) {
      return false;
    }
    if (this.unavailableReason === 'host-unreachable') {
      return false;
    }
    if (this.unavailableReason.length > 0 && this.selectedAgentId !== this.currentAgentId) {
      return false;
    }
    const staged = this.stagedTarget;
    const hasStaged = staged !== null && staged.agentId.length > 0;
    const baselineAgent = hasStaged && staged !== null ? staged.agentId : this.currentAgentId;
    const baselineModel = hasStaged && staged !== null ? staged.modelId : this.currentModelId;
    return this.selectedAgentId !== baselineAgent || this.selectedModelId !== baselineModel;
  }

  private canClearStaged(): boolean {
    return this.hasStagedTarget() && !this.busy && this.unavailableReason !== 'host-unreachable';
  }

  private handleConfirm(): void {
    if (!this.canConfirm()) {
      return;
    }
    const agent = this.selectedAgentOption();
    const agentId = agent ? agent.agentId : this.selectedAgentId;
    const agentLabel = agent ? agent.label : agentId;
    const models = agent && agent.models ? agent.models : [];
    const modelLabel = this.resolveModelLabel(models, this.selectedModelId);
    systemKits.haptics.impact('medium');
    if (agentId === this.currentAgentId && this.selectedModelId === this.currentModelId && this.hasStagedTarget()) {
      this.onClearStaged();
      return;
    }
    const target: HarnessSwitchTarget = {
      agentId: agentId,
      agentLabel: agentLabel,
      modelId: this.selectedModelId,
      modelLabel: modelLabel
    };
    this.onConfirm(target);
  }

  @Builder
  private agentGlyph(agentId: string, size: number) {
    if (agentId.length > 0 && resolveAgentIcon(agentId) !== undefined) {
      AgentBrandIcon({
        agentId: agentId,
        iconSize: size,
        iconRadius: AppRadius.MARK
      })
        .flexShrink(0)
    } else {
      PodPilotIcon({
        iconId: 'agent_working',
        iconSize: size,
        iconColor: $r('app.color.orca_muted')
      })
        .flexShrink(0)
    }
  }

  @Builder
  private targetSummaryCard() {
    AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
      Column() {
        Row({ space: AppSpacing.MD }) {
          this.agentGlyph(this.currentAgentId, AppIconSize.XL)
          Column({ space: AppSpacing.XXS }) {
            Text(tDynamic('session.harnessSwitch.currentAgent', undefined, 'Current'))
              .fontSize($r('app.float.orca_badge_size'))
              .lineHeight($r('app.float.orca_badge_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
            Text(this.currentSummaryText())
              .fontSize($r('app.float.orca_rowtitle_size'))
              .lineHeight($r('app.float.orca_rowtitle_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
        .alignItems(VerticalAlign.Center)

        if (this.stagedTarget !== null && this.stagedTarget.agentId.length > 0) {
          Divider()
            .color($r('app.color.orca_separator'))
            .strokeWidth(0.5)
            .margin({ left: AppSpacing.LG, right: AppSpacing.LG })

          Row({ space: AppSpacing.MD }) {
            this.agentGlyph(this.stagedTarget.agentId, AppIconSize.XL)
            Column({ space: AppSpacing.XXS }) {
              Text(tDynamic('session.harnessSwitch.stagedForNextTurn', undefined, 'Staged for next turn'))
                .fontSize($r('app.float.orca_badge_size'))
                .lineHeight($r('app.float.orca_badge_line'))
                .fontWeight(FontWeight.Medium)
                .fontColor(appAccent.accent)
              Text(this.stagedSummaryText())
                .fontSize($r('app.float.orca_rowtitle_size'))
                .lineHeight($r('app.float.orca_rowtitle_line'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Button(tDynamic('session.harnessSwitch.clearStaged', undefined, 'Clear staged'), { type: ButtonType.Capsule })
              .height(30)
              .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .backgroundColor($r('app.color.orca_composer_control'))
              .responseRegion({ x: -4, y: -7, width: '110%', height: AppTouch.ICON_BUTTON })
              .enabled(this.canClearStaged())
              .opacity(this.canClearStaged() ? 1 : AppFeedback.DISABLED_OPACITY)
              .onClick(() => {
                if (!this.canClearStaged()) {
                  return;
                }
                systemKits.haptics.impact('light');
                this.onClearStaged();
              })
          }
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      AppSheetHeader({
        title: tDynamic('session.harnessSwitch.title', undefined, 'Switch agent'),
        cancelLabel: tDynamic('session.screen.cancel', undefined, 'Cancel'),
        actionLabel: tDynamic('session.harnessSwitch.confirm', undefined, 'Confirm'),
        actionEnabled: this.canConfirm(),
        onCancel: () => this.onCancel(),
        onAction: () => this.handleConfirm()
      })

      Scroll() {
        Column({ space: AppSpacing.LG }) {
          if (this.currentAgentId.length > 0 || this.hasStagedTarget()) {
            this.targetSummaryCard()
          }

          if (this.lockBannerText().length > 0) {
            AppInlineBanner({
              tone: 'warning',
              message: this.lockBannerText()
            })
          } else if (this.inventoryFailed) {
            AppInlineBanner({
              tone: 'error',
              message: tDynamic('session.harnessSwitch.loadFailed', undefined, "Couldn't load agents"),
              actionLabel: tDynamic('session.harnessSwitch.retry', undefined, 'Retry'),
              onAction: () => this.onRetryInventory()
            })
          }

          Column({ space: AppSpacing.SM }) {
            Text(tDynamic('session.harnessSwitch.agentSection', undefined, 'Agent'))
              .fontSize($r('app.float.orca_sectionheader_size'))
              .lineHeight($r('app.float.orca_sectionheader_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .padding({ left: AppSpacing.XS })
              .width('100%')

            AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
              ForEach(this.displayAgentList(), (entry: HarnessSwitchAgentOption, idx: number) => {
                Column() {
                  if (idx > 0) {
                    Divider()
                      .color($r('app.color.orca_separator'))
                      .strokeWidth(0.5)
                      .margin({ left: 52 })
                  }
                  Row({ space: AppSpacing.MD }) {
                    this.agentGlyph(entry.agentId, AppIconSize.XXL)
                    Text(entry.label)
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .lineHeight($r('app.float.orca_rowtitle_line'))
                      .fontWeight(entry.agentId === this.selectedAgentId ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (entry.agentId === this.currentAgentId && this.selectedAgentId !== this.currentAgentId) {
                      AppStatusPill({
                        label: tDynamic('session.harnessSwitch.currentAgent', undefined, 'Current'),
                        tone: 'muted'
                      })
                    }
                    if (entry.agentId === this.selectedAgentId) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(AppIconSize.MD)
                        .fontColor([appAccent.accent])
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: AppTouch.MIN_TARGET })
                  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
                  .backgroundColor(Color.Transparent)
                  .enabled(!this.isAgentRowDisabled(entry))
                  .opacity(this.isAgentRowDisabled(entry) ? AppFeedback.DISABLED_OPACITY : 1)
                  .stateStyles({
                    normal: { .backgroundColor(Color.Transparent) },
                    pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => this.pickAgent(entry))
                }
                .width('100%')
              }, (entry: HarnessSwitchAgentOption) => entry.agentId)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          if (this.modelsForSelectedAgent().length > 0) {
            Column({ space: AppSpacing.SM }) {
              Text(tDynamic('session.harnessSwitch.modelSection', undefined, 'Model'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .lineHeight($r('app.float.orca_sectionheader_line'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({ left: AppSpacing.XS })
                .width('100%')

              if (this.modelsForSelectedAgent().length > 6) {
                AppTextField({
                  value: this.modelQuery,
                  placeholder: tDynamic('session.harnessSwitch.searchModels', undefined, 'Search models'),
                  showClearButton: true,
                  fieldHeight: 42,
                  fieldRadius: AppRadius.CONTROL,
                  onChange: (next: string) => {
                    this.modelQuery = next;
                  }
                })
              }

              if (this.filteredModels().length === 0) {
                Text(this.noModelsMatchText())
                  .fontSize($r('app.float.orca_meta_size'))
                  .lineHeight($r('app.float.orca_meta_line'))
                  .fontColor($r('app.color.orca_muted'))
                  .padding({ left: AppSpacing.XS, top: AppSpacing.XS, bottom: AppSpacing.XS })
                  .width('100%')
              } else {
                AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
                  ForEach(this.filteredModels(), (model: HarnessSwitchModelOption, idx: number) => {
                    Column() {
                      if (idx > 0) {
                        Divider()
                          .color($r('app.color.orca_separator'))
                          .strokeWidth(0.5)
                          .margin({ left: AppSpacing.LG })
                      }
                      Row({ space: AppSpacing.SM }) {
                        Text(model.label)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .lineHeight($r('app.float.orca_rowtitle_line'))
                          .fontWeight(model.id === this.selectedModelId ? FontWeight.Bold : FontWeight.Regular)
                          .fontColor($r('app.color.orca_foreground'))
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (model.isDefault === true) {
                          AppStatusPill({
                            label: tDynamic('session.harnessSwitch.defaultMarker', undefined, 'Default'),
                            tone: 'muted'
                          })
                        }
                        if (model.id === this.selectedModelId) {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(AppIconSize.MD)
                            .fontColor([appAccent.accent])
                        }
                      }
                      .width('100%')
                      .constraintSize({ minHeight: AppTouch.MIN_TARGET })
                      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
                      .backgroundColor(Color.Transparent)
                      .enabled(!this.busy && this.unavailableReason !== 'host-unreachable')
                      .opacity(this.busy || this.unavailableReason === 'host-unreachable' ? AppFeedback.DISABLED_OPACITY : 1)
                      .stateStyles({
                        normal: { .backgroundColor(Color.Transparent) },
                        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .onClick(() => this.pickModel(model))
                    }
                    .width('100%')
                  }, (model: HarnessSwitchModelOption) => model.id)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          Text(tDynamic('session.harnessSwitch.nextTurnCaption', undefined, 'Changes take effect on your next message.'))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
            .width('100%')
        }
        .width('100%')
        .padding({
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          top: AppSpacing.MD,
          bottom: AppSpacing.LG
        })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      Row({ space: AppSpacing.SM }) {
        if (this.hasStagedTarget()) {
          AppSecondaryButton({
            label: tDynamic('session.harnessSwitch.clearStaged', undefined, 'Clear staged'),
            fullWidth: false,
            buttonHeight: 44,
            horizontalPadding: AppSpacing.LG,
            isEnabled: this.canClearStaged(),
            onTap: () => this.onClearStaged()
          })
        } else {
          AppSecondaryButton({
            label: tDynamic('session.screen.cancel', undefined, 'Cancel'),
            fullWidth: false,
            buttonHeight: 44,
            horizontalPadding: AppSpacing.LG,
            onTap: () => this.onCancel()
          })
        }

        Column() {
          AppPrimaryButton({
            label: tDynamic('session.harnessSwitch.confirm', undefined, 'Confirm'),
            fullWidth: true,
            buttonHeight: 44,
            isEnabled: this.canConfirm(),
            loading: this.busy,
            onTap: () => this.handleConfirm()
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.MD)
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct HarnessSwitchDivider {
  @Param fromAgentId: string = '';
  @Param fromLabel: string = '';
  @Param toAgentId: string = '';
  @Param toLabel: string = '';
  @Param origin: string = '';
  @Param timeLabel: string = '';

  private resolvedOriginText(): string {
    if (this.origin === 'cli') {
      return tDynamic('session.harnessSwitch.viaCli', undefined, 'via CLI');
    }
    return '';
  }

  private a11ySummary(): string {
    const params: I18nParams = {};
    params['from'] = this.fromLabel || this.fromAgentId;
    params['to'] = this.toLabel || this.toAgentId;
    const base = tDynamic(
      'session.harnessSwitch.dividerSummary',
      params,
      'Switched from {{from}} to {{to}}'
    );
    const parts: string[] = [base];
    const originText = this.resolvedOriginText();
    if (originText.length > 0) {
      parts.push(originText);
    }
    if (this.timeLabel.length > 0) {
      parts.push(this.timeLabel);
    }
    return parts.join(' · ');
  }

  @Builder
  private smallAgentIcon(agentId: string) {
    if (agentId.length > 0 && resolveAgentIcon(agentId) !== undefined) {
      AgentBrandIcon({
        agentId: agentId,
        iconSize: AppIconSize.XS,
        iconRadius: AppRadius.MARK
      })
        .margin({ right: AppSpacing.XXS })
        .flexShrink(0)
    }
  }

  build() {
    Row({ space: AppSpacing.SM }) {
      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .layoutWeight(1)

      Row() {
        this.smallAgentIcon(this.fromAgentId)
        Text(this.fromLabel || this.fromAgentId)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })

        Text(' → ')
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .flexShrink(0)

        this.smallAgentIcon(this.toAgentId)
        Text(this.toLabel || this.toAgentId)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })

        if (this.resolvedOriginText().length > 0) {
          Text(` · ${this.resolvedOriginText()}`)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .flexShrink(0)
        }

        if (this.timeLabel.length > 0) {
          Text(` · ${this.timeLabel}`)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .flexShrink(0)
        }
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(1)
      .constraintSize({ minWidth: 0 })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 28 })
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XS, bottom: AppSpacing.XS })
    .alignItems(VerticalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(this.a11ySummary())
  }
}
