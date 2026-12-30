import { resolveAgentIcon } from '../mobile/agent-icons';
import {
  resolveLiveViewMaxRows,
  resolveLiveViewVisualMode
} from '../liveview/live-view-card-layout';

interface LiveViewCardSessionRow {
  t: string;
  s: string;
  p: string;
  a: string;
  at: string;
  b: string;
  h: string;
  l: string;
  r: string;
  ss: string;
  d: string;
}

@Entry({ useSharedStorage: true })
@Component
struct LiveViewCardPage {
  @LocalStorageProp('ohos.extra.param.key.colorMode') private colorMode: string = 'light';
  @LocalStorageProp('ohos.extra.param.key.fontColor') private systemFontColor: string = '';
  @LocalStorageProp('ohos.extra.param.key.contentWidth') private contentWidthRaw: string = '';

  @LocalStorageProp('phase') private phase: string = 'running';
  @LocalStorageProp('phaseLabel') private phaseLabel: string = 'Running';
  @LocalStorageProp('sessionTitle') private sessionTitle: string = '';
  @LocalStorageProp('agentName') private agentName: string = 'PodPilot';
  @LocalStorageProp('hostName') private hostName: string = '';
  @LocalStorageProp('hostSummary') private hostSummaryRaw: string = '';
  @LocalStorageProp('statusText') private statusText: string = '';
  @LocalStorageProp('showProgress') private showProgress: string = '0';
  @LocalStorageProp('progress') private progressRaw: string = '';
  @LocalStorageProp('accentColor') private accentColor: string = '#FF225BE3';
  @LocalStorageProp('sessionsJson') private sessionsJson: string = '';
  @LocalStorageProp('totalCount') private totalCountRaw: string = '0';
  @LocalStorageProp('doneCount') private doneCountRaw: string = '0';
  @LocalStorageProp('runningCount') private runningCountRaw: string = '0';
  @LocalStorageProp('attentionCount') private attentionCountRaw: string = '0';
  @LocalStorageProp('overflowCount') private overflowCountRaw: string = '0';
  @LocalStorageProp('hiddenCompletedCount') private hiddenCompletedCountRaw: string = '0';
  @LocalStorageProp('hiddenUnfinishedCount') private hiddenUnfinishedCountRaw: string = '0';
  @LocalStorageProp('moreLabel') private moreLabelRaw: string = 'More';

  @State private sharedColorMode: string = '';
  @State private sharedFontColor: string = '';
  @State private sharedContentWidth: string = '';
  @State private sharedSessionTitle: string = '';
  @State private sharedHostSummary: string = '';
  @State private sharedSessionsJson: string = '';
  @State private sharedTotalCount: string = '';
  @State private sharedDoneCount: string = '';
  @State private sharedRunningCount: string = '';
  @State private sharedAttentionCount: string = '';
  @State private sharedOverflowCount: string = '';
  @State private sharedHiddenCompletedCount: string = '';
  @State private sharedHiddenUnfinishedCount: string = '';
  @State private sharedMoreLabel: string = '';
  @State private sharedStatusText: string = '';
  @State private availableHeightVp: number = 0;
  @State private availableWidthVp: number = 0;

  aboutToAppear(): void {
    try {
      const storage = this.getUIContext().getSharedLocalStorage();
      if (!storage) {
        return;
      }
      this.sharedColorMode = this.readShared(storage, 'ohos.extra.param.key.colorMode');
      this.sharedFontColor = this.readShared(storage, 'ohos.extra.param.key.fontColor');
      this.sharedContentWidth = this.readShared(storage, 'ohos.extra.param.key.contentWidth');
      this.sharedSessionTitle = this.readShared(storage, 'sessionTitle');
      this.sharedHostSummary = this.readShared(storage, 'hostSummary');
      this.sharedSessionsJson = this.readShared(storage, 'sessionsJson');
      this.sharedTotalCount = this.readShared(storage, 'totalCount');
      this.sharedDoneCount = this.readShared(storage, 'doneCount');
      this.sharedRunningCount = this.readShared(storage, 'runningCount');
      this.sharedAttentionCount = this.readShared(storage, 'attentionCount');
      this.sharedOverflowCount = this.readShared(storage, 'overflowCount');
      this.sharedHiddenCompletedCount = this.readShared(storage, 'hiddenCompletedCount');
      this.sharedHiddenUnfinishedCount = this.readShared(storage, 'hiddenUnfinishedCount');
      this.sharedMoreLabel = this.readShared(storage, 'moreLabel');
      this.sharedStatusText = this.readShared(storage, 'statusText');
    } catch {
      // Fallback to @LocalStorageProp defaults when shared storage is unavailable
    }
  }

