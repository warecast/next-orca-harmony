import { LengthMetrics } from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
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
import { CARD_APPEAR_TRANSITION } from '../../ui/OrcaMotion';
import { OrcaPrimaryButton, OrcaStatusPill, OrcaTextField } from '../../ui/OrcaPrimitives';
import {
  contentMaxWidth,
  OrcaIconSize,
  OrcaRadius,
  OrcaShadow,
  OrcaSpacing,
  OrcaTypography
} from '../../ui/OrcaTheme';

@ComponentV2
export struct InlineApprovalCardsView {
  @Param cards: ApprovalCard[] = [];
  @Param sending: boolean = false;
  @Param chatFence: number = -1;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onAnswer: (card: ApprovalCard, choice: ApprovalChoice) => void = () => {};

  build() {
    Scroll() {
      Column({ space: OrcaSpacing.SM }) {
        ForEach(this.cards, (card: ApprovalCard) => {
          Column({ space: 10 }) {
            Row({ space: OrcaSpacing.SM }) {
              SymbolGlyph($r('sys.symbol.exclamationmark_shield_fill'))
                .fontSize(OrcaIconSize.LG)
                .fontColor([$r('app.color.orca_question')])
              OrcaStatusPill({
                label: t('session.screen.approvalBadge'),
                tone: 'question',
                solid: true
              })
              Text(card.title)
                .layoutWeight(1)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (card.detail) {
              Scroll() {
                Text(card.detail)
                  .fontFamily(OrcaTypography.MONO_FAMILY)
                  .fontSize($r('app.float.orca_codedense_size'))
                  .lineHeight($r('app.float.orca_codedense_line'))
                  .fontColor($r('app.color.orca_answer_card_text_secondary'))
                  .copyOption(CopyOptions.LocalDevice)
              }
              .constraintSize({ maxHeight: 140 })
              .width('100%')
              .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
              .backgroundColor($r('app.color.orca_answer_card_inset'))
              .borderRadius(OrcaRadius.CONTROL)
            }

            Column({ space: OrcaSpacing.XSM }) {
              ForEach(card.options, (choice: ApprovalChoice, idx: number) => {
                Button(choice.label, { type: ButtonType.Normal })
                  .width('100%')
                  .constraintSize({ minHeight: 42 })
                  .borderRadius(OrcaRadius.CONTROL)
                  .fontSize($r('app.float.orca_buttoncompact_size'))
                  .fontWeight(choice.send !== 'deny' && idx === 0 ? FontWeight.Bold : FontWeight.Medium)
                  .backgroundColor(
                    choice.send !== 'deny' && idx === 0
                      ? $r('app.color.orca_primary')
                      : $r('app.color.orca_answer_card_row')
                  )
                  .fontColor(
                    choice.send === 'deny'
                      ? $r('app.color.orca_answer_card_destructive_text')
                      : (idx === 0 ? $r('app.color.orca_primary_foreground') : $r('app.color.orca_foreground'))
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
            .margin({ top: OrcaSpacing.XS })
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.orca_answer_card_surface'))
          .border({ width: 1, color: $r('app.color.orca_answer_card_border') })
          .borderRadius(OrcaRadius.CARD)
          .shadow(OrcaShadow.FLOATING)
          .alignItems(HorizontalAlign.Start)
          .transition(CARD_APPEAR_TRANSITION)
        }, (card: ApprovalCard) => `${card.dispatch ?? ''}:${card.itemId}:${card.revision}`)
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.XSM, bottom: OrcaSpacing.XSM })
    }
    .align(Alignment.Top)
    .constraintSize({ maxHeight: '60%' })
    .width('100%')
    .edgeEffect(EdgeEffect.Spring)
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
  @Local private questionStateTick: number = 0;
  @Local private submittingQuestionId: string = '';

  private questionFieldKey(cardItemId: string, fieldId: string): string {
    return `${cardItemId}:${fieldId}`;
  }

  private isFieldSkipped(cardItemId: string, fieldId: string): boolean {
    return this.skippedFieldKeys.includes(this.questionFieldKey(cardItemId, fieldId));
  }

  private setFieldSkipped(cardItemId: string, fieldId: string, skipped: boolean): void {
    systemKits.haptics.impact('selection');
    const key = this.questionFieldKey(cardItemId, fieldId);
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
    this.questionStateTick++;
  }

  private isQuestionOptionSelected(cardItemId: string, fieldId: string, optionId: string): boolean {
    const key = this.questionFieldKey(cardItemId, fieldId);
    const selected = this.questionSelections[key];
    return Array.isArray(selected) && selected.includes(optionId);
  }

  private toggleQuestionOption(card: QuestionCard, field: QuestionField, option: QuestionOption): void {
    systemKits.haptics.impact('selection');
    const key = this.questionFieldKey(card.itemId, field.id);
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
    this.questionStateTick++;
  }

  private updateQuestionCustomInput(cardItemId: string, fieldId: string, value: string): void {
    const key = this.questionFieldKey(cardItemId, fieldId);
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
    this.questionStateTick++;
  }

  private canSubmitQuestionCard(card: QuestionCard): boolean {
    if (this.submittingQuestionId === card.itemId || this.sending || this.chatFence < 0) {
      return false;
    }
    let answeredCount = 0;
    for (const field of card.questions) {
      const key = this.questionFieldKey(card.itemId, field.id);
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

  private async submitQuestionCard(card: QuestionCard): Promise<void> {
    if (this.chatFence < 0) {
      return;
    }
    const answers: QuestionAnswer[] = [];
    for (const field of card.questions) {
      const key = this.questionFieldKey(card.itemId, field.id);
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
    this.submittingQuestionId = card.itemId;
    systemKits.haptics.impact('medium');
    try {
      await this.onSubmitAnswers(card, answers);
    } finally {
      this.submittingQuestionId = '';
    }
  }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        ForEach(this.questions, (card: QuestionCard) => {
          Column({ space: 10 }) {
            Row({ space: OrcaSpacing.SM }) {
              SymbolGlyph($r('sys.symbol.questionmark_circle_fill'))
                .fontSize(OrcaIconSize.LG)
                .fontColor([$r('app.color.orca_blue')])
              OrcaStatusPill({
                label: t('session.screen.questionBadge'),
                tone: 'accent',
                solid: true
              })
              if (this.questionStateTick >= 0) {
                Text(card.question || t('session.screen.questionFallbackPrompt'))
                  .layoutWeight(1)
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            ForEach(card.questions, (field: QuestionField) => {
              if (card.questions.length > 1 && field.skippable && this.isFieldSkipped(card.itemId, field.id)) {
                Row({ space: OrcaSpacing.SM }) {
                  SymbolGlyph($r('sys.symbol.minus'))
                    .fontSize(OrcaIconSize.SM)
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
                    .fontColor($r('app.color.orca_blue'))
                    .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS, top: OrcaSpacing.XXS, bottom: OrcaSpacing.XXS })
                    .onClick(() => this.setFieldSkipped(card.itemId, field.id, false))
                }
                .width('100%')
                .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: OrcaSpacing.XSM, bottom: OrcaSpacing.XSM })
                .backgroundColor($r('app.color.orca_chat_panel'))
                .borderRadius(OrcaRadius.CONTROL)
                .alignItems(VerticalAlign.Center)
              } else {
                Column({ space: OrcaSpacing.SM }) {
                  if (card.questions.length > 1 || (field.question && field.question !== card.question)) {
                    Row({ space: OrcaSpacing.SM }) {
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
                          .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: OrcaSpacing.XXS, bottom: OrcaSpacing.XXS })
                          .borderRadius(OrcaRadius.PILL)
                          .backgroundColor($r('app.color.orca_composer_control'))
                          .accessibilityText(t('session.screen.skipQuestion'))
                          .onClick(() => this.setFieldSkipped(card.itemId, field.id, true))
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  Flex({
                    wrap: FlexWrap.Wrap,
                    space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
                  }) {
                    ForEach(field.options, (option: QuestionOption) => {
                      Button({ type: ButtonType.Capsule }) {
                        Row({ space: 5 }) {
                          if (this.isQuestionOptionSelected(card.itemId, field.id, option.id)) {
                            SymbolGlyph($r('sys.symbol.checkmark'))
                              .fontSize(OrcaIconSize.SM)
                              .fontColor([$r('app.color.orca_button_primary_fg')])
                          }
                          Text(option.label + (option.recommended ? t('session.screen.recommendedSuffix') : ''))
                            .fontSize($r('app.float.orca_buttoncompact_size'))
                            .fontWeight(
                              this.isQuestionOptionSelected(card.itemId, field.id, option.id)
                                ? FontWeight.Bold
                                : FontWeight.Medium
                            )
                            .fontColor(
                              this.isQuestionOptionSelected(card.itemId, field.id, option.id)
                                ? $r('app.color.orca_button_primary_fg')
                                : $r('app.color.orca_foreground')
                            )
                        }
                        .alignItems(VerticalAlign.Center)
                      }
                      .height(38)
                      .padding({ left: 14, right: 14 })
                      .backgroundColor(
                        this.isQuestionOptionSelected(card.itemId, field.id, option.id)
                          ? $r('app.color.orca_button_primary_bg')
                          : $r('app.color.orca_composer_control')
                      )
                      .border({
                        width: option.recommended && !this.isQuestionOptionSelected(card.itemId, field.id, option.id) ? 1 : 0.5,
                        color: option.recommended || this.isQuestionOptionSelected(card.itemId, field.id, option.id)
                          ? $r('app.color.orca_blue')
                          : $r('app.color.orca_composer_border')
                      })
                      .stateEffect(false)
                      .stateStyles({
                        normal: { .opacity(1) },
                        pressed: { .opacity(0.84) }
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => this.toggleQuestionOption(card, field, option))
                    }, (option: QuestionOption) => `${field.id}:${option.id}:${this.questionStateTick}`)
                  }
                  .width('100%')

                  if (field.freeTextSupported || field.options.length === 0) {
                    OrcaTextField({
                      value: this.questionCustomInputs[this.questionFieldKey(card.itemId, field.id)] ?? '',
                      placeholder: field.placeholder || t('session.screen.customAnswerPlaceholder'),
                      fieldHeight: 44,
                      fieldRadius: OrcaRadius.SURFACE,
                      onChange: (val: string) => this.updateQuestionCustomInput(card.itemId, field.id, val)
                    })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }, (field: QuestionField) => `${card.itemId}:${field.id}:${this.questionStateTick}`)

            OrcaPrimaryButton({
              label: this.submittingQuestionId === card.itemId
                ? t('session.screen.submitting')
                : t('session.screen.submitAnswer'),
              buttonHeight: 44,
              isEnabled: this.canSubmitQuestionCard(card),
              loading: this.submittingQuestionId === card.itemId,
              onTap: () => {
                void this.submitQuestionCard(card);
              }
            })
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.orca_composer_surface'))
          .border({ width: 1, color: $r('app.color.orca_floating_border') })
          .borderRadius(OrcaRadius.CARD)
          .shadow(OrcaShadow.FLOATING)
          .alignItems(HorizontalAlign.Start)
          .transition(CARD_APPEAR_TRANSITION)
        }, (card: QuestionCard) => `${card.itemId}:${card.revision}:${this.questionStateTick}`)
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.XSM, bottom: OrcaSpacing.XSM })
    }
    .align(Alignment.Top)
    .constraintSize({ maxHeight: '60%' })
    .width('100%')
    .edgeEffect(EdgeEffect.Spring)
  }
}
