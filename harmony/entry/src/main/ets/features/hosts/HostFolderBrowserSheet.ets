import {
  filterVisibleHostDirectories,
  formatHostHomeRelativePath,
  HostDirectoryEntry,
  HostDirectoryListing,
  HostDirectoryReadOptions,
  hostFolderBaseName,
  readHostDirectory
} from '../../backends/orca/services/host-directory-service';
import { getHarmonyLocale, I18nParams, t, tDynamic } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppInlineBanner, AppLoadingBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppIconButton,
  AppPrimaryButton,
  AppSecondaryButton,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

function isChineseLocale(): boolean {
  return getHarmonyLocale().toLowerCase().startsWith('zh');
}

function folderText(key: string, en: string, zh: string, params?: I18nParams): string {
  return tDynamic(key, params, isChineseLocale() ? zh : en);
}

@ComponentV2
export struct HostFolderBrowserSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param hostId: string = '';
  @Param hostLabel: string = '';
  @Param startPath: string = '';
  @Param markGitRepos: boolean = false;
  @Param fallbackWorktree: string = '';
  @Param fallbackRootPath: string = '';
  @Event onClose: () => void = () => {};
  @Event onSelectFolder: (selectedPath: string) => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  private navigationSeq: number = 0;

  @Local private currentListing: HostDirectoryListing | null = null;
  @Local private homePath: string | null = null;
  @Local private loadingInitial: boolean = false;
  @Local private openingKey: string = '';
  @Local private errorText: string = '';
  @Local private failedPath: string = '';

  aboutToAppear(): void {
    void this.loadInitialDirectory();
  }

  private readOptions(): HostDirectoryReadOptions {
    const opts: HostDirectoryReadOptions = {
      markGitRepos: this.markGitRepos
    };
    if (this.fallbackWorktree.trim().length > 0) {
      opts.fallbackWorktree = this.fallbackWorktree.trim();
    }
    if (this.fallbackRootPath.trim().length > 0) {
      opts.fallbackRootPath = this.fallbackRootPath.trim();
    }
    return opts;
  }

  private isBusy(): boolean {
    return this.loadingInitial || this.openingKey.length > 0;
  }

  private async loadInitialDirectory(): Promise<void> {
    if (!this.hostId || !this.store.service || !this.store.connectedIds.includes(this.hostId)) {
      this.loadingInitial = false;
      this.errorText = folderText(
        'hostFolders.hostOffline',
        'Host is offline. Reconnect to browse folders.',
        '主机已离线，请重新连接后再浏览文件夹。'
      );
      this.failedPath = '';
      return;
    }
    const seq = ++this.navigationSeq;
    const opts = this.readOptions();
    const initialTarget = this.startPath.trim();
    this.loadingInitial = true;
    this.openingKey = '';
    this.errorText = '';
    this.failedPath = '';

    try {
      const client = this.store.service.client(this.hostId);
      const homeListing = await readHostDirectory(client, '~', opts);
      if (seq !== this.navigationSeq) {
        return;
      }
      this.homePath = homeListing.currentPath;

      if (initialTarget.length > 0 && initialTarget !== '~' && initialTarget !== homeListing.currentPath) {
        try {
          const targetListing = await readHostDirectory(client, initialTarget, opts);
          if (seq !== this.navigationSeq) {
            return;
          }
          this.currentListing = targetListing;
          return;
        } catch {
          // If the saved startPath no longer exists or is invalid, fall back cleanly to home.
        }
      }
      this.currentListing = homeListing;
    } catch (err) {
      if (seq !== this.navigationSeq) {
        return;
      }
      this.errorText = err instanceof Error && err.message.length > 0
        ? err.message
        : folderText(
          'hostFolders.loadFailed',
          'Could not load folders from this host.',
          '无法从该主机读取文件夹列表。'
        );
      this.failedPath = initialTarget || '~';
    } finally {
      if (seq === this.navigationSeq) {
        this.loadingInitial = false;
      }
    }
  }

  private async openDirectory(targetPath: string, key: string): Promise<void> {
    if (this.isBusy() || !targetPath) {
      return;
    }
    if (!this.hostId || !this.store.service || !this.store.connectedIds.includes(this.hostId)) {
      this.errorText = folderText(
        'hostFolders.hostOffline',
        'Host is offline. Reconnect to browse folders.',
        '主机已离线，请重新连接后再浏览文件夹。'
      );
      this.failedPath = targetPath;
      return;
    }
    const seq = ++this.navigationSeq;
    this.openingKey = key;
    this.errorText = '';
    this.failedPath = '';
    systemKits.haptics.impact('selection');

    try {
      const client = this.store.service.client(this.hostId);
      const next = await readHostDirectory(client, targetPath, this.readOptions());
      if (seq !== this.navigationSeq) {
        return;
      }
      this.currentListing = next;
    } catch (err) {
      if (seq !== this.navigationSeq) {
        return;
      }
      this.errorText = err instanceof Error && err.message.length > 0
        ? err.message
        : folderText(
          'hostFolders.loadFailed',
          'Could not load folders from this host.',
          '无法从该主机读取文件夹列表。'
        );
      this.failedPath = targetPath;
    } finally {
      if (seq === this.navigationSeq) {
        this.openingKey = '';
      }
    }
  }

  private currentParentPath(): string {
    return this.currentListing?.parentPath ?? '';
  }

  @Computed
  private get visibleFolders(): HostDirectoryEntry[] {
    if (!this.currentListing) {
      return [];
    }
    return filterVisibleHostDirectories(this.currentListing.entries, false);
  }

  private hiddenFolderCount(): number {
    if (!this.currentListing) {
      return 0;
    }
    let hidden = 0;
    for (let i = 0; i < this.currentListing.entries.length; i++) {
      const entry = this.currentListing.entries[i];
      if (entry.isDirectory && entry.name.startsWith('.')) {
        hidden++;
      }
    }
    return hidden;
  }

  private resolvedTitle(): string {
    const listing = this.currentListing;
    if (!listing) {
      return folderText('hostFolders.chooseFolderTitle', 'Choose a folder', '选择文件夹');
    }
    if (listing.isDriveList) {
      return folderText('hostFolders.computer', 'Computer', '电脑');
    }
    if (this.homePath && listing.currentPath === this.homePath) {
      return '~';
    }
    return hostFolderBaseName(listing.currentPath, listing.pathFlavor) || listing.currentPath;
  }

  private displayPath(): string {
    const listing = this.currentListing;
    if (!listing) {
      return '';
    }
    if (listing.isDriveList) {
      return folderText('hostFolders.computer', 'Computer', '电脑');
    }
    return formatHostHomeRelativePath(listing.currentPath, this.homePath, listing.pathFlavor);
  }

  private canSelectCurrent(): boolean {
    if (!this.currentListing || this.isBusy()) {
      return false;
    }
    return !this.currentListing.isDriveList && this.currentListing.currentPath.length > 0;
  }

  private selectButtonLabel(): string {
    if (this.currentListing && this.currentListing.isDriveList) {
      return folderText('hostFolders.chooseADrive', 'Choose a drive', '选择驱动器');
    }
    return folderText('hostFolders.selectThisFolder', 'Select this folder', '选择此文件夹');
  }

  private retryLoad(): void {
    const retryTarget = this.failedPath;
    if (!this.currentListing || !retryTarget) {
      void this.loadInitialDirectory();
      return;
    }
    void this.openDirectory(retryTarget, retryTarget);
  }

  @Builder
  private parentDirectoryRow(showDivider: boolean) {
    Column() {
      Row({ space: AppSpacing.MD }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.openingKey === '..') {
            LoadingProgress()
              .width(AppIconSize.MD)
              .height(AppIconSize.MD)
              .color(appAccent.accent)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_up'))
              .fontSize(AppIconSize.LG)
              .fontColor([appAccent.accent])
          }
        }
        .width(32)
        .height(32)
        .borderRadius(AppRadius.TILE)
        .backgroundColor($r('app.color.orca_accent'))

        Column({ space: AppSpacing.XXS }) {
          Text('..')
            .fontSize($r('app.float.orca_rowtitle_size'))
            .lineHeight($r('app.float.orca_rowtitle_line'))
            .fontWeight(FontWeight.Medium)
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_foreground'))
          Text(folderText('hostFolders.enclosingFolder', 'Enclosing folder', '上级文件夹'))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .constraintSize({ minHeight: AppTouch.MIN_TARGET })
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor(Color.Transparent)
      .opacity(this.isBusy() && this.openingKey !== '..' ? AppFeedback.DISABLED_OPACITY : 1)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityText(folderText('hostFolders.enclosingFolder', 'Enclosing folder', '上级文件夹'))
      .onClick(() => {
        const parent = this.currentParentPath();
        if (parent.length > 0) {
          void this.openDirectory(parent, '..');
        }
      })

      if (showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: 60, right: AppSpacing.LG })
      }
    }
    .width('100%')
  }

  @Builder
  private folderEntryRow(entry: HostDirectoryEntry, showDivider: boolean) {
    Column() {
      Row({ space: AppSpacing.MD }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r(entry.isGitRepo ? 'sys.symbol.folder_fill' : 'sys.symbol.folder'))
            .fontSize(AppIconSize.LG)
            .fontColor([entry.isGitRepo ? appAccent.accent : $r('app.color.orca_muted')])
        }
        .width(32)
        .height(32)
        .borderRadius(AppRadius.TILE)
        .backgroundColor($r('app.color.orca_accent'))

        Text(entry.name)
          .layoutWeight(1)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .lineHeight($r('app.float.orca_rowtitle_line'))
          .fontWeight(entry.isGitRepo ? FontWeight.Medium : FontWeight.Normal)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (entry.isGitRepo) {
          AppStatusPill({
            label: 'Git',
            tone: 'accent'
          })
        }

        if (this.openingKey === entry.path) {
          LoadingProgress()
            .width(AppIconSize.MD)
            .height(AppIconSize.MD)
            .color(appAccent.accent)
        } else {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
      }
      .width('100%')
      .constraintSize({ minHeight: AppTouch.MIN_TARGET })
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor(Color.Transparent)
      .opacity(this.isBusy() && this.openingKey !== entry.path ? AppFeedback.DISABLED_OPACITY : 1)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityText(entry.isGitRepo ? `${entry.name}, Git` : entry.name)
      .onClick(() => {
        void this.openDirectory(entry.path, entry.path);
      })

      if (showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: 60, right: AppSpacing.LG })
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      AppSheetHeader({
        title: this.resolvedTitle(),
        cancelLabel: t('common.cancel'),
        onCancel: () => this.onClose()
      })

      // Host & current path bar
      Row({ space: AppSpacing.SM }) {
        Column({ space: AppSpacing.XXS }) {
          if (this.hostLabel.length > 0) {
            Text(folderText('hostFolders.onHost', 'On {{host}}', '位于 {{host}}', buildI18nParams('host', this.hostLabel)))
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.currentListing !== null) {
            Text(this.displayPath())
              .fontSize($r('app.float.orca_codedense_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.currentParentPath().length > 0) {
          AppIconButton({
            symbol: $r('sys.symbol.arrow_up'),
            iconSize: AppIconSize.MD,
            buttonSize: AppTouch.COMPACT_CHIP,
            glass: true,
            isEnabled: !this.isBusy(),
            a11yLabel: folderText('hostFolders.enclosingFolder', 'Enclosing folder', '上级文件夹'),
            onTap: () => {
              const parent = this.currentParentPath();
              if (parent.length > 0) {
                void this.openDirectory(parent, '..');
              }
            }
          })
        }

        if (this.currentListing !== null) {
          AppIconButton({
            symbol: $r('sys.symbol.arrow_clockwise'),
            iconSize: AppIconSize.MD,
            buttonSize: AppTouch.COMPACT_CHIP,
            glass: true,
            isEnabled: !this.isBusy(),
            a11yLabel: t('common.retry'),
            onTap: () => {
              const current = this.currentListing?.currentPath;
              if (current) {
                void this.openDirectory(current, current);
              }
            }
          })
        }
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: AppSpacing.MD
      })
      .backgroundColor($r('app.color.orca_sheet_surface'))
      .alignItems(VerticalAlign.Center)

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      if (this.loadingInitial) {
        Column({ space: AppSpacing.MD }) {
          AppLoadingBanner({
            message: folderText('hostFolders.loadingFolders', 'Loading folders…', '正在加载文件夹…'),
            inline: true
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.errorText.length > 0 && this.currentListing === null) {
        Column({ space: AppSpacing.LG }) {
          AppInlineBanner({
            message: this.errorText,
            tone: 'error',
            cardRadius: AppRadius.SURFACE
          })
          AppSecondaryButton({
            label: t('common.retry'),
            leadingSymbol: $r('sys.symbol.arrow_clockwise'),
            fullWidth: false,
            onTap: () => {
              this.retryLoad();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XL })
        .justifyContent(FlexAlign.Start)
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll() {
          Column({ space: AppSpacing.MD }) {
            if (this.errorText.length > 0) {
              AppInlineBanner({
                message: this.errorText,
                tone: 'error',
                actionLabel: t('common.retry'),
                dismissible: true,
                cardRadius: AppRadius.SURFACE,
                onAction: () => {
                  this.retryLoad();
                },
                onDismiss: () => {
                  this.errorText = '';
                  this.failedPath = '';
                }
              })
            }

            if (this.currentListing !== null && this.currentListing.usedFallback) {
              AppInlineBanner({
                message: folderText(
                  'hostFolders.legacyFallbackNotice',
                  'This desktop version only supports browsing inside the active workspace.',
                  '当前桌面端版本仅支持浏览工作区目录，升级桌面端后可浏览任意主机文件夹。'
                ),
                tone: 'info',
                cardRadius: AppRadius.SURFACE
              })
            }

            if (this.currentListing !== null) {
              if (this.currentParentPath().length > 0 || this.visibleFolders.length > 0) {
                AppGroupedCard({
                  cardRadius: AppRadius.CARD,
                  cardColor: $r('app.color.orca_sheet_group'),
                  showBorder: false
                }) {
                  if (this.currentParentPath().length > 0) {
                    this.parentDirectoryRow(this.visibleFolders.length > 0)
                  }

                  if (this.visibleFolders.length > 0) {
                    ForEach(this.visibleFolders, (entry: HostDirectoryEntry, idx: number) => {
                      this.folderEntryRow(entry, idx < this.visibleFolders.length - 1)
                    }, (entry: HostDirectoryEntry) => `hf:${entry.path}`)
                  }
                }
              }

              if (this.visibleFolders.length === 0) {
                EmptyStateView({
                  title: folderText('hostFolders.noFolders', 'No folders', '没有文件夹'),
                  subtitle: this.hiddenFolderCount() > 0
                    ? folderText(
                      'hostFolders.hiddenFoldersNote',
                      'Hidden dot-folders are not shown.',
                      '已隐藏以“.”开头的文件夹。'
                    )
                    : '',
                  symbolIcon: $r('sys.symbol.folder')
                })
              }
            }
          }
          .padding({
            left: AppSpacing.LG,
            right: AppSpacing.LG,
            top: AppSpacing.MD,
            bottom: AppSpacing.LGX
          })
          .width('100%')
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
        .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
        .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      Row({ space: AppSpacing.MD }) {
        Column() {
          AppPrimaryButton({
            label: this.selectButtonLabel(),
            leadingSymbol: $r('sys.symbol.checkmark'),
            isEnabled: this.canSelectCurrent(),
            onTap: () => {
              const selected = this.currentListing?.currentPath;
              if (selected && this.canSelectCurrent()) {
                systemKits.haptics.notify('success');
                this.onSelectFolder(selected);
              }
            }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.LG)
      })
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_sheet_surface'))
  }
}
