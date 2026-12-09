const widgetStorage: LocalStorage = new LocalStorage();

const WIDGET_METRIC_VALUE_COMPACT_FP: number = 16;
const WIDGET_METRIC_VALUE_FP: number = 18;
const WIDGET_TITLE_COMPACT_FP: number = 13;
const WIDGET_TITLE_FP: number = 15;
const WIDGET_CAPTION_FP: number = 11;
const WIDGET_MICRO_FP: number = 10;
const WIDGET_ICON_SM_FP: number = 12;
const WIDGET_ICON_MD_FP: number = 14;

@Entry(widgetStorage)
@Component
struct OrcaWidgetCard {
  @LocalStorageProp('title') title: string = 'PodPilot';
  @LocalStorageProp('hostCount') hostCount: number = 0;
  @LocalStorageProp('activeAgents') activeAgents: number = 0;
  @LocalStorageProp('pendingApprovals') pendingApprovals: number = 0;
  @LocalStorageProp('statusText') statusText: string = '';
  @LocalStorageProp('updatedAt') updatedAt: string = '';
  @LocalStorageProp('dimension') dimension: number = 3;
  @LocalStorageProp('badgePendingLabel') badgePendingLabel: string = '';
  @LocalStorageProp('badgeActiveLabel') badgeActiveLabel: string = '';
  @LocalStorageProp('metricComputersShort') metricComputersShort: string = 'Hosts';
  @LocalStorageProp('metricComputersPaired') metricComputersPaired: string = 'Paired Hosts';
  @LocalStorageProp('metricAgents') metricAgents: string = 'Agents';
  @LocalStorageProp('metricActiveAgents') metricActiveAgents: string = 'Active Agents';
  @LocalStorageProp('metricApprovals') metricApprovals: string = 'Approvals';
  @LocalStorageProp('pendingItemsLabel') pendingItemsLabel: string = '';
  @LocalStorageProp('tabFeedLabel') tabFeedLabel: string = 'Feed';
  @LocalStorageProp('tabBotsLabel') tabBotsLabel: string = 'Bots';
  @LocalStorageProp('tabAgentsLabel') tabAgentsLabel: string = 'Agents';

  private openTab(targetTab: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        source: 'form_widget',
        targetTab,
        targetUri: `orca://tab/${targetTab}`
      }
    });
  }

  private isCompact(): boolean {
    return this.dimension === 2;
  }

  private metricValue(kind: string): string {
    if (kind === 'hosts') {
      return `${this.hostCount}`;
    }
    if (kind === 'agents') {
      return `${this.activeAgents}`;
    }
    return `${this.pendingApprovals}`;
  }

  private metricLabel(kind: string): string {
    if (kind === 'hosts') {
      return this.isCompact() ? this.metricComputersShort : this.metricComputersPaired;
    }
    if (kind === 'agents') {
      return this.isCompact() ? this.metricAgents : this.metricActiveAgents;
    }
    return this.metricApprovals;
  }

  private isMetricHighlighted(kind: string): boolean {
    return kind === 'approvals' && this.pendingApprovals > 0;
  }

  @Builder
  private metricTile(kind: string) {
    Column({ space: 2 }) {
      Text(this.metricValue(kind))
        .fontSize(this.isCompact() ? WIDGET_METRIC_VALUE_COMPACT_FP : WIDGET_METRIC_VALUE_FP)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isMetricHighlighted(kind) ? $r('app.color.orca_question_text') : $r('app.color.orca_foreground'))
        .maxLines(1)
      Text(this.metricLabel(kind))
        .fontSize(WIDGET_MICRO_FP)
        .fontColor(this.isMetricHighlighted(kind) ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding({ top: 6, bottom: 6, left: 6, right: 6 })
    .borderRadius(12)
    .backgroundColor(this.isMetricHighlighted(kind) ? $r('app.color.orca_question_tint') : $r('app.color.orca_surface_raised'))
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private quickTabChip(label: string, targetTab: string, accent: boolean, symbol: Resource) {
    Row({ space: 4 }) {
      SymbolGlyph(symbol)
        .fontSize(WIDGET_ICON_SM_FP)
        .fontColor([accent ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_foreground')])
      Text(label)
        .fontSize(WIDGET_CAPTION_FP)
        .fontWeight(FontWeight.Medium)
        .fontColor(accent ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .layoutWeight(1)
    .height(32)
    .padding({ left: 8, right: 8 })
    .borderRadius(16)
    .backgroundColor(accent ? $r('app.color.orca_blue') : $r('app.color.orca_surface_raised'))
    .onClick(() => {
      this.openTab(targetTab);
    })
  }

  build() {
    Column({ space: this.isCompact() ? 6 : 8 }) {
      // Top header: brand mark + live status badge
      Row({ space: 6 }) {
        SymbolGlyph(this.pendingApprovals > 0
          ? $r('sys.symbol.exclamationmark_triangle_fill')
          : $r('sys.symbol.dot_grid_2x2'))
          .fontSize(WIDGET_ICON_MD_FP)
          .fontColor([this.pendingApprovals > 0 ? $r('app.color.orca_question') : $r('app.color.orca_blue')])

        Text(this.title)
          .fontSize(this.isCompact() ? WIDGET_TITLE_COMPACT_FP : WIDGET_TITLE_FP)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.pendingApprovals > 0) {
          Text(this.badgePendingLabel || `${this.pendingApprovals}`)
            .fontSize(WIDGET_MICRO_FP)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_on_question'))
            .maxLines(1)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor($r('app.color.orca_question'))
        } else {
          Text(this.badgeActiveLabel || `${this.activeAgents}`)
            .fontSize(WIDGET_MICRO_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_blue'))
            .maxLines(1)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor($r('app.color.orca_surface_raised'))
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.isCompact()) {
        // 2x2 Compact Card
        Row({ space: 6 }) {
          this.metricTile('hosts')
          this.metricTile('agents')
        }
        .width('100%')

        Blank()

        Row({ space: 4 }) {
          Text(this.pendingApprovals > 0 ? (this.pendingItemsLabel || `${this.pendingApprovals}`) : this.statusText)
            .fontSize(WIDGET_MICRO_FP)
            .fontColor(this.pendingApprovals > 0 ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.updatedAt) {
            Text(this.updatedAt)
              .fontSize(WIDGET_MICRO_FP)
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        // 2x4 Wide Card with 3 live metrics + 3 tab deep-link buttons
        Row({ space: 8 }) {
          this.metricTile('hosts')
          this.metricTile('agents')
          this.metricTile('approvals')
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(this.statusText)
            .fontSize(WIDGET_CAPTION_FP)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.updatedAt) {
            Text(this.updatedAt)
              .fontSize(WIDGET_MICRO_FP)
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Blank()

        Row({ space: 6 }) {
          this.quickTabChip(this.tabFeedLabel, 'feed', false, $r('sys.symbol.bell_fill'))
          this.quickTabChip(
            this.pendingApprovals > 0 ? `${this.tabBotsLabel} · ${this.pendingApprovals}` : this.tabBotsLabel,
            'bots',
            this.pendingApprovals > 0,
            $r('sys.symbol.checkmark_circle_fill')
          )
          this.quickTabChip(this.tabAgentsLabel, 'agents', this.pendingApprovals === 0, $r('sys.symbol.dot_grid_2x2'))
        }
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .padding(this.isCompact() ? 12 : 14)
    .backgroundColor($r('app.color.orca_card'))
    .onClick(() => {
      this.openTab(this.pendingApprovals > 0 ? 'bots' : 'feed');
    })
  }
}
