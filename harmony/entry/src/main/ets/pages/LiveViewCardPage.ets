import {
  LiveViewCardDensity,
  resolveLiveViewCardDensity,
  resolveLiveViewMaxRows,
  resolveLiveViewVisualMode
} from '../liveview/live-view-card-layout';

interface LiveViewCardSessionRow {
  t: string;
  s: string;
  p: string;
  a: string;
  h: string;
  l: string;
  r: string;
  ss: string;
  d: string;
  w: string;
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
  @LocalStorageProp('hostInitial') private hostInitialRaw: string = '';
  @LocalStorageProp('overflowSummary') private overflowSummaryRaw: string = '';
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
  @State private sharedHostInitial: string = '';
  @State private sharedOverflowSummary: string = '';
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
      this.sharedHostInitial = this.readShared(storage, 'hostInitial');
      this.sharedOverflowSummary = this.readShared(storage, 'overflowSummary');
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

  private effectiveContentWidth(): string {
    return (this.sharedContentWidth || this.contentWidthRaw || '').trim();
  }

  private effectiveWidthVp(): number {
    if (this.availableWidthVp > 0) {
      return this.availableWidthVp;
    }
    const parsed = Number.parseFloat(this.effectiveContentWidth());
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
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

  private effectiveHostInitial(): string {
    const raw = (this.sharedHostInitial || this.hostInitialRaw || '').trim();
    if (raw.length > 0) {
      return raw.slice(0, 1).toUpperCase();
    }
    const summary = this.effectiveHostSummary();
    return summary.length > 0 ? summary.slice(0, 1).toUpperCase() : 'P';
  }

  private effectiveOverflowSummary(): string {
    const raw = (this.sharedOverflowSummary || this.overflowSummaryRaw || '').trim();
    if (raw.length > 0) {
      return raw;
    }
    const count = this.effectiveOverflowCount();
    return count > 0 ? `+${count}` : '';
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

  private miniCardFillForPhase(phase: string): string {
    if (phase === 'approval') {
      return this.badgeBgForPhase('approval');
    }
    return this.isDark() ? '#1FFFFFFF' : '#0F000000';
  }

  private isWideCard(): boolean {
    const w = this.effectiveWidthVp();
    return w >= 260;
  }

  private isCompactWidth(): boolean {
    const w = this.effectiveWidthVp();
    return w > 0 && w < 240;
  }

  private rowWhoText(row: LiveViewCardSessionRow): string {
    const parts: string[] = [];
    if (row.a && row.a !== row.t) {
      parts.push(row.a);
    }
    if (row.h && row.h !== row.a) {
      parts.push(row.h);
    }
    return parts.join(' · ');
  }

  private singleDetailText(): string {
    const rows = this.decodedSessionRows();
    if (rows.length > 0 && rows[0].d.length > 0) {
      return rows[0].d;
    }
    if (rows.length > 0 && rows[0].l.length > 0) {
      return rows[0].r.length > 0 ? `${rows[0].l} · ${rows[0].r}` : rows[0].l;
    }
    const parts: string[] = [];
    const title = this.effectiveSessionTitle();
    const agent = (this.agentName || '').trim();
    if (agent && agent !== title) {
      parts.push(agent);
    }
    const status = this.effectiveStatusText();
    if (status && status !== title && status !== agent && status !== this.phaseLabel) {
      parts.push(status);
    }
    const host = (this.hostName || '').trim();
    if (host && host !== agent && !this.isCompactWidth()) {
      parts.push(host);
    }
    return parts.join(' · ');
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
        const host = typeof entry['h'] === 'string' ? (entry['h'] as string).trim() : '';
        const left = typeof entry['l'] === 'string' ? (entry['l'] as string).trim() : '';
        const right = typeof entry['r'] === 'string' ? (entry['r'] as string).trim() : '';
        const statusSide = typeof entry['ss'] === 'string' ? (entry['ss'] as string).trim() : 'r';
        const detail = typeof entry['d'] === 'string' ? (entry['d'] as string).trim() : '';
        const workspace = typeof entry['w'] === 'string' ? (entry['w'] as string).trim() : '';
        if (!title && !agent) {
          continue;
        }
        rows.push({
          t: title || agent,
          s: status || this.phaseLabel,
          p: phase,
          a: agent,
          h: host,
          l: left,
          r: right,
          ss: statusSide,
          d: detail,
          w: workspace
        });
      }
      return rows;
    } catch {
      return [];
    }
  }

  private cardDensity(): LiveViewCardDensity {
    const count = Math.max(this.decodedSessionRows().length, this.parsedTotalCount());
    return resolveLiveViewCardDensity(count, this.availableHeightVp, this.effectiveWidthVp());
  }

