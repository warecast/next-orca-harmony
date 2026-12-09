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
  @LocalStorageProp('statusText') private statusText: string = '';
  @LocalStorageProp('progress') private progressRaw: string = '35';
  @LocalStorageProp('accentColor') private accentColor: string = '#FF225BE3';

  private isDark(): boolean {
    return this.colorMode === 'dark';
  }

  private resolvedPrimaryColor(): string {
    const raw = (this.systemFontColor || '').trim();
    if (raw.startsWith('#') && (raw.length === 7 || raw.length === 9)) {
      return raw;
    }
    return this.isDark() ? '#E6FFFFFF' : '#E6000000';
  }

  private resolvedMutedColor(): string {
    return this.isDark() ? '#99FFFFFF' : '#99000000';
  }

  private resolvedTrackColor(): string {
    return this.isDark() ? '#26FFFFFF' : '#14000000';
  }

  private resolvedSurfaceColor(): string {
    if (this.phase === 'approval') {
      return this.isDark() ? '#26EA580C' : '#14EA580C';
    }
    return this.isDark() ? '#1AFFFFFF' : '#0A000000';
  }

  private resolvedBadgeBg(): string {
    if (this.phase === 'approval') {
      return this.isDark() ? '#3DEA580C' : '#1FEA580C';
    }
    return this.isDark() ? '#3D225BE3' : '#1A225BE3';
  }

  private resolvedAccent(): string {
    const raw = (this.accentColor || '').trim();
    if (raw.startsWith('#') && (raw.length === 7 || raw.length === 9)) {
      return raw;
    }
    return this.phase === 'approval' ? '#FFEA580C' : '#FF225BE3';
  }

  private resolvedProgress(): number {
    const parsed = Number.parseInt(this.progressRaw, 10);
    if (isNaN(parsed)) {
      return this.phase === 'approval' ? 70 : 35;
    }
    return Math.max(0, Math.min(100, parsed));
  }

  private resolvedWidth(): Length {
    const parsed = Number.parseFloat(this.contentWidthRaw);
    if (!isNaN(parsed) && parsed > 0) {
      return parsed;
    }
    return '100%';
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.phaseLabel)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedAccent())
          .backgroundColor(this.resolvedBadgeBg())
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(999)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.agentName)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedPrimaryColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.hostName) {
          Text(this.hostName)
            .fontSize(11)
            .fontColor(this.resolvedMutedColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Progress({ value: this.resolvedProgress(), total: 100, type: ProgressType.Linear })
          .color(this.resolvedAccent())
          .backgroundColor(this.resolvedTrackColor())
          .style({ strokeWidth: 5, enableSmoothEffect: true })
          .layoutWeight(1)

        Text(`${this.resolvedProgress()}%`)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedMutedColor())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.statusText) {
        Text(this.statusText)
          .fontSize(12)
          .fontColor(this.resolvedMutedColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width(this.resolvedWidth())
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(12)
    .backgroundColor(this.resolvedSurfaceColor())
    .alignItems(HorizontalAlign.Start)
  }
}
