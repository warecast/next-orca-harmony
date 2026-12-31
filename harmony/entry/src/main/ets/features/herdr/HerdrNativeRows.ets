import { UnifiedInboxItem } from '../../application/unified-inbox';
import { abbreviateHerdrCwd, HerdrHostRecord } from '../../backends/herdr/herdr-host-config';
import { HerdrProjectGroup } from '../../backends/herdr/herdr-projects';
import { HerdrConnectionStatus } from '../../backends/herdr/herdr-session-store';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { buildI18nParams } from '../../state/SettingsState';
import { AppGroupedCard, AppStatusPill } from '../../ui/AppPrimitives';
import { AppActivityPill, AppLiveState } from '../../ui/AppStatusIndicator';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

const EMPTY_UNIFIED_ITEM: UnifiedInboxItem = {
  key: '',
  backend: 'herdr',
  hostId: '',
  hostName: '',
  title: '',
  subtitle: '',
  preview: '',
  attention: 'idle',
  blockedKind: '',
  activityAt: 0,
  isFinished: false,
  workspace: '',
  pane: '',
  terminalAddress: '',
  orcaFeedId: ''
};

const EMPTY_HERDR_HOST: HerdrHostRecord = {
  id: '',
  name: '',
  host: '',
  port: 22,
  username: '',
  dialVia: 'direct',
  authMethod: 'key',
  hostKeyFingerprint: '',
  hostKeyType: '',
  remoteCommand: '',
  lastOpenedAt: 0,
  lastCoreVersion: ''
};

function herdrDotState(attention: string): string {
  if (attention === 'needs_you') {
    return 'waiting';
  }
  if (attention === 'error') {
    return 'error';
  }
  if (attention === 'working') {
    return 'working';
  }
  if (attention === 'done') {
    return 'completed';
  }
  return 'inactive';
}

function herdrLiveState(attention: string): AppLiveState {
  if (attention === 'needs_you') {
    return 'needs_you';
  }
  if (attention === 'error') {
    return 'error';
  }
  if (attention === 'working') {
    return 'working';
  }
  if (attention === 'done') {
    return 'completed';
  }
  return 'idle';
}

function herdrBlockedLabel(item: UnifiedInboxItem): string {
  if (item.blockedKind.length > 0) {
    return `${t('herdr.host.badgeNeedsYou')} · ${item.blockedKind}`;
  }
  return t('herdr.host.badgeNeedsYou');
}

function herdrHostDotState(status: HerdrConnectionStatus): string {
  if (status === 'ready') {
    return 'connected';
  }
  if (status === 'connecting' || status === 'reconnecting') {
    return 'waiting';
  }
  if (status === 'auth-failed') {
    return 'auth-failed';
  }
  return 'inactive';
}

function herdrHostStatusText(status: HerdrConnectionStatus, activeCount: number): string {
  if (status === 'ready') {
    const countLabel = t('herdr.host.terminalsCount', buildI18nParams('count', activeCount));
    return `Herdr · ${t('herdr.host.statusOnline')} · ${countLabel}`;
  }
  if (status === 'connecting') {
    return `Herdr · ${t('herdr.host.statusConnecting')}`;
  }
  if (status === 'reconnecting') {
    return `Herdr · ${t('herdr.host.statusReconnecting')}`;
  }
  if (status === 'auth-failed') {
    return `Herdr · ${t('herdr.host.statusAuthFailed')}`;
  }
  if (status === 'hc-missing') {
    return `Herdr · ${t('herdr.host.statusHcMissing')}`;
  }
  if (status === 'error') {
    return `Herdr · ${t('herdr.host.statusError')}`;
  }
  return `Herdr · ${t('herdr.host.statusOffline')}`;
}

@ComponentV2
export struct HerdrFeedRow {
  @Param item: UnifiedInboxItem = EMPTY_UNIFIED_ITEM;
  @Event onOpen: () => void = () => {};

  @Local private hovered: boolean = false;

