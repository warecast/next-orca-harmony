import { resolveAgentIcon } from '../mobile/agent-icons';

const widgetStorage: LocalStorage = new LocalStorage();

const WIDGET_TITLE_COMPACT_FP: number = 12;
const WIDGET_ITEM_TITLE_FP: number = 12.5;
const WIDGET_EMPTY_TITLE_FP: number = 14;
const WIDGET_BODY_FP: number = 10.5;
const WIDGET_MICRO_FP: number = 9.5;

@Entry(widgetStorage)
@Component
struct OrcaWidgetCard {
  @LocalStorageProp('title') title: string = 'PodPilot';
  @LocalStorageProp('hostCount') hostCount: number = 0;
  @LocalStorageProp('onlineHostCount') onlineHostCount: number = 0;
  @LocalStorageProp('activeAgents') activeAgents: number = 0;
  @LocalStorageProp('pendingApprovals') pendingApprovals: number = 0;
  @LocalStorageProp('completedCount') completedCount: number = 0;
  @LocalStorageProp('attentionCount') attentionCount: number = 0;
  @LocalStorageProp('hostSummary') hostSummary: string = '';
  @LocalStorageProp('heroNumber') heroNumber: string = '';
  @LocalStorageProp('heroLabel') heroLabel: string = '';
  @LocalStorageProp('heroTone') heroTone: string = 'offline';
  @LocalStorageProp('headerBadge') headerBadge: string = '';
  @LocalStorageProp('onlineBadge') onlineBadge: string = '';
  @LocalStorageProp('summaryDevicesText') summaryDevicesText: string = '';
  @LocalStorageProp('summaryRunningText') summaryRunningText: string = '';
  @LocalStorageProp('summaryApprovalsText') summaryApprovalsText: string = '';
  @LocalStorageProp('statusText') statusText: string = '';
  @LocalStorageProp('updatedAt') updatedAt: string = '';
  @LocalStorageProp('dimension') dimension: number = 3;
  @LocalStorageProp('itemCount') itemCount: number = 0;

  @LocalStorageProp('item0Title') item0Title: string = '';
  @LocalStorageProp('item0Subtitle') item0Subtitle: string = '';
  @LocalStorageProp('item0Tone') item0Tone: string = 'idle';
  @LocalStorageProp('item0Badge') item0Badge: string = '';
  @LocalStorageProp('item0Backend') item0Backend: string = '';
  @LocalStorageProp('item0HostId') item0HostId: string = '';
  @LocalStorageProp('item0WorktreeId') item0WorktreeId: string = '';
  @LocalStorageProp('item0PaneKey') item0PaneKey: string = '';
  @LocalStorageProp('item0TargetTab') item0TargetTab: string = 'feed';
  @LocalStorageProp('item0CanCancel') item0CanCancel: boolean = false;
  @LocalStorageProp('item0AgentType') item0AgentType: string = '';
  @LocalStorageProp('item0LeftMeta') item0LeftMeta: string = '';
  @LocalStorageProp('item0RightMeta') item0RightMeta: string = '';
  @LocalStorageProp('item0StatusSide') item0StatusSide: string = 'r';
  @LocalStorageProp('item0Detail') item0Detail: string = '';

  @LocalStorageProp('item1Title') item1Title: string = '';
  @LocalStorageProp('item1Subtitle') item1Subtitle: string = '';
  @LocalStorageProp('item1Tone') item1Tone: string = 'idle';
  @LocalStorageProp('item1Badge') item1Badge: string = '';
  @LocalStorageProp('item1Backend') item1Backend: string = '';
  @LocalStorageProp('item1HostId') item1HostId: string = '';
  @LocalStorageProp('item1WorktreeId') item1WorktreeId: string = '';
  @LocalStorageProp('item1PaneKey') item1PaneKey: string = '';
  @LocalStorageProp('item1TargetTab') item1TargetTab: string = 'feed';
  @LocalStorageProp('item1CanCancel') item1CanCancel: boolean = false;
  @LocalStorageProp('item1AgentType') item1AgentType: string = '';
  @LocalStorageProp('item1LeftMeta') item1LeftMeta: string = '';
  @LocalStorageProp('item1RightMeta') item1RightMeta: string = '';
  @LocalStorageProp('item1StatusSide') item1StatusSide: string = 'r';
  @LocalStorageProp('item1Detail') item1Detail: string = '';

