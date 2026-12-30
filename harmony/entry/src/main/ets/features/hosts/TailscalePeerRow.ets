import { isDemoModeEffective, maskDemoIp } from '../../state/demo-mode-mask';
import { TailscalePeer } from '../../tailscale/tailscale-types';
import { AppSettingsDivider } from '../../ui/AppSettingsShell';
import { AppIconSize, AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';

function createEmptyPeer(): TailscalePeer {
  return {
    id: '',
    hostName: '',
    dnsName: '',
    tailscaleIps: [],
    online: false,
    os: ''
  };
}

@ComponentV2
export struct TailscalePeerRow {
  @Param peer: TailscalePeer = createEmptyPeer();
  @Param demoMode: boolean = false;
  @Param showDivider: boolean = false;
  @Event onCopyIp: (ip: string) => void = () => {};

  private displayName(): string {
    if (isDemoModeEffective(this.demoMode)) {
      return this.peer.hostName || 'demo-host';
    }
    if (this.peer.hostName.trim().length > 0) {
      return this.peer.hostName.trim();
    }
    const dns = this.peer.dnsName.trim().replace(/\.$/, '');
    return dns || this.peer.id;
  }

  private primaryIp(): string {
    return this.peer.tailscaleIps.length > 0 ? this.peer.tailscaleIps[0] : '';
  }

  private displayIp(): string {
    const ip = this.primaryIp();
    return ip ? maskDemoIp(ip, this.demoMode) : '';
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: AppSpacing.SM }) {
        StatusDot({
          state: this.peer.online ? 'connected' : 'inactive',
          dotSize: 7
        })

        Column({ space: AppSpacing.XXS }) {
          Row({ space: AppSpacing.XSM }) {
            Text(this.displayName())
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .lineHeight($r('app.float.orca_rowsubtitle_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
              .constraintSize({ minWidth: 0 })

            if (this.peer.os.trim().length > 0) {
              Text(this.peer.os.trim())
                .fontSize($r('app.float.orca_badge_size'))
                .lineHeight($r('app.float.orca_badge_line'))
                .fontColor($r('app.color.orca_muted'))
                .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                .backgroundColor($r('app.color.orca_accent'))
                .borderRadius(AppRadius.MARK)
                .maxLines(1)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.displayIp().length > 0) {
            Text(this.displayIp())
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)

        if (this.primaryIp().length > 0 && !isDemoModeEffective(this.demoMode)) {
          SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_muted')])
        }
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        const ip = this.primaryIp();
        if (!ip || isDemoModeEffective(this.demoMode)) {
          return;
        }
        this.onCopyIp(ip);
      })

      if (this.showDivider) {
        AppSettingsDivider({ insetLeft: AppSpacing.MD, insetRight: AppSpacing.MD })
      }
    }
    .width('100%')
  }
}
