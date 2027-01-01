import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import { terminalOverviewCache } from '../../application/terminal-overview-cache';
import {
  OverviewCounts,
  OverviewFilterKind,
  OverviewSessionItem,
  countOverviewItems,
  filterAndSortOverviewItems
} from '../../application/terminal-overview-model';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { appAccent } from '../../ui/AppAccentTheme';
import { AgentStatusAvatar } from '../../ui/AgentStatusAvatar';
import { AppIcons } from '../../ui/AppIcons';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  safeBottomInset
} from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import {
  resolveTerminalColorPalette,
  TerminalColorPalette
} from './terminal-color-themes';

@ComponentV2
struct OverviewFilterSegment {
  @Param kind: OverviewFilterKind = 'all';
  @Param activeFilter: OverviewFilterKind = 'all';
  @Param label: string = '';
  @Event onSelect: (kind: OverviewFilterKind) => void = () => {};

  build() {
    Text(this.label)
      .layoutWeight(1)
      .height(32)
      .textAlign(TextAlign.Center)
      .fontSize($r('app.float.orca_buttoncompact_size'))
      .fontWeight(this.activeFilter === this.kind ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(
        this.activeFilter === this.kind
          ? $r('app.color.orca_button_primary_fg')
          : $r('app.color.orca_muted')
      )
      .backgroundColor(
        this.activeFilter === this.kind
          ? appAccent.primaryBg
          : Color.Transparent
      )
      .borderRadius(AppRadius.PILL)
      .maxLines(1)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .onClick(() => this.onSelect(this.kind))
  }
}

@ComponentV2
export struct TerminalOverviewSheet {
  @Param items: OverviewSessionItem[] = [];
  @Param subtitle: string = '';
  @Param isDark: boolean = true;
  @Param breakpoint: BreakpointType = 'sm';
  @Param canCreateAgent: boolean = true;
  @Param canCreateTerminal: boolean = true;

  @Event onSelectItem: (item: OverviewSessionItem) => void = () => {};
  @Event onCreateAgent: () => void = () => {};
  @Event onCreateTerminal: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Event onHapticTap: () => void = () => {};

