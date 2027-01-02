import { t } from '../i18n/harmony-i18n';
import { BreakpointType } from '../navigation/Routes';
import { systemKits } from '../platform/system-kits-facade';
import { getWindowMetrics } from '../state/WindowMetricsState';
import { AppMotion, CARD_APPEAR_TRANSITION, TOP_BANNER_TRANSITION } from './AppMotion';
import {
  AppBadgeIconButton,
  AppIconButton,
  AppPrimaryButton,
  AppSecondaryButton
} from './AppPrimitives';
import { AppActivityGlyph, normalizeAppLiveState, resolveLiveStateColor } from './AppStatusIndicator';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  responsivePageTitleLine,
  responsivePageTitleSize,
  safeBottomInset
} from './AppTheme';
import { appAccent } from './AppAccentTheme';
import { PodPilotIconId, resolvePodPilotGlassMedia } from './icons/AppIconRegistry';
import { PodPilotIcon } from './icons/PodPilotIcon';
import { PodPilotGlassIcon } from './PodPilotGlassIcon';

export function statusDotColor(state: string): ResourceColor {
  return resolveLiveStateColor(normalizeAppLiveState(state));
}

@ComponentV2
export struct StatusDot {
  @Param state: string = '';
  @Param dotSize: number = 8;

  build() {
    if (
      this.state === 'blocked' ||
      this.state === 'waiting' ||
      this.state === 'permission' ||
      this.state === 'needs-you' ||
      this.state === 'needs_you'
    ) {
      AppActivityGlyph({
        state: normalizeAppLiveState(this.state),
        glyphSize: Math.max(16, this.dotSize + 8)
      })
        .accessibilityLevel('no')
    } else if (this.state === 'working' || this.state === 'monitoring') {
      AppActivityGlyph({
        state: normalizeAppLiveState(this.state),
        glyphSize: Math.max(12, this.dotSize + 4)
      })
        .accessibilityLevel('no')
    } else {
      Row()
        .width(this.dotSize)
        .height(this.dotSize)
        .borderRadius(99)
        .backgroundColor(statusDotColor(this.state))
        .opacity(!this.state ? 0 : (this.state === 'inactive' || this.state === 'idle' ? 0.45 : 1))
        .accessibilityLevel('no')
    }
  }
}

@ComponentV2
export struct EmptyStateView {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param actionLabel: string = '';
  @Param secondaryLabel: string = '';
  @Param icon: Resource | null = null;
  @Param symbolIcon: Resource | null = null;
  @Param iconId: PodPilotIconId | null = null;
  @Param actionSymbol: Resource | null = null;
  @Param secondarySymbol: Resource | null = null;
  @Param dockActionsBottom: boolean = false;
  @Event onAction: () => void = () => {};
  @Event onSecondary: () => void = () => {};

  private navIndicatorHeightVp(): number {
    return getWindowMetrics().navIndicatorHeightVp;
  }

