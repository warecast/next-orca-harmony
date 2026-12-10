import { I18nParams, t } from '../../i18n/harmony-i18n';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaGroupedCard, OrcaPrimaryButton, OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
import { OrcaIconSize, OrcaRadius, OrcaSpacing, safeBottomInset } from '../../ui/OrcaTheme';

@ComponentV2
export struct LeaveDraftSheet {
  @Param draftPreview: string = '';
  @Param attachmentCount: number = 0;

  @Event onKeepDraftAndLeave: () => void = () => {};
  @Event onDiscardAndLeave: () => void = () => {};
  @Event onContinueEditing: () => void = () => {};

  private pendingAttachmentsLabel(): string {
    const params: I18nParams = {};
    params['count'] = this.attachmentCount;
    return t('session.leaveDraft.pendingAttachments_one', params);
  }

  build() {
    Column({ space: OrcaSpacing.LG }) {
      Column({ space: OrcaSpacing.XSM }) {
        Text(t('session.leaveDraft.title'))
          .fontSize($r('app.float.orca_navtitle_size'))
          .lineHeight($r('app.float.orca_navtitle_line'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')

        Text(t('session.leaveDraft.subtitle'))
          .fontSize($r('app.float.orca_body_size'))
          .lineHeight($r('app.float.orca_body_line'))
          .fontColor($r('app.color.orca_muted'))
          .width('100%')
      }
      .width('100%')

      if (this.draftPreview.trim().length > 0 || this.attachmentCount > 0) {
        OrcaGroupedCard({
          cardRadius: OrcaRadius.SURFACE,
          cardColor: $r('app.color.orca_chat_panel'),
          cardPadding: OrcaSpacing.MD
        }) {
          Column({ space: OrcaSpacing.XS }) {
            if (this.draftPreview.trim().length > 0) {
              Text(this.draftPreview.trim())
                .fontSize($r('app.float.orca_rowsubtitle_size'))
                .lineHeight($r('app.float.orca_rowsubtitle_line'))
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
            if (this.attachmentCount > 0) {
              Row({ space: OrcaSpacing.XSM }) {
                SymbolGlyph($r('sys.symbol.paperclip'))
                  .fontSize(OrcaIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
                Text(this.pendingAttachmentsLabel())
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
              }
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }

      Column({ space: 10 }) {
        OrcaPrimaryButton({
          label: t('session.leaveDraft.keepDraft'),
          onTap: () => this.onKeepDraftAndLeave()
        })

        OrcaSecondaryButton({
          label: t('session.leaveDraft.discardDraft'),
          destructive: true,
          onTap: () => this.onDiscardAndLeave()
        })

        OrcaSecondaryButton({
          label: t('session.leaveDraft.continueEditing'),
          onTap: () => this.onContinueEditing()
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({
      left: OrcaSpacing.LGX,
      right: OrcaSpacing.LGX,
      top: OrcaSpacing.LG,
      bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LGX)
    })
  }
}