  @Local private filter: OverviewFilterKind = 'all';
  @Local private palette: TerminalColorPalette = resolveTerminalColorPalette('auto', true).palette;

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const themeId = terminalColorThemeStore.ensureLoaded(ctx);
      this.palette = resolveTerminalColorPalette(themeId, this.isDark).palette;
    } catch {
      this.palette = resolveTerminalColorPalette('auto', this.isDark).palette;
    }
  }

  @Computed
  get counts(): OverviewCounts {
    return countOverviewItems(this.items);
  }

  @Computed
  get visibleItems(): OverviewSessionItem[] {
    return filterAndSortOverviewItems(this.items, this.filter);
  }

  private columns(): number {
    return this.breakpoint === 'sm' ? 2 : 3;
  }

  private cardRows(): OverviewSessionItem[][] {
    const cols = this.columns();
    const list = this.visibleItems;
    const rows: OverviewSessionItem[][] = [];
    for (let i = 0; i < list.length; i += cols) {
      rows.push(list.slice(i, i + cols));
    }
    return rows;
  }

  private snapshotFor(item: OverviewSessionItem): image.PixelMap | undefined {
    return terminalOverviewCache.getSnapshot(item.key);
  }

  private previewLinesFor(item: OverviewSessionItem): string[] {
    const cached = terminalOverviewCache.getTailLines(item.key);
    if (cached.length > 0) {
      return cached;
    }
    if (item.previewLines.length > 0) {
      return item.previewLines;
    }
    const fallback: string[] = [];
    if (item.workspaceName.length > 0) {
      fallback.push(`$ ${item.workspaceName}`);
    }
    if (item.subtitle.length > 0) {
      fallback.push(item.subtitle);
    }
    if (item.statusLabel.length > 0) {
      fallback.push(`[${item.statusLabel}]`);
    }
    return fallback;
  }

  private dotStateFor(state: string): string {
    if (state === 'needs_you') {
      return 'waiting';
    }
    if (state === 'working') {
      return 'working';
    }
    if (state === 'error') {
      return 'error';
    }
    if (state === 'completed') {
      return 'completed';
    }
    return 'inactive';
  }

  @Builder
  private createMenu() {
    Menu() {
      if (this.canCreateAgent) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(AppIcons.AGENT),
          content: t('terminal.keyDock.overviewNewAgent')
        })
          .onClick(() => {
            this.onHapticTap();
            this.onCreateAgent();
          })
      }
      if (this.canCreateTerminal) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(AppIcons.TERMINAL),
          content: t('terminal.keyDock.overviewNewTerminal')
        })
          .onClick(() => {
            this.onHapticTap();
            this.onCreateTerminal();
          })
      }
    }
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      Row({ space: AppSpacing.SM }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(AppIcons.CLOSE)
            .fontSize(AppIconSize.MD)
            .fontColor([$r('app.color.orca_foreground')])
        }
        .width(38)
        .height(38)
        .padding(0)
        .backgroundColor($r('app.color.orca_composer_control'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .accessibilityText(t('common.close'))
        .onClick(() => {
          this.onHapticTap();
          this.onClose();
        })

        Column({ space: 2 }) {
          Text(t('terminal.keyDock.overviewTitle'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        if (this.canCreateAgent || this.canCreateTerminal) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_foreground')])
          }
          .width(38)
          .height(38)
          .padding(0)
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .accessibilityText(t('terminal.keyDock.overviewNewTerminal'))
          .bindMenu(this.createMenu())
        } else {
          Blank().width(38)
        }
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.MD })
      .alignItems(VerticalAlign.Center)

      Row({ space: 2 }) {
        OverviewFilterSegment({
          kind: 'all',
          activeFilter: this.filter,
          label: `${t('terminal.keyDock.overviewAll')} ${this.counts.all}`,
          onSelect: (k: OverviewFilterKind) => {
            this.onHapticTap();
            this.filter = k;
          }
        })
        OverviewFilterSegment({
          kind: 'agent',
          activeFilter: this.filter,
          label: `${t('terminal.keyDock.overviewAgent')} ${this.counts.agent}`,
          onSelect: (k: OverviewFilterKind) => {
            this.onHapticTap();
            this.filter = k;
          }
        })
        OverviewFilterSegment({
          kind: 'terminal',
          activeFilter: this.filter,
          label: `${t('terminal.keyDock.overviewTerminal')} ${this.counts.terminal}`,
          onSelect: (k: OverviewFilterKind) => {
            this.onHapticTap();
            this.filter = k;
          }
        })
      }
      .width('100%')
      .margin({ left: AppSpacing.MD, right: AppSpacing.MD })
      .padding(3)
      .borderRadius(AppRadius.PILL)
      .backgroundColor(appAccent.panelBg)
      .border({ width: 0.5, color: appAccent.cardBorder })

      if (this.visibleItems.length === 0) {
        Column() {
          Text(t('terminal.keyDock.overviewEmpty'))
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .fontColor($r('app.color.orca_muted'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll() {
          Column({ space: AppSpacing.MD }) {
            ForEach(
              this.cardRows(),
              (row: OverviewSessionItem[], rIdx: number) => {
                Row({ space: AppSpacing.SM }) {
                  ForEach(
                    row,
                    (item: OverviewSessionItem) => {
                      Column({ space: 8 }) {
                        Stack({ alignContent: Alignment.TopStart }) {
                          if (this.snapshotFor(item) !== undefined) {
                            Image(this.snapshotFor(item)!)
                              .width('100%')
                              .height('100%')
                              .objectFit(ImageFit.Cover)
                          } else {
                            Column({ space: 4 }) {
                              ForEach(
                                this.previewLinesFor(item),
                                (line: string, lIdx: number) => {
                                  Text(line)
                                    .fontFamily(AppTypography.MONO_FAMILY)
                                    .fontSize(9)
                                    .lineHeight(12)
                                    .fontColor(lIdx === 0 ? this.palette.blue : this.palette.foreground)
                                    .opacity(lIdx === 0 ? 0.95 : 0.78)
                                    .maxLines(1)
                                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                                    .width('100%')
                                },
                                (line: string, lIdx: number) => `ln:${item.key}:${lIdx}:${line}`
                              )
                            }
                            .width('100%')
                            .height('100%')
                            .padding(10)
                            .alignItems(HorizontalAlign.Start)
                            .justifyContent(FlexAlign.Start)
                            .backgroundColor(this.palette.background)
                          }
                        }
                        .width('100%')
                        .aspectRatio(0.76)
                        .borderRadius(AppRadius.CARD)
                        .clip(true)
                        .border({
                          width: item.isActive ? 2 : 0.5,
                          color: item.isActive ? appAccent.accent : appAccent.cardBorder
                        })

                        Row({ space: 8 }) {
                          AgentStatusAvatar({
                            state: item.liveState,
                            fallbackSymbol: item.kind === 'agent' ? AppIcons.AGENT : AppIcons.TERMINAL,
                            avatarSize: 24,
                            cutoutColor: appAccent.pageBg
                          })

                          Column({ space: 2 }) {
                            Text(item.title)
                              .fontSize($r('app.float.orca_meta_size'))
                              .fontWeight(item.isActive ? FontWeight.Bold : FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')

                            Row({ space: 4 }) {
                              StatusDot({
                                state: this.dotStateFor(item.liveState),
                                dotSize: 5
                              })
                              Text(
                                item.agentType.length > 0
                                  ? `${item.statusLabel} · ${item.agentType}`
                                  : `${item.statusLabel} · ${item.backend}`
                              )
                                .fontSize(10)
                                .fontColor($r('app.color.orca_muted'))
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .layoutWeight(1)
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        this.onHapticTap();
                        this.onSelectItem(item);
                      })
                    },
                    (item: OverviewSessionItem) => `ov:${item.key}:${item.isActive ? 1 : 0}:${item.liveState}`
                  )
                  if (row.length < this.columns()) {
                    Blank().layoutWeight(this.columns() - row.length)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              },
              (_row: OverviewSessionItem[], rIdx: number) => `ov-row:${rIdx}:${this.filter}:${this.visibleItems.length}`
            )
          }
          .width('100%')
          .padding({
            left: AppSpacing.MD,
            right: AppSpacing.MD,
            top: AppSpacing.XS,
            bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LG)
          })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(appAccent.pageBg)
  }
}
