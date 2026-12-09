import {
  FileNodeEntry,
  readWorkspaceDirectory,
  readWorkspaceFilePreview
} from '../../application/workspace-tools-service';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaSkeletonCard
} from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  contentMaxWidth,
  gridLanes,
  horizontalInset,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';

@Component
export struct FilesScreen {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  @Prop hostId: string = '';
  @Prop workspaceId: string = '';
  @Prop workspaceName: string = '';
  @Prop rootPath: string = '';
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private windowBreakpoint: BreakpointType = 'sm';
  onBack: () => void = () => {};

  @State private currentDir: string = '';
  @State private entries: FileNodeEntry[] = [];
  @State private query: string = '';
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private errorText: string = '';
  @State private previewOpen: boolean = false;
  @State private previewName: string = '';
  @State private previewContent: string = '';
  @State private previewLoading: boolean = false;

  aboutToAppear(): void {
    this.currentDir = '';
    void this.loadDirectory();
  }

  private effectiveHostId(): string {
    return this.hostId || this.store.currentHost?.id || '';
  }

  private effectiveWorktreeSelector(): string {
    const hId = this.effectiveHostId();
    let raw = this.workspaceId || this.store.selectedWorkspace || '';
    if (raw.startsWith('bot:')) {
      const targetBotId = raw.slice(4);
      const bots = hId ? (this.store.hostBotsByHost.get(hId) ?? this.store.feedBots) : this.store.feedBots;
      const matched = this.store.activeBotRow?.botId === targetBotId
        ? this.store.activeBotRow
        : bots.find((b: HomeRow) => b.botId === targetBotId);
      if (matched?.workspace) {
        raw = matched.workspace;
      } else {
        raw = '';
      }
    }
    if (!raw && this.store.activeBotRow && (!hId || !this.store.activeBotRow.hostId || this.store.activeBotRow.hostId === hId)) {
      raw = this.store.activeBotRow.workspace || '';
    }
    if (!raw) {
      raw = this.store.workspaces[0]?.id || '';
    }
    if (!raw) {
      return '';
    }
    return raw.startsWith('id:') ? raw : `id:${raw}`;
  }

  private async loadDirectory(): Promise<void> {
    const hId = this.effectiveHostId();
    const selector = this.effectiveWorktreeSelector();
    if (!hId || !this.store.service) {
      return;
    }
    if (!selector) {
      this.errorText = t('files.harmony.missingWorkspace');
      this.loading = false;
      this.refreshing = false;
      return;
    }
    this.loading = true;
    this.errorText = '';
    const client = this.store.service.client(hId);
    try {
      this.entries = await readWorkspaceDirectory(client, selector, this.currentDir);
    } catch (err) {
      this.errorText = (err as Error).message;
    } finally {
      this.loading = false;
      this.refreshing = false;
    }
  }

  private visibleEntries(): FileNodeEntry[] {
    const q = this.query.trim().toLowerCase();
    if (!q) {
      return this.entries;
    }
    return this.entries.filter((e: FileNodeEntry) => e.name.toLowerCase().includes(q));
  }

  private navigateUp(): void {
    if (!this.currentDir) {
      return;
    }
    const idx = this.currentDir.lastIndexOf('/');
    this.currentDir = idx > 0 ? this.currentDir.slice(0, idx) : '';
    void this.loadDirectory();
  }

  private async openPreview(entry: FileNodeEntry): Promise<void> {
    if (entry.isDir) {
      this.currentDir = entry.path;
      this.query = '';
      void this.loadDirectory();
      return;
    }
    const hId = this.effectiveHostId();
    const selector = this.effectiveWorktreeSelector();
    if (!hId || !selector || !this.store.service) {
      return;
    }
    this.previewName = entry.name;
    this.previewContent = '';
    this.previewLoading = true;
    this.previewOpen = true;
    try {
      const text = await readWorkspaceFilePreview(this.store.service.client(hId), selector, entry.path);
      this.previewContent = text || t('files.harmony.emptyOrBinary');
    } catch (err) {
      this.previewContent = (err as Error).message;
    } finally {
      this.previewLoading = false;
    }
  }

