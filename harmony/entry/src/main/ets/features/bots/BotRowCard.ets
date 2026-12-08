import { I18nParams, t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaActivityPill } from '../../ui/OrcaStatusIndicator';
import { OrcaRadius, OrcaSpacing } from '../../ui/OrcaTheme';
import { BotAvatarView, StatusDot } from '../../ui/StatusViews';

const EMPTY_BOT_ROW: HomeRow = {
  title: '',
  detail: '',
  workspace: '',
  pane: ''
};

@Component
export struct BotRowCard {
  @Prop row: HomeRow = EMPTY_BOT_ROW;
  @Prop showComputerSubtitle: boolean = false;
  @Prop computerSubtitleOverride: string = '';
  @Prop first: boolean = false;
  @Prop last: boolean = false;
  @Prop embedded: boolean = false;
  @Prop dimmed: boolean = false;
  @Prop isSelected: boolean = false;
  onSelect: () => void = () => {};
  onLongPress: () => void = () => {};

  private isRowDimmed(): boolean {
    return this.dimmed || this.row.paused === true || this.row.offline === true;
  }

  private resolvedDotState(): string {
    const raw = this.row.dot || this.row.state || '';
    if (!raw || raw === 'active' || raw === 'done' || raw === 'idle' || raw === 'inactive') {
      return '';
    }
    return raw;
  }

  private computerSubtitle(): string {
    if (!this.showComputerSubtitle) {
      return '';
    }
    return this.computerSubtitleOverride || this.row.desktopName || this.row.place || '';
  }

  private previewText(): string {
    if (this.row.detail && this.row.detail.trim().length > 0) {
      return this.row.detail;
    }
    if (this.row.paused) {
      return t('bots.harmony.row.paused');
    }
    if (this.row.offline) {
      return t('bots.harmony.row.offline');
    }
    return this.row.botAgent || '';
  }

  private combinedAccessibilityText(): string {
    const parts: string[] = [];
    if (this.row.title) {
      parts.push(this.row.title);
    }
    const hostLabel = this.computerSubtitle();
    if (hostLabel) {
      parts.push(hostLabel);
    }
    if (this.row.paused) {
      parts.push(t('bots.harmony.row.paused'));
    } else if (this.row.offline) {
      parts.push(t('bots.harmony.row.offline'));
    }
    if (this.row.needsYou && this.row.needsYou > 0) {
      const p: I18nParams = {};
      p['count'] = this.row.needsYou;
      parts.push(t('bots.harmony.row.needsYouCount', p));
    }
    if (this.row.unread) {
      parts.push(t('bots.harmony.row.unread'));
    }
    const preview = this.previewText();
    if (preview) {
      parts.push(preview);
    }
    if (this.row.age) {
      parts.push(this.row.age);
    }
    return parts.join(', ');
  }

  build() {
    Row({ space: OrcaSpacing.MD }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        BotAvatarView({
          avatarUri: this.row.avatarUri ?? '',
          mascot: this.row.mascot ?? '',
          avatarColor: this.row.avatarColor ?? '',
          avatarText: this.row.avatarText ?? '',
          avatarSize: 32
        })
          .opacity(this.isRowDimmed() ? 0.55 : 1)

        if (this.resolvedDotState().length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            StatusDot({
              state: this.resolvedDotState(),
              dotSize: 8
            })
          }
          .width(14)
          .height(14)
          .borderRadius(OrcaRadius.PILL)
          .backgroundColor($r('app.color.orca_card'))
          .border({ width: 1.5, color: $r('app.color.orca_card') })
          .translate({ x: 3, y: 3 })
        }
      }
      .width(34)
      .height(34)

      Column({ space: 3 }) {
        Row({ space: OrcaSpacing.SM }) {
          Text(this.row.title)
            .layoutWeight(1)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .lineHeight($r('app.float.orca_rowtitle_line'))
            .fontWeight(this.row.unread ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.isRowDimmed() ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
            .opacity(this.isRowDimmed() ? 0.78 : 1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.row.unread && !this.isRowDimmed()) {
            Circle()
              .width(8)
              .height(8)
              .fill($r('app.color.orca_blue'))
          }

          if (this.row.paused) {
            OrcaStatusPill({
              label: t('bots.harmony.row.paused'),
              tone: 'muted'
            })
          }

          if (this.row.needsYou && this.row.needsYou > 0) {
            OrcaActivityPill({
              state: 'needs_you',
              label: String(this.row.needsYou),
              solid: true,
              compact: true
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.computerSubtitle().length > 0) {
          Text(this.computerSubtitle())
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        Row({ space: OrcaSpacing.SM }) {
          Text(this.previewText())
            .layoutWeight(1)
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontColor(
              this.row.asking && !this.isRowDimmed()
                ? $r('app.color.orca_question_text')
                : (this.row.unread && !this.isRowDimmed()
                  ? $r('app.color.orca_foreground')
                  : $r('app.color.orca_muted'))
            )
            .fontWeight(
              (this.row.asking || this.row.unread) && !this.isRowDimmed()
                ? FontWeight.Medium
                : FontWeight.Normal
            )
            .opacity(this.isRowDimmed() ? 0.7 : 1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.row.age && this.row.age.length > 0) {
            Text(this.row.age)
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_muted'))
              .opacity(this.isRowDimmed() ? 0.7 : 1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: 62 })
    .padding({ left: this.isSelected ? 13 : OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
    .backgroundColor(
      this.isSelected
        ? $r('app.color.orca_selected')
        : (this.embedded ? Color.Transparent : $r('app.color.orca_card'))
    )
    .borderWidth({
      left: this.isSelected ? 3 : 0,
      right: 0,
      top: 0,
      bottom: 0
    })
    .borderColor(this.isSelected ? $r('app.color.orca_blue') : Color.Transparent)
    .borderRadius(this.embedded ? 0 : {
      topLeft: this.first ? OrcaRadius.CARD : 0,
      topRight: this.first ? OrcaRadius.CARD : 0,
      bottomLeft: this.last ? OrcaRadius.CARD : 0,
      bottomRight: this.last ? OrcaRadius.CARD : 0
    })
    .alignItems(VerticalAlign.Center)
    .stateStyles({
      normal: {
        .backgroundColor(
          this.isSelected
            ? $r('app.color.orca_selected')
            : (this.embedded ? Color.Transparent : $r('app.color.orca_card'))
        )
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .accessibilityText(this.combinedAccessibilityText())
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onSelect();
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => {
          systemKits.haptics.impact('medium');
          this.onLongPress();
        })
    )
  }
}
