import { t } from '../../i18n/harmony-i18n';
import { phoneKey } from '../../mobile/orca-mobile';
import { AppToggleRow } from '../../ui/AppFormRows';
import { AppFilterChip, AppTextField } from '../../ui/AppPrimitives';
import { AppFeedback, AppSpacing, AppTouch } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct TerminalShortcutEditor {
  @Param maxHeight: number = 280;
  @Event onCancel: () => void = () => {};
  @Event onSave: (label: string, sequence: string, enter: boolean) => void = () => {};
  @Local private customMode: string = 'text';
  @Local private customLetter: string = '';
  @Local private customLabelInput: string = '';
  @Local private customSequenceInput: string = '';
  @Local private customEnterEnabled: boolean = false;

  private customBytes(): string {
    if (this.customMode === 'text') {
      return this.customSequenceInput;
    }
    if (!/^[a-zA-Z]$/.test(this.customLetter)) {
      return '';
    }
    return phoneKey(this.customLetter.toLowerCase(), this.customMode === 'Ctrl', this.customMode === 'Alt').bytes;
  }

  private customName(): string {
    return this.customLabelInput.trim() || (this.customMode === 'text' ?
      this.customSequenceInput.trim().slice(0, 18) : this.customMode + '+' + this.customLetter.toUpperCase());
  }

  private canAddKey(): boolean {
    return this.customName().length > 0 && this.customBytes().length > 0;
  }

  private submitCustomKeyForm(): void {
    if (!this.canAddKey()) {
      return;
    }
    this.onSave(this.customName(), this.customBytes(), this.customMode === 'text' && this.customEnterEnabled);
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      Row() {
        AppFilterChip({
          label: t('terminal.keyDock.cancel'),
          onTap: () => this.onCancel()
        })
        Blank()
        Button(t('terminal.keyDock.add'), { type: ButtonType.Capsule })
          .height(AppTouch.COMPACT_CHIP)
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .fontWeight(FontWeight.Medium)
          .backgroundColor(appAccent.primaryBg)
          .fontColor($r('app.color.orca_button_primary_fg'))
          .enabled(this.canAddKey())
          .opacity(this.canAddKey() ? 1 : AppFeedback.DISABLED_OPACITY)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => this.submitCustomKeyForm())
      }
      .width('100%')
      Scroll() {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.XSM }) {
            ForEach(['text', 'Ctrl', 'Alt'], (mode: string) => {
              AppFilterChip({
                label: mode === 'text' ? t('terminal.keyDock.snippet') : mode,
                selected: this.customMode === mode,
                onTap: () => { this.customMode = mode; }
              })
            })
          }
          if (this.customMode === 'text') {
            AppTextField({
              value: this.customSequenceInput,
              placeholder: t('terminal.keyDock.customSequencePlaceholder'),
              fieldHeight: AppTouch.ICON_BUTTON,
              monospace: true,
              onChange: (val: string) => { this.customSequenceInput = val; }
            })
          } else {
            AppTextField({
              value: this.customLetter,
              maxLength: 1,
              placeholder: t('terminal.keyDock.singleLetter'),
              fieldHeight: AppTouch.ICON_BUTTON,
              monospace: true,
              onChange: (val: string) => { this.customLetter = val; }
            })
          }
          AppTextField({
            value: this.customLabelInput,
            placeholder: this.canAddKey() ? this.customName() : t('terminal.keyDock.draftLabel'),
            fieldHeight: AppTouch.ICON_BUTTON,
            onChange: (val: string) => { this.customLabelInput = val; }
          })
          if (this.customMode === 'text') {
            AppToggleRow({
              title: t('terminal.keyDock.sendEnter'),
              isOn: this.customEnterEnabled,
              grouped: true,
              onChange: (isOn: boolean) => { this.customEnterEnabled = isOn; }
            })
          }
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(112, this.maxHeight - AppTouch.COMPACT_CHIP - AppSpacing.SM) })
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
  }
}
