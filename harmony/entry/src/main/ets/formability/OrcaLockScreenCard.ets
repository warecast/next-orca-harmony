const lockWidgetStorage: LocalStorage = new LocalStorage();

@Entry(lockWidgetStorage)
@Component
struct OrcaLockScreenCard {
  @LocalStorageProp('heroTone') heroTone: string = 'offline';
  @LocalStorageProp('pendingApprovals') pendingApprovals: number = 0;
  @LocalStorageProp('activeAgents') activeAgents: number = 0;
  @LocalStorageProp('onlineHostCount') onlineHostCount: number = 0;
  @LocalStorageProp('headerBadge') headerBadge: string = '';
  @LocalStorageProp('openActionTab') openActionTab: string = 'agents';

  private badgeCountText(): string {
    if (this.pendingApprovals > 0) {
      return `${this.pendingApprovals}`;
    }
    if (this.activeAgents > 0) {
      return `${this.activeAgents}`;
    }
    if (this.onlineHostCount > 0) {
      return `${this.onlineHostCount}`;
    }
    return '—';
  }

  private badgeSymbol(): Resource {
    if (this.pendingApprovals > 0) {
      return $r('sys.symbol.bell_fill');
    }
    if (this.activeAgents > 0) {
      return $r('sys.symbol.bolt_fill');
    }
    return $r('sys.symbol.code_square');
  }

  build() {
    Column({ space: 2 }) {
      SymbolGlyph(this.badgeSymbol())
        .fontSize(20)
        .fontColor([$r('sys.color.font_on_primary')])

      Text(this.badgeCountText())
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_on_primary'))
        .maxLines(1)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {
          source: 'lock_screen_widget',
          targetTab: this.pendingApprovals > 0 ? 'feed' : (this.openActionTab || 'agents')
        }
      });
    })
  }
}
