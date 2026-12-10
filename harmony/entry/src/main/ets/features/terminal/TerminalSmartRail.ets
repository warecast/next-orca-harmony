import { SmartKey } from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaFeedback, OrcaSpacing, OrcaTouch } from '../../ui/OrcaTheme';

@ComponentV2
export struct TerminalSmartRail {
  @Param keys: SmartKey[] = [];
  @Param disabled: boolean = false;
  @Event onPressKey: (key: SmartKey) => void = () => {};

  build() {
    if (this.keys.length > 0) {
      Scroll() {
        Row({ space: OrcaSpacing.XSM }) {
          ForEach(this.keys, (key: SmartKey) => {
            Button(key.label, { type: ButtonType.Normal })
              .height(OrcaTouch.ICON_BUTTON)
              .constraintSize({ minWidth: OrcaTouch.ICON_BUTTON })
              .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
              .borderRadius($r('app.float.orca_radius_control'))
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.orca_composer_control'))
              .fontColor($r('app.color.orca_foreground'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .stateEffect(false)
              .stateStyles({
                normal: {
                  .backgroundColor($r('app.color.orca_composer_control'))
                },
                pressed: {
                  .backgroundColor($r('app.color.orca_pressed'))
                }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .hoverEffect(HoverEffect.Highlight)
              .maxFontScale(1.25)
              .enabled(!this.disabled)
              .opacity(this.disabled ? OrcaFeedback.DISABLED_OPACITY : 1)
              .accessibilityText(key.label)
              .onClick(() => {
                if (this.disabled) {
                  return;
                }
                systemKits.haptics.impact('light');
                this.onPressKey(key);
              })
          }, (key: SmartKey) => key.id + ':' + key.label)
        }
        .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })
      }
      .align(Alignment.Start)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .fadingEdge(true)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
    }
  }
}