  private readShared(storage: LocalStorage, key: string): string {
    const val = storage.get<string>(key);
    return val && val.trim().length > 0 ? val : '';
  }

  private effectiveColorMode(): string {
    return (this.sharedColorMode || this.colorMode || '').trim().toLowerCase();
  }

  private effectiveFontColor(): string {
    return (this.sharedFontColor || this.systemFontColor || '').trim();
  }

  private effectiveSessionTitle(): string {
    return (this.sharedSessionTitle || this.sessionTitle || this.agentName || 'PodPilot').trim();
  }

  private effectiveStatusText(): string {
    return (this.sharedStatusText || this.statusText || '').trim();
  }

  private effectiveHostSummary(): string {
    return (this.sharedHostSummary || this.hostSummaryRaw || this.hostName || '').trim();
  }

  private isValidHexColor(raw: string): boolean {
    return /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(raw);
  }

  private rgbLuminance(raw: string): number {
    if (!this.isValidHexColor(raw)) {
      return -1;
    }
    const hex = raw.length === 9 ? raw.slice(3) : raw.slice(1);
    const r = Number.parseInt(hex.slice(0, 2), 16);
    const g = Number.parseInt(hex.slice(2, 4), 16);
    const b = Number.parseInt(hex.slice(4, 6), 16);
    if (isNaN(r) || isNaN(g) || isNaN(b)) {
      return -1;
    }
    return 0.299 * r + 0.587 * g + 0.114 * b;
  }

  private isDark(): boolean {
    const mode = this.effectiveColorMode();
    if (mode === 'dark' || mode === '0' || mode === 'color_mode_dark') {
      return true;
    }
    const lum = this.rgbLuminance(this.effectiveFontColor());
    if (lum >= 140) {
      return true;
    }
    return false;
  }

  private resolvedPrimaryColor(): string {
    const dark = this.isDark();
    const sysColor = this.effectiveFontColor();
    const lum = this.rgbLuminance(sysColor);
    if (lum >= 0 && ((dark && lum >= 140) || (!dark && lum <= 110))) {
      return sysColor;
    }
    return dark ? '#FFFFFFFF' : '#E6000000';
  }

  private resolvedMutedColor(): string {
    return this.isDark() ? '#B8FFFFFF' : '#8F000000';
  }

  private resolvedTrackColor(): string {
    return this.isDark() ? '#33FFFFFF' : '#1A000000';
  }

  private resolvedCardFill(phase: string): string {
    if (phase === 'approval') {
      return this.badgeBgForPhase('approval');
    }
    return this.isDark() ? '#1FFFFFFF' : '#0F000000';
  }

  private resolvedCutoutColor(): string {
    return this.isDark() ? '#FF1B2030' : '#FFF7F9FE';
  }

  private dotColorForPhase(phase: string): string {
    if (phase === 'approval') {
      return this.isDark() ? '#FFFBBF24' : '#FFEA580C';
    }
    if (phase === 'error') {
      return this.isDark() ? '#FFF87171' : '#FFE40014';
    }
    if (phase === 'completed') {
      return this.isDark() ? '#FF34D399' : '#FF147638';
    }
    return this.isDark() ? '#FF60A5FA' : '#FF225BE3';
  }

  private badgeBgForPhase(phase: string): string {
    if (phase === 'approval') {
      return this.isDark() ? '#2EEA580C' : '#16EA580C';
    }
    if (phase === 'error') {
      return this.isDark() ? '#2EDC2626' : '#16E40014';
    }
    if (phase === 'completed') {
      return this.isDark() ? '#2E059669' : '#14147638';
    }
    return this.isDark() ? '#2E2563EB' : '#14225BE3';
  }

  private badgeTextColorForPhase(phase: string): string {
    if (phase === 'approval') {
      return this.isDark() ? '#FFFCD34D' : '#FFC2410C';
    }
    if (phase === 'error') {
      return this.isDark() ? '#FFFCA5A5' : '#FFB91C1C';
    }
    if (phase === 'completed') {
      return this.isDark() ? '#FF6EE7B7' : '#FF15803D';
    }
    return this.isDark() ? '#FF93C5FD' : '#FF1D4ED8';
  }

  private hasExplicitProgress(): boolean {
    if (this.showProgress !== '1') {
      return false;
    }
    const parsed = Number.parseInt(this.progressRaw, 10);
    return !isNaN(parsed) && isFinite(parsed);
  }

