@Entry({ useSharedStorage: true })
@Component
struct LiveViewCardPage {
  @LocalStorageProp('ohos.extra.param.key.colorMode') private colorMode: string = 'light';
  @LocalStorageProp('ohos.extra.param.key.fontColor') private systemFontColor: string = '';
  @LocalStorageProp('ohos.extra.param.key.contentWidth') private contentWidthRaw: string = '';

  @LocalStorageProp('phase') private phase: string = 'running';
  @LocalStorageProp('phaseLabel') private phaseLabel: string = 'Running';
  @LocalStorageProp('agentName') private agentName: string = 'PodPilot';
  @LocalStorageProp('hostName') private hostName: string = '';
  @LocalStorageProp('showProgress') private showProgress: string = '0';
  @LocalStorageProp('progress') private progressRaw: string = '';
  @LocalStorageProp('accentColor') private accentColor: string = '#FF225BE3';

  @State private sharedColorMode: string = '';
  @State private sharedFontColor: string = '';
  @State private sharedContentWidth: string = '';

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
    return this.isDark() ? '#CCFFFFFF' : '#99000000';
  }

  private resolvedTrackColor(): string {
    return this.isDark() ? '#33FFFFFF' : '#1F000000';
  }

  private resolvedBadgeBg(): string {
    if (this.phase === 'approval') {
      return this.isDark() ? '#52EA580C' : '#1FEA580C';
    }
    if (this.phase === 'error') {
      return this.isDark() ? '#52DC2626' : '#1FE40014';
    }
    if (this.phase === 'completed') {
      return this.isDark() ? '#4D059669' : '#1A147638';
    }
    return this.isDark() ? '#4D2563EB' : '#1A225BE3';
  }

  private resolvedDotColor(): string {
    if (this.phase === 'approval') {
      return this.isDark() ? '#FFFBBF24' : '#FFEA580C';
    }
    if (this.phase === 'error') {
      return this.isDark() ? '#FFF87171' : '#FFE40014';
    }
    if (this.phase === 'completed') {
      return this.isDark() ? '#FF34D399' : '#FF147638';
    }
    return this.isDark() ? '#FF60A5FA' : '#FF225BE3';
  }

  private resolvedBadgeTextColor(): string {
    if (this.phase === 'approval') {
      return this.isDark() ? '#FFFEF3C7' : '#FFC2410C';
    }
    if (this.phase === 'error') {
      return this.isDark() ? '#FFFEE2E2' : '#FFB91C1C';
    }
    if (this.phase === 'completed') {
      return this.isDark() ? '#FFD1FAE5' : '#FF15803D';
    }
    return this.isDark() ? '#FFDBEAFE' : '#FF1D4ED8';
  }

  private resolvedBarColor(): string {
    if (this.phase === 'approval') {
      return this.isDark() ? '#FFFBBF24' : '#FFEA580C';
    }
    if (this.phase === 'error') {
      return this.isDark() ? '#FFF87171' : '#FFE40014';
    }
    if (this.phase === 'completed') {
      return this.isDark() ? '#FF34D399' : '#FF147638';
    }
    if (this.phase === 'running') {
      return this.isDark() ? '#FF60A5FA' : '#FF225BE3';
    }
    const raw = (this.accentColor || '').trim();
    if (this.isValidHexColor(raw)) {
      return raw;
    }
    return this.isDark() ? '#FF60A5FA' : '#FF225BE3';
  }

  private stageSegmentColor(index: number): string {
    const dark = this.isDark();
    const track = this.resolvedTrackColor();
    if (this.phase === 'completed') {
      return dark ? '#FF34D399' : '#FF147638';
    }
    if (this.phase === 'approval') {
      return index <= 2 ? (dark ? '#FFFBBF24' : '#FFEA580C') : track;
    }
    if (this.phase === 'error') {
      return index === 1 ? (dark ? '#FFF87171' : '#FFE40014') : track;
    }
    // running stage bar: stage 1 active solid, stage 2 soft active pulse, stage 3 track
    if (index === 1) {
      return dark ? '#FF60A5FA' : '#FF225BE3';
    }
    if (index === 2) {
      return dark ? '#8060A5FA' : '#66225BE3';
    }
    return track;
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
    if (this.phase === 'completed') {
      return 100;
    }
    if (this.phase === 'approval') {
      return 70;
    }
    if (this.phase === 'error') {
      return 50;
    }
    return 35;
  }

  private isCompactWidth(): boolean {
    const parsed = Number.parseFloat(this.effectiveContentWidth());
    return !isNaN(parsed) && parsed > 0 && parsed < 240;
  }

  private shouldShowHostName(): boolean {
    return (this.hostName || '').trim().length > 0 && !this.isCompactWidth();
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(999)
            .backgroundColor(this.resolvedDotColor())

          Text(this.phaseLabel)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .maxFontScale(1.15)
            .fontColor(this.resolvedBadgeTextColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .backgroundColor(this.resolvedBadgeBg())
        .padding({ left: 8, right: 9, top: 3, bottom: 3 })
        .borderRadius(999)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .constraintSize({ maxWidth: '42%' })

        Text(this.agentName || 'PodPilot')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .maxFontScale(1.15)
          .fontColor(this.resolvedPrimaryColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })

        if (this.shouldShowHostName()) {
          Text(this.hostName.trim())
            .fontSize(12)
            .maxFontScale(1.15)
            .fontColor(this.resolvedMutedColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '34%' })
            .flexShrink(1)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.hasExplicitProgress()) {
        Row({ space: 8 }) {
          Progress({ value: this.resolvedProgress(), total: 100, type: ProgressType.Linear })
            .color(this.resolvedBarColor())
            .backgroundColor(this.resolvedTrackColor())
            .height(5)
            .style({ strokeWidth: 4, enableSmoothEffect: true })
            .layoutWeight(1)

          Text(`${this.resolvedProgress()}%`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .maxFontScale(1.15)
            .fontColor(this.resolvedMutedColor())
            .maxLines(1)
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 4 }) {
          Row()
            .height(4)
            .borderRadius(999)
            .backgroundColor(this.stageSegmentColor(1))
            .layoutWeight(1)

          Row()
            .height(4)
            .borderRadius(999)
            .backgroundColor(this.stageSegmentColor(2))
            .layoutWeight(1)

          Row()
            .height(4)
            .borderRadius(999)
            .backgroundColor(this.stageSegmentColor(3))
            .layoutWeight(1)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
    .alignItems(HorizontalAlign.Start)
  }
}
