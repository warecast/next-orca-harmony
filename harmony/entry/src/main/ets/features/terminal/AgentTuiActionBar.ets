import {
  buildAgentTuiQuickActions,
  TuiQuickAction
} from '../../application/terminal-key-encoder';
import { systemKits } from '../../platform/system-kits-facade';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';

/**
 * Context-aware Agent TUI quick action strip docked above the keyboard/key-dock.
 * Protocol-agnostic: consumes only `application/terminal-key-encoder.ts` so every
 * backend (Orca, Herdr, tmux, Rex, SSH) gets one-tap Allow/Deny/1/2/3/Esc/Ctrl+C.
 */
@ComponentV2
export struct AgentTuiActionBar {
  @Param agentType: string = '';
  @Param liveState: string = 'idle';
  @Param needYouKind: string = '';
  @Param isZh: boolean = true;
  @Event onSendSequence: (bytes: string) => void = () => {};

  private actions(): TuiQuickAction[] {
    return buildAgentTuiQuickActions(
      this.agentType,
      this.liveState,
      this.needYouKind,
      this.isZh
    );
  }

  build() {
    if (this.actions().length > 0) {
      Scroll() {
        Row({ space: AppSpacing.XSM }) {
          ForEach(this.actions(), (chip: TuiQuickAction) => {
            Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
              Text(chip.label)
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(chip.primary ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(chip.primary
                  ? '#FFFFFF'
                  : chip.destructive
                    ? $r('app.color.orca_destructive')
                    : $r('app.color.orca_foreground'))
                .maxLines(1)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }
            .height(30)
            .padding({ left: 12, right: 12 })
            .backgroundColor(chip.primary
              ? appAccent.primaryBg
              : chip.destructive
                ? $r('app.color.orca_diff_deleted_bg')
                : appAccent.cardBg)
            .border({
              width: 0.5,
              color: chip.primary
                ? appAccent.primaryBg
                : chip.destructive
                  ? '#33EF4444'
                  : appAccent.cardBorder
            })
            .borderRadius(AppRadius.PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onSendSequence(chip.bytes);
            })
          }, (chip: TuiQuickAction) => `tui-act:${chip.id}`)
        }
        .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 4, bottom: 4 })
        .alignItems(VerticalAlign.Center)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
    }
  }
}
