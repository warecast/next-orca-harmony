import { webview } from '@kit.ArkWeb';
import { t } from '../../i18n/harmony-i18n';
import {
  isAllowedBrowserNavigationUrl,
  isBlockedLoopbackPortUrl,
  isLocalDevOriginUrl,
  normalizeBrowserTargetUrl
} from '../../security/webview-url-guard';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import { OrcaIconButton } from '../../ui/OrcaPrimitives';
import { OrcaIconSize, OrcaRadius, OrcaSpacing } from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct BrowserScreen {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param initialUrl: string = 'http://localhost:3000';
  @Event onBack: () => void = () => {};

  private readonly controller: webview.WebviewController = new webview.WebviewController();
  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private urlInput: string = 'http://localhost:3000';
  @Local private currentUrl: string = 'http://localhost:3000';
  @Local private progress: number = 0;
  @Local private pageError: string = '';
  @Local private renderCrashCount: number = 0;

  aboutToAppear(): void {
    const start = normalizeBrowserTargetUrl(this.initialUrl) ?? 'http://localhost:3000';
    this.urlInput = start;
    this.currentUrl = start;
  }


  private navigateTo(raw: string): void {
    const target = normalizeBrowserTargetUrl(raw);
    if (!target || isBlockedLoopbackPortUrl(target, embeddedTailscaleService.getActiveTunnelPorts())) {
      this.pageError = t('session.browser.loadFailed');
      return;
    }
    this.urlInput = target;
    this.currentUrl = target;
    this.pageError = '';
    this.renderCrashCount = 0;
    try {
      this.controller.loadUrl(target);
    } catch (err) {
      this.pageError = (err as Error).message;
    }
  }

  private isLocalDevUrl(url: string): boolean {
    return isLocalDevOriginUrl(url);
  }

  private recoverRenderer(reason: string): void {
    if (this.renderCrashCount < 2) {
      this.renderCrashCount++;
      this.pageError = '';
      try {
        this.controller.refresh();
        return;
      } catch {
        // Fall through to error banner if refresh throws
      }
    }
    this.pageError = reason || t('session.browser.loadFailed');
  }

  build() {
    Column({ space: OrcaSpacing.XSM }) {
      PageHeaderBar({
        title: t('session.browser.title'),
        subtitle: this.currentUrl,
        onBack: () => this.onBack()
      })

      Row({ space: OrcaSpacing.SM }) {
        OrcaIconButton({
          symbol: $r('sys.symbol.chevron_backward'),
          iconSize: OrcaIconSize.LG,
          buttonSize: 40,
          glass: true,
          a11yLabel: t('session.browser.back'),
          onTap: () => {
            try {
              if (this.controller.accessBackward()) {
                this.controller.backward();
              }
            } catch {}
          }
        })

        OrcaIconButton({
          symbol: $r('sys.symbol.arrow_clockwise'),
          iconSize: OrcaIconSize.LG,
          buttonSize: 40,
          glass: true,
          a11yLabel: t('session.browser.refresh'),
          onTap: () => {
            this.pageError = '';
            try {
              this.controller.refresh();
            } catch {}
          }
        })

        TextInput({ text: this.urlInput, placeholder: 'https://…' })
          .id('orca-browser-url-input')
          .layoutWeight(1)
          .height(40)
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_text_tertiary'))
          .backgroundColor($r('app.color.orca_composer_control'))
          .borderRadius(OrcaRadius.CARD)
          .border({ width: 0.5, color: $r('app.color.orca_composer_border') })
          .padding({ left: 14, right: 14 })
          .enterKeyType(EnterKeyType.Go)
          .onChange((v: string) => {
            this.urlInput = v;
          })
          .onSubmit(() => this.navigateTo(this.urlInput))

        if (this.store.kits) {
          OrcaIconButton({
            symbol: $r('sys.symbol.share'),
            iconSize: OrcaIconSize.LG,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('session.browser.shareUrl'),
            onTap: () => {
              void this.store.kits?.share.shareText({
                title: t('session.browser.shareTitle'),
                text: this.currentUrl
              });
            }
          })
        }
      }
      .width('100%')
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, bottom: 2 })
      .alignItems(VerticalAlign.Center)

      if (this.progress > 0 && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color(appAccent.accent)
      }

      if (this.pageError) {
        Column() {
          OrcaInlineBanner({
            message: this.pageError,
            tone: 'error'
          })
        }
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
        .width('100%')
      }

      Web({ src: this.currentUrl, controller: this.controller })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .fileAccess(false)
        .geolocationAccess(false)
        .allowWindowOpenMethod(false)
        .mixedMode(this.isLocalDevUrl(this.currentUrl) ? MixedMode.Compatible : MixedMode.None)
        .layoutWeight(1)
        .width('100%')
        .onLoadIntercept((event) => {
          const reqUrl = event?.data?.getRequestUrl() ?? '';
          if (!isAllowedBrowserNavigationUrl(reqUrl)) {
            return true;
          }
          return isBlockedLoopbackPortUrl(reqUrl, embeddedTailscaleService.getActiveTunnelPorts());
        })
        .onProgressChange((event) => {
          this.progress = event?.newProgress ?? 0;
        })
        .onPageBegin((event) => {
          if (event?.url) {
            this.currentUrl = event.url;
            this.urlInput = event.url;
          }
          this.pageError = '';
        })
        .onErrorReceive((event) => {
          this.pageError = event?.error?.getErrorInfo() ?? t('session.browser.loadFailed');
        })
        .onRenderExited(() => {
          this.recoverRenderer(t('session.browser.loadFailed'));
        })
        .onRenderProcessNotResponding(() => {
          this.recoverRenderer(t('session.browser.loadFailed'));
        })
    }
    .width('100%')
    .height('100%')
    .padding({ bottom: this.metrics.navIndicatorHeightVp })
    .backgroundColor($r('app.color.orca_background'))
    .keyboardShortcut('l', [ModifierKey.CTRL], () => {
      try {
        this.getUIContext().getFocusController().requestFocus('orca-browser-url-input');
      } catch {}
    })
    .keyboardShortcut('r', [ModifierKey.CTRL], () => {
      this.pageError = '';
      try {
        this.controller.refresh();
      } catch {}
    })
  }
}
