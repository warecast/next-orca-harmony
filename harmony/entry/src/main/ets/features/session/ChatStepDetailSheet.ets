import { ChatToolItem } from '../../backends/orca/services/chat-transcript';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppGroupedCard } from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import { AppActivityGlyph } from '../../ui/AppStatusIndicator';
import {
  AppIconSize,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';

function stepDurationText(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '';
  }
  if (ms < 1000) {
    return `${ms}ms`;
  }
  return `${(ms / 1000).toFixed(1)}s`;
}

@ComponentV2
export struct ChatStepDetailSheet {
  @Param tool: ChatToolItem | null = null;
  @Param sourceLabel: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param maskText: (text: string) => string = (text: string) => text;
  @Event onClose: () => void = () => {};
  @Event onCopyText: (text: string) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private resolvedTitle(): string {
    return this.tool?.name || this.sourceLabel || t('session.screen.stepDetails');
  }

  private resolvedStatusLabel(): string {
    if (!this.tool) {
      return '';
    }
    if (this.tool.state === 'running') {
      return t('common.status.working');
    }
    if (this.tool.isError || this.tool.state === 'failed') {
      return t('common.status.error');
    }
    return t('common.status.done');
  }

  @Builder
  private sectionBlock(heading: string, bodyText: string, isError: boolean) {
    Column({ space: AppSpacing.XS }) {
      Row({ space: AppSpacing.SM }) {
        Text(heading)
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(isError ? $r('app.color.orca_destructive') : $r('app.color.orca_muted'))
          .layoutWeight(1)

        Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
              .fontSize(AppIconSize.XS)
              .fontColor([$r('app.color.orca_foreground')])
            Text(t('session.screen.copy'))
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor($r('app.color.orca_foreground'))
          }
          .alignItems(VerticalAlign.Center)
        }
        .height(28)
        .padding({ left: 10, right: 10 })
        .onClick(() => {
          systemKits.haptics.impact('selection');
          this.onCopyText(bodyText);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      AppGroupedCard() {
        Column() {
          Text(bodyText)
            .width('100%')
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize($r('app.float.orca_codedense_size'))
            .lineHeight($r('app.float.orca_codedense_line'))
            .fontColor(isError ? $r('app.color.orca_destructive') : $r('app.color.orca_foreground'))
            .copyOption(CopyOptions.LocalDevice)
        }
        .width('100%')
        .padding(AppSpacing.MD)
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      AppSheetHeader({
        title: this.resolvedTitle(),
        cancelLabel: t('common.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.tool !== null) {
            AppGroupedCard() {
              Column({ space: AppSpacing.XS }) {
                Row({ space: AppSpacing.SM }) {
                  if (this.tool.state === 'running') {
                    AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
                  } else if (this.tool.isError || this.tool.state === 'failed') {
                    SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                      .fontSize(AppIconSize.SM)
                      .fontColor([$r('app.color.orca_destructive')])
                  } else {
                    SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                      .fontSize(AppIconSize.SM)
                      .fontColor([$r('app.color.orca_green')])
                  }

                  Text(this.resolvedStatusLabel())
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(
                      this.tool.isError || this.tool.state === 'failed'
                        ? $r('app.color.orca_destructive')
                        : $r('app.color.orca_foreground')
                    )

                  if (stepDurationText(this.tool.durationMs).length > 0) {
                    Text(stepDurationText(this.tool.durationMs))
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                  }
                  Blank()
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.tool.summary) {
                  Text(this.maskText(this.tool.summary))
                    .width('100%')
                    .fontFamily(AppTypography.MONO_FAMILY)
                    .fontSize($r('app.float.orca_codedense_size'))
                    .lineHeight($r('app.float.orca_codedense_line'))
                    .fontColor($r('app.color.orca_muted'))
                    .copyOption(CopyOptions.LocalDevice)
                }
              }
              .width('100%')
              .padding(AppSpacing.MD)
              .alignItems(HorizontalAlign.Start)
            }

            if (this.tool.inputDetail) {
              this.sectionBlock(t('session.screen.toolInput'), this.maskText(this.tool.inputDetail), false)
            }

            if (this.tool.output) {
              this.sectionBlock(
                this.tool.isError ? t('session.screen.toolError') : t('session.screen.toolOutput'),
                this.maskText(this.tool.output),
                this.tool.isError || this.tool.state === 'failed'
              )
            }
          }
        }
        .width('100%')
        .padding({
          left: AppSpacing.LGX,
          right: AppSpacing.LGX,
          top: AppSpacing.SM,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
  }
}
