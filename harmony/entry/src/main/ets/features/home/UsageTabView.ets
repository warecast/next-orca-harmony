import { SymbolGlyphModifier } from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import {
  HomeStatsSummaryView,
  UsageBalanceRowView,
  UsageCardView,
  UsageDisplayMode,
  UsageMeterTone,
  UsageSectionView,
  UsageWindowView
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { showToastMessage } from '../../ui/Feedback';
import { OrcaIcons } from '../../ui/OrcaIcons';
import {
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  responsiveCardPadding,
  responsiveSectionGap
} from '../../ui/OrcaTheme';
import { EmptyStateView, SectionHeaderView, StatusDot } from '../../ui/StatusViews';

// Keep header title and non-wide progress bars on the same 48vp left grid.
const USAGE_ICON_TILE_SIZE: number = 36;
const USAGE_HEADER_GAP: number = OrcaSpacing.MD;
const USAGE_LEADING_GUTTER: number = USAGE_ICON_TILE_SIZE + USAGE_HEADER_GAP;
const USAGE_WINDOW_GAP: number = OrcaSpacing.SM;
const USAGE_WINDOW_LABEL_WIDTH: number = USAGE_LEADING_GUTTER - USAGE_WINDOW_GAP;
const USAGE_VALUE_WIDTH_USED: number = 44;
const USAGE_VALUE_WIDTH_REMAINING: number = 68;

@Component
export struct UsageTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  @Prop @Watch('onActiveChanged') active: boolean = false;
  onOpenPairSheet: () => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private connectedIds: string[] = [];
  @State private activeHostId: string = '';
  @State private displayMode: UsageDisplayMode = 'used';
  @State private sections: UsageSectionView[] = [];
  @State private stats: HomeStatsSummaryView | null = null;
  @State private hasSnapshot: boolean = false;
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private hostError: string = '';
  @State private usageRev: number = 0;
  @State private nowMs: number = Date.now();
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  private clockTimer: number = -1;

  aboutToAppear(): void {
    this.nowMs = Date.now();
    this.syncFromStore();
    if (this.active) {
      this.store.usageStore.ensureActiveUsage();
      this.startClockTimer();
    }
  }

  aboutToDisappear(): void {
    this.stopClockTimer();
  }

  private onActiveChanged(): void {
    if (this.active) {
      this.nowMs = Date.now();
      this.store.usageStore.ensureActiveUsage();
      this.syncFromStore();
      this.startClockTimer();
    } else {
      this.stopClockTimer();
    }
  }

  private startClockTimer(): void {
    if (this.clockTimer >= 0) {
      return;
    }
    this.clockTimer = setInterval(() => {
      this.nowMs = Date.now();
      this.syncFromStore();
    }, 60_000);
  }

  private stopClockTimer(): void {
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.hosts = this.store.hosts.slice();
    this.connectedIds = this.store.connectedIds.slice();
    this.activeHostId = this.store.usageStore.resolveActiveHostId();
    this.displayMode = this.store.usageStore.displayMode;
    this.hasSnapshot = this.store.usageStore.hasSnapshot(this.activeHostId);
    this.loading = this.store.usageStore.isHostLoading(this.activeHostId);
    this.refreshing = this.store.usageStore.isHostRefreshing(this.activeHostId);
    this.hostError = this.store.usageStore.getHostError(this.activeHostId);
    this.usageRev = this.store.usageStore.revision;
    this.sections = this.hasSnapshot
      ? this.store.usageStore.getSections(this.activeHostId, this.nowMs)
      : [];
    this.stats = this.store.usageStore.getStatsSummary();
  }

  private activeHost(): PairedHost | null {
    if (!this.activeHostId) {
      return null;
    }
    return this.hosts.find((host: PairedHost) => host.id === this.activeHostId) ?? null;
  }

  private isHostConnected(hostId: string): boolean {
    return !!hostId && this.connectedIds.includes(hostId);
  }

  private activeHostTitle(): string {
    const host = this.activeHost();
    if (!host) {
      return '';
    }
    return this.store.displayHostName(host.id, host.name);
  }

  private meterColor(tone: UsageMeterTone): Resource {
    if (tone === 'red') {
      return $r('app.color.orca_destructive');
    }
    if (tone === 'amber') {
      return $r('app.color.orca_question');
    }
    if (tone === 'green') {
      return $r('app.color.orca_done');
    }
    return $r('app.color.orca_muted');
  }

  private meterValueSlotWidth(): number {
    return this.displayMode === 'remaining' ? USAGE_VALUE_WIDTH_REMAINING : USAGE_VALUE_WIDTH_USED;
  }

  private providerInitial(card: UsageCardView): string {
    const label = (card.title || card.provider).trim();
    return label.length > 0 ? label.charAt(0).toUpperCase() : '';
  }

  private cardRenderKey(sectionId: string, card: UsageCardView): string {
    const winSig = card.windows
      .map((w: UsageWindowView) => `${w.key}=${w.shownPercent}:${w.valueLabel}:${w.tone}:${w.resetLabel}:${w.loading ? 1 : 0}`)
      .join('|');
    const balSig = card.balances
      .map((b: UsageBalanceRowView) => `${b.currencyCode}=${b.totalText}:${b.breakdownText}`)
      .join('|');
    return `${sectionId}:${card.key}:${card.active ? 1 : 0}:${card.fetching ? 1 : 0}:${card.statusLabel}:${card.statusMessage}:${card.balanceNotice}:${winSig}:${balSig}`;
  }

  private async handleRefresh(): Promise<void> {
    if (!this.activeHostId || !this.isHostConnected(this.activeHostId)) {
      this.refreshing = false;
      return;
    }
    this.store.kits?.haptics.impact('light');
    this.nowMs = Date.now();
    await this.store.usageStore.refreshUsage(this.activeHostId);
    this.syncFromStore();
  }

  private async handleReconnectActiveHost(): Promise<void> {
    const host = this.activeHost();
    if (!host) {
      return;
    }
    this.store.kits?.haptics.impact('selection');
    await this.store.refreshAllHosts();
    this.store.usageStore.ensureActiveUsage();
    this.syncFromStore();
    if (!this.isHostConnected(host.id)) {
      showToastMessage(t('home.harmony.allOfflineReconnecting'), 1800, this.getUIContext());
    }
  }

  @Builder
  private hostPickerMenu() {
    Menu() {
      ForEach(this.hosts, (host: PairedHost) => {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(
            this.isHostConnected(host.id) ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle')
          )
            .fontSize(OrcaIconSize.MD)
            .fontColor([
              this.isHostConnected(host.id) ? $r('app.color.orca_done') : $r('app.color.orca_muted')
            ]),
          content: this.store.displayHostName(host.id, host.name),
          labelInfo: host.id === this.activeHostId ? t('home.usage.active') : ''
        })
          .onClick(() => {
            this.store.kits?.haptics.impact('selection');
            this.store.usageStore.selectHost(host.id);
            this.syncFromStore();
          })
      }, (host: PairedHost) => `${host.id}:${this.isHostConnected(host.id) ? 1 : 0}:${host.id === this.activeHostId ? 1 : 0}`)
    }
  }

  @Builder
  private controlBar() {
    Row({ space: OrcaSpacing.SM }) {
      if (this.activeHost() !== null) {
        if (this.hosts.length > 1) {
          Row({ space: OrcaSpacing.XSM }) {
            StatusDot({
              state: this.isHostConnected(this.activeHostId) ? 'connected' : 'inactive',
              dotSize: 7
            })
            Text(this.activeHostTitle())
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.breakpoint === 'sm' ? 124 : 160 })
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(OrcaIconSize.XS)
              .fontColor([$r('app.color.orca_muted')])
          }
          .height(34)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.SM })
          .borderRadius(OrcaRadius.PILL)
          .backgroundColor($r('app.color.orca_card'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .bindMenu(this.hostPickerMenu())
        } else {
          Row({ space: OrcaSpacing.XSM }) {
            StatusDot({
              state: this.isHostConnected(this.activeHostId) ? 'connected' : 'inactive',
              dotSize: 7
            })
            Text(this.activeHostTitle())
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.breakpoint === 'sm' ? 124 : 180 })
          }
          .height(34)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
          .borderRadius(OrcaRadius.PILL)
          .backgroundColor($r('app.color.orca_card'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .alignItems(VerticalAlign.Center)
        }
      }

      Blank()

      // Segmented display mode toggle: Used vs Remaining
      Row({ space: 2 }) {
        this.displayModePill('used', t('home.usage.displayUsed'))
        this.displayModePill('remaining', t('home.usage.displayRemaining'))
      }
      .padding(2)
      .borderRadius(OrcaRadius.PILL)
      .backgroundColor($r('app.color.orca_card'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })

      if (this.activeHost() !== null) {
        OrcaIconButton({
          symbol: $r('sys.symbol.arrow_clockwise'),
          iconSize: OrcaIconSize.MD,
          buttonSize: 34,
          glass: true,
          isEnabled: this.isHostConnected(this.activeHostId) && !this.refreshing,
          a11yLabel: t('home.usage.refresh'),
          onTap: () => {
            void this.handleRefresh();
          }
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private displayModePill(mode: UsageDisplayMode, label: string) {
    Text(label)
      .fontSize($r('app.float.orca_badge_size'))
      .fontWeight(this.displayMode === mode ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.displayMode === mode ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
      .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 5, bottom: 5 })
      .borderRadius(OrcaRadius.PILL)
      .backgroundColor(this.displayMode === mode ? $r('app.color.orca_accent') : Color.Transparent)
      .maxLines(1)
      .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
      .onClick(() => {
        if (this.displayMode !== mode) {
          this.store.kits?.haptics.impact('selection');
          this.store.usageStore.setDisplayMode(mode);
          this.syncFromStore();
        }
      })
  }

  @Builder
  private statsSummarySection(summary: HomeStatsSummaryView) {
    Column({ space: 0 }) {
      SectionHeaderView({
        title: t('home.stats.heading')
      })

      OrcaGroupedCard() {
        Row() {
          this.statCell(summary.agentsSpawnedText, t('home.stats.agentsSpawned'))

          Divider()
            .vertical(true)
            .height(34)
            .color($r('app.color.orca_separator'))
            .strokeWidth(0.5)

          this.statCell(summary.agentTimeText, t('home.stats.agentTime'))

          Divider()
            .vertical(true)
            .height(34)
            .color($r('app.color.orca_separator'))
            .strokeWidth(0.5)

          this.statCell(summary.prsCreatedText, t('home.stats.prsCreated'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: 14, bottom: 13 })
      }
    }
    .width('100%')
  }

  @Builder
  private statCell(value: string, label: string) {
    Column({ space: OrcaSpacing.XXS }) {
      Text(value)
        .fontSize($r('app.float.orca_detailtitle_size'))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.orca_foreground'))
        .fontFeature('"tnum" on')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(label)
        .fontSize($r('app.float.orca_meta_size'))
        .fontColor($r('app.color.orca_muted'))
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
    .alignItems(HorizontalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(`${label}, ${value}`)
  }

  @Builder
  private usageWindowRow(win: UsageWindowView) {
    if (win.wide) {
      Column({ space: OrcaSpacing.XS }) {
        Text(win.label)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        this.meterTrackAndValue(win)

        if (win.resetLabel) {
          Text(win.resetLabel)
            .fontSize($r('app.float.orca_badge_size'))
            .lineHeight($r('app.float.orca_badge_line'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .accessibilityGroup(true)
      .accessibilityText(`${win.label}, ${win.valueLabel}${win.resetLabel ? `, ${win.resetLabel}` : ''}`)
    } else {
      Column({ space: OrcaSpacing.XXS }) {
        Row({ space: USAGE_WINDOW_GAP }) {
          Text(win.label)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width(USAGE_WINDOW_LABEL_WIDTH)
            .flexShrink(0)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row() {
            this.meterTrackAndValue(win)
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (win.resetLabel) {
          Text(win.resetLabel)
            .fontSize($r('app.float.orca_badge_size'))
            .lineHeight($r('app.float.orca_badge_line'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: USAGE_LEADING_GUTTER })
        }
      }
      .width('100%')
      .accessibilityGroup(true)
      .accessibilityText(`${win.label}, ${win.valueLabel}${win.resetLabel ? `, ${win.resetLabel}` : ''}`)
    }
  }

  @Builder
  private meterTrackAndValue(win: UsageWindowView) {
    Row({ space: OrcaSpacing.SM }) {
      Progress({
        value: win.shownPercent >= 0 ? win.shownPercent : 0,
        total: 100,
        type: ProgressType.Linear
      })
        .layoutWeight(1)
        .height(6)
        .color(this.meterColor(win.tone))
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .style({ strokeWidth: 6, enableSmoothEffect: true })

      Row() {
        if (win.loading) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color($r('app.color.orca_muted'))
        } else {
          Text(win.valueLabel)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor(win.unavailable ? $r('app.color.orca_text_tertiary') : $r('app.color.orca_foreground'))
            .fontFeature('"tnum" on')
            .textAlign(TextAlign.End)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width(this.meterValueSlotWidth())
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private balanceSection(card: UsageCardView) {
    Column({ space: OrcaSpacing.XS }) {
      ForEach(card.balances, (entry: UsageBalanceRowView) => {
        Column({ space: OrcaSpacing.XXS }) {
          Row({ space: OrcaSpacing.SM }) {
            Text(entry.label)
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_muted'))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(entry.totalText)
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .lineHeight($r('app.float.orca_rowsubtitle_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .fontFeature('"tnum" on')
              .flexShrink(0)
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (entry.breakdownText) {
            Text(entry.breakdownText)
              .fontSize($r('app.float.orca_badge_size'))
              .lineHeight($r('app.float.orca_badge_line'))
              .fontColor($r('app.color.orca_text_tertiary'))
              .fontFeature('"tnum" on')
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
      }, (entry: UsageBalanceRowView) => `${card.key}:${entry.currencyCode}:${entry.totalText}`)

      if (card.balanceNotice) {
        Text(card.balanceNotice)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor(card.balanceWarning ? $r('app.color.orca_question') : $r('app.color.orca_text_tertiary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding({ top: OrcaSpacing.XS })
  }

  @Builder
  private providerIconTile(card: UsageCardView) {
    Stack({ alignContent: Alignment.Center }) {
      if (resolveAgentIcon(card.provider)) {
        Image(resolveAgentIcon(card.provider)!)
          .width(20)
          .height(20)
          .borderRadius(OrcaRadius.MARK)
          .objectFit(ImageFit.Contain)
      } else if (this.providerInitial(card).length > 0) {
        Text(this.providerInitial(card))
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
      } else {
        SymbolGlyph(OrcaIcons.AGENT)
          .fontSize(OrcaIconSize.MD)
          .fontColor([$r('app.color.orca_muted')])
      }
    }
    .width(USAGE_ICON_TILE_SIZE)
    .height(USAGE_ICON_TILE_SIZE)
    .flexShrink(0)
    .borderRadius(OrcaRadius.TILE)
    .backgroundColor($r('app.color.orca_accent'))
  }

  @Builder
  private usageAccountCard(card: UsageCardView) {
    Column({ space: OrcaSpacing.SM }) {
      Row({ space: USAGE_HEADER_GAP }) {
        this.providerIconTile(card)

        Column({ space: OrcaSpacing.XXS }) {
          Text(this.store.maskText(card.title))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .lineHeight($r('app.float.orca_rowtitle_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (card.subtitle) {
            Text(this.store.maskText(card.subtitle))
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_muted'))
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (card.active) {
          OrcaStatusPill({
            label: t('home.usage.active'),
            tone: 'done'
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (card.windows.length > 0) {
        Column({ space: OrcaSpacing.SM }) {
          ForEach(card.windows, (win: UsageWindowView) => {
            this.usageWindowRow(win)
          }, (win: UsageWindowView) => `${card.key}:${win.key}:${win.shownPercent}:${win.valueLabel}:${win.resetLabel}:${win.loading ? 1 : 0}`)
        }
        .width('100%')
        .padding({ top: OrcaSpacing.XXS })
      }

      if (card.windows.length === 0 && (card.balances.length > 0 || card.balanceNotice)) {
        this.balanceSection(card)
      }

      if (card.statusLabel || card.statusMessage) {
        Column({ space: OrcaSpacing.XXS }) {
          if (card.statusLabel) {
            Text(card.statusLabel)
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          if (card.statusMessage) {
            Text(card.statusMessage)
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .width('100%')
        .padding({ top: OrcaSpacing.XXS })
      }
    }
    .width('100%')
    .padding({
      left: responsiveCardPadding(this.breakpoint),
      right: responsiveCardPadding(this.breakpoint),
      top: this.breakpoint === 'sm' ? OrcaSpacing.MD : 14,
      bottom: this.breakpoint === 'sm' ? OrcaSpacing.MD : 14
    })
  }

  @Builder
  private hostUsageContent() {
    if (this.hosts.length === 0) {
      EmptyStateView({
        symbolIcon: OrcaIcons.USAGE,
        title: t('home.usage.emptyTitle'),
        subtitle: t('home.usage.pairComputer'),
        actionLabel: t('hosts.tab.addDevice'),
        actionSymbol: $r('sys.symbol.plus'),
        onAction: () => {
          this.onOpenPairSheet();
        }
      })
        .margin({ top: OrcaSpacing.XL })
    } else if (!this.isHostConnected(this.activeHostId)) {
      EmptyStateView({
        symbolIcon: OrcaIcons.USAGE,
        title: t('home.usage.emptyTitle'),
        subtitle: t('home.usage.connectDesktop', buildI18nParams('desktop', this.activeHostTitle())),
        actionLabel: t('home.harmony.retry'),
        actionSymbol: $r('sys.symbol.arrow_clockwise'),
        onAction: () => {
          void this.handleReconnectActiveHost();
        }
      })
        .margin({ top: OrcaSpacing.XL })
    } else if (this.loading && !this.hasSnapshot) {
      Column({ space: OrcaSpacing.MD }) {
        LoadingProgress()
          .width(32)
          .height(32)
          .color($r('app.color.orca_blue'))
        Text(t('accounts.screen.loadingAccounts'))
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .fontColor($r('app.color.orca_muted'))
      }
      .width('100%')
      .padding({ top: 56, bottom: 48 })
      .alignItems(HorizontalAlign.Center)
    } else if (!this.hasSnapshot && this.hostError) {
      EmptyStateView({
        symbolIcon: $r('sys.symbol.exclamationmark_triangle'),
        title: t('home.usage.emptyTitle'),
        subtitle: this.hostError,
        actionLabel: t('home.harmony.retry'),
        actionSymbol: $r('sys.symbol.arrow_clockwise'),
        onAction: () => {
          void this.handleRefresh();
        }
      })
        .margin({ top: OrcaSpacing.XL })
    } else if (this.sections.length === 0) {
      EmptyStateView({
        symbolIcon: OrcaIcons.USAGE,
        title: t('home.usage.emptyTitle'),
        subtitle: t('home.usage.addAccountsOnComputer'),
        actionLabel: t('home.usage.refresh'),
        actionSymbol: $r('sys.symbol.arrow_clockwise'),
        onAction: () => {
          void this.handleRefresh();
        }
      })
        .margin({ top: OrcaSpacing.XL })
    } else {
      Column({ space: OrcaSpacing.MD }) {
        ForEach(this.sections, (section: UsageSectionView) => {
          Column({ space: 0 }) {
            SectionHeaderView({
              title: section.title,
              countText: section.updatedLabel
            })

            OrcaGroupedCard() {
              ForEach(section.cards, (card: UsageCardView, idx: number) => {
                if (idx > 0) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
                }
                this.usageAccountCard(card)
              }, (card: UsageCardView) => this.cardRenderKey(section.id, card))
            }
          }
          .width('100%')
        }, (section: UsageSectionView) => `${this.activeHostId}:${section.id}:${this.usageRev}:${this.nowMs}:${section.updatedLabel}:${section.cards.length}:${this.displayMode}`)
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      Refresh({ refreshing: $$this.refreshing }) {
        Scroll() {
          Column() {
            Column({ space: responsiveSectionGap(this.breakpoint) }) {
              if (this.hosts.length > 0) {
                this.controlBar()
              }

              if (this.stats !== null) {
                this.statsSummarySection(this.stats)
              }

              this.hostUsageContent()
            }
            .width('100%')
            .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
            .padding({
              left: horizontalInset(this.breakpoint),
              right: horizontalInset(this.breakpoint),
              top: OrcaSpacing.XS,
              bottom: floatingTabBottomClearance(this.navIndicatorHeightVp)
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .align(Alignment.TopStart)
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Auto)
        .scrollBarWidth(3)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring)
      }
      .layoutWeight(1)
      .width('100%')
      .onRefreshing(() => void this.handleRefresh())
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
