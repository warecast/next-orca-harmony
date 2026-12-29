import {
  LiveViewCardDensity,
  resolveLiveViewCardDensity,
  resolveLiveViewMaxRows
} from '../liveview/live-view-card-layout';

interface LiveViewCardSessionRow {
  t: string;
  s: string;
  p: string;
  a: string;
  h: string;
}

const LEAD_COL_VP: number = 14;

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
  @LocalStorageProp('statusText') private statusText: string = '';
  @LocalStorageProp('showProgress') private showProgress: string = '0';
  @LocalStorageProp('progress') private progressRaw: string = '';
  @LocalStorageProp('accentColor') private accentColor: string = '#FF225BE3';
  @LocalStorageProp('sessionsJson') private sessionsJson: string = '';
  @LocalStorageProp('totalCount') private totalCountRaw: string = '0';
  @LocalStorageProp('overflowCount') private overflowCountRaw: string = '0';
  @LocalStorageProp('hiddenCompletedCount') private hiddenCompletedCountRaw: string = '0';
  @LocalStorageProp('hiddenUnfinishedCount') private hiddenUnfinishedCountRaw: string = '0';
  @LocalStorageProp('moreLabel') private moreLabelRaw: string = 'More';

  @State private sharedColorMode: string = '';
  @State private sharedFontColor: string = '';
  @State private sharedContentWidth: string = '';
  @State private sharedSessionTitle: string = '';
  @State private sharedSessionsJson: string = '';
  @State private sharedTotalCount: string = '';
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
      const modeVal = storage.get<string>('ohos.extra.param.key.colorMode');
      if (modeVal && modeVal.trim().length > 0) {
        this.sharedColorMode = modeVal;
      }
      const fontVal = storage.get<string>('ohos.extra.param.key.fontColor');
      if (fontVal && fontVal.trim().length > 0) {
        this.sharedFontColor = fontVal;
      }
      const widthVal = storage.get<string>('ohos.extra.param.key.contentWidth');
      if (widthVal && widthVal.trim().length > 0) {
        this.sharedContentWidth = widthVal;
      }
      const titleVal = storage.get<string>('sessionTitle');
      if (titleVal && titleVal.trim().length > 0) {
        this.sharedSessionTitle = titleVal;
      }
      const sessionsVal = storage.get<string>('sessionsJson');
      if (sessionsVal && sessionsVal.trim().length > 0) {
        this.sharedSessionsJson = sessionsVal;
      }
      const totalVal = storage.get<string>('totalCount');
      if (totalVal && totalVal.trim().length > 0) {
        this.sharedTotalCount = totalVal;
      }
      const overflowVal = storage.get<string>('overflowCount');
      if (overflowVal && overflowVal.trim().length > 0) {
        this.sharedOverflowCount = overflowVal;
      }
      const hiddenCompletedVal = storage.get<string>('hiddenCompletedCount');
      if (hiddenCompletedVal && hiddenCompletedVal.trim().length > 0) {
        this.sharedHiddenCompletedCount = hiddenCompletedVal;
      }
      const hiddenUnfinishedVal = storage.get<string>('hiddenUnfinishedCount');
      if (hiddenUnfinishedVal && hiddenUnfinishedVal.trim().length > 0) {
        this.sharedHiddenUnfinishedCount = hiddenUnfinishedVal;
      }
      const moreVal = storage.get<string>('moreLabel');
      if (moreVal && moreVal.trim().length > 0) {
        this.sharedMoreLabel = moreVal;
      }
      const statusVal = storage.get<string>('statusText');
      if (statusVal && statusVal.trim().length > 0) {
        this.sharedStatusText = statusVal;
      }
    } catch {
      // Fallback to @LocalStorageProp defaults when shared storage is unavailable
    }
  }

  private effectiveColorMode(): string {
    const shared = (this.sharedColorMode || '').trim();
    if (shared.length > 0) {
      return shared.toLowerCase();
    }
    return (this.colorMode || '').trim().toLowerCase();
  }

  private effectiveFontColor(): string {
    const shared = (this.sharedFontColor || '').trim();
    if (shared.length > 0) {
      return shared;
    }
    return (this.systemFontColor || '').trim();
  }

  private effectiveContentWidth(): string {
    const shared = (this.sharedContentWidth || '').trim();
    if (shared.length > 0) {
      return shared;
    }
    return (this.contentWidthRaw || '').trim();
  }

  private effectiveSessionTitle(): string {
    const shared = (this.sharedSessionTitle || '').trim();
    if (shared.length > 0) {
      return shared;
    }
    const local = (this.sessionTitle || '').trim();
    if (local.length > 0) {
      return local;
    }
    return (this.agentName || '').trim() || 'PodPilot';
  }

  private effectiveStatusText(): string {
    const shared = (this.sharedStatusText || '').trim();
    if (shared.length > 0) {
      return shared;
    }
    return (this.statusText || '').trim();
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
    if (lum >= 0 && lum <= 100) {
      return false;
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

  private resolvedBarColor(): string {
    if (this.phase === 'approval' || this.phase === 'error' || this.phase === 'completed' || this.phase === 'running') {
      return this.dotColorForPhase(this.phase);
    }
    const raw = (this.accentColor || '').trim();
    if (this.isValidHexColor(raw)) {
      return raw;
    }
    return this.dotColorForPhase('running');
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

  private isCompactWidth(): boolean {
    const parsed = Number.parseFloat(this.effectiveContentWidth());
    return !isNaN(parsed) && parsed > 0 && parsed < 240;
  }

  private isWideCard(): boolean {
    const parsed = Number.parseFloat(this.effectiveContentWidth());
    return !isNaN(parsed) && parsed >= 260;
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

  private rowSubtitleText(row: LiveViewCardSessionRow): string {
    const parts: string[] = [];
    if (row.s) {
      parts.push(row.s);
    }
    const who = this.rowWhoText(row);
    if (who) {
      parts.push(who);
    }
    return parts.join(' · ');
  }

  private singleDetailText(): string {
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

  private parsedOverflowCount(): number {
    const raw = (this.sharedOverflowCount || this.overflowCountRaw || '0').trim();
    const parsed = Number.parseInt(raw, 10);
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
  }

  private parsedTotalCount(): number {
    const raw = (this.sharedTotalCount || this.totalCountRaw || '0').trim();
    const parsed = Number.parseInt(raw, 10);
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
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
        if (!title && !agent) {
          continue;
        }
        rows.push({
          t: title || agent,
          s: status || this.phaseLabel,
          p: phase,
          a: agent,
          h: host
        });
      }
      return rows;
    } catch {
      return [];
    }
  }

  private parsedHiddenCompletedCount(): number {
    const raw = (this.sharedHiddenCompletedCount || this.hiddenCompletedCountRaw || '0').trim();
    const parsed = Number.parseInt(raw, 10);
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
  }

  private parsedHiddenUnfinishedCount(): number {
    const raw = (this.sharedHiddenUnfinishedCount || this.hiddenUnfinishedCountRaw || '0').trim();
    const parsed = Number.parseInt(raw, 10);
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
  }

  private effectiveMoreLabel(): string {
    const shared = (this.sharedMoreLabel || '').trim();
    if (shared.length > 0) {
      return shared;
    }
    const local = (this.moreLabelRaw || '').trim();
    return local.length > 0 ? local : 'More';
  }

  private effectiveWidthVp(): number {
    if (this.availableWidthVp > 0) {
      return this.availableWidthVp;
    }
    const parsed = Number.parseFloat(this.effectiveContentWidth());
    return !isNaN(parsed) && parsed > 0 ? parsed : 0;
  }

  private miniCardFillForPhase(phase: string): string {
    if (phase === 'approval') {
      return this.badgeBgForPhase('approval');
    }
    return this.isDark() ? '#1FFFFFFF' : '#0F000000';
  }

  private miniCardOverflowText(): string {
    const done = this.parsedHiddenCompletedCount();
    const active = this.parsedHiddenUnfinishedCount();
    const parts: string[] = [];
    if (done > 0) {
      parts.push(`+${done} ✓`);
    }
    if (active > 0) {
      parts.push(`+${active} ○`);
    }
    if (parts.length > 0) {
      return parts.join('  ');
    }
    return `+${this.effectiveOverflowCount()}`;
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
    const decodedLen = this.decodedSessionRows().length;
    const fallbackTotal = decodedLen + this.parsedOverflowCount();
    return Math.max(0, fallbackTotal - visibleLen);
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
  private phaseLeadMarker(phase: string) {
    Row() {
      Row()
        .width(6)
        .height(6)
        .borderRadius(999)
        .backgroundColor(this.dotColorForPhase(phase))
    }
    .width(LEAD_COL_VP)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }

  build() {
    // The system Live View shell renders the icon, aggregate summary title, and timer above this slot.
    // Spend the entire custom card height budget on aligned session rows with zero duplicate header.
    Column({ space: this.cardDensity() === 'compactOneLine' ? 3 : 4 }) {
      if (this.cardDensity() === 'miniCards') {
        Row({ space: 6 }) {
          ForEach(
            this.visibleRows(),
            (row: LiveViewCardSessionRow) => {
              Column({ space: 2 }) {
                Row({ space: 4 }) {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(999)
                    .backgroundColor(this.dotColorForPhase(row.p))
                    .flexShrink(0)
                  Text(row.s)
                    .fontSize(9)
                    .fontWeight(FontWeight.Medium)
                    .maxFontScale(1.1)
                    .fontColor(this.badgeTextColorForPhase(row.p))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                    .constraintSize({ minWidth: 0 })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text(row.t)
                  .fontSize(11)
                  .fontWeight(row.p === 'approval' ? FontWeight.Bold : FontWeight.Medium)
                  .maxFontScale(1.1)
                  .fontColor(this.resolvedPrimaryColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                if (this.rowWhoText(row).length > 0) {
                  Text(this.rowWhoText(row))
                    .fontSize(9)
                    .maxFontScale(1.05)
                    .fontColor(this.resolvedMutedColor())
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 7, right: 7, top: 6, bottom: 6 })
              .borderRadius(10)
              .backgroundColor(this.miniCardFillForPhase(row.p))
            },
            (row: LiveViewCardSessionRow, idx: number) => `mini:${idx}:${row.t}:${row.p}:${row.s}:${row.a}:${row.h}`
          )
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (this.effectiveOverflowCount() > 0) {
          Row({ space: 6 }) {
            Text(this.miniCardOverflowText())
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .maxFontScale(1.1)
              .fontColor(this.resolvedMutedColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Text(this.effectiveMoreLabel())
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .maxFontScale(1.1)
              .fontColor(this.resolvedPrimaryColor())
              .maxLines(1)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 2, right: 2, top: 1 })
          .alignItems(VerticalAlign.Center)
        }
      } else if (this.cardDensity() !== 'single') {
        ForEach(
          this.visibleRows(),
          (row: LiveViewCardSessionRow, idx: number) => {
            if (this.cardDensity() === 'twoLine') {
              Row({ space: 6 }) {
                this.phaseLeadMarker(row.p)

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

                  if (this.rowWhoText(row).length > 0) {
                    Text(this.rowWhoText(row))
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
                this.phaseLeadMarker(row.p)

                Text(row.t)
                  .fontSize(12)
                  .fontWeight(row.p === 'approval' ? FontWeight.Bold : FontWeight.Medium)
                  .maxFontScale(1.15)
                  .fontColor(this.resolvedPrimaryColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })

                if (this.isWideCard() && this.rowWhoText(row).length > 0) {
                  Text(this.rowWhoText(row))
                    .fontSize(10)
                    .maxFontScale(1.1)
                    .fontColor(this.resolvedMutedColor())
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: '30%' })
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
        // Rich single-session layout: left-aligned marker + title + detail subtitle + optional progress
        Row({ space: 6 }) {
          this.phaseLeadMarker(this.phase)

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
                .maxLines(1)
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
              .color(this.resolvedBarColor())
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
          .padding({ left: LEAD_COL_VP + 10, right: 8 })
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
