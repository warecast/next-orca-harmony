import { t, tDynamic } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaActivityGlyph } from '../../ui/OrcaStatusIndicator';
import {
  contentMaxWidth,
  OrcaIconSize,
  OrcaSpacing,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { appAccent } from '../../ui/AppAccentTheme';

export interface ChatLiveRailPill {
  id: string;
  kind: 'turn' | 'plan' | 'task';
  label: string;
  detail: string;
  running: boolean;
}

@ComponentV2
export struct ChatLiveRail {
  @Param pills: ChatLiveRailPill[] = [];
  @Param breakpoint: BreakpointType = 'sm';
  @Event onSelectPill: (pill: ChatLiveRailPill) => void = () => {};

  build() {
    if (this.pills.length > 0) {
      Scroll() {
        Row({ space: OrcaSpacing.XS }) {
          ForEach(
            this.pills,
            (pill: ChatLiveRailPill) => {
              Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
                Row({ space: 6 }) {
                  if (pill.running) {
                    OrcaActivityGlyph({ state: 'working', glyphSize: OrcaIconSize.XS })
                  } else if (pill.kind === 'plan') {
                    SymbolGlyph($r('sys.symbol.list_checkmask'))
                      .fontSize(OrcaIconSize.XS)
                      .fontColor([appAccent.accent])
                  } else {
                    SymbolGlyph($r('sys.symbol.bolt'))
                      .fontSize(OrcaIconSize.XS)
                      .fontColor([$r('app.color.orca_muted')])
                  }

                  Text(pill.label)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(30)
              .padding({ left: 10, right: 10 })
              .backgroundColor($r('app.color.orca_panel'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.onSelectPill(pill);
              })
            },
            (pill: ChatLiveRailPill) => `${pill.id}:${pill.running ? 1 : 0}:${pill.label}`
          )
        }
        .alignItems(VerticalAlign.Center)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
    }
  }
}

@ComponentV2
export struct ChatLiveActivitySheet {
  @Param pills: ChatLiveRailPill[] = [];
  @Param hostLabel: string = '';
  @Param activityStatus: string = '';
  @Param queueDuringTurn: boolean = false;
  @Param terminal: boolean = false;
  @Param showChanges: boolean = false;
  @Event onChanges: () => void = () => {};
  @Param canStop: boolean = false;
  @Param stoppingTurn: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onClose: () => void = () => {};
  @Event onStopTurn: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('session.screen.liveActivity'),
        cancelLabel: t('common.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          Column({ space: OrcaSpacing.XS }) {
            Text(this.hostLabel)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontColor($r('app.color.orca_foreground'))
              .fontWeight(FontWeight.Medium)
              .width('100%')
            Text(this.activityStatus)
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_foreground'))
              .width('100%')
            if (this.queueDuringTurn) {
              Text(tDynamic('session.screen.queuedWhenActive', undefined, 'New messages queue during a running turn'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
            }
          }
          .width('100%')
          OrcaGroupedCard() {
            Column() {
              ForEach(
                this.pills,
                (pill: ChatLiveRailPill, idx: number) => {
                  Column() {
                    if (idx > 0) {
                      Divider()
                        .color($r('app.color.orca_separator'))
                        .strokeWidth(0.5)
                        .margin({ left: OrcaSpacing.LG })
                    }
                    Row({ space: OrcaSpacing.SM }) {
                      if (pill.running) {
                        OrcaActivityGlyph({ state: 'working', glyphSize: OrcaIconSize.SM })
                      } else if (pill.kind === 'plan') {
                        SymbolGlyph($r('sys.symbol.list_checkmask'))
                          .fontSize(OrcaIconSize.SM)
                          .fontColor([appAccent.accent])
                      } else {
                        SymbolGlyph($r('sys.symbol.bolt'))
                          .fontSize(OrcaIconSize.SM)
                          .fontColor([$r('app.color.orca_muted')])
                      }

                      Column({ space: 2 }) {
                        Text(pill.label)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .width('100%')
                        if (pill.detail) {
                          Text(pill.detail)
                            .fontSize($r('app.float.orca_meta_size'))
                            .lineHeight($r('app.float.orca_meta_line'))
                            .fontColor($r('app.color.orca_muted'))
                            .width('100%')
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .padding(OrcaSpacing.MD)
                    .alignItems(VerticalAlign.Top)
                  }
                  .width('100%')
                },
                (pill: ChatLiveRailPill) => `sheet:${pill.id}:${pill.running ? 1 : 0}:${pill.label}`
              )
            }
            .width('100%')
          }

          if (this.showChanges) {
            Column({ space: OrcaSpacing.XS }) {
              Button(tDynamic('session.screen.workingTree', undefined, 'View working tree changes'),
                { type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL })
                .width('100%')
                .height(44)
                .onClick(() => this.onChanges())
              Text(tDynamic('session.screen.workingTreeScope', undefined, 'Includes changes from other tasks.'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
            }
          }
          if (this.canStop) {
            Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
              Text(this.stoppingTurn ? t('chat.stopButton.stoppingState') :
                (this.terminal ? tDynamic('session.screen.terminalEsc', undefined, 'Send Esc to terminal') :
                  t('session.screen.stopTurn')))
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_on_destructive'))
            }
            .width('100%')
            .height(44)
            .backgroundColor($r('app.color.orca_destructive'))
            .enabled(!this.stoppingTurn)
            .opacity(this.stoppingTurn ? 0.6 : 1)
            .onClick(() => {
              systemKits.haptics.impact('medium');
              this.onStopTurn();
            })
          }
        }
        .width('100%')
        .padding({
          left: OrcaSpacing.LGX,
          right: OrcaSpacing.LGX,
          top: OrcaSpacing.SM,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.XL)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
  }
}
