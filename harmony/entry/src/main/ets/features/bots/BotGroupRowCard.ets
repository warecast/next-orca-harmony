import { BotGroupRecord } from '../../backends/orca/services/bot-group-service';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AppIcons } from '../../ui/AppIcons';
import { AppStatusPill } from '../../ui/AppPrimitives';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  responsiveRowTitleLine,
  responsiveRowTitleSize,
  responsiveSecondaryLine,
  responsiveSecondarySize
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

const EMPTY_BOT_GROUP: BotGroupRecord = {
  id: '',
  name: '',
  hostId: '',
  executionHostId: '',
  revision: 0,
  folder: '',
  folderWorkspaceId: '',
  createdAt: 0,
  replyModeKind: 'mentions',
  replyModeBotId: '',
  members: [],
  remoteMembers: [],
  threads: [],
  sidebarOrder: 0
};

// Matches BotAvatarView squircle corner radius for 32vp avatar size.
const GROUP_AVATAR_SIZE = 32;
const GROUP_AVATAR_RADIUS = Math.max(10, Math.round(GROUP_AVATAR_SIZE * 0.34));

@ComponentV2
export struct BotGroupRowCard {
  @Param group: BotGroupRecord = EMPTY_BOT_GROUP;
  @Param memberCountLabel: string = '';
  @Param previewText: string = '';
  @Param memberNamesLine: string = '';
  @Param dimmed: boolean = false;
  @Param isSelected: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onSelect: () => void = () => {};
  @Local private hovered: boolean = false;

  private combinedAccessibilityText(): string {
    const parts: string[] = [];
    if (this.group.name) {
      parts.push(this.group.name);
    }
    if (this.memberCountLabel) {
      parts.push(this.memberCountLabel);
    }
    if (this.previewText) {
      parts.push(this.previewText);
    }
    if (this.memberNamesLine) {
      parts.push(this.memberNamesLine);
    }
    return parts.join(', ');
  }

  build() {
    Row({ space: AppSpacing.MD }) {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(AppIcons.CHAT)
            .fontSize(AppIconSize.MD)
            .fontColor([this.dimmed ? $r('app.color.orca_muted') : appAccent.accent])
        }
        .width(GROUP_AVATAR_SIZE)
        .height(GROUP_AVATAR_SIZE)
        .borderRadius(GROUP_AVATAR_RADIUS)
        .backgroundColor(appAccent.tokenBg)
        .border({ width: 0.5, color: appAccent.cardBorder })
        .opacity(this.dimmed ? 0.55 : 1)
      }
      .width(34)
      .height(34)
      .margin({ top: AppSpacing.XXS })

      Column({ space: 3 }) {
        Row({ space: AppSpacing.XSM }) {
          Text(this.group.name)
            .layoutWeight(1)
            .fontSize(responsiveRowTitleSize(this.breakpoint))
            .lineHeight(responsiveRowTitleLine(this.breakpoint))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.dimmed ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
            .opacity(this.dimmed ? 0.78 : 1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.memberCountLabel.length > 0) {
            AppStatusPill({
              label: this.memberCountLabel,
              tone: this.dimmed ? 'muted' : 'accent'
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: 22 })
        .alignItems(VerticalAlign.Center)

        if (this.previewText.length > 0) {
          Text(this.previewText)
            .width('100%')
            .fontSize(responsiveSecondarySize(this.breakpoint))
            .lineHeight(responsiveSecondaryLine(this.breakpoint))
            .fontColor($r('app.color.orca_muted'))
            .opacity(this.dimmed ? 0.7 : 1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (this.memberNamesLine.length > 0) {
          Row({ space: AppSpacing.XSM }) {
            PodPilotIcon({
              iconId: 'bot_ext',
              iconSize: AppIconSize.SM,
              iconColor: $r('app.color.orca_muted')
            })
              .opacity(this.dimmed ? 0.7 : 1)

            Text(this.memberNamesLine)
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor($r('app.color.orca_muted'))
              .opacity(this.dimmed ? 0.7 : 1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(AppIcons.CHEVRON_RIGHT)
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
      .width(28)
      .height(28)
      .borderRadius(AppRadius.PILL)
      .margin({ top: AppSpacing.XXS })
    }
    .width('100%')
    .constraintSize({ minHeight: this.breakpoint === 'sm' ? 56 : 62 })
    .padding({
      left: this.breakpoint === 'sm' ? AppSpacing.MD : AppSpacing.LG,
      right: this.breakpoint === 'sm' ? AppSpacing.MD : AppSpacing.LG,
      top: this.breakpoint === 'sm' ? AppSpacing.SM : 10,
      bottom: this.breakpoint === 'sm' ? AppSpacing.SM : 10
    })
    .backgroundColor(
      this.isSelected
        ? appAccent.selectedBg
        : (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
    )
    .alignItems(VerticalAlign.Top)
    .stateStyles({
      normal: {
        .backgroundColor(
          this.isSelected
            ? appAccent.selectedBg
            : (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
        )
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((isHover: boolean) => {
      this.hovered = isHover;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.combinedAccessibilityText())
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onSelect();
    })
  }
}
