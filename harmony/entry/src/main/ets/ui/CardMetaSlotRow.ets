import {
  CardMetaSlotToken,
  CardMetaSlotsConfig,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS,
  ResolvedCardMetaSlots,
  resolveCardMetaSlotTokens
} from '../application/card-meta-slots';
import { AppStatusPill } from './AppPrimitives';
import { AppActivityPill, normalizeAppLiveState } from './AppStatusIndicator';
import { AppSpacing, AppTypography } from './AppTheme';

@ComponentV2
export struct CardMetaSlotRow {
  @Param config: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Param values: CardMetaValues = {};
  @Param compact: boolean = true;

  private resolved(): ResolvedCardMetaSlots {
    return resolveCardMetaSlotTokens(this.config, this.values);
  }

  private textSummary(tokens: CardMetaSlotToken[]): string {
    const parts: string[] = [];
    for (let i = 0; i < tokens.length; i++) {
      if (tokens[i].kind === 'text' && tokens[i].text.length > 0) {
        parts.push(tokens[i].text);
      }
    }
    return parts.join(' · ');
  }

  private statusToken(tokens: CardMetaSlotToken[]): CardMetaSlotToken | null {
    for (let i = 0; i < tokens.length; i++) {
      if (tokens[i].kind === 'status' && tokens[i].text.length > 0) {
        return tokens[i];
      }
    }
    return null;
  }

  private isMonoOnly(tokens: CardMetaSlotToken[]): boolean {
    let sawText = false;
    for (let i = 0; i < tokens.length; i++) {
      const tk = tokens[i];
      if (tk.kind === 'text') {
        sawText = true;
        if (tk.field !== 'pr' && tk.field !== 'diff' && tk.field !== 'worktree') {
          return false;
        }
      }
    }
    return sawText;
  }

  @Builder
  private statusChip(token: CardMetaSlotToken) {
    if (normalizeAppLiveState(token.statusState) === 'needs_you') {
      AppStatusPill({
        label: token.text,
        tone: 'question',
        solid: token.solid
      })
    } else if (normalizeAppLiveState(token.statusState) === 'error') {
      AppStatusPill({
        label: token.text,
        tone: 'destructive',
        solid: token.solid
      })
    } else if (normalizeAppLiveState(token.statusState) === 'offline' || normalizeAppLiveState(token.statusState) === 'idle') {
      AppStatusPill({
        label: token.text,
        tone: 'muted',
        solid: false
      })
    } else {
      AppActivityPill({
        state: normalizeAppLiveState(token.statusState),
        label: token.text,
        compact: this.compact
      })
    }
  }

  @Builder
  private slotGroup(tokens: CardMetaSlotToken[], stretchText: boolean) {
    Row({ space: AppSpacing.XSM }) {
      if (this.statusToken(tokens) !== null) {
        this.statusChip(this.statusToken(tokens) as CardMetaSlotToken)
      }
      if (this.textSummary(tokens).length > 0) {
        if (stretchText) {
          Text(this.textSummary(tokens))
            .layoutWeight(1)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .fontFamily(this.isMonoOnly(tokens) ? AppTypography.MONO_FAMILY : '')
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text(this.textSummary(tokens))
            .flexShrink(0)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .fontFamily(this.isMonoOnly(tokens) ? AppTypography.MONO_FAMILY : '')
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 160 })
        }
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    if (this.resolved().left.length > 0 || this.resolved().right.length > 0) {
      Row({ space: AppSpacing.SM }) {
        if (this.resolved().left.length > 0) {
          Row() {
            this.slotGroup(this.resolved().left, true)
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
        } else {
          Blank()
        }

        if (this.resolved().right.length > 0) {
          Row() {
            this.slotGroup(this.resolved().right, false)
          }
          .flexShrink(0)
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }
}