  @Builder
  filePreviewSheet() {
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: this.previewName,
        cancelLabel: t('common.close'),
        actionLabel: this.store.kits && this.previewContent ? t('common.copy') : '',
        actionEnabled: !this.previewLoading && this.previewContent.length > 0,
        onCancel: () => {
          this.previewOpen = false;
        },
        onAction: () => {
          void this.store.kits?.pasteboard.copyText(this.previewContent);
          this.store.setBanner(t('files.harmony.copiedContent'), false);
        }
      })

      if (this.store.kits && this.previewContent && !this.previewLoading) {
        Row({ space: OrcaSpacing.SM }) {
          Blank()
          OrcaIconButton({
            symbol: $r('sys.symbol.share'),
            iconSize: OrcaIconSize.LG,
            buttonSize: 38,
            glass: true,
            a11yLabel: t('files.harmony.shareFile'),
            onTap: () => {
              void this.store.kits?.share.shareText({
                title: this.previewName,
                text: this.previewContent
              });
            }
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      }

      if (this.previewLoading) {
        Column() {
          OrcaSkeletonCard({ rowCount: 4, showAvatar: false })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      } else {
        Scroll() {
          Text(this.previewContent)
            .fontSize($r('app.float.orca_codedense_size'))
            .lineHeight($r('app.float.orca_codedense_line'))
            .fontFamily(OrcaTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')
            .copyOption(CopyOptions.LocalDevice)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
        .padding(OrcaSpacing.MD)
        .margin({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.LG)
        })
        .backgroundColor($r('app.color.orca_chat_panel'))
        .borderRadius(OrcaRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      PageHeaderBar({
        title: t('files.harmony.screenTitle'),
        subtitle: this.workspaceName || this.rootPath || '/',
        onBack: () => this.onBack()
      })

      Column({ space: OrcaSpacing.SM }) {
        Row({ space: OrcaSpacing.SM }) {
          if (this.currentDir) {
            OrcaIconButton({
              symbol: $r('sys.symbol.arrow_up'),
              iconSize: OrcaIconSize.LG,
              buttonSize: 40,
              glass: true,
              a11yLabel: t('files.harmony.parentDirectory'),
              onTap: () => this.navigateUp()
            })
          }
          Text(this.currentDir ? `/${this.currentDir}` : (this.rootPath || '/'))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontFamily(OrcaTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_text_tertiary'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: horizontalInset(this.windowBreakpoint), right: horizontalInset(this.windowBreakpoint) })

        Search({
          value: this.query,
          placeholder: t('files.harmony.filterPlaceholder')
        })
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .margin({ left: horizontalInset(this.windowBreakpoint), right: horizontalInset(this.windowBreakpoint) })
          .onChange((v: string) => {
            this.query = v;
          })

        if (this.errorText) {
          Column() {
            OrcaInlineBanner({
              message: this.errorText,
              tone: 'error'
            })
          }
          .width('100%')
          .padding({ left: horizontalInset(this.windowBreakpoint), right: horizontalInset(this.windowBreakpoint) })
        }

        Refresh({ refreshing: $$this.refreshing }) {
          if (this.loading && this.entries.length === 0) {
            Scroll() {
              Column() {
                OrcaSkeletonCard({ rowCount: 6, showAvatar: true })
              }
              .width('100%')
              .padding({
                left: horizontalInset(this.windowBreakpoint),
                right: horizontalInset(this.windowBreakpoint),
                top: OrcaSpacing.SM,
                bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.LGX)
              })
            }
            .width('100%')
            .height('100%')
          } else if (this.visibleEntries().length === 0) {
            List() {
              ListItem() {
                EmptyStateView({
                  symbolIcon: $r('sys.symbol.folder'),
                  title: t('files.harmony.emptyTitle'),
                  subtitle: t('files.harmony.emptySubtitle')
                })
              }
            }
            .width('100%')
            .height('100%')
          } else {
            List({ space: OrcaSpacing.SM }) {
              ForEach(this.visibleEntries(), (entry: FileNodeEntry) => {
                ListItem() {
                  OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                    Row({ space: OrcaSpacing.MD }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r(entry.isDir ? 'sys.symbol.folder_fill' : 'sys.symbol.doc_text'))
                          .fontSize(OrcaIconSize.LG)
                          .fontColor([entry.isDir ? $r('app.color.orca_blue') : $r('app.color.orca_muted')])
                      }
                      .width(28)
                      .height(28)
                      .borderRadius(OrcaRadius.TILE)
                      .backgroundColor(entry.isDir ? $r('app.color.orca_skill_token_bg') : $r('app.color.orca_composer_control'))

                      Text(entry.name)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(entry.isDir ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor($r('app.color.orca_foreground'))
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })

                      if (entry.isDir) {
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(OrcaIconSize.SM)
                          .fontColor([$r('app.color.orca_text_tertiary')])
                      } else if (entry.size > 0) {
                        Text(entry.size > 1024 ? `${Math.round(entry.size / 1024)} KB` : `${entry.size} B`)
                          .fontSize($r('app.float.orca_badge_size'))
                          .fontColor($r('app.color.orca_text_tertiary'))
                          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                      }
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 52 })
                    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
                    .backgroundColor($r('app.color.orca_card'))
                    .stateStyles({
                      normal: { .backgroundColor($r('app.color.orca_card')) },
                      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
                    .hoverEffect(HoverEffect.Highlight)
                    .accessibilityGroup(true)
                    .onClick(() => {
                      systemKits.haptics.impact('selection');
                      void this.openPreview(entry);
                    })
                  }
                }
              }, (entry: FileNodeEntry) => entry.path)
            }
            .lanes(gridLanes(this.windowBreakpoint), OrcaSpacing.MD)
            .cachedCount(6)
            .scrollBar(BarState.Auto)
            .chainAnimation(true)
            .fadingEdge(true)
            .width('100%')
            .height('100%')
            .edgeEffect(EdgeEffect.Spring)
            .padding({
              left: horizontalInset(this.windowBreakpoint),
              right: horizontalInset(this.windowBreakpoint),
              top: OrcaSpacing.XS,
              bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.LGX)
            })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => {
          this.refreshing = true;
          void this.loadDirectory();
        })
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.windowBreakpoint) })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
    .bindSheet(
      $$this.previewOpen,
      this.filePreviewSheet(),
      orcaSheetOptions(this.windowBreakpoint, SheetSize.LARGE)
    )
  }
}
