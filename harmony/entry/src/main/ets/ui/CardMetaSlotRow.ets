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

const EMPTY_CARD_META_TOKEN: CardMetaSlotToken = {
  field: 'host',
  kind: 'text',
  text: '',
  statusState: '',
  solid: false
};

function summarizeSlotText(tokens: CardMetaSlotToken[]): string {
  const parts: string[] = [];
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].kind === 'text' && tokens[i].text.length > 0) {
      parts.push(tokens[i].text);
    }
  }
  return parts.join(' · ');
}

function findStatusToken(tokens: CardMetaSlotToken[]): CardMetaSlotToken | null {
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].kind === 'status' && tokens[i].text.length > 0) {
      return tokens[i];
    }
  }
  return null;
}

function isMonoOnlyTokens(tokens: CardMetaSlotToken[]): boolean {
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

@ComponentV2
struct CardMetaStatusChip {
  @Param token: CardMetaSlotToken = EMPTY_CARD_META_TOKEN;
  @Param compact: boolean = true;

  build() {
    if (normalizeAppLiveState(this.token.statusState) === 'needs_you') {
      AppStatusPill({
        label: this.token.text,
        tone: 'question',
        solid: this.token.solid
      })
    } else if (normalizeAppLiveState(this.token.statusState) === 'error') {
      AppStatusPill({
        label: this.token.text,
        tone: 'destructive',
        solid: this.token.solid
      })
    } else if (normalizeAppLiveState(this.token.statusState) === 'offline' || normalizeAppLiveState(this.token.statusState) === 'idle') {
      AppStatusPill({
        label: this.token.text,
        tone: 'muted',
        solid: false
      })
    } else {
      AppActivityPill({
        state: normalizeAppLiveState(this.token.statusState),
        label: this.token.text,
        compact: this.compact
      })
    }
  }
}

@ComponentV2
struct CardMetaSlotGroup {
  @Param tokens: CardMetaSlotToken[] = [];
  @Param stretchText: boolean = false;
  @Param compact: boolean = true;

  @Computed
  get activeStatus(): CardMetaSlotToken | null {
    return findStatusToken(this.tokens);
  }

  @Computed
  get textLine(): string {
    return summarizeSlotText(this.tokens);
  }

  @Computed
  get monoOnly(): boolean {
    return isMonoOnlyTokens(this.tokens);
  }

  build() {
    Row({ space: AppSpacing.XSM }) {
      if (this.activeStatus !== null) {
        CardMetaStatusChip({
          token: this.activeStatus,
          compact: this.compact
        })
      }
      if (this.textLine.length > 0) {
        if (this.stretchText) {
          Text(this.textLine)
            .layoutWeight(1)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .fontFamily(this.monoOnly ? AppTypography.MONO_FAMILY : undefined)
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text(this.textLine)
            .flexShrink(0)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .fontFamily(this.monoOnly ? AppTypography.MONO_FAMILY : undefined)
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 160 })
        }
      }
    }
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct CardMetaSlotRow {
  @Param config: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Param values: CardMetaValues = {};
  @Param compact: boolean = true;

  @Computed
  get resolved(): ResolvedCardMetaSlots {
    return resolveCardMetaSlotTokens(this.config, this.values);
  }

  @Computed
  get leftTokens(): CardMetaSlotToken[] {
    return this.resolved.left;
  }

  @Computed
  get rightTokens(): CardMetaSlotToken[] {
    return this.resolved.right;
  }

  build() {
    if (this.leftTokens.length > 0 || this.rightTokens.length > 0) {
      Row({ space: AppSpacing.SM }) {
        if (this.leftTokens.length > 0) {
          Row() {
            CardMetaSlotGroup({
              tokens: this.leftTokens,
              stretchText: true,
              compact: this.compact
            })
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
        } else {
          Blank()
        }

        if (this.rightTokens.length > 0) {
          Row() {
            CardMetaSlotGroup({
              tokens: this.rightTokens,
              stretchText: false,
              compact: this.compact
            })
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