  private resolvedProgress(): number {
    const parsed = Number.parseInt(this.progressRaw, 10);
    if (!isNaN(parsed) && isFinite(parsed)) {
      return Math.max(0, Math.min(100, parsed));
    }
    return 35;
  }

  private parseCount(shared: string, raw: string): number {
    const parsed = Number.parseInt((shared || raw || '0').trim(), 10);
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
  }

  private doneCount(): number {
    return this.parseCount(this.sharedDoneCount, this.doneCountRaw);
  }

  private runningCount(): number {
    return this.parseCount(this.sharedRunningCount, this.runningCountRaw);
  }

  private attentionCount(): number {
    return this.parseCount(this.sharedAttentionCount, this.attentionCountRaw);
  }

  private parsedTotalCount(): number {
    return this.parseCount(this.sharedTotalCount, this.totalCountRaw);
  }

  private parsedOverflowCount(): number {
    return this.parseCount(this.sharedOverflowCount, this.overflowCountRaw);
  }

  private parsedHiddenCompletedCount(): number {
    return this.parseCount(this.sharedHiddenCompletedCount, this.hiddenCompletedCountRaw);
  }

  private parsedHiddenUnfinishedCount(): number {
    return this.parseCount(this.sharedHiddenUnfinishedCount, this.hiddenUnfinishedCountRaw);
  }

  private effectiveMoreLabel(): string {
    return (this.sharedMoreLabel || this.moreLabelRaw || 'More').trim();
  }

  private decodedSessionRows(): LiveViewCardSessionRow[] {
    const raw = (this.sharedSessionsJson || this.sessionsJson || '').trim();
    if (!raw) {
      return [];
    }
    try {
      const decoded = JSON.parse(raw) as Object[];
      if (!Array.isArray(decoded)) {
        return [];
      }
      const rows: LiveViewCardSessionRow[] = [];
      for (let i = 0; i < decoded.length && rows.length < 3; i++) {
        const entry = decoded[i] as Record<string, Object>;
        if (!entry || typeof entry !== 'object') {
          continue;
        }
        const title = typeof entry['t'] === 'string' ? (entry['t'] as string).trim() : '';
        const status = typeof entry['s'] === 'string' ? (entry['s'] as string).trim() : '';
        const phase = typeof entry['p'] === 'string' ? (entry['p'] as string).trim() : 'running';
        const agent = typeof entry['a'] === 'string' ? (entry['a'] as string).trim() : '';
        const agentType = typeof entry['at'] === 'string' ? (entry['at'] as string).trim() : agent;
        const backend = typeof entry['b'] === 'string' ? (entry['b'] as string).trim() : '';
        const host = typeof entry['h'] === 'string' ? (entry['h'] as string).trim() : '';
        const left = typeof entry['l'] === 'string' ? (entry['l'] as string).trim() : '';
        const right = typeof entry['r'] === 'string' ? (entry['r'] as string).trim() : '';
        const statusSide = typeof entry['ss'] === 'string' ? (entry['ss'] as string).trim() : 'r';
        const detail = typeof entry['d'] === 'string' ? (entry['d'] as string).trim() : '';
        if (!title && !agent) {
          continue;
        }
        rows.push({
          t: title || agent,
          s: status || this.phaseLabel,
          p: phase,
          a: agent,
          at: agentType,
          b: backend,
          h: host,
          l: left,
          r: right,
          ss: statusSide,
          d: detail
        });
      }
      return rows;
    } catch {
      return [];
    }
  }

  private visibleRows(): LiveViewCardSessionRow[] {
    const rows = this.decodedSessionRows();
    if (rows.length > 0) {
      const maxRows = resolveLiveViewMaxRows(
        rows.length <= 1 ? 'single' : 'compactOneLine',
        this.availableHeightVp
      );
      return rows.slice(0, maxRows);
    }
    return [{
      t: this.effectiveSessionTitle(),
      s: this.phaseLabel,
      p: this.phase,
      a: this.agentName,
      at: this.agentName,
      b: '',
      h: this.hostName,
      l: this.hostName,
      r: '',
      ss: 'r',
      d: this.effectiveStatusText()
    }];
  }

  private effectiveOverflowCount(): number {
    const visibleLen = this.visibleRows().length;
    const total = this.parsedTotalCount();
    if (total > 0) {
      return Math.max(0, total - visibleLen);
    }
    return Math.max(0, this.decodedSessionRows().length + this.parsedOverflowCount() - visibleLen);
  }

