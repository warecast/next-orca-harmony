import { BreakpointType } from '../navigation/Routes';
import { getWindowMetrics, WindowMetricsState } from '../state/WindowMetricsState';
import { appAccent } from './AppAccentTheme';
import { AppGroupedCard } from './AppPrimitives';
import {
  AppSpacing,
  AppTypography,
  contentMaxWidth,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from './AppTheme';
import { PageHeaderBar } from './StatusViews';

export const SETTINGS_DIVIDER_INSET_TEXT: number = 16;
export const SETTINGS_DIVIDER_INSET_ICON: number = 56;

@ComponentV2
export struct AppSettingsPage {
  @Param title: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Param showBack: boolean = true;
  @Param sectionGap: number = AppSpacing.LG;
  @BuilderParam content: () => void = this.defaultContent;
  @Event onBack: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly scroller: Scroller = new Scroller();
  @Local private scrolled: boolean = false;

  @Builder
  private defaultContent() {
  }

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll(this.scroller) {
        Column() {
          Column({ space: this.sectionGap }) {
            this.content()
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          .padding({
            left: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
            right: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
            top: 56 + this.windowMetrics.statusBarHeightVp + AppSpacing.SM,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .fadingEdge(false)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onDidScroll(() => {
        const y = this.scroller.currentOffset()?.yOffset ?? 0;
        const next = y > 6;
        if (next !== this.scrolled) {
          this.scrolled = next;
        }
      })

      PageHeaderBar({
        title: this.title,
        showBack: this.showBack,
        translucent: true,
        scrolled: this.scrolled,
        onBack: () => this.onBack()
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(appAccent.pageBg)
  }
}

@ComponentV2
export struct AppSettingsSection {
  @Param title: string = '';
  @Param footer: string = '';
  @Param cardPadding: number = 0;
  @Param showBorder: boolean = true;
  @BuilderParam content: () => void = this.defaultContent;

  @Builder
  private defaultContent() {
  }

  build() {
    Column({ space: 0 }) {
      if (this.title) {
        Text(this.title)
          .fontSize($r('app.float.orca_sectionheader_size'))
          .lineHeight($r('app.float.orca_sectionheader_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.XSM })
      }

      AppGroupedCard({
        cardPadding: this.cardPadding,
        showBorder: this.showBorder
      }) {
        this.content()
      }

      if (this.footer) {
        Text(this.footer)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XSM })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct AppSettingsDivider {
  @Param insetLeft: number = SETTINGS_DIVIDER_INSET_TEXT;
  @Param insetRight: number = AppSpacing.LG;

  build() {
    Divider()
      .color($r('app.color.orca_separator'))
      .strokeWidth(0.5)
      .margin({ left: this.insetLeft, right: this.insetRight })
  }
}