  private metaLine(): string {
    if (this.item.subtitle.length > 0) {
      return `${this.item.hostName} · ${this.item.subtitle}`;
    }
    return this.item.hostName;
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.MD }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.desktop'))
              .fontSize(AppIconSize.LG)
              .fontColor([appAccent.accent])
          }
          .width(36)
          .height(36)
          .borderRadius(AppRadius.SURFACE)
          .backgroundColor($r('app.color.orca_accent'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })

          Stack({ alignContent: Alignment.Center }) {
            StatusDot({
              state: herdrDotState(this.item.attention),
              dotSize: 8
            })
          }
          .width(14)
          .height(14)
          .borderRadius(7)
          .backgroundColor($r('app.color.orca_card'))
          .border({ width: 1.5, color: $r('app.color.orca_card') })
          .translate({ x: 3, y: 3 })
        }
        .width(38)
        .height(38)

        Column({ space: AppSpacing.XS }) {
          Row({ space: AppSpacing.SM }) {
            Text(this.item.title)
              .layoutWeight(1)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .lineHeight($r('app.float.orca_rowtitle_line'))
              .fontWeight((this.item.attention === 'needs_you' || this.item.attention === 'error')
                ? FontWeight.Bold
                : FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(t('herdr.home.badgeSource'))
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxLines(1)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: AppSpacing.XSM }) {
            if (this.item.attention === 'needs_you') {
              AppStatusPill({
                label: herdrBlockedLabel(this.item),
                tone: 'destructive',
                solid: true
              })
            } else if (this.item.attention === 'error') {
              AppActivityPill({
                state: 'error',
                label: t('herdr.host.badgeError'),
                compact: true
              })
            }

            Text(this.metaLine())
              .layoutWeight(1)
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.item.preview.length > 0) {
        Text(this.item.preview)
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .lineHeight($r('app.float.orca_rowsubtitle_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: AppSpacing.XXS })
          .width('100%')
      }
    }
    .width('100%')
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: AppSpacing.MD,
      bottom: AppSpacing.MD
    })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
    .stateStyles({
      normal: {
        .backgroundColor(this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((isHover: boolean) => {
      this.hovered = isHover;
    })
    .accessibilityGroup(true)
    .accessibilityText(`${this.item.title} ${this.metaLine()}`)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpen();
    })
  }
}

@ComponentV2
export struct HerdrAgentRow {
  @Param item: UnifiedInboxItem = EMPTY_UNIFIED_ITEM;
  @Param compact: boolean = false;
  @Event onOpen: () => void = () => {};

  @Local private hovered: boolean = false;

