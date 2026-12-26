const quickWidgetStorage: LocalStorage = new LocalStorage();

const QUICK_TITLE_FP: number = 13;
const QUICK_HERO_FP: number = 15;
const QUICK_BODY_FP: number = 12;
const QUICK_MICRO_FP: number = 10;

@Entry(quickWidgetStorage)
@Component
struct OrcaQuickLaunchCard {
  @LocalStorageProp('title') title: string = 'PodPilot';
  @LocalStorageProp('heroTone') heroTone: string = 'ready';
  @LocalStorageProp('onlineBadge') onlineBadge: string = '';
  @LocalStorageProp('headerBadge') headerBadge: string = '';
  @LocalStorageProp('dimension') dimension: number = 3;
  @LocalStorageProp('quickTitle') quickTitle: string = 'Quick Launch';
  @LocalStorageProp('quickPromptPlaceholder') quickPromptPlaceholder: string = 'Ask an agent…';
  @LocalStorageProp('quickNewLabel') quickNewLabel: string = 'New';
  @LocalStorageProp('quickVoiceLabel') quickVoiceLabel: string = 'Voice';
  @LocalStorageProp('quickAgentsLabel') quickAgentsLabel: string = 'Agents';
  @LocalStorageProp('quickTerminalLabel') quickTerminalLabel: string = 'Terminal';

  private isCompact(): boolean {
    return this.dimension === 2;
  }

  private openUri(targetUri: string, fallbackTab: string = 'feed'): void {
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

  @Builder
  private buildCompactQuickCard() {
    Column() {
      Row({ space: 6 }) {
        Column()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.toneDotColor(this.heroTone))

        Text(this.title)
          .fontSize(QUICK_TITLE_FP)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.onlineBadge) {
          Text(this.onlineBadge)
            .fontSize(QUICK_MICRO_FP)
            .fontColor($r('app.color.orca_text_tertiary'))
            .maxLines(1)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Blank()

      Column({ space: 2 }) {
        Text(this.quickTitle)
          .fontSize(QUICK_HERO_FP)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.headerBadge || this.quickPromptPlaceholder)
          .fontSize(QUICK_MICRO_FP)
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Blank()

      Row({ space: 6 }) {
        Row({ space: 5 }) {
          Text(this.quickNewLabel)
            .fontSize(QUICK_BODY_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.arrow_up_circle_fill'))
            .fontSize(15)
            .fontColor([$r('app.color.orca_foreground')])
        }
        .layoutWeight(1)
        .height(34)
        .padding({ left: 10, right: 8 })
        .borderRadius(17)
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openUri('orca://quick/new', 'agents');
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.mic_fill'))
            .fontSize(14)
            .fontColor([$r('app.color.orca_button_primary_fg')])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor($r('app.color.orca_blue'))
        .onClick(() => {
          this.openUri('orca://quick/voice', 'agents');
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor(Color.Transparent)
    .onClick(() => {
      this.openUri('orca://quick/new', 'agents');
    })
  }

  @Builder
  private buildWideQuickCard() {
    Column({ space: 10 }) {
      Row({ space: 7 }) {
        Column()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.toneDotColor(this.heroTone))

        Text(this.title)
          .fontSize(QUICK_TITLE_FP)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.headerBadge) {
          Text(this.headerBadge)
            .fontSize(QUICK_MICRO_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.toneBadgeFg(this.heroTone))
            .maxLines(1)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor(this.toneSurfaceBg(this.heroTone))
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Composer-like quick prompt capsule + dedicated one-tap Voice trigger
      Row({ space: 8 }) {
        Row({ space: 8 }) {
          Text(this.quickPromptPlaceholder)
            .fontSize(QUICK_BODY_FP)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.arrow_up_circle_fill'))
            .fontSize(20)
            .fontColor([$r('app.color.orca_foreground')])
        }
        .layoutWeight(1)
        .height(42)
        .padding({ left: 12, right: 10 })
        .borderRadius(14)
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openUri('orca://quick/new', 'agents');
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.mic_fill'))
            .fontSize(17)
            .fontColor([$r('app.color.orca_button_primary_fg')])
        }
        .width(42)
        .height(42)
        .borderRadius(14)
        .backgroundColor($r('app.color.orca_blue'))
        .onClick(() => {
          this.openUri('orca://quick/voice', 'agents');
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Bottom quick route strip
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus_square'))
            .fontSize(12)
            .fontColor([$r('app.color.orca_foreground')])
          Text(this.quickNewLabel)
            .fontSize(QUICK_MICRO_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .onClick(() => {
          this.openUri('orca://quick/new', 'agents');
        })

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.dot_grid_2x2'))
            .fontSize(12)
            .fontColor([$r('app.color.orca_foreground')])
          Text(this.quickAgentsLabel)
            .fontSize(QUICK_MICRO_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .onClick(() => {
          this.openUri('orca://tab/agents', 'agents');
        })

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.keyboard'))
            .fontSize(12)
            .fontColor([$r('app.color.orca_foreground')])
          Text(this.quickTerminalLabel)
            .fontSize(QUICK_MICRO_FP)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.orca_translucent_fill'))
        .onClick(() => {
          this.openUri('orca://quick/terminal', 'agents');
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor(Color.Transparent)
  }

  build() {
    if (this.isCompact()) {
      this.buildCompactQuickCard();
    } else {
      this.buildWideQuickCard();
    }
  }
}
