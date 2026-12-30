import { UnifiedHostStatus, UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { UnifiedInboxItem } from '../../application/unified-inbox';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaGroupedCard, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaActivityPill, OrcaLiveState } from '../../ui/OrcaStatusIndicator';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography
} from '../../ui/OrcaTheme';
import { StatusDot } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

const EMPTY_UNIFIED_ITEM: UnifiedInboxItem = {
  key: '',
  backend: '',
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

const EMPTY_HOST_SUMMARY: UnifiedHostSummary = {
  backend: '',
  hostId: '',
  name: '',
  subtitle: '',
  endpoint: '',
  status: 'idle',
  connected: false,
  error: '',
  needsYouCount: 0,
  workingCount: 0,
  lastOpenedAt: 0
};

function attentionDotState(attention: string): string {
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

function attentionLiveState(attention: string): OrcaLiveState {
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

function blockedBadgeLabel(item: UnifiedInboxItem): string {
  if (item.blockedKind.length > 0) {
    return `${t('herdr.host.badgeNeedsYou')} · ${item.blockedKind}`;
  }
  return t('herdr.host.badgeNeedsYou');
}

function hostDotState(status: UnifiedHostStatus): string {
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

function hostStatusSummary(host: UnifiedHostSummary): string {
  const prefix = host.backend ? host.backend.toUpperCase() : 'SSH';
  if (host.status === 'ready') {
    return `${prefix} · ${t('herdr.host.statusOnline')}`;
  }
  if (host.status === 'connecting') {
    return `${prefix} · ${t('herdr.host.statusConnecting')}`;
  }
  if (host.status === 'reconnecting') {
    return `${prefix} · ${t('herdr.host.statusReconnecting')}`;
  }
  if (host.status === 'auth-failed') {
    return `${prefix} · ${t('herdr.host.statusAuthFailed')}`;
  }
  if (host.status === 'error') {
    return `${prefix} · ${t('herdr.host.statusError')}`;
  }
  return `${prefix} · ${t('herdr.host.statusOffline')}`;
}

@ComponentV2
export struct UnifiedFeedRow {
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
    Column({ space: OrcaSpacing.SM }) {
      Row({ space: OrcaSpacing.MD }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.desktop'))
              .fontSize(OrcaIconSize.LG)
              .fontColor([appAccent.accent])
          }
          .width(36)
          .height(36)
          .borderRadius(OrcaRadius.SURFACE)
          .backgroundColor($r('app.color.orca_accent'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })

          Stack({ alignContent: Alignment.Center }) {
            StatusDot({
              state: attentionDotState(this.item.attention),
              dotSize: 8
            })
          }
          .width(12)
          .height(12)
          .borderRadius(6)
          .backgroundColor($r('app.color.orca_card'))
        }
        .width(38)
        .height(38)

        Column({ space: 2 }) {
          Row({ space: OrcaSpacing.XS }) {
            Text(this.item.title)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.item.attention === 'needs_you') {
              OrcaStatusPill({
                label: blockedBadgeLabel(this.item),
                tone: 'question',
                solid: true
              })
            } else if (this.item.attention === 'error') {
              OrcaStatusPill({
                label: t('herdr.host.badgeError'),
                tone: 'destructive',
                solid: true
              })
            } else if (this.item.attention === 'working') {
              OrcaActivityPill({
                state: 'working',
                label: t('herdr.host.badgeWorking')
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.metaLine())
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
      .alignItems(VerticalAlign.Center)

      if (this.item.preview.length > 0) {
        Text(this.item.preview)
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .padding(OrcaSpacing.MD)
    .borderRadius(OrcaRadius.CARD)
    .backgroundColor(this.hovered ? $r('app.color.orca_accent') : $r('app.color.orca_card'))
    .border({
      width: this.item.attention === 'needs_you' ? 1 : 0.5,
      color: this.item.attention === 'needs_you'
        ? $r('app.color.orca_question')
        : $r('app.color.orca_border')
    })
    .stateStyles({
      normal: { .backgroundColor(this.hovered ? $r('app.color.orca_accent') : $r('app.color.orca_card')) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpen();
    })
  }
}

@ComponentV2
export struct UnifiedAgentRow {
  @Param item: UnifiedInboxItem = EMPTY_UNIFIED_ITEM;
  @Param grouped: boolean = true;
  @Event onOpen: () => void = () => {};

  @Local private hovered: boolean = false;

  build() {
    Row({ space: OrcaSpacing.MD }) {
      StatusDot({
        state: attentionDotState(this.item.attention),
        dotSize: 8
      })

      Column({ space: 2 }) {
        Text(this.item.title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Text(this.item.subtitle || this.item.hostName)
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .fontFamily(OrcaTypography.MONO_FAMILY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      OrcaActivityPill({
        state: attentionLiveState(this.item.attention)
      })
    }
    .width('100%')
    .constraintSize({ minHeight: OrcaTouch.MIN_TARGET })
    .padding({
      left: OrcaSpacing.MD,
      right: OrcaSpacing.MD,
      top: OrcaSpacing.SM,
      bottom: OrcaSpacing.SM
    })
    .borderRadius(this.grouped ? 0 : OrcaRadius.CARD)
    .backgroundColor(
      this.hovered
        ? $r('app.color.orca_accent')
        : (this.grouped ? Color.Transparent : $r('app.color.orca_card'))
    )
    .stateStyles({
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onOpen();
    })
  }
}

@ComponentV2
export struct UnifiedSidebarHostRow {
  @Param host: UnifiedHostSummary = EMPTY_HOST_SUMMARY;
  @Event onSelect: () => void = () => {};

  @Local private hovered: boolean = false;

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        StatusDot({
          state: hostDotState(this.host.status),
          dotSize: 8
        })
      }
      .width(18)
      .height(20)

      Column({ space: OrcaSpacing.XXS }) {
        Text(this.host.name)
          .fontSize($r('app.float.orca_code_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(hostStatusSummary(this.host))
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.host.needsYouCount > 0) {
        OrcaStatusPill({
          label: String(this.host.needsYouCount),
          tone: 'question',
          solid: true
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({
      left: OrcaSpacing.MD,
      right: OrcaSpacing.MD,
      top: OrcaSpacing.SM,
      bottom: OrcaSpacing.SM
    })
    .borderRadius(OrcaRadius.SURFACE)
    .backgroundColor(this.hovered ? $r('app.color.orca_pressed') : Color.Transparent)
    .stateStyles({
      normal: { .backgroundColor(this.hovered ? $r('app.color.orca_pressed') : Color.Transparent) },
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
  }
}

@ComponentV2
export struct UnifiedHostSectionCard {
  @Param title: string = '';
  @Param items: UnifiedInboxItem[] = [];
  @Event onOpenItem: (item: UnifiedInboxItem) => void = () => {};

  build() {
    OrcaGroupedCard() {
      Column({ space: 0 }) {
        Row({ space: OrcaSpacing.SM }) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(OrcaIconSize.MD)
            .fontColor([appAccent.accent])
          Text(this.title)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(String(this.items.length))
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
        }
        .width('100%')
        .padding({
          left: OrcaSpacing.MD,
          right: OrcaSpacing.MD,
          top: OrcaSpacing.MD,
          bottom: OrcaSpacing.SM
        })

        ForEach(
          this.items,
          (item: UnifiedInboxItem) => {
            UnifiedAgentRow({
              item,
              grouped: true,
              onOpen: () => this.onOpenItem(item)
            })
          },
          (item: UnifiedInboxItem) => `${item.key}:${item.attention}:${item.activityAt}`
        )
      }
      .width('100%')
    }
  }
}