  build() {
    Row({ space: AppSpacing.SM }) {
      Stack({ alignContent: Alignment.Center }) {
        StatusDot({
          state: herdrDotState(this.item.attention),
          dotSize: 8
        })
      }
      .width(18)
      .height(20)
      .margin({ top: 1 })

      Column({ space: AppSpacing.XXS }) {
        Row({ space: AppSpacing.SM }) {
          Text(this.item.title)
            .layoutWeight(1)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(this.item.attention === 'needs_you' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.item.attention === 'needs_you') {
            AppStatusPill({
              label: herdrBlockedLabel(this.item),
              tone: 'question',
              solid: true
            })
          } else if (this.item.attention === 'working' || this.item.attention === 'error') {
            AppActivityPill({
              state: herdrLiveState(this.item.attention),
              label: this.item.attention === 'working' ? t('herdr.host.badgeWorking') : t('herdr.host.badgeError'),
              compact: true
            })
          } else if (this.item.attention === 'done') {
            AppStatusPill({
              label: t('herdr.host.badgeDone'),
              tone: 'done'
            })
          } else {
            AppStatusPill({
              label: t('herdr.host.badgeIdle'),
              tone: 'muted'
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.item.preview.length > 0) {
          Text(this.item.preview)
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        if (this.item.subtitle.length > 0) {
          Row({ space: AppSpacing.XSM }) {
            SymbolGlyph($r('sys.symbol.desktop'))
              .fontSize(AppIconSize.SM)
              .fontColor([$r('app.color.orca_muted')])
            Text(this.item.subtitle)
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
    .constraintSize({ minHeight: this.compact ? 54 : 62 })
    .padding({
      left: 14,
      right: 14,
      top: 10,
      bottom: 10
    })
    .backgroundColor(this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
    .stateStyles({
      normal: {
        .backgroundColor(this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((isHover: boolean) => {
      this.hovered = isHover;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.item.title)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpen();
    })
  }
}

@ComponentV2
export struct SidebarHerdrHostRow {
  @Param host: HerdrHostRecord = EMPTY_HERDR_HOST;
  @Param status: HerdrConnectionStatus = 'idle';
  @Param activeCount: number = 0;
  @Param needsYouCount: number = 0;
  @Event onSelect: () => void = () => {};
  @Event onLongPress: () => void = () => {};

  @Local private hovered: boolean = false;

  private rowBackground(): ResourceColor {
    if (this.hovered) {
      return $r('app.color.orca_pressed');
    }
    return Color.Transparent;
  }

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        StatusDot({
          state: herdrHostDotState(this.status),
          dotSize: 8
        })
      }
      .width(18)
      .height(20)

      Column({ space: AppSpacing.XXS }) {
        Text(this.host.name)
          .fontSize($r('app.float.orca_code_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(herdrHostStatusText(this.status, this.activeCount))
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.needsYouCount > 0) {
        AppStatusPill({
          label: String(this.needsYouCount),
          tone: 'question',
          solid: true
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .borderRadius(AppRadius.SURFACE)
    .backgroundColor(this.rowBackground())
    .stateStyles({
      normal: { .backgroundColor(this.rowBackground()) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.host.name)
    .onClick(() => this.onSelect())
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => this.onLongPress())
    )
  }
}

const EMPTY_HERDR_PROJECT_GROUP: HerdrProjectGroup = {
  key: '',
  name: '',
  path: '',
  hostId: '',
  hostName: '',
  items: [],
  needsYouCount: 0,
  workingCount: 0,
  activeCount: 0,
  latestActivityAt: 0
};

@ComponentV2
export struct HerdrProjectSectionHeader {
  @Param name: string = '';
  @Param hostName: string = '';
  @Param showHostName: boolean = false;
  @Param count: number = 0;
  @Param collapsed: boolean = false;
  @Event onToggle: () => void = () => {};
  @Event onNewInProject: () => void = () => {};

  build() {
    Row({ space: AppSpacing.XS }) {
      Row({ space: AppSpacing.XSM }) {
        SymbolGlyph(this.collapsed ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
          .fontSize(AppIconSize.XS)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])

        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize(AppIconSize.SM)
          .fontColor([appAccent.accent])

        Text(this.name)
          .fontSize($r('app.float.orca_sectionheader_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)

        if (this.showHostName && this.hostName.length > 0) {
          Text(`· ${this.hostName}`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
        }

        Text(String(this.count))
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_muted'))
          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          .borderRadius(AppRadius.PILL)
          .backgroundColor($r('app.color.orca_accent'))
      }
      .layoutWeight(1)
      .constraintSize({ minHeight: 34 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.onToggle();
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(AppIconSize.SM)
          .fontColor([appAccent.accent])
      }
      .width(30)
      .height(30)
      .padding(0)
      .backgroundColor(Color.Transparent)
      .accessibilityText(t('herdr.group.newInProject'))
      .responseRegion({ x: -7, y: -7, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.onNewInProject();
      })
    }
    .width('100%')
    .padding({ left: AppSpacing.XS, right: AppSpacing.XXS, top: AppSpacing.XS, bottom: AppSpacing.XXS })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct HerdrWorkspaceProjectCard {
  @Param group: HerdrProjectGroup = EMPTY_HERDR_PROJECT_GROUP;
  @Event onOpenTerminal: (hostId: string, terminalAddress: string) => void = () => {};
  @Event onNewInProject: (hostId: string, cwd: string) => void = () => {};

  @Local private expanded: boolean = false;

  private summaryLabel(): string {
    if (this.group.needsYouCount > 0) {
      return t('herdr.host.blockedCount', buildI18nParams('count', this.group.needsYouCount));
    }
    if (this.group.workingCount > 0) {
      return t('herdr.host.workingCount', buildI18nParams('count', this.group.workingCount));
    }
    return t('herdr.host.terminalsCount', buildI18nParams('count', this.group.activeCount));
  }

  private visibleItems(): UnifiedInboxItem[] {
    if (this.expanded || this.group.items.length <= 4) {
      return this.group.items;
    }
    return this.group.items.slice(0, 4);
  }

  build() {
    AppGroupedCard({ cardPadding: 0 }) {
      Column({ space: 0 }) {
        Row({ space: AppSpacing.SM }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.folder_fill'))
              .fontSize(AppIconSize.MD)
              .fontColor([appAccent.accent])
          }
          .width(34)
          .height(34)
          .borderRadius(AppRadius.SURFACE)
          .backgroundColor($r('app.color.orca_accent'))

          Column({ space: 2 }) {
            Row({ space: AppSpacing.XS }) {
              Text(this.group.name)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (this.group.needsYouCount > 0) {
                AppStatusPill({
                  label: this.summaryLabel(),
                  tone: 'question',
                  solid: true
                })
              } else if (this.group.workingCount > 0) {
                AppActivityPill({
                  state: 'working',
                  label: this.summaryLabel(),
                  compact: true
                })
              } else if (this.group.activeCount > 0) {
                AppStatusPill({
                  label: this.summaryLabel(),
                  tone: 'muted'
                })
              }

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([appAccent.accent])
              }
              .width(30)
              .height(30)
              .padding(0)
              .backgroundColor($r('app.color.orca_accent'))
              .accessibilityText(t('herdr.group.newInProject'))
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.onNewInProject(this.group.hostId, this.group.path);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(
              this.group.path.length > 0
                ? `Herdr · ${this.group.hostName} · ${abbreviateHerdrCwd(this.group.path)}`
                : `Herdr · ${this.group.hostName}`
            )
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .alignItems(VerticalAlign.Center)

        ForEach(
          this.visibleItems(),
          (item: UnifiedInboxItem) => {
            Column() {
              Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
              HerdrAgentRow({
                item: item,
                compact: true,
                onOpen: () => {
                  this.onOpenTerminal(item.hostId, item.terminalAddress);
                }
              })
            }
            .width('100%')
          },
          (item: UnifiedInboxItem) => `${item.key}:${item.attention}:${item.blockedKind}:${item.activityAt}:${item.title}`
        )

        if (this.group.items.length > 4) {
          Column() {
            Divider().color($r('app.color.orca_separator')).strokeWidth(0.5)
            Text(
              this.expanded
                ? t('common.close')
                : t('herdr.workspaces.moreCount', buildI18nParams('count', this.group.items.length - 4))
            )
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor(appAccent.accent)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: AppSpacing.SM, bottom: AppSpacing.SM })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.expanded = !this.expanded;
              })
          }
          .width('100%')
        }
      }
      .width('100%')
    }
  }
}
