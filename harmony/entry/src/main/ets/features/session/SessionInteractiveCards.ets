import { LengthMetrics } from '@kit.ArkUI';
import {
  buildPairedServerAskOptions,
  PairedServerAskDecision,
  PairedServerAskEntry,
  pairedServerAskEntryKey,
  PairedServerAskOption,
  shouldHideCollapseFooterForAsk
} from '../../backends/orca/services/host-paired-server-asks-service';
import { I18nParams, t, tDynamic } from '../../i18n/harmony-i18n';
import {
  ApprovalCard,
  ApprovalChoice,
  QuestionAnswer,
  QuestionCard,
  QuestionField,
  QuestionOption
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import {
  pruneQuestionDraftState,
  questionCardInstanceKey,
  questionFieldDraftKey
} from './question-draft-state';
import { CARD_APPEAR_TRANSITION } from '../../ui/AppMotion';
import { AppPrimaryButton, AppStatusPill, AppTextField } from '../../ui/AppPrimitives';
import {
  contentMaxWidth,
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

interface TwoButtonApprovalSplit {
  allow: ApprovalChoice;
  deny: ApprovalChoice;
  moreOptions: ApprovalChoice[];
}

function normalizeApprovalSendId(send: string): string {
  const trimmed = send.trim();
  const colonIdx = trimmed.lastIndexOf(':');
  return colonIdx >= 0 ? trimmed.slice(colonIdx + 1) : trimmed;
}

function isDenyChoice(choice: ApprovalChoice): boolean {
  const id = normalizeApprovalSendId(choice.send).toLowerCase();
  return id === 'deny' || id === 'decline' || id === 'reject_once' || id === 'reject';
}

function splitTwoButtonApproval(card: ApprovalCard): TwoButtonApprovalSplit | null {
  if (card.options.length < 2 || card.options.length > 4) {
    return null;
  }
  let allow: ApprovalChoice | null = null;
  let deny: ApprovalChoice | null = null;
  const moreOptions: ApprovalChoice[] = [];
  for (let i = 0; i < card.options.length; i++) {
    const opt = card.options[i];
    const id = normalizeApprovalSendId(opt.send).toLowerCase();
    if (!allow && (id === 'allow' || id === 'accept' || id === 'allow_once')) {
      allow = opt;
    } else if (!deny && (id === 'deny' || id === 'decline' || id === 'reject_once')) {
      deny = opt;
    } else if (
      id === 'allowforsession' ||
      id === 'acceptforsession' ||
      id === 'allow_always' ||
      id === 'cancel'
    ) {
      moreOptions.push(opt);
    } else {
      return null;
    }
  }
  if (!allow || !deny) {
    return null;
  }
  return {
    allow: allow,
    deny: deny,
    moreOptions: moreOptions
  };
}

@ComponentV2
export struct InlineApprovalCardsView {
  @Param cards: ApprovalCard[] = [];
  @Param sending: boolean = false;
  @Param chatFence: number = -1;
  @Param breakpoint: BreakpointType = 'sm';
  @Param language: string = 'en';

  @Event onAnswer: (card: ApprovalCard, choice: ApprovalChoice) => void = () => {};

  @Local private expandedDetailKeys: string[] = [];

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh');
  }

  private cardKey(card: ApprovalCard): string {
    return `${card.dispatch ?? ''}:${card.itemId}:${card.revision}`;
  }

  private isDetailLong(detail: string): boolean {
    if (detail.length > 140) {
      return true;
    }
    let lines = 1;
    for (let i = 0; i < detail.length; i++) {
      if (detail.charCodeAt(i) === 10) {
        lines++;
        if (lines > 4) {
          return true;
        }
      }
    }
    return false;
  }

  private isDetailExpanded(card: ApprovalCard): boolean {
    return this.expandedDetailKeys.includes(this.cardKey(card));
  }

  private toggleDetailExpanded(card: ApprovalCard): void {
    const key = this.cardKey(card);
    systemKits.haptics.impact('selection');
    if (this.expandedDetailKeys.includes(key)) {
      this.expandedDetailKeys = this.expandedDetailKeys.filter((k: string) => k !== key);
    } else {
      this.expandedDetailKeys = this.expandedDetailKeys.concat(key);
    }
  }

  @Builder
  private overflowActionsMenu(card: ApprovalCard, choices: ApprovalChoice[]) {
    Menu() {
      ForEach(choices, (choice: ApprovalChoice) => {
        MenuItem({ content: choice.label })
          .enabled(!this.sending && (!!card.dispatch || this.chatFence >= 0))
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onAnswer(card, choice);
          })
      }, (choice: ApprovalChoice) => choice.send + ':' + choice.label)
    }
  }

  @Builder
  private approvalCardView(card: ApprovalCard, split: TwoButtonApprovalSplit | null) {
    Column({ space: AppSpacing.SM }) {
      // Flush title row aligned with card edges; overflow menu holds secondary choices
      Row({ space: AppSpacing.SM }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_shield_fill'))
          .fontSize(AppIconSize.MD)
          .fontColor([$r('app.color.orca_question')])
        Text(card.title)
          .layoutWeight(1)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .lineHeight($r('app.float.orca_rowtitle_line'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (split !== null && split.moreOptions.length > 0) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_muted')])
          }
          .width(32)
          .height(32)
          .responseRegion({ x: -6, y: -6, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
          .backgroundColor(Color.Transparent)
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .bindMenu(this.overflowActionsMenu(card, split.moreOptions))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 24 })
      .alignItems(VerticalAlign.Center)

      if (card.detail) {
        Column({ space: AppSpacing.XS }) {
          Scroll() {
            Text(card.detail)
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontSize($r('app.float.orca_codedense_size'))
              .lineHeight($r('app.float.orca_codedense_line'))
              .fontColor($r('app.color.orca_answer_card_text_secondary'))
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: this.isDetailExpanded(card) ? 320 : 108 })
          .width('100%')
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

          if (this.isDetailLong(card.detail)) {
            Row() {
              Text(
                this.isDetailExpanded(card)
                  ? (this.isZh() ? '收起' : 'Show less')
                  : (this.isZh() ? '查看完整命令' : 'Show full')
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor(appAccent.accent)
                .padding({ top: 2, bottom: 2 })
                .responseRegion({ x: -8, y: -12, width: '120%', height: AppTouch.ICON_BUTTON })
                .onClick(() => this.toggleDetailExpanded(card))
              Blank()
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .backgroundColor($r('app.color.orca_answer_card_inset'))
        .borderRadius(AppRadius.CONTROL)
      }

      if (split !== null) {
        Row({ space: AppSpacing.SM }) {
          Button(split.deny.label, { type: ButtonType.Capsule })
            .layoutWeight(1)
            .constraintSize({ minHeight: 44 })
            .fontSize($r('app.float.orca_buttoncompact_size'))
            .fontWeight(FontWeight.Medium)
            .backgroundColor($r('app.color.orca_answer_card_row'))
            .fontColor($r('app.color.orca_answer_card_destructive_text'))
            .enabled(!this.sending && (!!card.dispatch || this.chatFence >= 0))
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(0.84) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onAnswer(card, split.deny);
            })

          Button(split.allow.label, { type: ButtonType.Capsule })
            .layoutWeight(1)
            .constraintSize({ minHeight: 44 })
            .fontSize($r('app.float.orca_buttoncompact_size'))
            .fontWeight(FontWeight.Bold)
            .backgroundColor(appAccent.primaryBg)
            .fontColor($r('app.color.orca_button_primary_fg'))
            .enabled(!this.sending && (!!card.dispatch || this.chatFence >= 0))
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(0.84) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onAnswer(card, split.allow);
            })
        }
        .width('100%')
        .margin({ top: AppSpacing.XXS })
      } else {
        Column({ space: AppSpacing.SM }) {
          ForEach(card.options, (choice: ApprovalChoice, idx: number) => {
            Button(choice.label, { type: ButtonType.Capsule })
              .width('100%')
              .constraintSize({ minHeight: 44 })
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .fontWeight(!isDenyChoice(choice) && idx === 0 ? FontWeight.Bold : FontWeight.Medium)
              .backgroundColor(
                !isDenyChoice(choice) && idx === 0
                  ? appAccent.primaryBg
                  : $r('app.color.orca_answer_card_row')
              )
              .fontColor(
                isDenyChoice(choice)
                  ? $r('app.color.orca_answer_card_destructive_text')
                  : (idx === 0 ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_foreground'))
              )
              .enabled(!this.sending && (!!card.dispatch || this.chatFence >= 0))
              .stateEffect(false)
              .stateStyles({
                normal: { .opacity(1) },
                pressed: { .opacity(0.84) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.onAnswer(card, choice);
              })
          }, (choice: ApprovalChoice) => choice.send + choice.label)
        }
        .width('100%')
        .margin({ top: AppSpacing.XXS })
      }
    }
    .width('100%')
    .padding(AppSpacing.LG)
    .backgroundColor($r('app.color.orca_answer_card_surface'))
    .border({ width: 1, color: $r('app.color.orca_answer_card_border') })
    .borderRadius(AppRadius.CARD)
    .shadow(AppShadow.FLOATING)
    .alignItems(HorizontalAlign.Start)
    .transition(CARD_APPEAR_TRANSITION)
  }

  build() {
    Scroll() {
      Column({ space: AppSpacing.SM }) {
        ForEach(this.cards, (card: ApprovalCard) => {
          this.approvalCardView(card, splitTwoButtonApproval(card))
        }, (card: ApprovalCard) => `${card.dispatch ?? ''}:${card.itemId}:${card.revision}`)
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XSM, bottom: AppSpacing.XSM })
    }
    .align(Alignment.Top)
    .constraintSize({ maxHeight: '60%' })
    .width('100%')
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }
}

@ComponentV2
export struct InlineQuestionCardsView {
  @Param questions: QuestionCard[] = [];
  @Param sending: boolean = false;
  @Param chatFence: number = -1;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onSubmitAnswers: (card: QuestionCard, answers: QuestionAnswer[]) => Promise<void> = async () => {};

  @Local private questionSelections: Record<string, string[]> = {};
  @Local private questionCustomInputs: Record<string, string> = {};
  @Local private skippedFieldKeys: string[] = [];
  @Local private submittingCardKey: string = '';

  @Monitor('questions')
  private onQuestionsChanged(): void {
    const pruned = pruneQuestionDraftState(
      this.questions,
      this.questionSelections,
      this.questionCustomInputs,
      this.skippedFieldKeys
    );
    if (pruned.changed) {
      this.questionSelections = pruned.selections;
      this.questionCustomInputs = pruned.customInputs;
      this.skippedFieldKeys = pruned.skippedKeys;
    }
  }

  private questionFieldKey(card: QuestionCard, fieldId: string): string {
    return questionFieldDraftKey(card.itemId, card.revision, fieldId);
  }

  private isFieldSkipped(card: QuestionCard, fieldId: string): boolean {
    return this.skippedFieldKeys.includes(this.questionFieldKey(card, fieldId));
  }

  private setFieldSkipped(card: QuestionCard, fieldId: string, skipped: boolean): void {
    systemKits.haptics.impact('selection');
    const key = this.questionFieldKey(card, fieldId);
    if (skipped) {
      if (!this.skippedFieldKeys.includes(key)) {
        this.skippedFieldKeys = this.skippedFieldKeys.concat(key);
      }
      const nextSelections: Record<string, string[]> = {};
      for (const k of Object.keys(this.questionSelections)) {
        if (k !== key) {
          nextSelections[k] = this.questionSelections[k];
        }
      }
      this.questionSelections = nextSelections;
      const nextInputs: Record<string, string> = {};
      for (const k of Object.keys(this.questionCustomInputs)) {
        if (k !== key) {
          nextInputs[k] = this.questionCustomInputs[k];
        }
      }
      this.questionCustomInputs = nextInputs;
    } else {
      this.skippedFieldKeys = this.skippedFieldKeys.filter((item: string) => item !== key);
    }
  }

  private isQuestionOptionSelected(card: QuestionCard, fieldId: string, optionId: string): boolean {
    const key = this.questionFieldKey(card, fieldId);
    const selected = this.questionSelections[key];
    return Array.isArray(selected) && selected.includes(optionId);
  }

  private toggleQuestionOption(card: QuestionCard, field: QuestionField, option: QuestionOption): void {
    systemKits.haptics.impact('selection');
    const key = this.questionFieldKey(card, field.id);
    const current = this.questionSelections[key] ?? [];
    let nextList: string[];
    if (field.multiSelect) {
      if (current.includes(option.id)) {
        nextList = current.filter((id: string) => id !== option.id);
      } else {
        nextList = current.concat(option.id);
      }
    } else {
      nextList = current.includes(option.id) ? [] : [option.id];
    }
    const nextMap: Record<string, string[]> = {};
    for (const k of Object.keys(this.questionSelections)) {
      if (k !== key) {
        nextMap[k] = this.questionSelections[k];
      }
    }
    nextMap[key] = nextList;
    this.questionSelections = nextMap;
    if (nextList.length > 0 && this.skippedFieldKeys.includes(key)) {
      this.skippedFieldKeys = this.skippedFieldKeys.filter((item: string) => item !== key);
    }
  }

  private updateQuestionCustomInput(card: QuestionCard, fieldId: string, value: string): void {
    const key = this.questionFieldKey(card, fieldId);
    const nextMap: Record<string, string> = {};
    for (const k of Object.keys(this.questionCustomInputs)) {
      if (k !== key) {
        nextMap[k] = this.questionCustomInputs[k];
      }
    }
    nextMap[key] = value;
    this.questionCustomInputs = nextMap;
    if (value.trim().length > 0 && this.skippedFieldKeys.includes(key)) {
      this.skippedFieldKeys = this.skippedFieldKeys.filter((item: string) => item !== key);
    }
  }

  private canSubmitQuestionCard(card: QuestionCard): boolean {
    const cardKey = questionCardInstanceKey(card.itemId, card.revision);
    if (this.submittingCardKey === cardKey || this.sending || this.chatFence < 0) {
      return false;
    }
    let answeredCount = 0;
    for (const field of card.questions) {
      const key = this.questionFieldKey(card, field.id);
      const selected = this.questionSelections[key] ?? [];
      const custom = (this.questionCustomInputs[key] ?? '').trim();
      const skipped = this.skippedFieldKeys.includes(key) && field.skippable;
      if (selected.length > 0 || custom.length > 0) {
        answeredCount++;
      } else if (!field.skippable && !skipped) {
        return false;
      }
    }
    return card.questions.length > 0 && answeredCount > 0;
  }

  private fieldHasDetailedOptions(field: QuestionField): boolean {
    return field.options.some((opt: QuestionOption) => opt.description.trim().length > 0);
  }

  private async submitQuestionCard(card: QuestionCard): Promise<void> {
    if (this.chatFence < 0) {
      return;
    }
    const answers: QuestionAnswer[] = [];
    for (const field of card.questions) {
      const key = this.questionFieldKey(card, field.id);
      const selected = this.questionSelections[key] ?? [];
      const custom = (this.questionCustomInputs[key] ?? '').trim();
      if (selected.length === 0 && !custom && field.skippable) {
        continue;
      }
      const ans: QuestionAnswer = {
        questionId: field.id,
        optionIds: custom.length > 0 && !field.multiSelect ? [] : selected
      };
      if (custom.length > 0) {
        ans.other = custom;
      }
      answers.push(ans);
    }
    if (answers.length === 0) {
      return;
    }
    const cardKey = questionCardInstanceKey(card.itemId, card.revision);
    this.submittingCardKey = cardKey;
    systemKits.haptics.impact('medium');
    try {
      await this.onSubmitAnswers(card, answers);
    } finally {
      if (this.submittingCardKey === cardKey) {
        this.submittingCardKey = '';
      }
    }
  }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        ForEach(this.questions, (card: QuestionCard) => {
          Column({ space: 10 }) {
            Row({ space: AppSpacing.SM }) {
              SymbolGlyph($r('sys.symbol.questionmark_circle_fill'))
                .fontSize(AppIconSize.LG)
                .fontColor([appAccent.accent])
              AppStatusPill({
                label: t('session.screen.questionBadge'),
                tone: 'accent',
                solid: true
              })
              Text(card.question || t('session.screen.questionFallbackPrompt'))
                .layoutWeight(1)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            ForEach(card.questions, (field: QuestionField) => {
              if (card.questions.length > 1 && field.skippable && this.isFieldSkipped(card, field.id)) {
                Row({ space: AppSpacing.SM }) {
                  SymbolGlyph($r('sys.symbol.minus'))
                    .fontSize(AppIconSize.SM)
                    .fontColor([$r('app.color.orca_muted')])
                  Text(`${field.header || field.question}: ${t('session.screen.skipped')}`)
                    .layoutWeight(1)
                    .fontSize($r('app.float.orca_footnote_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(t('session.screen.change'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(appAccent.accent)
                    .padding({ left: AppSpacing.XS, right: AppSpacing.XS, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
                    .responseRegion({ x: -8, y: -12, width: '130%', height: AppTouch.ICON_BUTTON })
                    .onClick(() => this.setFieldSkipped(card, field.id, false))
                }
                .width('100%')
                .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XSM, bottom: AppSpacing.XSM })
                .backgroundColor($r('app.color.orca_chat_panel'))
                .borderRadius(AppRadius.CONTROL)
                .alignItems(VerticalAlign.Center)
              } else {
                Column({ space: AppSpacing.SM }) {
                  if (card.questions.length > 1 || (field.question && field.question !== card.question)) {
                    Row({ space: AppSpacing.SM }) {
                      Text(field.question)
                        .layoutWeight(1)
                        .fontSize($r('app.float.orca_rowsubtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                      if (card.questions.length > 1 && field.skippable) {
                        Text(t('session.screen.skip'))
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_muted'))
                          .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
                          .borderRadius(AppRadius.PILL)
                          .backgroundColor($r('app.color.orca_composer_control'))
                          .responseRegion({ x: -6, y: -12, width: '120%', height: AppTouch.ICON_BUTTON })
                          .accessibilityText(t('session.screen.skipQuestion'))
                          .onClick(() => this.setFieldSkipped(card, field.id, true))
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  if (this.fieldHasDetailedOptions(field)) {
                    Column({ space: AppSpacing.SM }) {
                      ForEach(field.options, (option: QuestionOption) => {
                        Row({ space: AppSpacing.MD }) {
                          if (field.multiSelect) {
                            Stack({ alignContent: Alignment.Center }) {
                              if (this.isQuestionOptionSelected(card, field.id, option.id)) {
                                SymbolGlyph($r('sys.symbol.checkmark'))
                                  .fontSize(AppIconSize.XS)
                                  .fontColor([$r('app.color.orca_button_primary_fg')])
                              }
                            }
                            .width(20)
                            .height(20)
                            .borderRadius(AppRadius.TILE)
                            .backgroundColor(
                              this.isQuestionOptionSelected(card, field.id, option.id)
                                ? appAccent.primaryBg
                                : $r('app.color.orca_card')
                            )
                            .border({
                              width: this.isQuestionOptionSelected(card, field.id, option.id) ? 0 : 1,
                              color: $r('app.color.orca_border')
                            })
                          }

                          Column({ space: AppSpacing.XXS }) {
                            Row({ space: AppSpacing.XSM }) {
                              Text(option.label + (option.recommended ? t('session.screen.recommendedSuffix') : ''))
                                .fontSize($r('app.float.orca_buttoncompact_size'))
                                .lineHeight($r('app.float.orca_buttoncompact_line'))
                                .fontWeight(
                                  this.isQuestionOptionSelected(card, field.id, option.id)
                                    ? FontWeight.Bold
                                    : FontWeight.Medium
                                )
                                .fontColor($r('app.color.orca_foreground'))
                                .layoutWeight(1)
                            }
                            .width('100%')

                            if (option.description.trim().length > 0) {
                              Text(option.description)
                                .fontSize($r('app.float.orca_meta_size'))
                                .lineHeight($r('app.float.orca_meta_line'))
                                .fontColor($r('app.color.orca_muted'))
                                .width('100%')
                            }
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)

                          if (!field.multiSelect && this.isQuestionOptionSelected(card, field.id, option.id)) {
                            SymbolGlyph($r('sys.symbol.checkmark'))
                              .fontSize(AppIconSize.SM)
                              .fontColor([appAccent.accent])
                          }
                        }
                        .width('100%')
                        .constraintSize({ minHeight: AppTouch.ICON_BUTTON })
                        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                        .borderRadius(AppRadius.CONTROL)
                        .backgroundColor(
                          this.isQuestionOptionSelected(card, field.id, option.id)
                            ? appAccent.selectedBg
                            : $r('app.color.orca_composer_control')
                        )
                        .border({
                          width: (option.recommended || this.isQuestionOptionSelected(card, field.id, option.id)) ? 1 : 0.5,
                          color: (option.recommended || this.isQuestionOptionSelected(card, field.id, option.id))
                            ? appAccent.accent
                            : $r('app.color.orca_composer_border')
                        })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                        .onClick(() => this.toggleQuestionOption(card, field, option))
                      }, (option: QuestionOption) => `${field.id}:d:${option.id}`)
                    }
                    .width('100%')
                  } else {
                    Flex({
                      wrap: FlexWrap.Wrap,
                      space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
                    }) {
                      ForEach(field.options, (option: QuestionOption) => {
                        Button({ type: ButtonType.Capsule }) {
                          Row({ space: 5 }) {
                            if (this.isQuestionOptionSelected(card, field.id, option.id)) {
                              SymbolGlyph($r('sys.symbol.checkmark'))
                                .fontSize(AppIconSize.SM)
                                .fontColor([$r('app.color.orca_button_primary_fg')])
                            }
                            Text(option.label + (option.recommended ? t('session.screen.recommendedSuffix') : ''))
                              .fontSize($r('app.float.orca_buttoncompact_size'))
                              .fontWeight(
                                this.isQuestionOptionSelected(card, field.id, option.id)
                                  ? FontWeight.Bold
                                  : FontWeight.Medium
                              )
                              .fontColor(
                                this.isQuestionOptionSelected(card, field.id, option.id)
                                  ? $r('app.color.orca_button_primary_fg')
                                  : $r('app.color.orca_foreground')
                              )
                              .flexShrink(1)
                              .constraintSize({ minWidth: 0 })
                          }
                          .alignItems(VerticalAlign.Center)
                        }
                        .constraintSize({ minHeight: 38, maxWidth: '100%' })
                        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                        .responseRegion({ x: 0, y: -3, width: '100%', height: AppTouch.ICON_BUTTON })
                        .backgroundColor(
                          this.isQuestionOptionSelected(card, field.id, option.id)
                            ? appAccent.primaryBg
                            : $r('app.color.orca_composer_control')
                        )
                        .border({
                          width: option.recommended && !this.isQuestionOptionSelected(card, field.id, option.id) ? 1 : 0.5,
                          color: option.recommended || this.isQuestionOptionSelected(card, field.id, option.id)
                            ? appAccent.accent
                            : $r('app.color.orca_composer_border')
                        })
                        .stateEffect(false)
                        .stateStyles({
                          normal: { .opacity(1) },
                          pressed: { .opacity(0.84) }
                        })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                        .onClick(() => this.toggleQuestionOption(card, field, option))
                      }, (option: QuestionOption) => `${field.id}:${option.id}`)
                    }
                    .width('100%')
                  }

                  if (field.freeTextSupported || field.options.length === 0) {
                    AppTextField({
                      value: this.questionCustomInputs[this.questionFieldKey(card, field.id)] ?? '',
                      placeholder: field.placeholder || t('session.screen.customAnswerPlaceholder'),
                      fieldHeight: 44,
                      fieldRadius: AppRadius.SURFACE,
                      onChange: (val: string) => this.updateQuestionCustomInput(card, field.id, val)
                    })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }, (field: QuestionField) => this.questionFieldKey(card, field.id))

            AppPrimaryButton({
              label: this.submittingCardKey === questionCardInstanceKey(card.itemId, card.revision)
                ? t('session.screen.submitting')
                : t('session.screen.submitAnswer'),
              buttonHeight: 44,
              isEnabled: this.canSubmitQuestionCard(card),
              loading: this.submittingCardKey === questionCardInstanceKey(card.itemId, card.revision),
              onTap: () => {
                void this.submitQuestionCard(card);
              }
            })
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.orca_answer_card_surface'))
          .border({ width: 1, color: $r('app.color.orca_answer_card_border') })
          .borderRadius(AppRadius.CARD)
          .shadow(AppShadow.FLOATING)
          .alignItems(HorizontalAlign.Start)
          .transition(CARD_APPEAR_TRANSITION)
        }, (card: QuestionCard) => questionCardInstanceKey(card.itemId, card.revision))
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XSM, bottom: AppSpacing.XSM })
    }
    .align(Alignment.Top)
    .constraintSize({ maxHeight: '60%' })
    .width('100%')
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }
}

@ComponentV2
export struct InlinePairedServerAsksView {
  @Param entries: PairedServerAskEntry[] = [];
  @Param decidingKey: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param language: string = 'en';

  @Event onDecide: (entry: PairedServerAskEntry, decision: PairedServerAskDecision) => void = () => {};

  @Local private collapsedKeys: string[] = [];

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh');
  }

  private optionLabel(opt: PairedServerAskOption): string {
    if (!this.isZh()) {
      return opt.fallbackLabel;
    }
    if (opt.decision === 'once') {
      return '仅本次允许';
    }
    if (opt.decision === 'allow' || opt.decision === 'always') {
      return '始终允许';
    }
    if (opt.decision === 'not_now') {
      return '暂不处理';
    }
    if (opt.decision === 'deny') {
      return '拒绝';
    }
    return opt.fallbackLabel;
  }

  private isCollapsed(entry: PairedServerAskEntry): boolean {
    if (shouldHideCollapseFooterForAsk(entry.card)) {
      return false;
    }
    return this.collapsedKeys.includes(pairedServerAskEntryKey(entry.hostId, entry.card.messageId));
  }

  private toggleCollapse(entry: PairedServerAskEntry): void {
    const key = pairedServerAskEntryKey(entry.hostId, entry.card.messageId);
    systemKits.haptics.impact('selection');
    if (this.collapsedKeys.includes(key)) {
      this.collapsedKeys = this.collapsedKeys.filter((k: string) => k !== key);
    } else {
      this.collapsedKeys = this.collapsedKeys.concat(key);
    }
  }

  build() {
    Scroll() {
      Column({ space: AppSpacing.SM }) {
        ForEach(this.entries, (entry: PairedServerAskEntry) => {
          Column({ space: AppSpacing.SM }) {
            Row({ space: AppSpacing.SM }) {
              SymbolGlyph($r('sys.symbol.exclamationmark_shield_fill'))
                .fontSize(AppIconSize.MD)
                .fontColor([$r('app.color.orca_question')])
              Text(
                `${entry.card.botName || 'Bot'} · ${entry.card.sourceServerName || (this.isZh() ? '已配对设备' : 'Paired server')}`
              )
                .layoutWeight(1)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .lineHeight($r('app.float.orca_rowtitle_line'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (entry.card.delivered === true) {
                AppStatusPill({
                  label: this.isZh() ? '已送达' : 'Delivered',
                  tone: 'done'
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (!this.isCollapsed(entry)) {
              if (entry.card.prompt) {
                Text(entry.card.prompt)
                  .fontSize($r('app.float.orca_footnote_size'))
                  .lineHeight($r('app.float.orca_footnote_line'))
                  .fontColor($r('app.color.orca_answer_card_text_secondary'))
                  .copyOption(CopyOptions.LocalDevice)
                  .width('100%')
                  .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                  .backgroundColor($r('app.color.orca_answer_card_inset'))
                  .borderRadius(AppRadius.CONTROL)
              }

              Flex({
                wrap: FlexWrap.Wrap,
                space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) }
              }) {
                ForEach(buildPairedServerAskOptions(entry.card), (opt: PairedServerAskOption) => {
                  Button(this.optionLabel(opt), { type: ButtonType.Capsule })
                    .flexGrow(1)
                    .constraintSize({ minHeight: 40, minWidth: 96 })
                    .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                    .fontSize($r('app.float.orca_buttoncompact_size'))
                    .fontWeight(opt.tone === 'primary' ? FontWeight.Bold : FontWeight.Medium)
                    .labelStyle({ maxLines: 1, overflow: TextOverflow.Ellipsis })
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    .backgroundColor(
                      opt.tone === 'primary'
                        ? appAccent.primaryBg
                        : $r('app.color.orca_answer_card_row')
                    )
                    .fontColor(
                      opt.tone === 'primary'
                        ? $r('app.color.orca_button_primary_fg')
                        : (opt.decision === 'deny'
                          ? $r('app.color.orca_answer_card_destructive_text')
                          : (opt.tone === 'neutral' ? $r('app.color.orca_muted') : $r('app.color.orca_foreground')))
                    )
                    .enabled(
                      this.decidingKey !== pairedServerAskEntryKey(entry.hostId, entry.card.messageId)
                    )
                    .stateEffect(false)
                    .stateStyles({
                      normal: { .opacity(1) },
                      pressed: { .opacity(0.84) }
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onClick(() => {
                      systemKits.haptics.impact('light');
                      this.onDecide(entry, opt.decision);
                    })
                }, (opt: PairedServerAskOption) => `${entry.hostId}:${entry.card.messageId}:${opt.decision}`)
              }
              .width('100%')
              .margin({ top: AppSpacing.XXS })
            }

            if (!shouldHideCollapseFooterForAsk(entry.card)) {
              Row() {
                Text(
                  this.isCollapsed(entry)
                    ? (this.isZh() ? '展开请求' : 'Show request')
                    : (this.isZh() ? '暂不处理' : 'Not now')
                )
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .padding({ top: 2, bottom: 2 })
                  .onClick(() => this.toggleCollapse(entry))
                Blank()
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.orca_answer_card_surface'))
          .border({ width: 1, color: $r('app.color.orca_answer_card_border') })
          .borderRadius(AppRadius.CARD)
          .shadow(AppShadow.FLOATING)
          .alignItems(HorizontalAlign.Start)
          .transition(CARD_APPEAR_TRANSITION)
        }, (entry: PairedServerAskEntry) => `${pairedServerAskEntryKey(entry.hostId, entry.card.messageId)}:${entry.card.delivered === true ? 'd' : 'p'}`)
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XSM, bottom: AppSpacing.XSM })
    }
    .align(Alignment.Top)
    .constraintSize({ maxHeight: '60%' })
    .width('100%')
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }
}

export type UsageLimitWindowKind = '' | 'session' | 'weekly' | 'weeklyModel' | 'credits';

@ComponentV2
export struct UsageLimitStatusCard {
  @Param message: string = '';
  @Param limitWindow: UsageLimitWindowKind = '';
  @Param resetTimeLabel: string = '';
  @Param resetPassed: boolean = false;
  @Param limitedAccount: string = '';
  @Param autoContinueEnabled: boolean = false;
  @Param canToggleAutoContinue: boolean = false;
  @Param autoContinuePending: boolean = false;
  @Param autoContinueError: string = '';
  @Param canResume: boolean = false;
  @Param resuming: boolean = false;
  @Param canSwitchAccount: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onToggleAutoContinue: (enabled: boolean) => void = () => {};
  @Event onResume: () => void = () => {};
  @Event onSwitchAccount: () => void = () => {};

  private titleText(): string {
    if (this.limitWindow === 'session') {
      return tDynamic('session.usageLimit.titleSession', undefined, 'Session limit');
    }
    if (this.limitWindow === 'weekly') {
      return tDynamic('session.usageLimit.titleWeekly', undefined, 'Weekly limit');
    }
    if (this.limitWindow === 'weeklyModel') {
      return tDynamic('session.usageLimit.titleWeeklyModel', undefined, 'Weekly model limit');
    }
    if (this.limitWindow === 'credits') {
      return tDynamic('session.usageLimit.titleCredits', undefined, 'Extra usage limit');
    }
    return tDynamic('session.usageLimit.title', undefined, 'Usage limit');
  }

  private metaText(): string {
    if (this.resetPassed) {
      return tDynamic('session.usageLimit.metaReset', undefined, 'Reset');
    }
    if (this.resetTimeLabel.length === 0) {
      return '';
    }
    if (this.limitedAccount.length > 0) {
      const params: I18nParams = {};
      params['account'] = this.limitedAccount;
      params['time'] = this.resetTimeLabel;
      return tDynamic(
        'session.usageLimit.metaLimitedAccount',
        params,
        '{{account}} · {{time}}'
      );
    }
    const params: I18nParams = {};
    params['time'] = this.resetTimeLabel;
    return tDynamic(
      'session.usageLimit.metaResets',
      params,
      'Resets {{time}}'
    );
  }

  private headerA11yLabel(): string {
    const meta = this.metaText();
    return meta.length > 0 ? `${this.titleText()}, ${meta}` : this.titleText();
  }

  private autoContinueA11yLabel(): string {
    if (this.resetTimeLabel.length > 0 && !this.resetPassed) {
      const params: I18nParams = {};
      params['time'] = this.resetTimeLabel;
      return tDynamic(
        'session.usageLimit.autoContinueAt',
        params,
        'Auto-continue at {{time}}'
      );
    }
    return tDynamic('session.usageLimit.autoContinue', undefined, 'Auto-continue');
  }

  private showAutoContinueRow(): boolean {
    return this.canToggleAutoContinue || this.autoContinueEnabled || this.autoContinuePending || this.autoContinueError.length > 0;
  }

  private showActionRow(): boolean {
    return this.canResume || this.canSwitchAccount;
  }

  build() {
    Column() {
      Row({ space: AppSpacing.SM }) {
        SymbolGlyph($r('sys.symbol.hourglass'))
          .fontSize(AppIconSize.MD)
          .fontColor([this.resetPassed ? $r('app.color.orca_muted') : $r('app.color.orca_question')])
          .flexShrink(0)

        Text(this.titleText())
          .fontSize($r('app.float.orca_rowtitle_size'))
          .lineHeight($r('app.float.orca_rowtitle_line'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .flexShrink(0)

        if (this.metaText().length > 0) {
          Text(this.metaText())
            .layoutWeight(1)
            .textAlign(TextAlign.End)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .alignItems(VerticalAlign.Center)
      .accessibilityGroup(true)
      .accessibilityText(this.headerA11yLabel())

      if (this.message.length > 0) {
        Text(this.message)
          .width('100%')
          .fontSize($r('app.float.orca_footnote_size'))
          .lineHeight($r('app.float.orca_footnote_line'))
          .fontColor($r('app.color.orca_answer_card_text_secondary'))
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.MD })
      }

      if (this.showAutoContinueRow()) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)

        Row({ space: AppSpacing.MD }) {
          Text(tDynamic('session.usageLimit.autoContinue', undefined, 'Auto-continue'))
            .layoutWeight(1)
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.autoContinuePending) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color($r('app.color.orca_muted'))
          }

          Toggle({ type: ToggleType.Switch, isOn: this.autoContinueEnabled })
            .selectedColor(appAccent.accent)
            .enabled(this.canToggleAutoContinue && !this.autoContinuePending)
            .opacity(this.canToggleAutoContinue && !this.autoContinuePending ? 1 : AppFeedback.DISABLED_OPACITY)
            .accessibilityText(this.autoContinueA11yLabel())
            .onChange((value: boolean) => {
              if (value === this.autoContinueEnabled || !this.canToggleAutoContinue || this.autoContinuePending) {
                return;
              }
              systemKits.haptics.impact('selection');
              this.onToggleAutoContinue(value);
            })
        }
        .width('100%')
        .constraintSize({ minHeight: AppTouch.MIN_TARGET })
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XS, bottom: AppSpacing.XS })
        .alignItems(VerticalAlign.Center)

        if (this.autoContinueError.length > 0) {
          Text(this.autoContinueError)
            .width('100%')
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_destructive'))
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.MD })
        }
      }

      if (this.showActionRow()) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)

        Flex({
          wrap: FlexWrap.Wrap,
          space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) }
        }) {
          if (this.canResume) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: AppSpacing.XS }) {
                if (this.resuming) {
                  LoadingProgress()
                    .width(14)
                    .height(14)
                    .color($r('app.color.orca_button_disabled_fg'))
                } else {
                  SymbolGlyph($r('sys.symbol.play_circle'))
                    .fontSize(AppIconSize.SM)
                    .fontColor([$r('app.color.orca_button_primary_fg')])
                }
                Text(tDynamic('session.usageLimit.resume', undefined, 'Continue'))
                  .fontSize($r('app.float.orca_buttoncompact_size'))
                  .lineHeight($r('app.float.orca_buttoncompact_line'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    this.resuming
                      ? $r('app.color.orca_button_disabled_fg')
                      : $r('app.color.orca_button_primary_fg')
                  )
                  .maxLines(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .alignItems(VerticalAlign.Center)
            }
            .height(36)
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
            .backgroundColor(this.resuming ? $r('app.color.orca_button_disabled_bg') : appAccent.primaryBg)
            .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.ICON_BUTTON })
            .enabled(!this.resuming)
            .opacity(1)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.resuming) {
                return;
              }
              systemKits.haptics.impact('medium');
              this.onResume();
            })
          }

          if (this.canSwitchAccount) {
            Button(tDynamic('session.usageLimit.switchAccount', undefined, 'Switch account'), { type: ButtonType.Capsule })
              .height(36)
              .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .backgroundColor($r('app.color.orca_answer_card_row'))
              .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.ICON_BUTTON })
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .stateEffect(false)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.onSwitchAccount();
              })
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    .backgroundColor($r('app.color.orca_chat_panel'))
    .border({ width: 0.5, color: $r('app.color.orca_border') })
    .borderRadius(AppRadius.SURFACE)
    .clip(true)
    .alignItems(HorizontalAlign.Start)
    .transition(CARD_APPEAR_TRANSITION)
  }
}
