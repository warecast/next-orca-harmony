import { I18nParams, t } from '../../i18n/harmony-i18n';
import { AppIconSize, AppRadius, AppShadow, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import { TerminalSearchStatus } from './terminal-bridge';

function formatMatchBadge(status: TerminalSearchStatus): string {
  if (status.query.length === 0) {
    return '';
  }
  if (status.total <= 0) {
    return t('terminal.find.noMatches');
  }
  const current = Math.max(1, Math.min(status.total, status.selected + 1));
  const params: I18nParams = {};
  params['current'] = current;
  params['total'] = status.total;
  return t('terminal.find.matchCount', params);
}

@ComponentV2
export struct TerminalFindBar {
  @Param query: string = '';
  @Param status: TerminalSearchStatus = { active: false, total: 0, selected: -1, query: '' };
  @Param inputId: string = 'orca-terminal-find-input';
  @Param topInsetVp: number = AppSpacing.SM;
  @Event onQueryChange: (query: string) => void = () => {};
  @Event onNavigate: (next: boolean) => void = () => {};
  @Event onClose: () => void = () => {};

  private focusTimer: number = -1;

  aboutToAppear(): void {
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      try {
        this.getUIContext().getFocusController().requestFocus(this.inputId);
      } catch {
        // Ignore transient focus errors on teardown.
      }
    }, 40) as number;
  }

  aboutToDisappear(): void {
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
  }

  build() {
    Row({ space: AppSpacing.XS }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(AppIconSize.SM)
        .fontColor([$r('app.color.orca_muted')])
        .accessibilityLevel('no')
        .margin({ left: AppSpacing.XS })

      TextInput({
        text: this.query,
        placeholder: t('terminal.find.placeholder')
      })
        .id(this.inputId)
        .layoutWeight(1)
        .height(32)
        .padding({ left: 4, right: 4, top: 0, bottom: 0 })
        .fontSize($r('app.float.orca_meta_size'))
        .fontColor($r('app.color.orca_foreground'))
        .placeholderColor($r('app.color.orca_muted'))
        .caretColor(appAccent.accent)
        .backgroundColor(Color.Transparent)
        .enterKeyType(EnterKeyType.Search)
        .onChange((value: string) => {
          this.onQueryChange(value);
        })
        .onSubmit(() => {
          this.onNavigate(true);
        })

      if (this.query.length > 0) {
        Text(formatMatchBadge(this.status))
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.status.total > 0 ? $r('app.color.orca_muted') : $r('app.color.orca_destructive'))
          .fontFeature('"tnum" on')
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .padding({ left: 4, right: 4 })
      }

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_up'))
          .fontSize(AppIconSize.XS)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontWeight(FontWeight.Bold)
          .fontColor([this.status.total > 0 ? $r('app.color.orca_foreground') : $r('app.color.orca_button_disabled_fg')])
          .accessibilityLevel('no')
      }
      .width(28)
      .height(28)
      .padding(0)
      .enabled(this.status.total > 0)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .responseRegion({ x: -10, y: -10, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
      .stateEffect(false)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .focusable(false)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(t('terminal.nav.prevTurn'))
      .onClick(() => {
        this.onNavigate(false);
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(AppIconSize.XS)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontWeight(FontWeight.Bold)
          .fontColor([this.status.total > 0 ? $r('app.color.orca_foreground') : $r('app.color.orca_button_disabled_fg')])
          .accessibilityLevel('no')
      }
      .width(28)
      .height(28)
      .padding(0)
      .enabled(this.status.total > 0)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .responseRegion({ x: -10, y: -10, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
      .stateEffect(false)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .focusable(false)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(t('terminal.nav.nextTurn'))
      .onClick(() => {
        this.onNavigate(true);
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(AppIconSize.XS)
          .fontWeight(FontWeight.Bold)
          .fontColor([$r('app.color.orca_muted')])
          .accessibilityLevel('no')
      }
      .width(28)
      .height(28)
      .padding(0)
      .backgroundColor(Color.Transparent)
      .responseRegion({ x: -10, y: -10, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
      .stateEffect(false)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .focusable(false)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(t('common.close'))
      .onClick(() => {
        this.onClose();
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: 420 })
    .height(40)
    .padding({ left: AppSpacing.SM, right: AppSpacing.XS })
    .margin({ top: this.topInsetVp })
    .borderRadius(AppRadius.PILL)
    .backgroundColor($r('app.color.orca_composer_surface'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
    .shadow(AppShadow.FLOATING)
    .alignItems(VerticalAlign.Center)
  }
}
