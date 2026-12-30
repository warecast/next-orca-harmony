import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
import {
  OrcaSettingsDivider,
  OrcaSettingsPage,
  OrcaSettingsSection
} from '../../ui/OrcaSettingsShell';
import { OrcaRadius, OrcaSpacing, OrcaTypography } from '../../ui/OrcaTheme';
import { appAccent } from '../../ui/AppAccentTheme';

const FONT_KINDS: ('system' | 'serif' | 'mono')[] = ['system', 'serif', 'mono'];
const LINE_SPACINGS: ('compact' | 'default' | 'relaxed')[] = ['compact', 'default', 'relaxed'];

@ComponentV2
export struct ChatSettings {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private currentFontFamily(): string {
    const kind = this.store.settingsState.chatFontFamily;
    if (kind === 'mono') {
      return OrcaTypography.MONO_FAMILY;
    }
    if (kind === 'serif') {
      return 'serif';
    }
    return '';
  }

  private currentLineHeightMultiplier(): number {
    const spacing = this.store.settingsState.chatLineSpacing;
    if (spacing === 'compact') {
      return 1.32;
    }
    if (spacing === 'relaxed') {
      return 1.66;
    }
    return 1.48;
  }

  private fontKindLabel(kind: 'system' | 'serif' | 'mono'): string {
    if (kind === 'serif') {
      return t('settings.harmony.chat.fontSerif');
    }
    if (kind === 'mono') {
      return t('settings.harmony.chat.fontMono');
    }
    return t('settings.harmony.chat.fontSystem');
  }

  private lineSpacingLabel(spacing: 'compact' | 'default' | 'relaxed'): string {
    if (spacing === 'compact') {
      return t('settings.harmony.chat.spacingCompact');
    }
    if (spacing === 'relaxed') {
      return t('settings.harmony.chat.spacingRelaxed');
    }
    return t('settings.harmony.chat.spacingDefault');
  }

  private isNonDefault(): boolean {
    return (
      this.store.settingsState.chatFontSize !== 15 ||
      this.store.settingsState.chatFontFamily !== 'system' ||
      this.store.settingsState.chatLineSpacing !== 'default'
    );
  }

  @Builder
  private previewBubble(text: string, isUser: boolean) {
    Text(text)
      .fontSize(this.store.settingsState.chatFontSize)
      .lineHeight(Math.round(this.store.settingsState.chatFontSize * this.currentLineHeightMultiplier()))
      .fontFamily(this.currentFontFamily())
      .fontColor($r('app.color.orca_foreground'))
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .borderRadius(OrcaRadius.CARD)
      .backgroundColor(isUser ? $r('app.color.orca_chat_user_surface') : $r('app.color.orca_chat_panel'))
      .border({
        width: 0.5,
        color: isUser ? $r('app.color.orca_chat_user_border') : $r('app.color.orca_border')
      })
      .constraintSize({ maxWidth: '92%' })
  }

  build() {
    OrcaSettingsPage({
      title: t('settings.harmony.chat.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      OrcaSettingsSection({ cardPadding: OrcaSpacing.MD }) {
        Column({ space: OrcaSpacing.SM }) {
          Row() {
            Blank()
            this.previewBubble(t('settings.harmony.chat.previewUser'), true)
          }
          .width('100%')

          Row() {
            this.previewBubble(t('settings.harmony.chat.previewAssistant'), false)
            Blank()
          }
          .width('100%')
        }
        .width('100%')
      }

      OrcaSettingsSection({
        title: t('settings.harmony.chat.textHeading'),
        footer: t('settings.harmony.chat.footer')
      }) {
        Column({ space: OrcaSpacing.XSM }) {
          Row() {
            Text(t('settings.harmony.chat.sizeLabel'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text(`${this.store.settingsState.chatFontSize}pt`)
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
              .fontFeature('"tnum" on')
          }
          .width('100%')

          Slider({
            value: this.store.settingsState.chatFontSize,
            min: 12,
            max: 22,
            step: 1
          })
            .width('100%')
            .selectedColor(appAccent.accent)
            .onChange((value: number, mode: SliderChangeMode) => {
              if (mode === SliderChangeMode.Moving || mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.store.settingsState.setChatFontSize(value);
              }
            })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.SM })

        OrcaSettingsDivider()

        Column({ space: OrcaSpacing.SM }) {
          Text(t('settings.harmony.chat.fontLabel'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')

          Row({ space: 2 }) {
            ForEach(FONT_KINDS, (kind: 'system' | 'serif' | 'mono') => {
              Text(this.fontKindLabel(kind))
                .layoutWeight(1)
                .height(34)
                .textAlign(TextAlign.Center)
                .fontSize($r('app.float.orca_buttoncompact_size'))
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor(
                  this.store.settingsState.chatFontFamily === kind
                    ? $r('app.color.orca_button_primary_fg')
                    : $r('app.color.orca_muted')
                )
                .backgroundColor(
                  this.store.settingsState.chatFontFamily === kind
                    ? appAccent.primaryBg
                    : Color.Transparent
                )
                .borderRadius(OrcaRadius.PILL)
                .onClick(() => {
                  this.store.kits?.haptics.impact('selection');
                  this.store.settingsState.setChatFontFamily(kind);
                })
            }, (kind: 'system' | 'serif' | 'mono') => `chat-font:${kind}`)
          }
          .width('100%')
          .padding(3)
          .borderRadius(OrcaRadius.PILL)
          .backgroundColor($r('app.color.orca_panel'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })

        OrcaSettingsDivider()

        Column({ space: OrcaSpacing.SM }) {
          Text(t('settings.harmony.chat.lineSpacingLabel'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')

          Row({ space: 2 }) {
            ForEach(LINE_SPACINGS, (spacing: 'compact' | 'default' | 'relaxed') => {
              Text(this.lineSpacingLabel(spacing))
                .layoutWeight(1)
                .height(34)
                .textAlign(TextAlign.Center)
                .fontSize($r('app.float.orca_buttoncompact_size'))
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor(
                  this.store.settingsState.chatLineSpacing === spacing
                    ? $r('app.color.orca_button_primary_fg')
                    : $r('app.color.orca_muted')
                )
                .backgroundColor(
                  this.store.settingsState.chatLineSpacing === spacing
                    ? appAccent.primaryBg
                    : Color.Transparent
                )
                .borderRadius(OrcaRadius.PILL)
                .onClick(() => {
                  this.store.kits?.haptics.impact('selection');
                  this.store.settingsState.setChatLineSpacing(spacing);
                })
            }, (spacing: 'compact' | 'default' | 'relaxed') => `chat-spacing:${spacing}`)
          }
          .width('100%')
          .padding(3)
          .borderRadius(OrcaRadius.PILL)
          .backgroundColor($r('app.color.orca_panel'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
      }

      if (this.isNonDefault()) {
        OrcaSecondaryButton({
          label: t('settings.harmony.chat.reset'),
          onTap: () => {
            this.store.kits?.haptics.impact('selection');
            this.store.settingsState.resetChatTextSettings();
          }
        })
      }
    }
  }
}
