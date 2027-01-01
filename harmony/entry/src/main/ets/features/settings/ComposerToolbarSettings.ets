import {
  ComposerActionCapabilities,
  ComposerToolbarActionId,
  ComposerToolbarConfig,
  ComposerToolbarZone,
  composerToolbarConfigKey,
  defaultComposerToolbarConfig,
  moveComposerToolbarAction,
  reorderComposerToolbarAction,
  resolveVisibleComposerToolbar
} from '../../application/composer-toolbar-config';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { ShellStore } from '../../state/ShellStore';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppFilterChip } from '../../ui/AppPrimitives';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection
} from '../../ui/AppSettingsShell';
import { AppIconSize, AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { showToastMessage } from '../../ui/Feedback';

const ALL_PREVIEW_CAPS: ComposerActionCapabilities = {
  canAdd: true,
  canTerminalLink: true,
  canModel: true,
  canEffort: true,
  canVoice: true
};

@ComponentV2
struct ComposerActionChipEditor {
  @Param actionId: ComposerToolbarActionId = 'add';
  @Param label: string = '';
  @Param zone: ComposerToolbarZone = 'text_left';
  @Param indexInZone: number = 0;
  @Param zoneCount: number = 1;
  @Event onMoveWithin: (delta: -1 | 1) => void = () => {};
  @Event onMoveZone: (target: ComposerToolbarZone) => void = () => {};

  private symbolForAction(id: ComposerToolbarActionId): Resource {
    if (id === 'add') {
      return $r('sys.symbol.plus');
    }
    if (id === 'terminal_link') {
      return $r('sys.symbol.link');
    }
    if (id === 'model') {
      return $r('sys.symbol.star_hexagon');
    }
    if (id === 'effort') {
      return $r('sys.symbol.slider_horizontal_2');
    }
    return $r('sys.symbol.mic');
  }

  @Builder
  private chipMenu() {
    Menu() {
      if (this.indexInZone > 0) {
        MenuItem({ content: t('settings.harmony.terminal.composer.moveLeft') })
          .onClick(() => this.onMoveWithin(-1))
      }
      if (this.indexInZone < this.zoneCount - 1) {
        MenuItem({ content: t('settings.harmony.terminal.composer.moveRight') })
          .onClick(() => this.onMoveWithin(1))
      }
      if (this.zone !== 'text_left') {
        MenuItem({ content: t('settings.harmony.terminal.composer.moveToLeft') })
          .onClick(() => this.onMoveZone('text_left'))
      }
      if (this.zone !== 'beside_send') {
        MenuItem({ content: t('settings.harmony.terminal.composer.moveBesideSend') })
          .onClick(() => this.onMoveZone('beside_send'))
      }
      if (this.zone !== 'hidden') {
        MenuItem({ content: t('settings.harmony.terminal.composer.hide') })
          .contentFontColor($r('app.color.orca_destructive'))
          .onClick(() => this.onMoveZone('hidden'))
      }
    }
  }

  build() {
    Row({ space: 5 }) {
      SymbolGlyph(this.symbolForAction(this.actionId))
        .fontSize(13)
        .fontColor([this.zone === 'hidden' ? $r('app.color.orca_muted') : $r('app.color.orca_foreground')])
      Text(this.label)
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.zone === 'hidden' ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
        .maxLines(1)
    }
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(AppRadius.CONTROL)
    .backgroundColor(appAccent.panelBg)
    .border({ width: 0.5, color: appAccent.cardBorder })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .bindMenu(this.chipMenu())
  }
}

@ComponentV2
struct ComposerZoneSection {
  @Param title: string = '';
  @Param zone: ComposerToolbarZone = 'text_left';
  @Param items: ComposerToolbarActionId[] = [];
  @Param configKey: string = '';
  @Event onMoveWithin: (id: ComposerToolbarActionId, delta: -1 | 1) => void = () => {};
  @Event onMoveZone: (id: ComposerToolbarActionId, target: ComposerToolbarZone) => void = () => {};

  private actionLabel(id: ComposerToolbarActionId): string {
    return t(`settings.harmony.terminal.composer.actions.${id}`);
  }

  build() {
    Column({ space: AppSpacing.XS }) {
      Text(this.title)
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
        .width('100%')

      if (this.items.length === 0) {
        Text(t('settings.harmony.terminal.composer.emptyZone'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_text_tertiary'))
          .padding({ top: 4, bottom: 4 })
      } else {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          ForEach(
            this.items,
            (id: ComposerToolbarActionId, idx: number) => {
              Row() {
                ComposerActionChipEditor({
                  actionId: id,
                  label: this.actionLabel(id),
                  zone: this.zone,
                  indexInZone: idx,
                  zoneCount: this.items.length,
                  onMoveWithin: (delta: -1 | 1) => this.onMoveWithin(id, delta),
                  onMoveZone: (target: ComposerToolbarZone) => this.onMoveZone(id, target)
                })
              }
              .margin({ right: 6, bottom: 6 })
            },
            (id: ComposerToolbarActionId) => `${this.zone}:${id}:${this.configKey}`
          )
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: AppSpacing.SM,
      bottom: AppSpacing.SM
    })
  }
}

@ComponentV2
export struct ComposerToolbarSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private selectedHostKey: string = '';

  private availableHosts(): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    return this.shell.listAllHosts();
  }

  private hostKeyFor(host: UnifiedHostSummary): string {
    return `${host.backend}:${host.hostId}`;
  }

  private activeConfig(): ComposerToolbarConfig {
    return this.shell.settingsState.getComposerToolbarForHost(this.selectedHostKey);
  }

  private commitConfig(next: ComposerToolbarConfig): void {
    this.shell.settingsState.setComposerToolbarForHost(next, this.selectedHostKey);
  }

  private previewGlyph(id: ComposerToolbarActionId): Resource {
    if (id === 'add') {
      return $r('sys.symbol.plus');
    }
    if (id === 'terminal_link') {
      return $r('sys.symbol.link');
    }
    if (id === 'model') {
      return $r('sys.symbol.star_hexagon');
    }
    if (id === 'effort') {
      return $r('sys.symbol.slider_horizontal_2');
    }
    return $r('sys.symbol.mic');
  }

  private isDefault(): boolean {
    if (this.selectedHostKey.length > 0) {
      return !this.shell.settingsState.hasComposerToolbarHostOverride(this.selectedHostKey);
    }
    return (
      composerToolbarConfigKey(this.activeConfig()) ===
      composerToolbarConfigKey(defaultComposerToolbarConfig())
    );
  }

  private zoneItems(zone: ComposerToolbarZone): ComposerToolbarActionId[] {
    const cfg = this.activeConfig();
    if (zone === 'text_left') {
      return cfg.textLeft;
    }
    if (zone === 'beside_send') {
      return cfg.besideSend;
    }
    return cfg.hidden;
  }

  @Builder
  private previewCard() {
    Column({ space: AppSpacing.XS }) {
      Text(t('settings.harmony.terminal.composer.previewTitle'))
        .fontSize(AppTypography.META)
        .fontColor($r('app.color.orca_muted'))
        .width('100%')

      Row({ space: 6 }) {
        ForEach(
          resolveVisibleComposerToolbar(this.activeConfig(), ALL_PREVIEW_CAPS, false).textLeft,
          (id: ComposerToolbarActionId) => {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.previewGlyph(id))
                .fontSize(13)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
          },
          (id: ComposerToolbarActionId) => `prev-l:${id}`
        )

        Text(t('settings.harmony.terminal.composer.previewPlaceholder'))
          .layoutWeight(1)
          .constraintSize({ minWidth: 36 })
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 4, right: 4 })

        ForEach(
          resolveVisibleComposerToolbar(this.activeConfig(), ALL_PREVIEW_CAPS, false).besideSend,
          (id: ComposerToolbarActionId) => {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.previewGlyph(id))
                .fontSize(13)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
          },
          (id: ComposerToolbarActionId) => `prev-r:${id}`
        )

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_up'))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor([$r('app.color.orca_button_primary_fg')])
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(appAccent.primaryBg)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(AppRadius.PILL)
      .backgroundColor(appAccent.panelBg)
      .border({ width: 0.5, color: appAccent.cardBorder })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: AppSpacing.MD,
      bottom: AppSpacing.MD
    })
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.terminal.composer.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      if (this.availableHosts().length > 0) {
        Scroll() {
          Row({ space: AppSpacing.XS }) {
            AppFilterChip({
              label: t('settings.harmony.appearance.cardMeta.allHostsDefault'),
              selected: this.selectedHostKey.length === 0,
              onTap: () => {
                this.shell.kits?.haptics.impact('selection');
                this.selectedHostKey = '';
              }
            })
            ForEach(
              this.availableHosts(),
              (host: UnifiedHostSummary) => {
                AppFilterChip({
                  label: this.shell.settingsState.hasComposerToolbarHostOverride(this.hostKeyFor(host))
                    ? `${host.name} · ${t('settings.harmony.appearance.cardMeta.hostOverrideBadge')}`
                    : host.name,
                  selected: this.selectedHostKey === this.hostKeyFor(host),
                  onTap: () => {
                    this.shell.kits?.haptics.impact('selection');
                    this.selectedHostKey = this.hostKeyFor(host);
                  }
                })
              },
              (host: UnifiedHostSummary) => this.hostKeyFor(host)
            )
          }
          .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .margin({ bottom: AppSpacing.XS })
      }

      AppSettingsSection({
        footer: t('settings.harmony.terminal.composer.footer')
      }) {
        this.previewCard()
        AppSettingsDivider()
        ComposerZoneSection({
          title: t('settings.harmony.terminal.composer.zoneLeft'),
          zone: 'text_left',
          items: this.zoneItems('text_left'),
          configKey: composerToolbarConfigKey(this.activeConfig()),
          onMoveWithin: (id: ComposerToolbarActionId, delta: -1 | 1) => {
            this.shell.kits?.haptics.impact('selection');
            this.commitConfig(reorderComposerToolbarAction(this.activeConfig(), id, delta));
          },
          onMoveZone: (id: ComposerToolbarActionId, target: ComposerToolbarZone) => {
            this.shell.kits?.haptics.impact('selection');
            this.commitConfig(moveComposerToolbarAction(this.activeConfig(), id, target));
          }
        })
        AppSettingsDivider()
        ComposerZoneSection({
          title: t('settings.harmony.terminal.composer.zoneBesideSend'),
          zone: 'beside_send',
          items: this.zoneItems('beside_send'),
          configKey: composerToolbarConfigKey(this.activeConfig()),
          onMoveWithin: (id: ComposerToolbarActionId, delta: -1 | 1) => {
            this.shell.kits?.haptics.impact('selection');
            this.commitConfig(reorderComposerToolbarAction(this.activeConfig(), id, delta));
          },
          onMoveZone: (id: ComposerToolbarActionId, target: ComposerToolbarZone) => {
            this.shell.kits?.haptics.impact('selection');
            this.commitConfig(moveComposerToolbarAction(this.activeConfig(), id, target));
          }
        })
        AppSettingsDivider()
        ComposerZoneSection({
          title: t('settings.harmony.terminal.composer.zoneHidden'),
          zone: 'hidden',
          items: this.zoneItems('hidden'),
          configKey: composerToolbarConfigKey(this.activeConfig()),
          onMoveWithin: (id: ComposerToolbarActionId, delta: -1 | 1) => {
            this.shell.kits?.haptics.impact('selection');
            this.commitConfig(reorderComposerToolbarAction(this.activeConfig(), id, delta));
          },
          onMoveZone: (id: ComposerToolbarActionId, target: ComposerToolbarZone) => {
            this.shell.kits?.haptics.impact('selection');
            this.commitConfig(moveComposerToolbarAction(this.activeConfig(), id, target));
          }
        })
        AppSettingsDivider()

        Row({ space: AppSpacing.SM }) {
          SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
            .fontSize(AppIconSize.MD)
            .fontColor([appAccent.accent])
          Text(t('settings.harmony.terminal.composer.applyAll'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(appAccent.accent)
        }
        .width('100%')
        .constraintSize({ minHeight: 46 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          this.shell.kits?.haptics.impact('selection');
          this.shell.settingsState.applyComposerToolbarToAllHosts(this.activeConfig());
          showToastMessage(t('settings.harmony.terminal.composer.appliedAll'), 1600, this.getUIContext());
        })

        AppSettingsDivider()

        Row() {
          Text(t('settings.harmony.terminal.composer.reset'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isDefault() ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
        }
        .width('100%')
        .constraintSize({ minHeight: 46 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .opacity(this.isDefault() ? 0.45 : 1)
        .enabled(!this.isDefault())
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          if (this.isDefault()) {
            return;
          }
          this.shell.kits?.haptics.impact('selection');
          this.shell.settingsState.resetComposerToolbar(this.selectedHostKey);
        })
      }
    }
  }
}