  private visibleRows(): LiveViewCardSessionRow[] {
    const rows = this.decodedSessionRows();
    const maxRows = resolveLiveViewMaxRows(this.cardDensity(), this.availableHeightVp);
    return rows.slice(0, maxRows);
  }

  private effectiveOverflowCount(): number {
    const visibleLen = this.visibleRows().length;
    const total = this.parsedTotalCount();
    if (total > 0) {
      return Math.max(0, total - visibleLen);
    }
    return Math.max(0, this.decodedSessionRows().length + this.parsedOverflowCount() - visibleLen);
  }

  private shouldShowInlineOverflow(idx: number): boolean {
    return idx === this.visibleRows().length - 1 && this.effectiveOverflowCount() > 0;
  }

  @Builder
  private statusPill(label: string, phase: string) {
    Text(label)
      .fontSize(10)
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
  private liveStatusRing(phase: string, size: number) {
    if (phase === 'running') {
      Progress({ value: 28, total: 100, type: ProgressType.Ring })
        .width(size)
        .height(size)
        .color(this.dotColorForPhase('running'))
        .backgroundColor(this.resolvedTrackColor())
        .style({ strokeWidth: 2, enableScanEffect: false })
        .flexShrink(0)
    } else if (phase === 'completed') {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(size - 1)
          .height(size - 1)
          .borderRadius(999)
          .border({ width: 1.8, color: this.dotColorForPhase('completed') })
        Row()
          .width(Math.max(5, Math.round(size * 0.4)))
          .height(Math.max(5, Math.round(size * 0.4)))
          .borderRadius(999)
          .backgroundColor(this.dotColorForPhase('completed'))
      }
      .width(size)
      .height(size)
      .flexShrink(0)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(size - 1)
          .height(size - 1)
          .borderRadius(999)
          .border({ width: 1.8, color: this.dotColorForPhase(phase === 'error' ? 'error' : 'approval') })
        Text('!')
          .fontSize(Math.max(8, Math.round(size * 0.62)))
          .fontWeight(FontWeight.Bolder)
          .fontColor(this.dotColorForPhase(phase === 'error' ? 'error' : 'approval'))
          .lineHeight(Math.max(9, Math.round(size * 0.68)))
      }
      .width(size)
      .height(size)
      .flexShrink(0)
    }
  }

  @Builder
  private statusRingCounter(kind: string, count: number) {
    Row({ space: 4 }) {
      this.liveStatusRing(kind === 'done' ? 'completed' : (kind === 'running' ? 'running' : 'approval'), 15)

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
    Column({ space: this.cardDensity() === 'compactOneLine' ? 3 : 4 }) {
      if (resolveLiveViewVisualMode(this.availableHeightVp) === 'small') {
        this.smallCardView()
      } else if (this.cardDensity() === 'miniCards') {
        Row({ space: 10 }) {
          ForEach(
            this.visibleRows().slice(0, 2),
            (row: LiveViewCardSessionRow, idx: number) => {
              if (idx > 0) {
                Divider()
                  .vertical(true)
                  .height(50)
                  .strokeWidth(0.5)
                  .color(this.isDark() ? '#26FFFFFF' : '#18000000')
              }
              Column({ space: 3 }) {
                Row({ space: 5 }) {
                  this.liveStatusRing(row.p, 13)
                  Text(row.s)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .maxFontScale(1.05)
                    .fontColor(this.badgeTextColorForPhase(row.p))
                    .maxLines(1)
                    .flexShrink(0)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text(row.w || row.t)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .maxFontScale(1.1)
                  .fontColor(this.resolvedPrimaryColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Text(row.d || row.l || (row.w ? row.t : this.rowWhoText(row)))
                  .fontSize(10.5)
                  .maxFontScale(1.05)
                  .fontColor(this.resolvedMutedColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 2, right: 2, top: 2, bottom: 2 })
              .borderRadius(8)
              .backgroundColor(row.p === 'approval' ? this.miniCardFillForPhase(row.p) : Color.Transparent)
            },
            (row: LiveViewCardSessionRow, idx: number) => `mini:${idx}:${row.t}:${row.p}:${row.s}:${row.w}:${row.l}`
          )
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.effectiveHostSummary().length > 0 || this.effectiveOverflowCount() > 0) {
          Row({ space: 6 }) {
            if (this.effectiveHostSummary().length > 0) {
              Row({ space: 6 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Text(this.effectiveHostInitial())
                    .fontSize(10)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.resolvedPrimaryColor())
                }
                .width(18)
                .height(18)
                .borderRadius(4)
                .backgroundColor(this.isDark() ? '#28FFFFFF' : '#1A000000')

                Text(this.effectiveHostSummary())
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .maxFontScale(1.1)
                  .fontColor(this.resolvedPrimaryColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
              }
              .alignItems(VerticalAlign.Center)
              .flexShrink(1)
            }

            Blank()

            if (this.effectiveOverflowSummary().length > 0) {
              Text(this.effectiveOverflowSummary())
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .maxFontScale(1.1)
                .fontColor(this.resolvedMutedColor())
                .maxLines(1)
                .flexShrink(0)
            }
          }
          .width('100%')
          .padding({ left: 2, right: 2, top: 4 })
          .alignItems(VerticalAlign.Center)
        }
      } else if (this.cardDensity() !== 'single') {
        ForEach(
          this.visibleRows(),
          (row: LiveViewCardSessionRow, idx: number) => {
            if (this.cardDensity() === 'twoLine') {
              Row({ space: 6 }) {
                this.liveStatusRing(row.p, 15)

                Column({ space: 1 }) {
                  Row({ space: 6 }) {
                    Text(row.t)
                      .fontSize(12)
                      .fontWeight(row.p === 'approval' ? FontWeight.Bold : FontWeight.Medium)
                      .maxFontScale(1.15)
                      .fontColor(this.resolvedPrimaryColor())
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .constraintSize({ minWidth: 0 })

                    this.statusPill(row.s, row.p)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (row.d || row.l || this.rowWhoText(row)) {
                    Text(row.d
                      ? (this.rowWhoText(row) ? `${this.rowWhoText(row)} · ${row.d}` : row.d)
                      : (row.r ? `${row.l || this.rowWhoText(row)} · ${row.r}` : (row.l || this.rowWhoText(row))))
                      .fontSize(10)
                      .maxFontScale(1.1)
                      .fontColor(this.resolvedMutedColor())
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                .constraintSize({ minWidth: 0 })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .backgroundColor(row.p === 'approval' ? this.badgeBgForPhase('approval') : Color.Transparent)
              .borderRadius(row.p === 'approval' ? 8 : 0)
              .padding(row.p === 'approval' ? { left: 4, right: 8, top: 3, bottom: 3 } : { left: 4, right: 8, top: 1, bottom: 1 })
            } else {
              Row({ space: 6 }) {
                this.liveStatusRing(row.p, 14)

                Text(row.t)
                  .fontSize(12)
                  .fontWeight(row.p === 'approval' ? FontWeight.Bold : FontWeight.Medium)
                  .maxFontScale(1.15)
                  .fontColor(this.resolvedPrimaryColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })

                if (this.isWideCard() && (row.d || row.l || this.rowWhoText(row))) {
                  Text(row.d || row.l || this.rowWhoText(row))
                    .fontSize(10)
                    .maxFontScale(1.1)
                    .fontColor(this.resolvedMutedColor())
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: '34%' })
                    .flexShrink(1)
                }

                this.statusPill(row.s, row.p)

                if (this.shouldShowInlineOverflow(idx)) {
                  Text(`+${this.effectiveOverflowCount()}`)
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .maxFontScale(1.1)
                    .fontColor(this.resolvedMutedColor())
                    .backgroundColor(this.resolvedTrackColor())
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .borderRadius(999)
                    .maxLines(1)
                    .flexShrink(0)
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .backgroundColor(row.p === 'approval' ? this.badgeBgForPhase('approval') : Color.Transparent)
              .borderRadius(row.p === 'approval' ? 8 : 0)
              .padding(row.p === 'approval' ? { left: 4, right: 8, top: 2, bottom: 2 } : { left: 4, right: 8, top: 1, bottom: 1 })
            }
          },
          (row: LiveViewCardSessionRow, idx: number) =>
            `${idx}:${this.cardDensity()}:${row.t}:${row.p}:${row.s}:${row.a}:${row.h}:${this.shouldShowInlineOverflow(idx) ? this.effectiveOverflowCount() : 0}`
        )
      } else {
        Row({ space: 6 }) {
          this.liveStatusRing(this.phase, 16)

          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text(this.effectiveSessionTitle())
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .maxFontScale(1.15)
                .fontColor(this.resolvedPrimaryColor())
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })

              this.statusPill(this.phaseLabel, this.phase)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.singleDetailText().length > 0) {
              Text(this.singleDetailText())
                .fontSize(11)
                .maxFontScale(1.1)
                .fontColor(this.resolvedMutedColor())
                .maxLines(this.hasExplicitProgress() ? 1 : 2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ minWidth: 0 })
        }
        .width('100%')
        .padding({ left: 4, right: 8 })
        .alignItems(VerticalAlign.Center)

        if (this.hasExplicitProgress()) {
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
          .padding({ left: 26, right: 8 })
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
