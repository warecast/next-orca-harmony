const widgetStorage: LocalStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct OrcaWidgetCard {
  @LocalStorageProp('title') title: string = 'Orca Workspace';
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

  @Builder
  private metricTile(value: string, label: string, highlight: boolean) {
    Column({ space: 2 }) {
      Text(value)
        .fontSize(this.isCompact() ? 16 : 18)
        .fontWeight(FontWeight.Bold)
        .fontColor(highlight ? $r('app.color.orca_question_text') : $r('app.color.orca_foreground'))
        .maxLines(1)
      Text(label)
        .fontSize(10)
        .fontColor(highlight ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding({ top: 6, bottom: 6, left: 6, right: 6 })
    .borderRadius(12)
    .backgroundColor(highlight ? $r('app.color.orca_question_tint') : $r('app.color.orca_surface_raised'))
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private quickTabChip(label: string, targetTab: string, accent: boolean, symbol: Resource) {
    Row({ space: 4 }) {
      SymbolGlyph(symbol)
        .fontSize(12)
        .fontColor([accent ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_foreground')])
      Text(label)
        .fontSize(11)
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
          .fontSize(14)
          .fontColor([this.pendingApprovals > 0 ? $r('app.color.orca_question') : $r('app.color.orca_blue')])

        Text(this.title)
          .fontSize(this.isCompact() ? 13 : 15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.pendingApprovals > 0) {
          Text(this.badgePendingLabel || `${this.pendingApprovals}`)
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_on_question'))
            .maxLines(1)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor($r('app.color.orca_question'))
        } else {
          Text(this.badgeActiveLabel || `${this.activeAgents}`)
            .fontSize(10)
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
          this.metricTile(`${this.hostCount}`, this.metricComputersShort, false)
          this.metricTile(`${this.activeAgents}`, this.metricAgents, false)
        }
        .width('100%')

        Blank()

        Row({ space: 4 }) {
          Text(this.pendingApprovals > 0 ? (this.pendingItemsLabel || `${this.pendingApprovals}`) : this.statusText)
            .fontSize(10)
            .fontColor(this.pendingApprovals > 0 ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.updatedAt) {
            Text(this.updatedAt)
              .fontSize(9)
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        // 2x4 Wide Card with 3 live metrics + 3 tab deep-link buttons
        Row({ space: 8 }) {
          this.metricTile(`${this.hostCount}`, this.metricComputersPaired, false)
          this.metricTile(`${this.activeAgents}`, this.metricActiveAgents, false)
          this.metricTile(`${this.pendingApprovals}`, this.metricApprovals, this.pendingApprovals > 0)
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(this.statusText)
            .fontSize(11)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.updatedAt) {
            Text(this.updatedAt)
              .fontSize(10)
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
