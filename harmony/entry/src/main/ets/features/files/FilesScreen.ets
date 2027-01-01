import { LengthMetrics } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { abbreviateWorkspacePath } from '../../application/workspace-path-format';
import {
  classifyFilePreviewKind,
  compactDirectoryEntries,
  FileNodeEntry,
  formatByteSize,
  readWorkspaceDirectory
} from '../../backends/orca/services/workspace-tools-service';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { FilePreviewSheet } from './FilePreviewSheet';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppIconButton,
  AppSkeletonCard
} from '../../ui/AppPrimitives';
import { appSheetOptions } from '../../ui/AppSheet';
import {
  chunkGridRows,
  contentMaxWidth,
  emptyGridSlotIndices,
  gridLanes,
  horizontalInset,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct FilesScreen {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param hostId: string = '';
  @Param workspaceId: string = '';
  @Param workspaceName: string = '';
  @Param rootPath: string = '';
  @Event onBack: () => void = () => {};

  private readonly listScroller: Scroller = new Scroller();

  @Local private currentDir: string = '';
  @Local private entries: FileNodeEntry[] = [];
  @Local private query: string = '';
  @Local private loading: boolean = false;
  @Local private refreshing: boolean = false;
  @Local private errorText: string = '';
  @Local private previewOpen: boolean = false;
  @Local private previewName: string = '';
  @Local private previewPath: string = '';
  @Local private localWidthVp: number = 0;
  private loadSeq: number = 0;

  @Computed
  private get compactFoldersEnabled(): boolean {
    return this.store.settingsState.compactFolders;
  }

  @Monitor('compactFoldersEnabled')
  private onCompactFoldersChanged(): void {
    void this.loadDirectory();
  }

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
    const seq = ++this.loadSeq;
    this.loading = true;
    this.errorText = '';
    const rawWorkspaceId = selector.startsWith('id:') ? selector.slice(3) : selector;
    const execHost = this.store.catalogStore.effectiveExecutionHostForWorkspace(hId, rawWorkspaceId);
    try {
      const client = this.store.service.scopedClient(hId, execHost);
      const loaded = await readWorkspaceDirectory(client, selector, this.currentDir);
      if (seq !== this.loadSeq) {
        return;
      }
      if (this.store.settingsState.compactFolders) {
        const compacted = await compactDirectoryEntries(client, selector, loaded);
        if (seq !== this.loadSeq) {
          return;
        }
        this.entries = compacted;
      } else {
        this.entries = loaded;
      }
    } catch (err) {
      if (seq !== this.loadSeq) {
        return;
      }
      this.errorText = (err as Error).message;
    } finally {
      if (seq === this.loadSeq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  @Computed
  private get visibleEntriesList(): FileNodeEntry[] {
    const q = this.query.trim().toLowerCase();
    if (!q) {
      return this.entries;
    }
    return this.entries.filter((e: FileNodeEntry) => e.name.toLowerCase().includes(q));
  }

  private effectiveBreakpoint(): BreakpointType {
    return getWindowMetrics().windowBreakpoint;
  }

  private effectiveLanes(): number {
    return gridLanes(this.effectiveBreakpoint(), false, this.localWidthVp);
  }

  private navigateToDir(dir: string): void {
    if (dir === this.currentDir) {
      return;
    }
    this.currentDir = dir;
    this.query = '';
    void this.loadDirectory();
  }

  private breadcrumbTargets(): string[] {
    if (!this.currentDir) {
      return [];
    }
    const parts = this.currentDir.split('/').filter((p: string) => p.length > 0);
    const targets: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      targets.push(parts.slice(0, i + 1).join('/'));
    }
    return targets;
  }

  private breadcrumbLabel(target: string): string {
    const idx = target.lastIndexOf('/');
    return idx >= 0 ? target.slice(idx + 1) : target;
  }

  private navigateUp(): void {
    if (!this.currentDir) {
      return;
    }
    const idx = this.currentDir.lastIndexOf('/');
    this.currentDir = idx > 0 ? this.currentDir.slice(0, idx) : '';
    void this.loadDirectory();
  }

  private isDarkTheme(): boolean {
    if (this.store.themeIndex === 2) {
      return true;
    }
    if (this.store.themeIndex === 1) {
      return false;
    }
    return this.store.context?.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  private openPreviewByPath(relativePath: string, displayName: string): void {
    const hId = this.effectiveHostId();
    const selector = this.effectiveWorktreeSelector();
    if (!hId || !selector || !this.store.service) {
      return;
    }
    this.previewName = displayName;
    this.previewPath = relativePath;
    this.previewOpen = true;
  }

  private openPreview(entry: FileNodeEntry): void {
    if (entry.isDir) {
      this.currentDir = entry.path;
      this.query = '';
      void this.loadDirectory();
      return;
    }
    this.openPreviewByPath(entry.path, entry.name);
  }

  private entryIconResource(entry: FileNodeEntry): Resource {
    if (entry.isDir) {
      return $r('sys.symbol.folder_fill');
    }
    const kind = classifyFilePreviewKind(entry.path);
    if (kind === 'image' || kind === 'svg') {
      return $r('sys.symbol.picture');
    }
    if (kind === 'html') {
      return $r('sys.symbol.discover');
    }
    return $r('sys.symbol.doc_text');
  }

  private entryIconColor(entry: FileNodeEntry): ResourceColor {
    if (entry.isDir) {
      return appAccent.accent;
    }
    const kind = classifyFilePreviewKind(entry.path);
    if (kind === 'image' || kind === 'svg' || kind === 'html') {
      return appAccent.accent;
    }
    if (kind === 'pdf') {
      return $r('app.color.orca_destructive');
    }
    return $r('app.color.orca_muted');
  }

  private entryIconBg(entry: FileNodeEntry): ResourceColor {
    if (entry.isDir) {
      return appAccent.tokenBg;
    }
    const kind = classifyFilePreviewKind(entry.path);
    if (kind === 'image' || kind === 'svg' || kind === 'html') {
      return $r('app.color.orca_accent');
    }
    if (kind === 'pdf') {
      return $r('app.color.orca_diff_deleted_bg');
    }
    return $r('app.color.orca_composer_control');
  }

  @Builder
  private fileEntryRowContent(entry: FileNodeEntry) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.entryIconResource(entry))
        .fontSize(AppIconSize.LG)
        .fontColor([this.entryIconColor(entry)])
    }
    .width(28)
    .height(28)
    .borderRadius(AppRadius.TILE)
    .backgroundColor(this.entryIconBg(entry))

    Text(entry.name)
      .fontSize($r('app.float.orca_rowtitle_size'))
      .fontWeight(entry.isDir ? FontWeight.Medium : FontWeight.Normal)
      .fontColor($r('app.color.orca_foreground'))
      .layoutWeight(1)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })

    if (entry.isDir) {
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(AppIconSize.SM)
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
        .fontColor([$r('app.color.orca_text_tertiary')])
    } else if (entry.size > 0) {
      Text(formatByteSize(entry.size))
        .fontSize($r('app.float.orca_badge_size'))
        .fontColor($r('app.color.orca_text_tertiary'))
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
    }
  }

  @Builder
  filePreviewSheet() {
    FilePreviewSheet({
      store: this.store,
      hostId: this.effectiveHostId(),
      worktreeSelector: this.effectiveWorktreeSelector(),
      filePath: this.previewPath,
      fileName: this.previewName,
      isDark: this.isDarkTheme(),
      onClose: () => {
        this.previewOpen = false;
      },
      onNavigateFile: (relativePath: string, displayName: string) => {
        this.openPreviewByPath(relativePath, displayName);
      }
    })
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      PageHeaderBar({
        title: t('files.harmony.screenTitle'),
        subtitle: this.workspaceName || this.rootPath || '/',
        onBack: () => this.onBack()
      })

      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.SM }) {
          if (this.currentDir) {
            AppIconButton({
              symbol: $r('sys.symbol.arrow_up'),
              iconSize: AppIconSize.LG,
              buttonSize: 40,
              glass: true,
              a11yLabel: t('files.harmony.parentDirectory'),
              onTap: () => this.navigateUp()
            })
          }
          if (this.currentDir) {
            Scroll() {
              Row({ space: 4 }) {
                Button(t('files.harmony.rootDirectory'), { type: ButtonType.Capsule })
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .backgroundColor($r('app.color.orca_composer_control'))
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .onClick(() => {
                    systemKits.haptics.impact('selection');
                    this.navigateToDir('');
                  })

                ForEach(this.breadcrumbTargets(), (target: string, idx: number) => {
                  Row({ space: 4 }) {
                    Text('/')
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontFamily(AppTypography.MONO_FAMILY)
                      .fontColor($r('app.color.orca_text_tertiary'))
                    Button(this.breadcrumbLabel(target), { type: ButtonType.Capsule })
                      .height(28)
                      .padding({ left: 10, right: 10 })
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontFamily(AppTypography.MONO_FAMILY)
                      .fontWeight(idx === this.breadcrumbTargets().length - 1 ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(
                        idx === this.breadcrumbTargets().length - 1
                          ? $r('app.color.orca_foreground')
                          : $r('app.color.orca_muted')
                      )
                      .backgroundColor(
                        idx === this.breadcrumbTargets().length - 1
                          ? $r('app.color.orca_accent')
                          : $r('app.color.orca_composer_control')
                      )
                      .border({ width: 0.5, color: $r('app.color.orca_border') })
                      .onClick(() => {
                        systemKits.haptics.impact('selection');
                        this.navigateToDir(target);
                      })
                  }
                  .alignItems(VerticalAlign.Center)
                }, (target: string) => `bc:${target}`)
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .fadingEdge(true)
            .layoutWeight(1)
              .edgeEffect(EdgeEffect.Spring)
          } else {
            Text(this.rootPath ? abbreviateWorkspacePath(this.rootPath, 34) : '/')
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_text_tertiary'))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: horizontalInset(this.effectiveBreakpoint()), right: horizontalInset(this.effectiveBreakpoint()) })

        if (this.effectiveBreakpoint() !== 'sm') {
          Search({
            value: this.query,
            placeholder: t('files.harmony.filterPlaceholder')
          })
            .cancelButton({ style: CancelButtonStyle.INPUT })
            .margin({ left: horizontalInset(this.effectiveBreakpoint()), right: horizontalInset(this.effectiveBreakpoint()) })
            .onChange((v: string) => {
              this.query = v;
            })
        }

        if (this.errorText) {
          Column() {
            AppInlineBanner({
              message: this.errorText,
              tone: 'error'
            })
          }
          .width('100%')
          .padding({ left: horizontalInset(this.effectiveBreakpoint()), right: horizontalInset(this.effectiveBreakpoint()) })
        }

        Refresh({ refreshing: this.refreshing!! }) {
          if (this.loading && this.entries.length === 0) {
            Scroll() {
              Column() {
                AppSkeletonCard({ rowCount: 6, showAvatar: true })
              }
              .width('100%')
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint()),
                top: AppSpacing.SM,
                bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
              })
            }
            .width('100%')
            .height('100%')
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          } else if (this.visibleEntriesList.length === 0) {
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
            List({ space: AppSpacing.SM, scroller: this.listScroller }) {
              if (this.effectiveLanes() <= 1) {
                Repeat(this.visibleEntriesList)
                  .each((ri: RepeatItem<FileNodeEntry>) => {
                    ListItem() {
                      AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
                        Row({ space: AppSpacing.MD }) {
                          this.fileEntryRowContent(ri.item)
                        }
                        .width('100%')
                        .constraintSize({ minHeight: 52 })
                        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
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
                          void this.openPreview(ri.item);
                        })
                      }
                    }
                  })
                  .key((entry: FileNodeEntry) => entry.path)
                  .virtualScroll()
              } else {
                Repeat(chunkGridRows(this.visibleEntriesList, this.effectiveLanes()))
                  .each((rowItem: RepeatItem<FileNodeEntry[]>) => {
                    ListItem() {
                      Flex({
                        direction: FlexDirection.Row,
                        alignItems: ItemAlign.Stretch,
                        space: { main: LengthMetrics.vp(AppSpacing.MD) }
                      }) {
                        ForEach(rowItem.item, (entry: FileNodeEntry) => {
                          Row({ space: AppSpacing.MD }) {
                            this.fileEntryRowContent(entry)
                          }
                          .layoutWeight(1)
                          .alignItems(VerticalAlign.Center)
                          .constraintSize({ minHeight: 52 })
                          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
                          .backgroundColor($r('app.color.orca_card'))
                          .borderRadius(AppRadius.SURFACE)
                          .border({ width: 0.5, color: $r('app.color.orca_border') })
                          .clip(true)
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
                        }, (entry: FileNodeEntry) => entry.path)

                        if (rowItem.item.length < this.effectiveLanes()) {
                          ForEach(
                            emptyGridSlotIndices(this.effectiveLanes() - rowItem.item.length),
                            (slotIdx: number) => {
                              Column()
                                .layoutWeight(1)
                            },
                            (slotIdx: number) => `empty:${slotIdx}`
                          )
                        }
                      }
                      .width('100%')
                    }
                    .width('100%')
                  })
                  .key((row: FileNodeEntry[]) => `${row.map((entry: FileNodeEntry) => entry.path).join('|')}:${this.effectiveLanes()}`)
                  .virtualScroll()
              }
            }
            .cachedCount(6)
            .scrollBar(appScrollBarState(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
            .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
            .fadingEdge(false)
            .width('100%')
            .height('100%')
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint()),
              top: AppSpacing.XS,
              bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
            })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => {
          this.refreshing = true;
          void this.loadDirectory();
        })

        if (this.effectiveBreakpoint() === 'sm') {
          Row() {
            Search({
              value: this.query,
              placeholder: t('files.harmony.filterPlaceholder')
            })
              .cancelButton({ style: CancelButtonStyle.INPUT })
              .layoutWeight(1)
              .onChange((v: string) => {
                this.query = v;
              })
          }
          .width('100%')
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint()),
            top: AppSpacing.XS,
            bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.SM)
          })
          .backgroundColor($r('app.color.orca_grouped'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: { top: 0.5 }, color: $r('app.color.orca_separator') })
        }
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      .onAreaChange((_old: Area, area: Area) => {
        const nextWidth = Number(area.width);
        if (nextWidth > 0 && nextWidth !== this.localWidthVp) {
          this.localWidthVp = nextWidth;
        }
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
    .bindSheet(
      this.previewOpen!!,
      this.filePreviewSheet(),
      appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE)
    )
  }
}
