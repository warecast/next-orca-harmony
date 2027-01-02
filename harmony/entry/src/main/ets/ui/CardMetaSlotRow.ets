import {
  CardMetaSlotToken,
  CardMetaSlotsConfig,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS,
  ResolvedCardMetaRows,
  ResolvedCardMetaSlots,
  resolveCardMetaRows,
  resolveCardMetaSlotTokens
} from '../application/card-meta-slots';
import { AppStatusPill } from './AppPrimitives';
import { AppActivityPill, normalizeAppLiveState } from './AppStatusIndicator';
import { AppIconSize, AppSpacing, AppTypography } from './AppTheme';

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

function findStatusTextToken(tokens: CardMetaSlotToken[]): CardMetaSlotToken | null {
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].kind === 'status_text' && tokens[i].text.length > 0) {
      return tokens[i];
    }
  }
  return null;
}

function findChangesToken(tokens: CardMetaSlotToken[]): CardMetaSlotToken | null {
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].kind === 'changes' && tokens[i].text.length > 0) {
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
      if (tk.field !== 'pr' && tk.field !== 'diff' && tk.field !== 'worktree' && tk.field !== 'changes' && tk.field !== 'backend') {
        return false;
      }
    }
  }
  return sawText;
}

function statusTextColor(state: string): Resource {
  const normalized = normalizeAppLiveState(state);
  if (normalized === 'needs_you') {
    return $r('app.color.orca_question');
  }
  if (normalized === 'error') {
    return $r('app.color.orca_destructive');
  }
  if (normalized === 'completed') {
    return $r('app.color.orca_done');
  }
  if (normalized === 'working') {
    return $r('app.color.orca_working');
  }
  return $r('app.color.orca_muted');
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
    } else if (normalizeAppLiveState(this.token.statusState) === 'completed') {
      Row({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.checkmark_circle'))
          .fontSize(AppIconSize.XS)
          .fontColor([$r('app.color.orca_done')])
        Text(this.token.text)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_done'))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(VerticalAlign.Center)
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
struct CardMetaChangesChip {
  @Param token: CardMetaSlotToken = EMPTY_CARD_META_TOKEN;

  build() {
    Row({ space: 4 }) {
      if ((this.token.additions ?? 0) > 0) {
        Text(`+${this.token.additions ?? 0}`)
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_done'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      }
      if ((this.token.deletions ?? 0) > 0) {
        Text(`-${this.token.deletions ?? 0}`)
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_destructive'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      }
    }
    .flexShrink(0)
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
struct CardMetaSlotGroup {
  @Param tokens: CardMetaSlotToken[] = [];
  @Param stretchText: boolean = false;
  @Param compact: boolean = true;
  @Param primaryEmphasis: boolean = false;

  @Computed
  get activeStatus(): CardMetaSlotToken | null {
    return findStatusToken(this.tokens);
  }

  @Computed
  get activeStatusText(): CardMetaSlotToken | null {
    return findStatusTextToken(this.tokens);
  }

  @Computed
  get activeChanges(): CardMetaSlotToken | null {
    return findChangesToken(this.tokens);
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
      if (this.activeChanges !== null) {
        CardMetaChangesChip({
          token: this.activeChanges
        })
      }
      if (this.textLine.length > 0) {
        if (this.stretchText) {
          Text(this.textLine)
            .layoutWeight(1)
            .fontSize(this.primaryEmphasis ? $r('app.float.orca_rowtitle_size') : $r('app.float.orca_meta_size'))
            .lineHeight(this.primaryEmphasis ? $r('app.float.orca_rowtitle_line') : $r('app.float.orca_meta_line'))
            .fontWeight(this.primaryEmphasis ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.primaryEmphasis ? $r('app.color.orca_foreground') : $r('app.color.orca_text_tertiary'))
            .opacity(this.primaryEmphasis ? 1.0 : 0.85)
            .fontFamily(this.monoOnly ? AppTypography.MONO_FAMILY : undefined)
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text(this.textLine)
            .flexShrink(0)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .opacity(0.85)
            .fontFamily(this.monoOnly ? AppTypography.MONO_FAMILY : undefined)
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 160 })
        }
      }
      if (this.activeStatusText !== null) {
        Text(this.activeStatusText.text)
          .flexShrink(0)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor(statusTextColor(this.activeStatusText.statusState))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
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
  get resolvedExtraRow(): ResolvedCardMetaSlots {
    if (!this.config.rows) {
      return { left: [], right: [] };
    }
    return resolveCardMetaRows(this.config, this.values)[2];
  }

  @Computed
  get leftTokens(): CardMetaSlotToken[] {
    return this.resolved.left;
  }

  @Computed
  get rightTokens(): CardMetaSlotToken[] {
    return this.resolved.right;
  }

  @Computed
  get hasExtraRow(): boolean {
    return this.resolvedExtraRow.left.length > 0 || this.resolvedExtraRow.right.length > 0;
  }

  build() {
    if (this.leftTokens.length > 0 || this.rightTokens.length > 0 || this.hasExtraRow) {
      Column({ space: 2 }) {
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

        if (this.hasExtraRow) {
          CardMetaResolvedLine({
            row: this.resolvedExtraRow,
            compact: this.compact,
            primaryEmphasis: false
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }
}

@ComponentV2
struct CardMetaResolvedLine {
  @Param row: ResolvedCardMetaSlots = { left: [], right: [] };
  @Param compact: boolean = true;
  @Param primaryEmphasis: boolean = false;

  build() {
    if (this.row.left.length > 0 || this.row.right.length > 0) {
      Row({ space: AppSpacing.SM }) {
        if (this.row.left.length > 0) {
          Row() {
            CardMetaSlotGroup({
              tokens: this.row.left,
              stretchText: true,
              compact: this.compact,
              primaryEmphasis: this.primaryEmphasis
            })
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
        } else {
          Blank()
        }

        if (this.row.right.length > 0) {
          Row() {
            CardMetaSlotGroup({
              tokens: this.row.right,
              stretchText: false,
              compact: this.compact,
              primaryEmphasis: false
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

@ComponentV2
export struct CardMetaRowsBlock {
  @Param config: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Param values: CardMetaValues = {};
  @Param compact: boolean = true;
  @Param includePrimaryRow: boolean = true;

  @Computed
  get resolvedRows(): ResolvedCardMetaRows {
    return resolveCardMetaRows(this.config, this.values);
  }

  @Computed
  get hasAnyVisibleRow(): boolean {
    const r = this.resolvedRows;
    const show0 = this.includePrimaryRow && (r[0].left.length > 0 || r[0].right.length > 0);
    const show1 = r[1].left.length > 0 || r[1].right.length > 0;
    const show2 = r[2].left.length > 0 || r[2].right.length > 0;
    return show0 || show1 || show2;
  }

  build() {
    if (this.hasAnyVisibleRow) {
      Column({ space: 2 }) {
        if (this.includePrimaryRow) {
          CardMetaResolvedLine({
            row: this.resolvedRows[0],
            compact: this.compact,
            primaryEmphasis: true
          })
        }
        CardMetaResolvedLine({
          row: this.resolvedRows[1],
          compact: this.compact,
          primaryEmphasis: false
        })
        CardMetaResolvedLine({
          row: this.resolvedRows[2],
          compact: this.compact,
          primaryEmphasis: false
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }
}