  @LocalStorageProp('item2Title') item2Title: string = '';
  @LocalStorageProp('item2Subtitle') item2Subtitle: string = '';
  @LocalStorageProp('item2Tone') item2Tone: string = 'idle';
  @LocalStorageProp('item2Badge') item2Badge: string = '';
  @LocalStorageProp('item2Backend') item2Backend: string = '';
  @LocalStorageProp('item2HostId') item2HostId: string = '';
  @LocalStorageProp('item2WorktreeId') item2WorktreeId: string = '';
  @LocalStorageProp('item2PaneKey') item2PaneKey: string = '';
  @LocalStorageProp('item2TargetTab') item2TargetTab: string = 'feed';
  @LocalStorageProp('item2CanCancel') item2CanCancel: boolean = false;
  @LocalStorageProp('item2AgentType') item2AgentType: string = '';
  @LocalStorageProp('item2LeftMeta') item2LeftMeta: string = '';
  @LocalStorageProp('item2RightMeta') item2RightMeta: string = '';
  @LocalStorageProp('item2StatusSide') item2StatusSide: string = 'r';
  @LocalStorageProp('item2Detail') item2Detail: string = '';

  @LocalStorageProp('item3Title') item3Title: string = '';
  @LocalStorageProp('item3Subtitle') item3Subtitle: string = '';
  @LocalStorageProp('item3Tone') item3Tone: string = 'idle';
  @LocalStorageProp('item3Badge') item3Badge: string = '';
  @LocalStorageProp('item3Backend') item3Backend: string = '';
  @LocalStorageProp('item3HostId') item3HostId: string = '';
  @LocalStorageProp('item3WorktreeId') item3WorktreeId: string = '';
  @LocalStorageProp('item3PaneKey') item3PaneKey: string = '';
  @LocalStorageProp('item3TargetTab') item3TargetTab: string = 'feed';
  @LocalStorageProp('item3CanCancel') item3CanCancel: boolean = false;
  @LocalStorageProp('item3AgentType') item3AgentType: string = '';
  @LocalStorageProp('item3LeftMeta') item3LeftMeta: string = '';
  @LocalStorageProp('item3RightMeta') item3RightMeta: string = '';
  @LocalStorageProp('item3StatusSide') item3StatusSide: string = 'r';
  @LocalStorageProp('item3Detail') item3Detail: string = '';

  @LocalStorageProp('stopActionLabel') stopActionLabel: string = 'Stop';
  @LocalStorageProp('emptyTitle') emptyTitle: string = '';
  @LocalStorageProp('emptySubtitle') emptySubtitle: string = '';
  @LocalStorageProp('openActionLabel') openActionLabel: string = '';
  @LocalStorageProp('openActionTab') openActionTab: string = 'feed';
  @LocalStorageProp('quickNewLabel') quickNewLabel: string = 'New';
  @LocalStorageProp('quickVoiceLabel') quickVoiceLabel: string = 'Voice';
  @LocalStorageProp('widgetCallToken') widgetCallToken: string = '';

  private isCompact(): boolean {
    return this.dimension === 2;
  }

  private isLarge(): boolean {
    return this.dimension === 4;
  }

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

