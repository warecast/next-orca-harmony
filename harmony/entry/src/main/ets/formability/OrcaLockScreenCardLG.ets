const lockLgWidgetStorage: LocalStorage = new LocalStorage();

@Entry(lockLgWidgetStorage)
@Component
struct OrcaLockScreenCardLG {
  @LocalStorageProp('title') title: string = 'PodPilot';
  @LocalStorageProp('heroTone') heroTone: string = 'offline';
  @LocalStorageProp('pendingApprovals') pendingApprovals: number = 0;
  @LocalStorageProp('activeAgents') activeAgents: number = 0;
  @LocalStorageProp('headerBadge') headerBadge: string = '';
  @LocalStorageProp('statusText') statusText: string = '';
  @LocalStorageProp('item0Title') item0Title: string = '';
  @LocalStorageProp('item0Backend') item0Backend: string = '';
  @LocalStorageProp('item0HostId') item0HostId: string = '';
  @LocalStorageProp('item0WorktreeId') item0WorktreeId: string = '';
  @LocalStorageProp('item0PaneKey') item0PaneKey: string = '';
  @LocalStorageProp('item0TargetTab') item0TargetTab: string = 'feed';

  private badgeSymbol(): Resource {
    if (this.pendingApprovals > 0) {
      return $r('sys.symbol.bell_fill');
    }
    if (this.activeAgents > 0) {
      return $r('sys.symbol.bolt_fill');
    }
    return $r('sys.symbol.code_square');
  }

  private openTarget(): void {
    if (this.item0HostId) {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {
          source: 'lock_screen_widget',
          backend: this.item0Backend,
          hostId: this.item0HostId,
          worktreeId: this.item0WorktreeId,
          paneKey: this.item0PaneKey,
          targetTab: this.item0TargetTab || 'feed'
        }
      });
      return;
    }
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        source: 'lock_screen_widget',
        targetTab: this.pendingApprovals > 0 ? 'feed' : 'agents'
      }
    });
  }

  build() {
    Row({ space: 6 }) {
      Column({ space: 2 }) {
        Text(this.headerBadge || this.title)
          .fontSize($r('sys.float.Body_M'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_on_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.item0Title || this.statusText)
          .fontSize($r('sys.float.Caption_M'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_on_primary'))
          .opacity(0.8)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph(this.badgeSymbol())
        .fontSize(20)
        .fontColor([$r('sys.color.font_on_primary')])
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: $r('sys.float.padding_level6'),
      right: $r('sys.float.padding_level6')
    })
    .onClick(() => {
      this.openTarget();
    })
  }
}
