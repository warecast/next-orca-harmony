import { LengthMetrics } from '@kit.ArkUI';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { BOT_MASCOTS } from '../../mobile/bot-mascots';
import {
  BOT_AVATAR_COLORS,
  ChatAgent,
  chatAgents,
  DEFAULT_BOT_AVATAR_COLOR,
  isDarkBotAvatarColor,
  PICKABLE_BOT_MASCOT_IDS
} from '../../mobile/orca-mobile';
import { PairedHost } from '../../persistence/host-store';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { AppInlineBanner } from '../../ui/AppFormRows';
import { AppMotion } from '../../ui/AppMotion';
import {
  AppFilterChip,
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton,
  AppTextArea,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';
import { BotAvatarView } from './BotAvatarView';
import { appAccent } from '../../ui/AppAccentTheme';

const MASCOT_KEYS: string[] = PICKABLE_BOT_MASCOT_IDS.length > 0
  ? PICKABLE_BOT_MASCOT_IDS
  : ['A1', 'B1', 'D1', 'E1', 'F1', 'G1', 'H1', 'H2', 'I1', 'J1', 'K2', 'L2', 'M1', 'N1', 'O1', 'P3', 'Q1', 'R3', 'T1'];

const AVATAR_SWATCHES: string[] = BOT_AVATAR_COLORS.length > 0
  ? BOT_AVATAR_COLORS
  : [DEFAULT_BOT_AVATAR_COLOR || '#b3dbf4'];

@ComponentV2
export struct NewBotSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param initialHostId: string = '';
  @Event onClose: () => void = () => {};
  @Event onCreated: (hostId: string, botId: string) => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private botName: string = '';
  @Local private purpose: string = '';
  @Local private selectedMascot: string = 'A1';
  @Local private selectedColor: string = DEFAULT_BOT_AVATAR_COLOR;
  @Local private selectedAgentId: string = chatAgents.length > 0 ? chatAgents[0].id : 'claude';
  @Local private selectedHostId: string = '';
  @Local private submitting: boolean = false;
  @Local private errorText: string = '';

  aboutToAppear(): void {
    const idx = Math.floor(Math.random() * MASCOT_KEYS.length);
    this.selectedMascot = MASCOT_KEYS[idx] ?? 'A1';
    this.selectedColor = AVATAR_SWATCHES[idx % AVATAR_SWATCHES.length] ?? DEFAULT_BOT_AVATAR_COLOR;
    this.selectedHostId = this.resolveDefaultHostId();
    this.ensureValidSelectedAgent();
    if (this.selectedHostId) {
      void this.store.loadHostMetadata(this.selectedHostId).then(() => {
        this.ensureValidSelectedAgent();
      });
    }
  }

  private enabledAgents(): ChatAgent[] {
    return this.store.enabledBotAgentsForHost(this.selectedHostId);
  }

  private ensureValidSelectedAgent(): void {
    const list = this.enabledAgents();
    if (list.length > 0 && !list.some((a: ChatAgent) => a.id === this.selectedAgentId)) {
      this.selectedAgentId = this.store.defaultBotAgentForHost(this.selectedHostId);
    }
  }

  private resolveDefaultHostId(): string {
    if (this.initialHostId && this.store.hosts.some((h: PairedHost) => h.id === this.initialHostId)) {
      return this.initialHostId;
    }
    if (this.store.connectedIds.length > 0) {
      return this.store.connectedIds[0];
    }
    if (this.store.hosts.length > 0) {
      return this.store.hosts[0].id;
    }
    return '';
  }

  private canSubmit(): boolean {
    return this.botName.trim().length > 0
      && this.selectedHostId.length > 0
      && !this.submitting
      && !this.store.botActionBusy;
  }

  private mascotA11yLabel(key: string): string {
    const p: I18nParams = {};
    p['key'] = key;
    return t('bots.harmony.newSheet.mascotA11y', p);
  }

  private async submitCreate(): Promise<void> {
    if (!this.canSubmit()) {
      return;
    }
    this.submitting = true;
    this.errorText = '';
    systemKits.haptics.impact('medium');
    try {
      const created = await this.store.createBot(this.selectedHostId, {
        name: this.botName.trim(),
        agent: this.selectedAgentId,
        mascot: this.selectedMascot,
        avatarColor: this.selectedColor,
        purpose: this.purpose.trim()
      });
      if (created) {
        systemKits.haptics.notify('success');
        showToastMessage(t('bots.harmony.newSheet.createdToast'), 1800, this.getUIContext());
        this.onCreated(this.selectedHostId, created.botId ?? '');
        this.onClose();
      } else {
        const msg = this.store.bannerMessage || t('bots.harmony.newSheet.createFailed');
        this.errorText = msg;
        showHarmonySnackBar(this.getUIContext(), msg, true);
      }
    } finally {
      this.submitting = false;
    }
  }

  build() {
    Column() {
      AppSheetHeader({
        title: t('bots.harmony.newSheet.title'),
        cancelLabel: t('common.cancel'),
        actionLabel: this.submitting
          ? t('bots.harmony.newSheet.creating')
          : t('bots.harmony.newSheet.create'),
        actionEnabled: this.canSubmit(),
        onCancel: () => this.onClose(),
        onAction: () => {
          void this.submitCreate();
        }
      })

      Scroll() {
        Column({ space: AppSpacing.LG }) {
          if (this.errorText.length > 0) {
            AppInlineBanner({
              message: this.errorText,
              tone: 'error'
            })
          }

          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: AppSpacing.MD }) {
              Row({ space: 14 }) {
                BotAvatarView({
                  mascot: this.selectedMascot,
                  avatarColor: this.selectedColor,
                  avatarSize: 56
                })
                Column({ space: AppSpacing.XS }) {
                  Text(t('bots.harmony.newSheet.avatarTitle'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                  Text(t('bots.harmony.newSheet.avatarSubtitle'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
              }
              .width('100%')

              Scroll() {
                Row({ space: AppSpacing.XSM }) {
                  ForEach(AVATAR_SWATCHES, (swatch: string) => {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(28)
                        .height(28)
                        .borderRadius(14)
                        .backgroundColor(swatch)
                        .border({ width: 0.5, color: $r('app.color.orca_border') })
                      if (this.selectedColor === swatch) {
                        Row()
                          .width(10)
                          .height(10)
                          .borderRadius(5)
                          .backgroundColor(isDarkBotAvatarColor(swatch) ? Color.White : '#1f2126')
                      }
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(AppRadius.PILL)
                    .border({
                      width: this.selectedColor === swatch ? 2 : 0,
                      color: $r('app.color.orca_foreground')
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .accessibilityText(swatch)
                    .onClick(() => {
                      systemKits.haptics.impact('selection');
                      this.getUIContext().animateTo({ curve: AppMotion.SPRING_SNAPPY }, () => {
                        this.selectedColor = swatch;
                      });
                    })
                  }, (swatch: string) => swatch)
                }
                .padding({ top: AppSpacing.XXS, bottom: AppSpacing.XXS })
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .align(Alignment.TopStart)
              .width('100%')
                .edgeEffect(EdgeEffect.Spring)

              Scroll() {
                Row({ space: AppSpacing.SM }) {
                  ForEach(MASCOT_KEYS, (key: string) => {
                    Stack({ alignContent: Alignment.Center }) {
                      if (BOT_MASCOTS[key]) {
                        Image(BOT_MASCOTS[key])
                          .width(36)
                          .height(36)
                          .borderRadius(AppRadius.TILE)
                          .backgroundColor(
                            this.selectedMascot === key ? this.selectedColor : $r('app.color.orca_accent')
                          )
                      }
                    }
                    .width(46)
                    .height(46)
                    .borderRadius(AppRadius.SURFACE)
                    .border({
                      width: this.selectedMascot === key ? 2 : 0.5,
                      color: this.selectedMascot === key
                        ? appAccent.accent
                        : $r('app.color.orca_border')
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .accessibilityText(this.mascotA11yLabel(key))
                    .onClick(() => {
                      systemKits.haptics.impact('selection');
                      this.getUIContext().animateTo({ curve: AppMotion.SPRING_SNAPPY }, () => {
                        this.selectedMascot = key;
                      });
                    })
                  }, (key: string) => key)
                }
                .padding({ top: AppSpacing.XXS, bottom: AppSpacing.XXS })
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .align(Alignment.TopStart)
              .width('100%')
                .edgeEffect(EdgeEffect.Spring)
            }
            .width('100%')
          }

          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: AppSpacing.MD }) {
              AppTextField({
                value: this.botName,
                label: t('bots.harmony.newSheet.identity'),
                placeholder: t('bots.harmony.newSheet.namePlaceholder'),
                maxLength: 64,
                fieldRadius: AppRadius.SURFACE,
                fieldBg: $r('app.color.orca_sheet_group'),
                onChange: (val: string) => {
                  this.botName = val;
                }
              })

              AppTextArea({
                value: this.purpose,
                label: t('bots.harmony.newSheet.purposeLabel'),
                placeholder: t('bots.harmony.newSheet.purposePlaceholder'),
                maxLength: 1200,
                areaHeight: 104,
                fieldRadius: AppRadius.SURFACE,
                fieldBg: $r('app.color.orca_sheet_group'),
                onChange: (val: string) => {
                  this.purpose = val;
                }
              })
            }
            .width('100%')
          }

          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: 10 }) {
              Text(t('bots.harmony.newSheet.agent'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')

              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
                ForEach(this.enabledAgents(), (agent: ChatAgent) => {
                  AppFilterChip({
                    label: agent.label,
                    selected: this.selectedAgentId === agent.id,
                    onTap: () => {
                      this.selectedAgentId = agent.id;
                    }
                  })
                }, (agent: ChatAgent) => agent.id)
              }
              .width('100%')
            }
            .width('100%')
          }

          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: 10 }) {
              Text(t('bots.harmony.newSheet.runsOn'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')

              if (this.store.hosts.length === 0) {
                Text(t('bots.harmony.newSheet.pairFirst'))
                  .fontSize($r('app.float.orca_footnote_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ top: AppSpacing.XS, bottom: AppSpacing.XS })
              } else {
                Column({ space: AppSpacing.XSM }) {
                  ForEach(this.store.hosts, (host: PairedHost) => {
                    Row({ space: 10 }) {
                      StatusDot({
                        state: this.store.connectedIds.includes(host.id) ? 'connected' : 'inactive',
                        dotSize: 8
                      })
                      Column({ space: AppSpacing.XXS }) {
                        Text(this.store.displayHostName(host.id, host.name))
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(this.selectedHostId === host.id ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(
                          this.store.connectedIds.includes(host.id)
                            ? t('bots.harmony.newSheet.connected')
                            : t('bots.harmony.newSheet.offlineReconnect')
                        )
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontColor($r('app.color.orca_muted'))
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      if (this.selectedHostId === host.id) {
                        SymbolGlyph($r('sys.symbol.checkmark'))
                          .fontSize(AppIconSize.LG)
                          .fontColor([appAccent.accent])
                      }
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 52 })
                    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                    .borderRadius(AppRadius.SURFACE)
                    .backgroundColor(
                      this.selectedHostId === host.id
                        ? $r('app.color.orca_accent')
                        : Color.Transparent
                    )
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .accessibilityGroup(true)
                    .accessibilityText(
                      `${this.store.displayHostName(host.id, host.name)}, ${this.store.connectedIds.includes(host.id)
                        ? t('bots.harmony.newSheet.connected')
                        : t('bots.harmony.row.offline')}`
                    )
                    .onClick(() => {
                      systemKits.haptics.impact('selection');
                      this.selectedHostId = host.id;
                      this.ensureValidSelectedAgent();
                      void this.store.loadHostMetadata(host.id).then(() => {
                        this.ensureValidSelectedAgent();
                      });
                    })
                  }, (host: PairedHost) => host.id)
                }
                .width('100%')
              }
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 14, bottom: AppSpacing.XL })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

      Divider().color($r('app.color.orca_separator')).strokeWidth(0.5)

      Row({ space: AppSpacing.MD }) {
        Column() {
          AppSecondaryButton({
            label: t('common.cancel'),
            onTap: () => this.onClose()
          })
        }
        .layoutWeight(1)

        Column() {
          AppPrimaryButton({
            label: this.submitting
              ? t('bots.harmony.newSheet.creating')
              : t('bots.harmony.newSheet.create'),
            isEnabled: this.canSubmit(),
            loading: this.submitting,
            onTap: () => {
              void this.submitCreate();
            }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.LGX)
      })
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_sheet_surface'))
  }
}