  private fallbackSymbolForBackend(backend: string): Resource {
    const b = backend.trim().toLowerCase();
    if (b === 'herdr' || b === 'tmux' || b === 'ssh' || b === 'rex') {
      return $r('sys.symbol.code_square');
    }
    return $r('sys.symbol.AI_square_stack_fill');
  }

  private showDetailLines(): boolean {
    const rows = this.visibleRows();
    if (rows.length <= 1) {
      return true;
    }
    return this.availableHeightVp <= 0 || this.availableHeightVp >= 96;
  }

  @Builder
  private statusPill(label: string, phase: string) {
    Text(label)
      .fontSize(9.5)
      .fontWeight(FontWeight.Medium)
      .maxFontScale(1.1)
      .fontColor(this.badgeTextColorForPhase(phase))
      .backgroundColor(this.badgeBgForPhase(phase))
      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
      .borderRadius(999)
      .maxLines(1)
      .flexShrink(0)
  }

  @Builder
  private statusRingBadge(phase: string, badgeSize: number) {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        if (phase === 'approval' || phase === 'error') {
          Text('!')
            .fontSize(Math.max(7, badgeSize - 5))
            .fontWeight(FontWeight.Bolder)
            .fontColor(Color.White)
            .lineHeight(badgeSize - 2)
            .textAlign(TextAlign.Center)
        }
      }
      .width(phase === 'approval' || phase === 'error' ? badgeSize - 2 : badgeSize - 4)
      .height(phase === 'approval' || phase === 'error' ? badgeSize - 2 : badgeSize - 4)
      .borderRadius(999)
      .backgroundColor(this.dotColorForPhase(phase))
    }
    .width(badgeSize)
    .height(badgeSize)
    .borderRadius(999)
    .backgroundColor(this.resolvedCutoutColor())
  }

  @Builder
  private liveAvatar(phase: string, agentType: string, backend: string, size: number) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (phase === 'running') {
          Progress({ value: 28, total: 100, type: ProgressType.Ring })
            .width(size + 5)
            .height(size + 5)
            .color(this.dotColorForPhase('running'))
            .backgroundColor(this.resolvedTrackColor())
            .style({ strokeWidth: 2, enableScanEffect: false })
        } else {
          Row()
            .width(size + 5)
            .height(size + 5)
            .borderRadius(999)
            .border({ width: 1.2, color: this.dotColorForPhase(phase) })
            .opacity(phase === 'completed' ? 0.65 : 0.8)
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
              .fontColor([this.dotColorForPhase(phase)])
          }
        }
        .width(size)
        .height(size)
        .borderRadius(999)
        .backgroundColor(this.badgeBgForPhase(phase))
      }
      .width(size + 5)
      .height(size + 5)

      if (phase !== 'running') {
        this.statusRingBadge(phase, 12)
      }
    }
    .width(size + 5)
    .height(size + 5)
    .flexShrink(0)
  }

  @Builder
  private statusRingCounter(kind: string, count: number) {
    Row({ space: 4 }) {
      if (kind === 'running') {
        Progress({ value: 30, total: 100, type: ProgressType.Ring })
          .width(15)
          .height(15)
          .color(this.dotColorForPhase('running'))
          .backgroundColor(this.resolvedTrackColor())
          .style({ strokeWidth: 2, enableScanEffect: false })
      } else if (kind === 'done') {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(14)
            .height(14)
            .borderRadius(999)
            .border({ width: 1.4, color: this.dotColorForPhase('completed') })
          Row()
            .width(6)
            .height(6)
            .borderRadius(999)
            .backgroundColor(this.dotColorForPhase('completed'))
        }
        .width(15)
        .height(15)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(14)
            .height(14)
            .borderRadius(999)
            .border({ width: 1.4, color: this.dotColorForPhase('approval') })
          Text('!')
            .fontSize(9)
            .fontWeight(FontWeight.Bolder)
            .fontColor(this.dotColorForPhase('approval'))
            .lineHeight(10)
        }
        .width(15)
        .height(15)
      }

      Text(String(count))
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .maxFontScale(1.1)
        .fontColor(count > 0 ? this.resolvedPrimaryColor() : this.resolvedMutedColor())
        .maxLines(1)
    }
    .opacity(count > 0 ? 1 : 0.45)
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }

  @Builder
  private feedLikeRow(row: LiveViewCardSessionRow, showDetail: boolean) {
    Column({ space: 3 }) {
      Row({ space: 8 }) {
        this.liveAvatar(row.p, row.at || row.a, row.b, 26)

        Column({ space: 2 }) {
          Text(row.t)
            .fontSize(12)
            .fontWeight(row.p === 'approval' ? FontWeight.Bold : FontWeight.Medium)
            .maxFontScale(1.1)
            .fontColor(this.resolvedPrimaryColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Row({ space: 6 }) {
            Row({ space: 4 }) {
              if (row.ss === 'l') {
                this.statusPill(row.s, row.p)
              }
              if (row.l.length > 0) {
                Text(row.l)
                  .fontSize(10)
                  .maxFontScale(1.05)
                  .fontColor(this.resolvedMutedColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })
              }
            }
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .alignItems(VerticalAlign.Center)

            if (row.ss === 'r' || row.r.length > 0) {
              Row({ space: 4 }) {
                if (row.r.length > 0) {
                  Text(row.r)
                    .fontSize(10)
                    .maxFontScale(1.05)
                    .fontColor(this.resolvedMutedColor())
                    .maxLines(1)
                    .flexShrink(0)
                }
                if (row.ss === 'r') {
                  this.statusPill(row.s, row.p)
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
        .constraintSize({ minWidth: 0 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (showDetail && row.d.length > 0) {
        Text(row.d)
          .fontSize(10)
          .maxFontScale(1.05)
          .fontColor(this.resolvedMutedColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .borderRadius(10)
    .backgroundColor(this.resolvedCardFill(row.p))
  }

  @Builder
  private smallCardView() {
    Row({ space: 8 }) {
      Row({ space: 10 }) {
        this.statusRingCounter('done', this.doneCount())
        this.statusRingCounter('running', this.runningCount())
        this.statusRingCounter('attention', this.attentionCount())
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)

      Blank()

      if (this.effectiveHostSummary().length > 0) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.desktop'))
            .fontSize(12)
            .fontColor([this.resolvedMutedColor()])
          Text(this.effectiveHostSummary())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .maxFontScale(1.1)
            .fontColor(this.resolvedMutedColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
            .constraintSize({ maxWidth: 130 })
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 6, right: 8, top: 4, bottom: 4 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 5 }) {
      if (resolveLiveViewVisualMode(this.availableHeightVp) === 'small') {
        this.smallCardView()
      } else {
        ForEach(
          this.visibleRows(),
          (row: LiveViewCardSessionRow) => {
            this.feedLikeRow(row, this.showDetailLines())
          },
          (row: LiveViewCardSessionRow, idx: number) =>
            `lv:${idx}:${row.t}:${row.p}:${row.l}:${row.r}:${row.ss}:${row.d}`
        )

        if (this.visibleRows().length === 1 && this.hasExplicitProgress()) {
          Row({ space: 8 }) {
            Progress({ value: this.resolvedProgress(), total: 100, type: ProgressType.Linear })
              .color(this.dotColorForPhase(this.phase))
              .backgroundColor(this.resolvedTrackColor())
              .height(4)
              .style({ strokeWidth: 4, enableSmoothEffect: true })
              .layoutWeight(1)
            Text(`${this.resolvedProgress()}%`)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .maxFontScale(1.1)
              .fontColor(this.resolvedMutedColor())
              .maxLines(1)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 4, right: 4 })
          .alignItems(VerticalAlign.Center)
        }

        if (this.effectiveOverflowCount() > 0) {
          Row({ space: 8 }) {
            Row({ space: 8 }) {
              this.statusRingCounter('done', this.parsedHiddenCompletedCount())
              this.statusRingCounter('running', this.parsedHiddenUnfinishedCount())
            }
            .alignItems(VerticalAlign.Center)

            Blank()

            Text(`+${this.effectiveOverflowCount()} ${this.effectiveMoreLabel()}`)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .maxFontScale(1.1)
              .fontColor(this.resolvedPrimaryColor())
              .maxLines(1)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 4, right: 4 })
          .alignItems(VerticalAlign.Center)
        }
      }
    }
    .width('100%')
    .padding({ top: 1, bottom: 1 })
    .alignItems(HorizontalAlign.Start)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      if (typeof newArea.height === 'number' && isFinite(newArea.height) && newArea.height > 0) {
        if (Math.abs(this.availableHeightVp - newArea.height) >= 1) {
          this.availableHeightVp = newArea.height;
        }
      }
      if (typeof newArea.width === 'number' && isFinite(newArea.width) && newArea.width > 0) {
        if (Math.abs(this.availableWidthVp - newArea.width) >= 1) {
          this.availableWidthVp = newArea.width;
        }
      }
    })
  }
}
