import { t } from '../../i18n/harmony-i18n';
import { PageHeaderBar } from '../../ui/StatusViews';

@Builder
function emptySshHostSlot(): void {}

/**
 * Shared responsive header + split-pane shell for SSH-backed host detail screens
 * (Herdr, tmux, and future modes).
 */
@ComponentV2
export struct SshHostSplitShell {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param isSplit: boolean = false;
  @Param listWidthVp: number = 340;
  @Param showHeaderTrailing: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onContainerWidthChange: (widthVp: number) => void = () => {};
  @BuilderParam headerTrailing: () => void = emptySshHostSlot;
  @BuilderParam listPane: () => void = emptySshHostSlot;
  @BuilderParam detailPane: () => void = emptySshHostSlot;

  build() {
    Column({ space: 0 }) {
      if (this.showHeaderTrailing) {
        PageHeaderBar({
          title: this.title,
          subtitle: this.subtitle,
          showBack: true,
          backA11y: t('common.back'),
          onBack: () => this.onBack(),
          trailing: () => {
            this.headerTrailing();
          }
        })
      } else {
        PageHeaderBar({
          title: this.title,
          subtitle: this.subtitle,
          showBack: true,
          backA11y: t('common.back'),
          onBack: () => this.onBack()
        })
      }

      if (this.isSplit) {
        Row({ space: 0 }) {
          Column() {
            this.listPane();
          }
          .width(this.listWidthVp)
          .height('100%')
          .border({ width: { right: 0.5 }, color: $r('app.color.orca_separator') })

          Column() {
            this.detailPane();
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor($r('app.color.orca_background'))
        }
        .layoutWeight(1)
        .width('100%')
      } else {
        Column() {
          this.listPane();
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .onAreaChange((_old: Area, area: Area) => {
      const w = Number(area.width);
      if (w > 0) {
        this.onContainerWidthChange(w);
      }
    })
  }
}