  private openQuickUri(targetUri: string, fallbackTab: string = 'agents'): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        source: 'form_widget',
        targetTab: fallbackTab,
        targetUri
      }
    });
  }

  private requestSilentRefresh(): void {
    postCardAction(this, {
      action: 'call',
      abilityName: 'EntryAbility',
      params: {
        method: 'refreshWidget',
        widgetCallToken: this.widgetCallToken
      }
    });
  }

  private focusHostId(index: number): string {
    return index === 0 ? this.item0HostId : (index === 1 ? this.item1HostId :
      (index === 2 ? this.item2HostId : this.item3HostId));
  }

  private focusWorktreeId(index: number): string {
    return index === 0 ? this.item0WorktreeId : (index === 1 ? this.item1WorktreeId :
      (index === 2 ? this.item2WorktreeId : this.item3WorktreeId));
  }

  private focusPaneKey(index: number): string {
    return index === 0 ? this.item0PaneKey : (index === 1 ? this.item1PaneKey :
      (index === 2 ? this.item2PaneKey : this.item3PaneKey));
  }

  private focusTargetTab(index: number): string {
    return index === 0 ? this.item0TargetTab : (index === 1 ? this.item1TargetTab :
      (index === 2 ? this.item2TargetTab : this.item3TargetTab));
  }

  private focusCanCancel(index: number): boolean {
    if (this.activeAgents <= 0) {
      return false;
    }
    if (index === 0) {
      return this.item0CanCancel && this.item0Tone === 'running';
    }
    if (index === 1) {
      return this.item1CanCancel && this.item1Tone === 'running';
    }
    if (index === 2) {
      return this.item2CanCancel && this.item2Tone === 'running';
    }
    return this.item3CanCancel && this.item3Tone === 'running';
  }

  private requestCancelAgentTurn(index: number): void {
    if (!this.focusCanCancel(index)) {
      return;
    }
    const hostId = this.focusHostId(index);
    const worktreeId = this.focusWorktreeId(index);
    const paneKey = this.focusPaneKey(index);
    if (!hostId || (!worktreeId && !paneKey)) {
      return;
    }
    postCardAction(this, {
      action: 'call',
      abilityName: 'EntryAbility',
      params: {
        method: 'cancelAgentTurn',
        hostId,
        worktreeId,
        paneKey,
        widgetCallToken: this.widgetCallToken
      }
    });
  }

  private focusBackend(index: number): string {
    return index === 0 ? this.item0Backend : (index === 1 ? this.item1Backend :
      (index === 2 ? this.item2Backend : this.item3Backend));
  }

  private focusAgentType(index: number): string {
    return index === 0 ? this.item0AgentType : (index === 1 ? this.item1AgentType :
      (index === 2 ? this.item2AgentType : this.item3AgentType));
  }

  private focusLeftMeta(index: number): string {
    return index === 0 ? this.item0LeftMeta : (index === 1 ? this.item1LeftMeta :
      (index === 2 ? this.item2LeftMeta : this.item3LeftMeta));
  }

  private focusRightMeta(index: number): string {
    return index === 0 ? this.item0RightMeta : (index === 1 ? this.item1RightMeta :
      (index === 2 ? this.item2RightMeta : this.item3RightMeta));
  }

  private focusStatusSide(index: number): string {
    return index === 0 ? this.item0StatusSide : (index === 1 ? this.item1StatusSide :
      (index === 2 ? this.item2StatusSide : this.item3StatusSide));
  }

  private focusDetail(index: number): string {
    return index === 0 ? this.item0Detail : (index === 1 ? this.item1Detail :
      (index === 2 ? this.item2Detail : this.item3Detail));
  }

  private openFocusItem(index: number): void {
    const backend = this.focusBackend(index);
    const hostId = this.focusHostId(index);
    const worktreeId = this.focusWorktreeId(index);
    const paneKey = this.focusPaneKey(index);
    const targetTab = this.focusTargetTab(index);

    if (hostId && (worktreeId || paneKey)) {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {
          source: 'form_widget',
          backend,
          hostId,
          worktreeId,
          paneKey
        }
      });
      return;
    }
    this.openTab(targetTab || 'feed');
  }

  private effectiveDoneCount(): number {
    return this.completedCount > 0 ? this.completedCount : 0;
  }

  private effectiveAttentionCount(): number {
    return this.attentionCount > 0 ? this.attentionCount : this.pendingApprovals;
  }

  private effectiveHostLabel(): string {
    if (this.hostSummary && this.hostSummary.trim().length > 0) {
      return this.hostSummary.trim();
    }
    if (this.onlineBadge && this.onlineBadge.trim().length > 0) {
      return this.onlineBadge.trim();
    }
    return this.title;
  }

  private toneDotColor(tone: string): Resource {
    if (tone === 'attention') {
      return $r('app.color.orca_question');
    }
    if (tone === 'running') {
      return $r('app.color.orca_blue');
    }
    if (tone === 'ready' || tone === 'done') {
      return $r('app.color.orca_done');
    }
    return $r('app.color.orca_text_tertiary');
  }

  private toneBadgeFg(tone: string): Resource {
    if (tone === 'attention') {
      return $r('app.color.orca_question_text');
    }
    if (tone === 'running') {
      return $r('app.color.orca_skill_token');
    }
    if (tone === 'ready' || tone === 'done') {
      return $r('app.color.orca_done');
    }
    return $r('app.color.orca_muted');
  }

  private toneSurfaceBg(tone: string): Resource {
    if (tone === 'attention') {
      return $r('app.color.orca_question_tint');
    }
    if (tone === 'running') {
      return $r('app.color.orca_skill_token_bg');
    }
    return $r('app.color.orca_translucent_fill');
  }

  private focusTitle(index: number): string {
    return index === 0 ? this.item0Title : (index === 1 ? this.item1Title :
      (index === 2 ? this.item2Title : this.item3Title));
  }

  private focusSubtitle(index: number): string {
    return index === 0 ? this.item0Subtitle : (index === 1 ? this.item1Subtitle :
      (index === 2 ? this.item2Subtitle : this.item3Subtitle));
  }

  private focusTone(index: number): string {
    return index === 0 ? this.item0Tone : (index === 1 ? this.item1Tone :
      (index === 2 ? this.item2Tone : this.item3Tone));
  }

  private focusBadge(index: number): string {
    return index === 0 ? this.item0Badge : (index === 1 ? this.item1Badge :
      (index === 2 ? this.item2Badge : this.item3Badge));
  }

  private fallbackSymbolForBackend(backend: string): Resource {
    const b = backend.trim().toLowerCase();
    if (b === 'herdr' || b === 'tmux' || b === 'ssh' || b === 'rex') {
      return $r('sys.symbol.code_square');
    }
    return $r('sys.symbol.AI_square_stack_fill');
  }

  @Builder
  private widgetRingCounter(kind: string, count: number, compact: boolean = false) {
    Row({ space: compact ? 3 : 4 }) {
      if (kind === 'running') {
        Progress({ value: 30, total: 100, type: ProgressType.Ring })
          .width(compact ? 14 : 16)
          .height(compact ? 14 : 16)
          .color($r('app.color.orca_blue'))
          .backgroundColor($r('app.color.orca_border'))
          .style({ strokeWidth: 2, enableScanEffect: false })
      } else if (kind === 'done') {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(compact ? 13 : 15)
            .height(compact ? 13 : 15)
            .borderRadius(99)
            .border({ width: 1.4, color: $r('app.color.orca_done') })
          Row()
            .width(compact ? 5 : 6)
            .height(compact ? 5 : 6)
            .borderRadius(99)
            .backgroundColor($r('app.color.orca_done'))
        }
        .width(compact ? 14 : 16)
        .height(compact ? 14 : 16)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(compact ? 13 : 15)
            .height(compact ? 13 : 15)
            .borderRadius(99)
            .border({ width: 1.4, color: $r('app.color.orca_question') })
          Text('!')
            .fontSize(compact ? 8 : 9)
            .fontWeight(FontWeight.Bolder)
            .fontColor($r('app.color.orca_question'))
            .lineHeight(compact ? 9 : 10)
        }
        .width(compact ? 14 : 16)
        .height(compact ? 14 : 16)
      }

      Text(String(count))
        .fontSize(compact ? 12 : 13)
        .fontWeight(FontWeight.Bold)
        .fontColor(count > 0 ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
        .maxLines(1)
    }
    .opacity(count > 0 ? 1 : 0.45)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openTab(kind === 'running' ? 'agents' : 'feed');
    })
  }

  @Builder
  private widgetAgentAvatar(tone: string, agentType: string, backend: string, size: number) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (tone === 'running') {
          Progress({ value: 28, total: 100, type: ProgressType.Ring })
            .width(size + 5)
            .height(size + 5)
            .color($r('app.color.orca_blue'))
            .backgroundColor($r('app.color.orca_border'))
            .style({ strokeWidth: 2, enableScanEffect: false })
        } else {
          Row()
            .width(size + 5)
            .height(size + 5)
            .borderRadius(99)
            .border({ width: 1.2, color: this.toneDotColor(tone) })
            .opacity(tone === 'done' ? 0.65 : 0.8)
        }

        Stack({ alignContent: Alignment.Center }) {
          if (resolveAgentIcon(agentType) !== undefined) {
            Image(resolveAgentIcon(agentType) as Resource)
              .width(Math.round(size * 0.6))
              .height(Math.round(size * 0.6))
              .objectFit(ImageFit.Contain)
          } else {
            SymbolGlyph(this.fallbackSymbolForBackend(backend))
              .fontSize(Math.round(size * 0.56))
              .fontColor([this.toneDotColor(tone)])
          }
        }
        .width(size)
        .height(size)
        .borderRadius(99)
        .backgroundColor(this.toneSurfaceBg(tone))
      }
      .width(size + 5)
      .height(size + 5)

      if (tone !== 'running') {
        Stack({ alignContent: Alignment.Center }) {
          Stack({ alignContent: Alignment.Center }) {
            if (tone === 'attention') {
              Text('!')
                .fontSize(7)
                .fontWeight(FontWeight.Bolder)
                .fontColor(Color.White)
                .lineHeight(9)
                .textAlign(TextAlign.Center)
            }
          }
          .width(tone === 'attention' ? 10 : 7)
          .height(tone === 'attention' ? 10 : 7)
          .borderRadius(99)
          .backgroundColor(this.toneDotColor(tone))
        }
        .width(12)
        .height(12)
        .borderRadius(99)
        .backgroundColor($r('app.color.orca_card'))
      }
    }
    .width(size + 5)
    .height(size + 5)
    .flexShrink(0)
  }

  @Builder
  private widgetStatusPill(label: string, tone: string) {
    Text(label)
      .fontSize(WIDGET_MICRO_FP)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.toneBadgeFg(tone))
      .backgroundColor(this.toneSurfaceBg(tone))
      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
      .borderRadius(99)
      .maxLines(1)
      .flexShrink(0)
  }

  // Feed-like card shared by 2x4 and 4x4 desktop widgets.
  @Builder
  private widgetFeedCard(index: number, large: boolean = false) {
    Column({ space: 3 }) {
      Row({ space: 8 }) {
        this.widgetAgentAvatar(
          this.focusTone(index),
          this.focusAgentType(index),
          this.focusBackend(index),
          large ? 28 : 24
        )

        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.focusTitle(index))
              .fontSize(WIDGET_ITEM_TITLE_FP)
              .fontWeight(this.focusTone(index) === 'attention' ? FontWeight.Bold : FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (large && this.focusCanCancel(index)) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.square_fill'))
                  .fontSize(7)
                  .fontColor([$r('app.color.orca_destructive')])
                Text(this.stopActionLabel || 'Stop')
                  .fontSize(WIDGET_MICRO_FP)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_destructive'))
                  .maxLines(1)
              }
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(10)
              .backgroundColor($r('app.color.orca_diff_deleted_bg'))
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.requestCancelAgentTurn(index);
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 5 }) {
            Row({ space: 4 }) {
              if (this.focusStatusSide(index) === 'l' && this.focusBadge(index)) {
                this.widgetStatusPill(this.focusBadge(index), this.focusTone(index))
              }
              Text(this.focusLeftMeta(index) || this.focusSubtitle(index))
                .fontSize(WIDGET_BODY_FP)
                .fontColor($r('app.color.orca_muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .layoutWeight(1)
            .alignItems(VerticalAlign.Center)

            if (this.focusRightMeta(index) || (this.focusStatusSide(index) === 'r' && this.focusBadge(index))) {
              Row({ space: 4 }) {
                if (this.focusRightMeta(index)) {
                  Text(this.focusRightMeta(index))
                    .fontSize(WIDGET_MICRO_FP)
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                }
                if (this.focusStatusSide(index) === 'r' && this.focusBadge(index)) {
                  this.widgetStatusPill(this.focusBadge(index), this.focusTone(index))
                }
              }
              .flexShrink(0)
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if ((large || this.itemCount === 1) && this.focusDetail(index).length > 0) {
        Text(this.focusDetail(index))
          .fontSize(WIDGET_BODY_FP)
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .layoutWeight((!large || this.itemCount >= 3) ? 1 : 0)
    .padding({ left: 9, right: 9, top: 6, bottom: 6 })
    .borderRadius(12)
    .backgroundColor(this.toneSurfaceBg(this.focusTone(index)))
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.openFocusItem(index);
    })
  }

  @Builder
  private widgetSummaryHeader() {
    Row({ space: 8 }) {
      Row({ space: 10 }) {
        this.widgetRingCounter('done', this.effectiveDoneCount(), false)
        this.widgetRingCounter('running', this.activeAgents, false)
        this.widgetRingCounter('attention', this.effectiveAttentionCount(), false)
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)

      Blank()

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.desktop'))
          .fontSize(11)
          .fontColor([$r('app.color.orca_muted')])
        Text(this.effectiveHostLabel())
          .fontSize(WIDGET_BODY_FP)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
        if (this.updatedAt) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(10)
            .fontColor([$r('app.color.orca_text_tertiary')])
        }
      }
      .padding({ left: 4, right: 2, top: 2, bottom: 2 })
      .alignItems(VerticalAlign.Center)
      .flexShrink(1)
      .onClick(() => {
        this.requestSilentRefresh();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private buildCompactCard() {
    Column() {
      // Top row: brand + device name
      Row({ space: 5 }) {
        Text(this.title)
          .fontSize(WIDGET_TITLE_COMPACT_FP)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .layoutWeight(1)

        if (this.hostSummary) {
          Text(this.hostSummary)
            .fontSize(WIDGET_MICRO_FP)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 68 })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Blank()

      // Middle: 3 status-ring counters (完成 / 运行中 / 需要注意)
      Row({ space: 10 }) {
        this.widgetRingCounter('done', this.effectiveDoneCount(), true)
        this.widgetRingCounter('running', this.activeAgents, true)
        this.widgetRingCounter('attention', this.effectiveAttentionCount(), true)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)

      Blank()

      // Bottom: single-line latest focus cue
      Row({ space: 6 }) {
        if (this.itemCount > 0 && this.item0Title) {
          this.widgetAgentAvatar(this.item0Tone, this.item0AgentType, this.item0Backend, 16)
          Text(this.item0Title)
            .fontSize(WIDGET_BODY_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Text(this.statusText)
            .fontSize(WIDGET_BODY_FP)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor(Color.Transparent)
    .onClick(() => {
      if (this.itemCount > 0 && this.item0Title) {
        this.openFocusItem(0);
      } else {
        this.openTab(this.openActionTab || 'feed');
      }
    })
  }

  @Builder
  private buildWideCard() {
    Column({ space: 8 }) {
      this.widgetSummaryHeader()

      if (this.itemCount > 0 && this.item0Title) {
        Column({ space: 6 }) {
          this.widgetFeedCard(0, false)
          if (this.itemCount > 1 && this.item1Title) {
            this.widgetFeedCard(1, false)
          }
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.heroTone === 'ready'
              ? $r('sys.symbol.checkmark_circle_fill')
              : $r('sys.symbol.dot_grid_2x2'))
              .fontSize(20)
              .fontColor([this.heroTone === 'ready' ? $r('app.color.orca_done') : $r('app.color.orca_blue')])
          }
          .width(38)
          .height(38)
          .borderRadius(12)
          .backgroundColor(this.toneSurfaceBg(this.heroTone === 'ready' ? 'running' : this.heroTone))

          Column({ space: 2 }) {
            Text(this.emptyTitle || this.heroLabel || this.title)
              .fontSize(WIDGET_EMPTY_TITLE_FP)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.emptySubtitle || this.statusText)
              .fontSize(WIDGET_BODY_FP)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.heroTone === 'ready') {
            Row({ space: 6 }) {
              Text(this.quickNewLabel || 'New')
                .fontSize(WIDGET_BODY_FP)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_button_primary_fg'))
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(14)
                .backgroundColor($r('app.color.orca_blue'))
                .onClick(() => {
                  this.openQuickUri('orca://quick/new', 'agents');
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.mic_fill'))
                  .fontSize(13)
                  .fontColor([$r('app.color.orca_foreground')])
              }
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor($r('app.color.orca_translucent_fill'))
              .onClick(() => {
                this.openQuickUri('orca://quick/voice', 'agents');
              })
            }
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(12)
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor(Color.Transparent)
    .onClick(() => {
      if (this.itemCount > 0 && this.item0Title) {
        this.openFocusItem(0);
      } else {
        this.openTab(this.openActionTab || 'feed');
      }
    })
  }

  @Builder
  private buildLargeCard() {
    Column({ space: 9 }) {
      this.widgetSummaryHeader()

      if (this.itemCount > 0 && this.item0Title) {
        Column({ space: 7 }) {
          this.widgetFeedCard(0, true)
          if (this.itemCount > 1 && this.item1Title) {
            this.widgetFeedCard(1, true)
          }
          if (this.itemCount > 2 && this.item2Title) {
            this.widgetFeedCard(2, true)
          }
          if (this.itemCount > 3 && this.item3Title) {
            this.widgetFeedCard(3, true)
          }
          if (this.itemCount < 3) {
            Blank()
          }
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Column({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.heroTone === 'ready'
              ? $r('sys.symbol.checkmark_circle_fill')
              : $r('sys.symbol.dot_grid_2x2'))
              .fontSize(24)
              .fontColor([this.heroTone === 'ready' ? $r('app.color.orca_done') : $r('app.color.orca_blue')])
          }
          .width(48)
          .height(48)
          .borderRadius(14)
          .backgroundColor(this.toneSurfaceBg(this.heroTone === 'ready' ? 'running' : this.heroTone))

          Column({ space: 4 }) {
            Text(this.emptyTitle || this.heroLabel || this.title)
              .fontSize(WIDGET_EMPTY_TITLE_FP)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
            Text(this.emptySubtitle || this.statusText)
              .fontSize(WIDGET_BODY_FP)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)

          if (this.heroTone === 'ready') {
            Row({ space: 8 }) {
              Text(this.quickNewLabel || 'New')
                .fontSize(WIDGET_BODY_FP)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_button_primary_fg'))
                .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                .borderRadius(16)
                .backgroundColor($r('app.color.orca_blue'))
                .onClick(() => {
                  this.openQuickUri('orca://quick/new', 'agents');
                })

              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.mic_fill'))
                  .fontSize(12)
                  .fontColor([$r('app.color.orca_foreground')])
                Text(this.quickVoiceLabel || 'Voice')
                  .fontSize(WIDGET_BODY_FP)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
              }
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(16)
              .backgroundColor($r('app.color.orca_translucent_fill'))
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.openQuickUri('orca://quick/voice', 'agents');
              })
            }
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .borderRadius(14)
        .backgroundColor($r('app.color.orca_translucent_fill'))
      }
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor(Color.Transparent)
    .onClick(() => {
      if (this.itemCount > 0 && this.item0Title) {
        this.openFocusItem(0);
      } else {
        this.openTab(this.openActionTab || 'feed');
      }
    })
  }

  build() {
    if (this.isCompact()) {
      this.buildCompactCard();
    } else if (this.isLarge()) {
      this.buildLargeCard();
    } else {
      this.buildWideCard();
    }
  }
}
