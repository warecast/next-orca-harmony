import { ApprovalCard, ApprovalChoice, QuestionCard } from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { BANNER_TRANSITION } from '../../ui/OrcaMotion';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaShadow,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography
} from '../../ui/OrcaTheme';
import { appAccent } from '../../ui/AppAccentTheme';

interface QuickApprovalPair {
  allow: ApprovalChoice;
  deny: ApprovalChoice;
}

function normalizeChoiceId(send: string): string {
  const trimmed = send.trim();
  const colonIdx = trimmed.lastIndexOf(':');
  return (colonIdx >= 0 ? trimmed.slice(colonIdx + 1) : trimmed).toLowerCase();
}

function extractQuickApprovalPair(card: ApprovalCard | null): QuickApprovalPair | null {
  if (!card || card.options.length < 2 || card.options.length > 4) {
    return null;
  }
  let allow: ApprovalChoice | null = null;
  let deny: ApprovalChoice | null = null;
  for (let i = 0; i < card.options.length; i++) {
    const opt = card.options[i];
    const id = normalizeChoiceId(opt.send);
    if (!allow && (id === 'allow' || id === 'accept' || id === 'allow_once')) {
      allow = opt;
    } else if (!deny && (id === 'deny' || id === 'decline' || id === 'reject_once')) {
      deny = opt;
    }
  }
  if (!allow || !deny) {
    return null;
  }
  return { allow: allow, deny: deny };
}

@ComponentV2
export struct SessionApprovalDockBar {
  @Param approvals: ApprovalCard[] = [];
  @Param questions: QuestionCard[] = [];
  @Param pairedAskCount: number = 0;
  @Param sending: boolean = false;
  @Param chatFence: number = -1;
  @Param language: string = 'en';
  @Event onAnswerApproval: (card: ApprovalCard, choice: ApprovalChoice) => void = () => {};
  @Event onExpand: () => void = () => {};

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh');
  }

  private primaryApproval(): ApprovalCard | null {
    return this.approvals.length > 0 ? this.approvals[0] : null;
  }

  private totalPendingCount(): number {
    return this.approvals.length + this.questions.length + this.pairedAskCount;
  }

  private barTitle(): string {
    const approval = this.primaryApproval();
    if (approval && approval.title.trim().length > 0) {
      return approval.title.trim();
    }
    if (this.questions.length > 0) {
      const q = this.questions[0];
      const firstPrompt = q.questions.length > 0 ? q.questions[0].question.trim() : '';
      return firstPrompt || (this.isZh() ? '等待回答问题' : 'Question waiting');
    }
    return this.isZh() ? '有待处理确认' : 'Action needed';
  }

  private countBadge(): string {
    const count = this.totalPendingCount();
    if (count <= 1) {
      return '';
    }
    return `${count}`;
  }

  private canAnswerQuick(card: ApprovalCard): boolean {
    return !this.sending && (!!card.dispatch || this.chatFence >= 0);
  }

  build() {
    Row({ space: OrcaSpacing.SM }) {
      Row({ space: OrcaSpacing.XSM }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_shield_fill'))
          .fontSize(OrcaIconSize.MD)
          .fontColor([$r('app.color.orca_question')])
          .flexShrink(0)

        Text(this.barTitle())
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })

        if (this.countBadge().length > 0) {
          Text(this.countBadge())
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_question_text'))
            .backgroundColor($r('app.color.orca_question_tint'))
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(999)
            .maxLines(1)
            .flexShrink(0)
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        systemKits.haptics.impact('light');
        this.onExpand();
      })

      if (this.primaryApproval() !== null && extractQuickApprovalPair(this.primaryApproval()) !== null) {
        Row({ space: OrcaSpacing.XS }) {
          Button(extractQuickApprovalPair(this.primaryApproval())!.deny.label, { type: ButtonType.Capsule })
            .height(30)
            .padding({ left: 10, right: 10 })
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
            .backgroundColor($r('app.color.orca_answer_card_row'))
            .fontColor($r('app.color.orca_answer_card_destructive_text'))
            .enabled(this.canAnswerQuick(this.primaryApproval()!))
            .responseRegion({ x: -2, y: -7, width: '108%', height: OrcaTouch.ICON_BUTTON })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              const card = this.primaryApproval();
              const pair = extractQuickApprovalPair(card);
              if (card && pair) {
                systemKits.haptics.impact('light');
                this.onAnswerApproval(card, pair.deny);
              }
            })

          Button(extractQuickApprovalPair(this.primaryApproval())!.allow.label, { type: ButtonType.Capsule })
            .height(30)
            .padding({ left: 11, right: 11 })
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Bold)
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
            .backgroundColor(appAccent.primaryBg)
            .fontColor($r('app.color.orca_button_primary_fg'))
            .enabled(this.canAnswerQuick(this.primaryApproval()!))
            .responseRegion({ x: -2, y: -7, width: '108%', height: OrcaTouch.ICON_BUTTON })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              const card = this.primaryApproval();
              const pair = extractQuickApprovalPair(card);
              if (card && pair) {
                systemKits.haptics.impact('light');
                this.onAnswerApproval(card, pair.allow);
              }
            })
        }
        .flexShrink(0)
      } else {
        Button(this.isZh() ? '查看' : 'Review', { type: ButtonType.Capsule })
          .height(30)
          .padding({ left: 12, right: 12 })
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Bold)
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .backgroundColor(appAccent.primaryBg)
          .fontColor($r('app.color.orca_button_primary_fg'))
          .responseRegion({ x: -2, y: -7, width: '108%', height: OrcaTouch.ICON_BUTTON })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .flexShrink(0)
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onExpand();
          })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 44, maxHeight: 48 })
    .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.SM, top: 6, bottom: 6 })
    .backgroundColor($r('app.color.orca_composer_surface'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: 0.5, color: $r('app.color.orca_question') })
    .borderRadius(OrcaRadius.SURFACE)
    .shadow(OrcaShadow.HAIRLINE)
    .alignItems(VerticalAlign.Center)
    .transition(BANNER_TRANSITION)
  }
}
