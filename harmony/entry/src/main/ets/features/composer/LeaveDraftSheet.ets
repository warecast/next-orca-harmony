import { I18nParams, t } from '../../i18n/harmony-i18n';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppGroupedCard, AppPrimaryButton, AppSecondaryButton } from '../../ui/AppPrimitives';
import { AppIconSize, AppRadius, AppSpacing, safeBottomInset } from '../../ui/AppTheme';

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
    Column({ space: AppSpacing.LG }) {
      Column({ space: AppSpacing.XSM }) {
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
        AppGroupedCard({
          cardRadius: AppRadius.SURFACE,
          cardColor: $r('app.color.orca_chat_panel'),
          cardPadding: AppSpacing.MD
        }) {
          Column({ space: AppSpacing.XS }) {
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
              Row({ space: AppSpacing.XSM }) {
                SymbolGlyph($r('sys.symbol.paperclip'))
                  .fontSize(AppIconSize.SM)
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
        AppPrimaryButton({
          label: t('session.leaveDraft.keepDraft'),
          onTap: () => this.onKeepDraftAndLeave()
        })

        AppSecondaryButton({
          label: t('session.leaveDraft.discardDraft'),
          destructive: true,
          onTap: () => this.onDiscardAndLeave()
        })

        AppSecondaryButton({
          label: t('session.leaveDraft.continueEditing'),
          onTap: () => this.onContinueEditing()
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({
      left: AppSpacing.LGX,
      right: AppSpacing.LGX,
      top: AppSpacing.LG,
      bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
    })
  }
}