  @Builder
  private emptyBody() {
    Column({ space: 10 }) {
      if (this.iconId !== null && resolvePodPilotGlassMedia(this.iconId) !== null) {
        PodPilotGlassIcon({
          iconId: this.iconId,
          badgeSize: 64,
          variant: 'vivid',
          preferGlassArt: true,
          showGlow: true
        })
          .margin({ bottom: AppSpacing.XSM })
      } else if (this.iconId !== null || this.symbolIcon !== null || this.icon !== null) {
        PodPilotGlassIcon({
          iconId: this.iconId,
          symbol: this.iconId !== null ? null : this.symbolIcon,
          image: this.iconId !== null ? null : this.icon,
          badgeSize: 72,
          glyphSize: 28,
          variant: 'hero',
          preferGlassArt: false,
          showGlow: true,
          effect: 'appear'
        })
          .margin({ bottom: AppSpacing.XSM })
      }
      Text(this.title)
        .fontSize($r('app.float.orca_emptytitle_size'))
        .lineHeight($r('app.float.orca_emptytitle_line'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_foreground'))
        .textAlign(TextAlign.Center)
      if (this.subtitle) {
        Text(this.subtitle)
          .fontSize($r('app.float.orca_emptybody_size'))
          .lineHeight($r('app.float.orca_emptybody_line'))
          .fontColor($r('app.color.orca_muted'))
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private primaryActionButton(fullWidth: boolean) {
    AppPrimaryButton({
      label: this.actionLabel,
      leadingSymbol: this.actionSymbol,
      fullWidth: fullWidth,
      onTap: () => this.onAction()
    })
  }

  @Builder
  private secondaryActionButton(fullWidth: boolean) {
    AppSecondaryButton({
      label: this.secondaryLabel,
      leadingSymbol: this.secondarySymbol,
      fullWidth: fullWidth,
      onTap: () => this.onSecondary()
    })
  }

  build() {
    if (this.dockActionsBottom) {
      Column() {
        Column() {
          this.emptyBody()
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: AppSpacing.XL, right: AppSpacing.XL })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        if (this.actionLabel || this.secondaryLabel) {
          Column({ space: 10 }) {
            if (this.actionLabel) {
              this.primaryActionButton(true)
            }
            if (this.secondaryLabel) {
              this.secondaryActionButton(true)
            }
          }
          .width('100%')
          .padding({ top: AppSpacing.MD, bottom: safeBottomInset(this.navIndicatorHeightVp(), AppSpacing.LG) })
        }
      }
      .width('100%')
      .height('100%')
    } else {
      Column({ space: 10 }) {
        this.emptyBody()
        if (this.actionLabel) {
          Column() {
            this.primaryActionButton(false)
          }
          .margin({ top: AppSpacing.SM })
        }
        if (this.secondaryLabel) {
          this.secondaryActionButton(false)
        }
      }
      .width('100%')
      .padding(28)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
  }
}

@ComponentV2
export struct OfflineBanner {
  @Param visible: boolean = false;
  @Param message: string = '';
  @Param retryLabel: string = '';
  @Param inset: boolean = true;
  @Event onRetry: () => void = () => {};

  build() {
    if (this.visible) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
          .fontSize(AppIconSize.MD)
          .fontColor([$r('app.color.orca_question')])
          .accessibilityLevel('no')
        Text(this.message)
          .fontSize($r('app.float.orca_footnote_size'))
          .lineHeight($r('app.float.orca_footnote_line'))
          .fontColor($r('app.color.orca_foreground'))
          .layoutWeight(1)
        if (this.retryLabel) {
          Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
            Text(this.retryLabel)
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_button_secondary_fg'))
              .maxLines(1)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
            .constraintSize({ minWidth: 56, minHeight: 36 })
            .height(36)
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
            .stateEffect(false)
            .stateStyles({
              normal: {
                .backgroundColor($r('app.color.orca_button_secondary_bg'))
              },
              pressed: {
                .backgroundColor($r('app.color.orca_pressed'))
              }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .responseRegion({ x: 0, y: -6, width: '100%', height: AppTouch.MIN_TARGET })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.retryLabel)
            .onClick(() => this.onRetry())
        }
      }
      .width(this.inset ? undefined : '100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: AppSpacing.LG, right: 10, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .margin({
        left: this.inset ? AppSpacing.LG : 0,
        right: this.inset ? AppSpacing.LG : 0,
        bottom: AppSpacing.MD
      })
      .backgroundColor(appAccent.cardBg)
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .borderRadius(AppRadius.CARD)
      .border({ width: 0.5, color: appAccent.cardBorder })
      .alignItems(VerticalAlign.Center)
      .transition(CARD_APPEAR_TRANSITION)
    }
  }
}

@ComponentV2
export struct SectionHeaderView {
  @Param title: string = '';
  @Param countText: string = '';
  @Param actionLabel: string = '';
  @Param collapsible: boolean = false;
  @Param collapsed: boolean = false;
  @Param leadingIconId: PodPilotIconId | null = null;
  @Event onAction: () => void = () => {};
  @Event onToggle: () => void = () => {};

  @Builder
  private titleContent() {
    if (this.collapsible) {
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(AppIconSize.SM)
        .fontColor([$r('app.color.orca_muted')])
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
        .flexShrink(0)
        .rotate({ angle: this.collapsed ? -90 : 0 })
        .animation({ duration: AppMotion.DURATION_FAST, curve: AppMotion.FLUID_CURVE })
        .accessibilityLevel('no')
    }
    if (this.leadingIconId !== null) {
      PodPilotIcon({
        iconId: this.leadingIconId,
        iconSize: 15,
        iconColor: $r('app.color.orca_muted')
      })
        .flexShrink(0)
        .accessibilityLevel('no')
    }
    Text(this.title)
      .fontSize($r('app.float.orca_sectionheader_size'))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.orca_muted'))
      .flexShrink(1)
      .constraintSize({ minWidth: 0 })
      .maxLines(1)
      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
    if (this.countText) {
      Text(this.countText)
        .fontSize($r('app.float.orca_badge_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
        .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
        .backgroundColor($r('app.color.orca_accent'))
        .borderRadius(AppRadius.PILL)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .flexShrink(0)
    }
  }

  build() {
    Row({ space: AppSpacing.SM }) {
      if (this.collapsible) {
        Row({ space: AppSpacing.SM }) {
          this.titleContent()
          Blank()
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0, minHeight: 28 })
        .alignItems(VerticalAlign.Center)
        .borderRadius(AppRadius.TILE)
        .responseRegion({ x: 0, y: -10, width: '100%', height: AppTouch.MIN_TARGET })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(
          `${this.title}, ${this.collapsed ? t('home.groups.expand') : t('home.groups.collapse')}`
        )
        .onClick(() => this.onToggle())
      } else {
        this.titleContent()
        Blank()
      }
      if (this.actionLabel) {
        Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
          Text(this.actionLabel)
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(appAccent.accent)
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        }
          .height(28)
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
          .flexShrink(0)
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .responseRegion({ x: 0, y: -10, width: '100%', height: AppTouch.MIN_TARGET })
          .stateEffect(false)
          .stateStyles({
            normal: {
              .backgroundColor($r('app.color.orca_button_secondary_bg'))
            },
            pressed: {
              .backgroundColor($r('app.color.orca_pressed'))
            }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.actionLabel)
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .padding({ left: 0, right: 0, top: 14, bottom: AppSpacing.SM })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct PageHeaderBar {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param showBack: boolean = true;
  @Param backA11y: string = '';
  @Param includeStatusBarInset: boolean = true;
  @Param translucent: boolean = false;
  @Param scrolled: boolean = true;
  @BuilderParam trailing: () => void = this.emptyTrailing;
  @Event onBack: () => void = () => {};

  @Builder
  private emptyTrailing() {
  }

  private statusBarHeightVp(): number {
    return getWindowMetrics().statusBarHeightVp;
  }

  private cutoutLeftVp(): number {
    return getWindowMetrics().cutoutLeftVp;
  }

  private cutoutRightVp(): number {
    return getWindowMetrics().cutoutRightVp;
  }

  private topInset(): number {
    return this.includeStatusBarInset ? this.statusBarHeightVp() : 0;
  }

  build() {
    Row({ space: 10 }) {
      if (this.showBack) {
        AppIconButton({
          symbol: $r('sys.symbol.chevron_backward'),
          iconSize: AppIconSize.XL,
          buttonSize: AppTouch.ICON_BUTTON,
          glass: true,
          iconColor: $r('app.color.orca_button_secondary_fg'),
          a11yLabel: this.backA11y || t('common.back'),
          onTap: () => this.onBack()
        })
      }
      Column({ space: AppSpacing.XXS }) {
        Text(this.title)
          .fontSize($r('app.float.orca_detailtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        if (this.subtitle) {
          Text(this.subtitle)
            .fontSize($r('app.float.orca_navsubtitle_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      this.trailing()
    }
    .width('100%')
    .height(56 + this.topInset())
    .alignItems(VerticalAlign.Center)
    .padding({
      left: AppSpacing.MD + this.cutoutLeftVp(),
      right: AppSpacing.MD + this.cutoutRightVp(),
      top: this.topInset()
    })
    .backgroundBlurStyle(this.translucent && this.scrolled ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
    .border(this.translucent && this.scrolled
      ? { width: { bottom: 0.5 }, color: $r('app.color.orca_separator') }
      : { width: 0 })
    .animation({ duration: 180, curve: Curve.EaseOut })
  }
}

@ComponentV2
export struct AppSearchHeader {
  @Param title: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param searchQuery: string = '';
  @Param searchPlaceholder: string = '';
  @Param cancelLabel: string = '';
  @Param searchA11yLabel: string = '';
  @Param filterA11yLabel: string = '';
  @Param showSearch: boolean = true;
  @Param showFilter: boolean = true;
  @Param filterCount: number = 0;
  @Param glassButtons: boolean = false;
  @Param inlineWidthThreshold: number = 460;
  @Param inlineSearchWidth: number = 196;
  @Param leftPaddingExtra: number = 0;
  @Param showSidebarButton: boolean = false;
  @Param sidebarButtonOverlay: boolean = false;
  @Param sidebarActive: boolean = false;
  @Param sidebarA11yLabel: string = '';
  @Param includeStatusBarInset: boolean = false;
  @Param backgroundColorToken: ResourceColor = Color.Transparent;
  @Param searchInputIdPrefix: string = 'orca_search_header';
  @Param searchTrigger: number = 0;
  @Param resetTrigger: number = 0;
  @BuilderParam leadingSlot: () => void = this.emptyLeadingSlot;
  @BuilderParam trailingSlot: () => void = this.emptyLeadingSlot;
  @Event onSearchChange: (query: string) => void = () => {};
  @Event onSearchSubmit: (query: string) => void = () => {};
  @Event onOpenFilter: () => void = () => {};
  @Event onToggleSidebar: () => void = () => {};
  @Event onSearchExpandedChange: (expanded: boolean) => void = () => {};

  private readonly searchController: SearchController = new SearchController();

  @Local private searchExpanded: boolean = false;
  @Local private searchBounce: number = 0;
  @Local private filterBounce: number = 0;
  @Local private sidebarBounce: number = 0;
  @Local private barWidthVp: number = 0;

  private statusBarHeightVp(): number {
    return getWindowMetrics().statusBarHeightVp;
  }

  private cutoutLeftVp(): number {
    return getWindowMetrics().cutoutLeftVp;
  }

  private cutoutRightVp(): number {
    return getWindowMetrics().cutoutRightVp;
  }

  @Builder
  private emptyLeadingSlot() {
  }

  private useInlineSearch(): boolean {
    if (this.barWidthVp === 0) {
      return false;
    }
    return this.barWidthVp - this.cutoutLeftVp() - this.cutoutRightVp() >= this.inlineWidthThreshold;
  }

  private isCompactExpanded(): boolean {
    return this.showSearch && !this.useInlineSearch() &&
      (this.searchExpanded || this.searchQuery.trim().length > 0);
  }

  private resolvedCancelLabel(): string {
    return this.cancelLabel || t('common.cancel');
  }

  private resolvedSearchA11y(): string {
    return this.searchA11yLabel || t('common.search');
  }

  private resolvedFilterA11y(): string {
    return this.filterA11yLabel || t('common.filter');
  }

  private setSearchExpanded(next: boolean): void {
    if (this.searchExpanded !== next) {
      this.searchExpanded = next;
      this.onSearchExpandedChange(next);
    }
  }

  private focusActiveSearchInput(): void {
    const targetId = this.useInlineSearch()
      ? `${this.searchInputIdPrefix}_inline`
      : `${this.searchInputIdPrefix}_compact`;
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus(targetId);
      } catch {
        // Ignore if focus controller is unavailable
      }
    }, 60);
  }

  private animateExpanded(next: boolean, after?: () => void): void {
    try {
      this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
        this.setSearchExpanded(next);
        if (after) {
          after();
        }
      });
    } catch {
      this.setSearchExpanded(next);
      if (after) {
        after();
      }
    }
  }

  @Monitor('searchTrigger')
  private onSearchTriggerChanged(): void {
    if (!this.showSearch) {
      return;
    }
    if (!this.useInlineSearch()) {
      this.animateExpanded(true);
    }
    this.focusActiveSearchInput();
  }

  @Monitor('resetTrigger')
  private onResetTriggerChanged(): void {
    this.searchController.stopEditing();
    this.setSearchExpanded(this.searchQuery.trim().length > 0);
  }

  private toggleCompactSearch(): void {
    if (this.searchExpanded) {
      this.searchController.stopEditing();
      if (this.searchQuery.trim().length === 0) {
        this.animateExpanded(false);
      }
      return;
    }
    this.animateExpanded(true);
    this.focusActiveSearchInput();
  }

  private cancelCompactSearch(): void {
    systemKits.haptics.impact('light');
    this.searchController.stopEditing();
    this.animateExpanded(false, () => {
      this.onSearchChange('');
    });
  }

  build() {
    Column() {
      Row({ space: this.showSidebarButton ? AppSpacing.SM : AppSpacing.XSM }) {
        if (this.showSidebarButton) {
          if (this.sidebarButtonOverlay) {
            Row()
              .width(AppTouch.ICON_BUTTON)
              .height(AppTouch.ICON_BUTTON)
              .flexShrink(0)
          } else {
            AppIconButton({
              symbol: this.sidebarActive ? $r('sys.symbol.open_sidebar') : $r('sys.symbol.close_sidebar'),
              iconSize: AppIconSize.XL,
              buttonSize: AppTouch.ICON_BUTTON,
              active: this.sidebarActive,
              glass: true,
              bounceTrigger: this.sidebarBounce,
              a11yLabel: this.sidebarA11yLabel || t('home.harmony.toggleSidebar'),
              onTap: () => {
                this.sidebarBounce++;
                this.onToggleSidebar();
              }
            })
          }
        }

        this.leadingSlot()
        if (this.title) {
          Text(this.title)
            .fontSize(responsivePageTitleSize(this.breakpoint))
            .lineHeight(responsivePageTitleLine(this.breakpoint))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
            .textAlign(TextAlign.Start)
            .constraintSize({ minWidth: 0 })
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        } else {
          if (!this.useInlineSearch() || !this.showSearch || this.inlineSearchWidth > 0) {
            Blank()
          }
        }

        if (this.showSearch) {
          if (this.useInlineSearch()) {
            if (this.inlineSearchWidth > 0) {
              Search({
                value: this.searchQuery,
                placeholder: this.searchPlaceholder,
                controller: this.searchController
              })
                .id(`${this.searchInputIdPrefix}_inline`)
                .width(this.inlineSearchWidth)
                .height(36)
                .borderRadius(18)
                .backgroundColor(appAccent.cardBg)
                .cancelButton({ style: CancelButtonStyle.INPUT })
                .onChange((q: string) => {
                  this.onSearchChange(q);
                })
                .onSubmit((q: string) => {
                  this.searchController.stopEditing();
                  this.onSearchSubmit(q);
                })
            } else {
              Search({
                value: this.searchQuery,
                placeholder: this.searchPlaceholder,
                controller: this.searchController
              })
                .id(`${this.searchInputIdPrefix}_inline`)
                .layoutWeight(1)
                .height(38)
                .borderRadius(19)
                .backgroundColor(appAccent.cardBg)
                .cancelButton({ style: CancelButtonStyle.INPUT })
                .onChange((q: string) => {
                  this.onSearchChange(q);
                })
                .onSubmit((q: string) => {
                  this.searchController.stopEditing();
                  this.onSearchSubmit(q);
                })
            }
          } else {
            AppIconButton({
              symbol: $r('sys.symbol.magnifyingglass'),
              iconSize: AppIconSize.LG,
              glass: this.glassButtons,
              active: this.searchExpanded || this.searchQuery.length > 0,
              bounceTrigger: this.searchBounce,
              a11yLabel: this.resolvedSearchA11y(),
              onTap: () => {
                this.searchBounce++;
                this.toggleCompactSearch();
              }
            })
          }
        }

        if (this.showFilter) {
          AppBadgeIconButton({
            symbol: $r('sys.symbol.slider_horizontal_2'),
            iconSize: AppIconSize.LG,
            glass: this.glassButtons,
            active: this.filterCount > 0,
            badgeCount: this.filterCount,
            bounceTrigger: this.filterBounce,
            a11yLabel: this.resolvedFilterA11y(),
            onTap: () => {
              this.filterBounce++;
              this.onOpenFilter();
            }
          })
        }

        this.trailingSlot()
      }
      .width('100%')
      .height(this.title ? 56 : undefined)
      .padding({
        left: (this.showSidebarButton
          ? AppSpacing.MD
          : (this.title ? AppSpacing.LG + this.leftPaddingExtra : AppSpacing.LG)) + this.cutoutLeftVp(),
        right: (this.title ? AppSpacing.MD : AppSpacing.LG) + this.cutoutRightVp(),
        bottom: this.title ? 0 : AppSpacing.SM
      })
      .alignItems(VerticalAlign.Center)

      if (this.isCompactExpanded()) {
        Row({ space: AppSpacing.SM }) {
          Search({
            value: this.searchQuery,
            placeholder: this.searchPlaceholder,
            controller: this.searchController
          })
            .id(`${this.searchInputIdPrefix}_compact`)
            .height(38)
            .borderRadius(19)
            .layoutWeight(1)
            .backgroundColor(appAccent.cardBg)
            .cancelButton({ style: CancelButtonStyle.INPUT })
            .onChange((q: string) => {
              this.onSearchChange(q);
            })
            .onSubmit((q: string) => {
              this.searchController.stopEditing();
              this.onSearchSubmit(q);
            })

          Button(this.resolvedCancelLabel(), { type: ButtonType.Capsule })
            .height(38)
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
            .stateEffect(false)
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
            .border({ width: 0.5, color: appAccent.cardBorder })
            .fontColor(appAccent.accent)
            .fontSize(AppTypography.BUTTON_COMPACT)
            .fontWeight(FontWeight.Medium)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.MIN_TARGET })
            .hoverEffect(HoverEffect.Highlight)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.resolvedCancelLabel())
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => this.cancelCompactSearch())
        }
        .width('100%')
        .padding({
          left: AppSpacing.LG + this.cutoutLeftVp(),
          right: AppSpacing.LG + this.cutoutRightVp(),
          bottom: AppSpacing.SM
        })
        .transition(TOP_BANNER_TRANSITION)
      }
    }
    .width('100%')
    .padding({ top: this.includeStatusBarInset ? this.statusBarHeightVp() : 0 })
    .backgroundColor(this.backgroundColorToken)
    .onAreaChange((_old: Area, area: Area) => {
      const nextWidth = Number(area.width);
      if (nextWidth > 0 && nextWidth !== this.barWidthVp) {
        this.barWidthVp = nextWidth;
      }
    })
  }
}
