import { unifiedDataChannel } from '@kit.ArkData';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  extractTerminalEntities,
  formatQuoteForComposer,
  TerminalEntityGroup,
  TerminalEntityItem,
  TerminalEntityKind
} from '../../application/terminal-entity-extractor';
import {
  CleanTranscriptBlock,
  cleanTerminalTranscript,
  joinCleanTranscript
} from '../../application/terminal-transcript-cleaner';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { AppSheetHeader } from '../../ui/AppSheet';
import { showToastMessage } from '../../ui/Feedback';
import { AppIconSize, AppRadius, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

type SnapshotTab = 'raw' | 'structured' | 'entities';

function entityGroupTitle(kind: TerminalEntityKind): string {
  if (kind === 'url') {
    return t('terminal.entities.urls');
  }
  if (kind === 'path') {
    return t('terminal.entities.files');
  }
  if (kind === 'command') {
    return t('terminal.entities.commands');
  }
  if (kind === 'code') {
    return t('terminal.entities.codeDiffs');
  }
  return t('terminal.entities.errors');
}

function attachPlainDragPayload(event: DragEvent, text: string): void {
  if (!text) {
    return;
  }
  const data = new unifiedDataChannel.UnifiedData();
  const record = new unifiedDataChannel.PlainText();
  record.textContent = text;
  data.addRecord(record);
  event.setData(data);
}

@ComponentV2
export struct TerminalSnapshotSheet {
  @Param rawText: string = '';
  @Param isDark: boolean = true;
  @Event onClose: () => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onQuoteToComposer: (formattedQuote: string) => void = () => {};

  @Local private activeTab: SnapshotTab = 'raw';

  @Computed
  private get cleanedBlocks(): CleanTranscriptBlock[] {
    return cleanTerminalTranscript(this.rawText);
  }

  @Computed
  private get entityGroups(): TerminalEntityGroup[] {
    return extractTerminalEntities(this.rawText);
  }

  private copyPlainText(text: string): void {
    if (!text) {
      return;
    }
    pasteboard.getSystemPasteboard()
      .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
      .then(() => {
        systemKits.haptics.impact('light');
        showToastMessage(t('terminal.clipboard.copiedFromTerminal'), 1800, this.getUIContext());
      })
      .catch(() => {});
  }

  private copyCurrentTabAll(): void {
    if (this.activeTab === 'structured') {
      this.copyPlainText(joinCleanTranscript(this.cleanedBlocks));
    } else {
      this.copyPlainText(this.rawText);
    }
  }

  private quoteAndClose(text: string, kind?: TerminalEntityKind): void {
    const formatted = formatQuoteForComposer(text, kind);
    if (formatted.length === 0) {
      return;
    }
    systemKits.haptics.impact('light');
    this.onQuoteToComposer(formatted);
    this.onClose();
  }

  @Builder
  private tabPill(tab: SnapshotTab, label: string) {
    Button(label, { type: ButtonType.Capsule })
      .layoutWeight(1)
      .height(30)
      .padding({ left: 8, right: 8 })
      .fontSize($r('app.float.orca_meta_size'))
      .fontWeight(FontWeight.Medium)
      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      .labelStyle({ maxLines: 1, overflow: TextOverflow.Ellipsis })
      .backgroundColor(this.activeTab === tab ? appAccent.primaryBg : Color.Transparent)
      .fontColor(this.activeTab === tab ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
      .stateEffect(false)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.activeTab = tab;
      })
  }

  @Builder
  private rawSelectableView() {
    Scroll() {
      Column({ space: AppSpacing.SM }) {
        Text(this.rawText)
          .width('100%')
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontSize(12)
          .lineHeight(18)
          .fontColor($r('app.color.orca_foreground'))
          .copyOption(CopyOptions.LocalDevice)
          .padding(AppSpacing.MD)
          .borderRadius(AppRadius.SURFACE)
          .backgroundColor($r('app.color.orca_card'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.XL })
    }
    .layoutWeight(1)
    .width('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  private structuredBlockCard(block: CleanTranscriptBlock) {
    Column({ space: AppSpacing.XS }) {
      Text(block.content)
        .width('100%')
        .fontFamily(block.kind === 'code' || block.kind === 'diff' ? AppTypography.MONO_FAMILY : undefined)
        .fontSize(block.kind === 'heading' ? 14 : (block.kind === 'code' || block.kind === 'diff' ? 12 : 13))
        .fontWeight(block.kind === 'heading' ? FontWeight.Medium : FontWeight.Regular)
        .lineHeight(block.kind === 'heading' ? 20 : 18)
        .fontColor($r('app.color.orca_foreground'))
        .copyOption(CopyOptions.LocalDevice)

      Row({ space: AppSpacing.XS }) {
        if (block.kind !== 'text') {
          Text(block.kind.toUpperCase())
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(appAccent.accent)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(AppRadius.PILL)
            .backgroundColor(appAccent.tokenBg)
        }
        Blank()
        Button(t('terminal.selection.copy'), { type: ButtonType.Capsule })
          .height(26)
          .padding({ left: 10, right: 10 })
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .responseRegion({ x: -2, y: -8, width: '108%', height: AppTouch.ICON_BUTTON })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.copyPlainText(block.content);
          })

        Button(t('terminal.selection.quote'), { type: ButtonType.Capsule })
          .height(26)
          .padding({ left: 10, right: 10 })
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(appAccent.accent)
          .backgroundColor(appAccent.tokenBg)
          .responseRegion({ x: -2, y: -8, width: '108%', height: AppTouch.ICON_BUTTON })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            const kind: TerminalEntityKind | undefined = (block.kind === 'code' || block.kind === 'diff') ? 'code' : undefined;
            this.quoteAndClose(block.content, kind);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(AppSpacing.SM)
    .borderRadius(AppRadius.SURFACE)
    .backgroundColor(block.kind === 'code' || block.kind === 'diff' ? $r('app.color.orca_grouped') : $r('app.color.orca_card'))
    .border({ width: 0.5, color: $r('app.color.orca_border') })
    .draggable(true)
    .onDragStart((event: DragEvent) => {
      const kind: TerminalEntityKind | undefined = (block.kind === 'code' || block.kind === 'diff') ? 'code' : undefined;
      attachPlainDragPayload(event, formatQuoteForComposer(block.content, kind));
    })
  }

  @Builder
  private structuredListView() {
    if (this.cleanedBlocks.length === 0) {
      this.emptyView()
    } else {
      List({ space: AppSpacing.SM }) {
        ForEach(this.cleanedBlocks, (block: CleanTranscriptBlock, index: number) => {
          ListItem() {
            this.structuredBlockCard(block)
          }
        }, (block: CleanTranscriptBlock, index: number) => `${block.kind}-${index}-${block.content.length}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.XL })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  private entityItemRow(item: TerminalEntityItem) {
    Row({ space: AppSpacing.SM }) {
      Text(item.label)
        .layoutWeight(1)
        .fontFamily(item.kind === 'url' || item.kind === 'path' || item.kind === 'command' || item.kind === 'code'
          ? AppTypography.MONO_FAMILY
          : undefined)
        .fontSize(12)
        .lineHeight(17)
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(item.kind === 'code' ? 4 : 2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(CopyOptions.LocalDevice)

      Row({ space: 4 }) {
        if (item.kind === 'url') {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(AppIconSize.XS)
              .fontColor([appAccent.accent])
          }
          .width(28)
          .height(28)
          .padding(0)
          .backgroundColor(appAccent.tokenBg)
          .responseRegion({ x: -4, y: -8, width: 36, height: AppTouch.ICON_BUTTON })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onOpenLink(item.value);
          })
        }

        Button(t('terminal.selection.copy'), { type: ButtonType.Capsule })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .responseRegion({ x: -2, y: -8, width: '108%', height: AppTouch.ICON_BUTTON })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.copyPlainText(item.value);
          })

        Button(t('terminal.selection.quote'), { type: ButtonType.Capsule })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(appAccent.accent)
          .backgroundColor(appAccent.tokenBg)
          .responseRegion({ x: -2, y: -8, width: '108%', height: AppTouch.ICON_BUTTON })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.quoteAndClose(item.value, item.kind);
          })
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .width('100%')
    .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XS, bottom: AppSpacing.XS })
    .borderRadius(AppRadius.SURFACE)
    .backgroundColor($r('app.color.orca_card'))
    .border({ width: 0.5, color: $r('app.color.orca_border') })
    .alignItems(VerticalAlign.Center)
    .draggable(true)
    .onDragStart((event: DragEvent) => {
      attachPlainDragPayload(event, formatQuoteForComposer(item.value, item.kind));
    })
  }

  @Builder
  private entitiesListView() {
    if (this.entityGroups.length === 0) {
      this.emptyView()
    } else {
      List({ space: AppSpacing.MD }) {
        ForEach(this.entityGroups, (group: TerminalEntityGroup) => {
          ListItem() {
            Column({ space: AppSpacing.XS }) {
              Text(entityGroupTitle(group.kind))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({ left: AppSpacing.XS })

              ForEach(group.items, (item: TerminalEntityItem, idx: number) => {
                this.entityItemRow(item)
              }, (item: TerminalEntityItem, idx: number) => `${item.kind}-${idx}-${item.value}`)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }, (group: TerminalEntityGroup) => group.kind)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.XL })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  private emptyView() {
    Column() {
      Text(t('terminal.snapshot.empty'))
        .fontSize($r('app.float.orca_meta_size'))
        .fontColor($r('app.color.orca_muted'))
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Column({ space: 0 }) {
      AppSheetHeader({
        title: t('terminal.snapshot.title'),
        cancelLabel: t('common.close'),
        actionLabel: this.rawText.trim().length > 0 ? t('terminal.snapshot.copyAll') : '',
        actionEnabled: this.rawText.trim().length > 0,
        onCancel: () => {
          this.onClose();
        },
        onAction: () => {
          this.copyCurrentTabAll();
        }
      })

      Row() {
        Row({ space: 3 }) {
          this.tabPill('raw', t('terminal.snapshot.rawSelectable'))
          this.tabPill('structured', t('terminal.snapshot.structuredView'))
          this.tabPill('entities', t('terminal.snapshot.entities'))
        }
        .width('100%')
        .padding(3)
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_composer_control'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      if (this.rawText.trim().length === 0) {
        this.emptyView()
      } else if (this.activeTab === 'raw') {
        this.rawSelectableView()
      } else if (this.activeTab === 'structured') {
        this.structuredListView()
      } else {
        this.entitiesListView()
      }
    }
    .width('100%')
    .height('100%')
  }
}
