import { util } from '@kit.ArkTS';
import { LengthMetrics } from '@kit.ArkUI';
import {
  addRepoOnHost,
  AdmittedRepoSummary,
  cancelRepoCloneOnHost,
  cloneRepoOnHost,
  loadDefaultCreateParent
} from '../../backends/orca/services/workspace-create-service';
import { getHarmonyLocale, HarmonyI18nKey, t, tDynamic } from '../../i18n/harmony-i18n';
import { ChatAgent, chatAgents, RepoCatalogOption } from '../../mobile/orca-mobile';
import { PairedHost } from '../../persistence/host-store';
import { SetupDecisionMode } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore, RepoHooksSummary } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { AppInlineBanner, AppLoadingBanner, AppSelectRow } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton,
  AppTextArea,
  AppTextField
} from '../../ui/AppPrimitives';
import { appSheetOptions, AppSheetHeader } from '../../ui/AppSheet';
import { HostFolderBrowserSheet } from '../hosts/HostFolderBrowserSheet';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

interface SetupOptionItem {
  id: SetupDecisionMode;
  labelKey: HarmonyI18nKey;
}

const SETUP_DECISION_OPTIONS: SetupOptionItem[] = [
  { id: 'inherit', labelKey: 'home.createWorkspace.hookDefault' },
  { id: 'run', labelKey: 'home.createWorkspace.hookRun' },
  { id: 'skip', labelKey: 'home.createWorkspace.hookSkip' }
];

@ComponentV2
export struct NewWorkspaceSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param initialHostId: string = '';
  @Event onClose: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private selectedHostId: string = '';
  @Local private isGitMode: boolean = true;
  @Local private repos: RepoCatalogOption[] = [];
  @Local private loadingRepos: boolean = false;
  @Local private selectedGitRepoId: string = '';
  @Local private selectedFolderRepoId: string = '';
  @Local private workspaceName: string = '';
  @Local private nameWasGenerated: boolean = false;
  @Local private folderPath: string = '';
  @Local private baseBranch: string = '';
  @Local private selectedAgentId: string = '__blank__';
  @Local private initialPrompt: string = '';
  @Local private setupDecision: SetupDecisionMode = 'inherit';
  @Local private hooksSummary: RepoHooksSummary = {
    hasSetup: false,
    setupRunPolicy: 'run-by-default',
    command: ''
  };
  @Local private loadingHooks: boolean = false;
  @Local private submitting: boolean = false;
  @Local private errorText: string = '';
  @Local private admissionOpen: boolean = false;
  @Local private admissionMode: 'clone' | 'add' = 'clone';
  @Local private cloneUrl: string = '';
  @Local private cloneDestination: string = '';
  @Local private cloneFolderName: string = '';
  @Local private addRepoPath: string = '';
  @Local private admittingRepo: boolean = false;
  @Local private admissionError: string = '';
  @Local private activeCloneOpId: string = '';
  @Local private folderBrowserOpen: boolean = false;
  @Local private folderBrowserTarget: 'addRepoPath' | 'cloneDestination' = 'cloneDestination';
  @Local private folderBrowserStartPath: string = '';
  @Local private folderBrowserFallbackWorktree: string = '';
  @Local private folderBrowserFallbackRootPath: string = '';

  private hooksRevision: number = 0;
  private repoRevision: number = 0;

  @Computed
  private get trackedHosts(): PairedHost[] {
    return this.store.hosts;
  }

  aboutToAppear(): void {
    const defaultHost = this.resolveDefaultHostId();
    if (defaultHost) {
      void this.selectHost(defaultHost);
    }
  }

  @Monitor('trackedHosts')
  private onHostsChanged(): void {
    if (!this.selectedHostId) {
      const nextHost = this.resolveDefaultHostId();
      if (nextHost) {
        void this.selectHost(nextHost);
      }
    }
  }

  private resolveDefaultHostId(): string {
    if (this.initialHostId && this.store.hosts.some((h: PairedHost) => h.id === this.initialHostId)) {
      return this.initialHostId;
    }
    if (this.store.catalogHost && this.store.hosts.some((h: PairedHost) => h.id === this.store.catalogHost)) {
      return this.store.catalogHost;
    }
    if (this.store.connectedIds.length > 0) {
      return this.store.connectedIds[0];
    }
    return this.store.hosts[0]?.id ?? '';
  }

  private gitRepos(): RepoCatalogOption[] {
    return this.repos.filter((repo: RepoCatalogOption) => repo.isGit);
  }

  private folderRepos(): RepoCatalogOption[] {
    return this.repos.filter((repo: RepoCatalogOption) => !repo.isGit);
  }

  private async selectHost(hostId: string): Promise<void> {
    if (!hostId) {
      return;
    }
    const rev = ++this.repoRevision;
    this.selectedHostId = hostId;
    this.errorText = '';
    this.admissionError = '';
    this.cloneDestination = '';
    this.loadingRepos = true;
    this.repos = [];
    this.selectedGitRepoId = '';
    this.selectedFolderRepoId = '';
    this.folderPath = '';
    this.hooksSummary = { hasSetup: false, setupRunPolicy: 'run-by-default', command: '' };
    if (this.selectedAgentId !== '__blank__' && !this.availableAgentIds().includes(this.selectedAgentId)) {
      this.selectedAgentId = '__blank__';
    }

    if (!this.workspaceName.trim() || this.nameWasGenerated) {
      this.applySuggestedName(hostId);
    }

    if (this.admissionOpen) {
      void this.prefillCloneDestination(hostId);
    }

    try {
      const loaded = await this.store.loadReposForHost(hostId);
      if (rev !== this.repoRevision || this.selectedHostId !== hostId) {
        return;
      }
      this.repos = loaded;
      const gRepos = this.gitRepos();
      if (gRepos.length > 0) {
        this.selectedGitRepoId = gRepos[0].id;
        void this.refreshHooksSummary();
      }
      const fRepos = this.folderRepos();
      if (fRepos.length > 0) {
        this.selectedFolderRepoId = fRepos[0].id;
        this.folderPath = fRepos[0].path;
      }
    } finally {
      if (rev === this.repoRevision) {
        this.loadingRepos = false;
      }
    }
  }

  private applySuggestedName(hostId: string): void {
    const suggested = this.store.suggestWorkspaceName(hostId);
    if (suggested) {
      this.workspaceName = suggested;
      this.nameWasGenerated = true;
    }
  }

  private async refreshHooksSummary(): Promise<void> {
    if (!this.selectedHostId || !this.selectedGitRepoId || !this.isGitMode) {
      this.hooksSummary = { hasSetup: false, setupRunPolicy: 'run-by-default', command: '' };
      return;
    }
    const rev = ++this.hooksRevision;
    this.loadingHooks = true;
    try {
      const summary = await this.store.loadRepoHooksSummary(
        this.selectedHostId,
        this.selectedGitRepoId,
        this.baseBranch
      );
      if (rev === this.hooksRevision) {
        this.hooksSummary = summary;
      }
    } finally {
      if (rev === this.hooksRevision) {
        this.loadingHooks = false;
      }
    }
  }

  private resolvedFolderRepoId(): string {
    if (this.selectedFolderRepoId) {
      return this.selectedFolderRepoId;
    }
    const trimmedPath = this.folderPath.trim();
    if (!trimmedPath) {
      return '';
    }
    const matched = this.folderRepos().find((repo: RepoCatalogOption) => repo.path === trimmedPath);
    return matched ? matched.id : trimmedPath;
  }

  private async prefillCloneDestination(hostId: string): Promise<void> {
    if (!hostId || !this.store.service || !this.store.connectedIds.includes(hostId)) {
      return;
    }
    const client = this.store.service.tryClient(hostId);
    if (!client) {
      return;
    }
    try {
      const parentPath = await loadDefaultCreateParent(client);
      if (this.selectedHostId === hostId && !this.cloneDestination.trim()) {
        this.cloneDestination = parentPath || '~/orca/projects';
      }
    } catch {
      // Non-fatal default path prefill
    }
  }

  private browseButtonLabel(): string {
    const zh = getHarmonyLocale().toLowerCase().startsWith('zh');
    return tDynamic('hostFolders.browse', undefined, zh ? '浏览' : 'Browse');
  }

  private openFolderBrowser(target: 'addRepoPath' | 'cloneDestination'): void {
    const hostId = this.selectedHostId;
    if (!hostId || !this.store.service || !this.store.connectedIds.includes(hostId)) {
      this.admissionError = t('home.createWorkspace.repoAdmissionOffline');
      showHarmonySnackBar(this.getUIContext(), this.admissionError, true);
      return;
    }
    const hostWorkspaces = this.store.hostCatalogs.get(hostId) ?? [];
    const fallbackWs = hostWorkspaces.length > 0 ? hostWorkspaces[0] : null;
    this.folderBrowserTarget = target;
    this.folderBrowserStartPath = (target === 'addRepoPath' ? this.addRepoPath : this.cloneDestination).trim();
    this.folderBrowserFallbackWorktree = fallbackWs ? fallbackWs.id : '';
    this.folderBrowserFallbackRootPath = fallbackWs ? fallbackWs.path : '';
    systemKits.haptics.impact('selection');
    this.folderBrowserOpen = true;
  }

  private selectedHostLabel(): string {
    const host = this.store.hosts.find((h: PairedHost) => h.id === this.selectedHostId);
    if (!host) {
      return '';
    }
    return this.store.displayHostName(host.id, host.name);
  }

  @Builder
  private browseFolderButton(target: 'addRepoPath' | 'cloneDestination') {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: AppSpacing.XS }) {
        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize(AppIconSize.MD)
          .fontColor([appAccent.accent])
        Text(this.browseButtonLabel())
          .fontSize($r('app.float.orca_buttoncompact_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(appAccent.accent)
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(46)
    .padding({ left: 14, right: 14 })
    .flexShrink(0)
    .backgroundColor($r('app.color.orca_accent'))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityText(this.browseButtonLabel())
    .onClick(() => {
      this.openFolderBrowser(target);
    })
  }

  @Builder
  private folderBrowserSheetBuilder() {
    HostFolderBrowserSheet({
      store: this.store,
      hostId: this.selectedHostId,
      hostLabel: this.selectedHostLabel(),
      startPath: this.folderBrowserStartPath,
      markGitRepos: this.folderBrowserTarget === 'addRepoPath',
      fallbackWorktree: this.folderBrowserFallbackWorktree,
      fallbackRootPath: this.folderBrowserFallbackRootPath,
      onClose: () => {
        this.folderBrowserOpen = false;
      },
      onSelectFolder: (selectedPath: string) => {
        if (this.folderBrowserTarget === 'addRepoPath') {
          this.addRepoPath = selectedPath;
        } else {
          this.cloneDestination = selectedPath;
        }
        this.admissionError = '';
        this.folderBrowserOpen = false;
      }
    })
  }

  private toggleAdmissionPanel(): void {
    systemKits.haptics.impact('selection');
    this.admissionOpen = !this.admissionOpen;
    this.admissionError = '';
    if (this.admissionOpen && !this.cloneDestination.trim()) {
      void this.prefillCloneDestination(this.selectedHostId);
    }
  }

  private canSubmitAdmission(): boolean {
    if (!this.selectedHostId || this.admittingRepo) {
      return false;
    }
    if (this.admissionMode === 'clone') {
      return this.cloneUrl.trim().length > 0 && this.cloneDestination.trim().length > 0;
    }
    return this.addRepoPath.trim().length > 0;
  }

  private async cancelActiveClone(): Promise<void> {
    if (!this.activeCloneOpId || !this.selectedHostId || !this.store.service) {
      return;
    }
    const opId = this.activeCloneOpId;
    const client = this.store.service.tryClient(this.selectedHostId);
    if (!client) {
      return;
    }
    systemKits.haptics.impact('light');
    try {
      await cancelRepoCloneOnHost(client, opId);
    } catch {
      // Ignore cancel failures when host is offline
    }
  }

  private async submitRepoAdmission(): Promise<void> {
    if (!this.canSubmitAdmission()) {
      return;
    }
    const hostId = this.selectedHostId;
    if (!this.store.service || !this.store.connectedIds.includes(hostId)) {
      this.admissionError = t('home.createWorkspace.repoAdmissionOffline');
      return;
    }
    this.admittingRepo = true;
    this.admissionError = '';
    systemKits.haptics.impact('medium');

    let admitted: AdmittedRepoSummary | null = null;
    try {
      const client = this.store.service.client(hostId);
      if (this.admissionMode === 'clone') {
        const opId = util.generateRandomUUID();
        this.activeCloneOpId = opId;
        admitted = await cloneRepoOnHost(
          client,
          this.cloneUrl.trim(),
          this.cloneDestination.trim(),
          this.cloneFolderName.trim() || undefined,
          opId
        );
        if (admitted === null) {
          showToastMessage(t('home.createWorkspace.cloneCancelled'), 1800, this.getUIContext());
          return;
        }
      } else {
        admitted = await addRepoOnHost(client, this.addRepoPath.trim(), 'git');
      }

      const refreshed = await this.store.loadReposForHost(hostId, true);
      if (this.selectedHostId === hostId) {
        this.repos = refreshed;
        this.selectedGitRepoId = admitted.id;
        this.admissionOpen = false;
        this.cloneUrl = '';
        this.cloneFolderName = '';
        this.addRepoPath = '';
        void this.refreshHooksSummary();
      }
      systemKits.haptics.notify('success');
      showToastMessage(
        t('home.createWorkspace.repoAdmittedToast', buildI18nParams('name', admitted.displayName)),
        2000,
        this.getUIContext()
      );
    } catch (err) {
      const msg = (err as Error).message || t('home.createWorkspace.repoAdmissionFailed');
      this.admissionError = msg;
      showHarmonySnackBar(this.getUIContext(), msg, true);
    } finally {
      this.activeCloneOpId = '';
      this.admittingRepo = false;
    }
  }

  private canSubmit(): boolean {
    if (!this.selectedHostId || this.submitting || this.admittingRepo || this.store.creatingWorkspace) {
      return false;
    }
    if (this.workspaceName.trim().length === 0) {
      return false;
    }
    if (this.isGitMode) {
      return this.selectedGitRepoId.length > 0;
    }
    return this.resolvedFolderRepoId().length > 0;
  }

  private async submitCreate(): Promise<void> {
    if (!this.canSubmit()) {
      return;
    }
    this.submitting = true;
    this.errorText = '';
    systemKits.haptics.impact('medium');
    try {
      const repoId = this.isGitMode ? this.selectedGitRepoId : this.resolvedFolderRepoId();
      const outcome = await this.store.createWorkspace({
        hostId: this.selectedHostId,
        repoId: repoId,
        isGit: this.isGitMode,
        name: this.workspaceName.trim(),
        nameWasGenerated: this.nameWasGenerated,
        baseBranch: this.isGitMode ? this.baseBranch.trim() : '',
        agentId: this.selectedAgentId,
        setupDecision: this.isGitMode ? this.setupDecision : 'inherit',
        comment: this.initialPrompt.trim()
      });
      if (outcome !== null) {
        systemKits.haptics.notify('success');
        showToastMessage(
          t('home.createWorkspace.createdToast'),
          1800,
          this.getUIContext()
        );
        this.onClose();
      } else {
        const errMsg = this.store.bannerMessage || t('home.createWorkspace.createFailed');
        this.errorText = errMsg;
        showHarmonySnackBar(this.getUIContext(), errMsg, true);
      }
    } finally {
      this.submitting = false;
    }
  }

  private agentLabel(agentId: string): string {
    if (agentId === '__blank__') {
      return t('home.createWorkspace.noneBlank');
    }
    const matched = chatAgents.find((a: ChatAgent) => a.id === agentId);
    return matched ? matched.label : agentId;
  }

  private availableAgentIds(): string[] {
    const ids: string[] = ['__blank__'];
    for (const agent of this.store.enabledAgentsForHost(this.selectedHostId)) {
      ids.push(agent.id);
    }
    return ids;
  }

  build() {
    Column() {
      AppSheetHeader({
        title: t('home.createWorkspace.title'),
        cancelLabel: t('common.cancel'),
        actionLabel: this.submitting ? t('home.createWorkspace.creating') : t('home.createWorkspace.create'),
        actionEnabled: this.canSubmit(),
        onCancel: () => this.onClose(),
        onAction: () => {
          void this.submitCreate();
        }
      })

      Scroll() {
        Column({ space: AppSpacing.LG }) {
          if (this.errorText.length > 0) {
            AppInlineBanner({
              message: this.errorText,
              tone: 'error',
              cardRadius: AppRadius.SURFACE
            })
          }

          // 1. Target Device Selector
          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: 10 }) {
              Text(t('home.createSession.targetDevice'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')

              if (this.store.hosts.length === 0) {
                Text(t('home.createSession.pairFirst'))
                  .fontSize($r('app.float.orca_footnote_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
              } else {
                AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardColor: $r('app.color.orca_sheet_group'), showBorder: false }) {
                  ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
                    AppSelectRow({
                      title: this.store.displayHostName(host.id, host.name),
                      subtitle: this.store.connectedIds.includes(host.id)
                        ? t('home.createSession.connected')
                        : t('home.createWorkspace.offlineReconnect'),
                      selected: this.selectedHostId === host.id,
                      leadingSymbol: $r('sys.symbol.desktop'),
                      leadingSymbolColor: this.store.connectedIds.includes(host.id)
                        ? $r('app.color.orca_done')
                        : $r('app.color.orca_muted'),
                      grouped: true,
                      showDivider: idx < this.store.hosts.length - 1,
                      onTap: () => {
                        if (this.selectedHostId !== host.id) {
                          void this.selectHost(host.id);
                        }
                      }
                    })
                  }, (host: PairedHost) => `ws-host:${host.id}`)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 2. Mode Switch: Git Worktree vs Folder Workspace
          Row({ space: AppSpacing.SM }) {
            Column() {
              AppFilterChip({
                label: t('home.createWorkspace.gitWorktree'),
                selected: this.isGitMode,
                fullWidth: true,
                onTap: () => {
                  this.isGitMode = true;
                  void this.refreshHooksSummary();
                }
              })
            }
            .layoutWeight(1)

            Column() {
              AppFilterChip({
                label: t('home.createWorkspace.folderWorkspace'),
                selected: !this.isGitMode,
                fullWidth: true,
                onTap: () => {
                  this.isGitMode = false;
                }
              })
            }
            .layoutWeight(1)
          }
          .width('100%')

          // 3. Repository / Folder Source
          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: AppSpacing.MD }) {
              if (this.isGitMode) {
                Row({ space: AppSpacing.SM }) {
                  Text(t('home.createWorkspace.gitRepository'))
                    .fontSize($r('app.float.orca_sectionheader_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_muted'))
                    .layoutWeight(1)

                  Button({ type: ButtonType.Capsule }) {
                    Row({ space: AppSpacing.XXS }) {
                      SymbolGlyph($r(this.admissionOpen ? 'sys.symbol.xmark' : 'sys.symbol.plus'))
                        .fontSize(AppIconSize.SM)
                        .fontColor([appAccent.accent])
                      Text(
                        this.admissionOpen
                          ? t('home.createWorkspace.closeRepoAdmission')
                          : t('home.createWorkspace.addOrCloneRepo')
                      )
                        .fontSize($r('app.float.orca_buttoncompact_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor(appAccent.accent)
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                  .height(30)
                  .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                  .backgroundColor($r('app.color.orca_accent'))
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    this.toggleAdmissionPanel();
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.admissionOpen) {
                  Column({ space: AppSpacing.MD }) {
                    Row({ space: AppSpacing.SM }) {
                      Column() {
                        AppFilterChip({
                          label: t('home.createWorkspace.cloneTab'),
                          selected: this.admissionMode === 'clone',
                          fullWidth: true,
                          onTap: () => {
                            this.admissionMode = 'clone';
                            this.admissionError = '';
                            if (!this.cloneDestination.trim()) {
                              void this.prefillCloneDestination(this.selectedHostId);
                            }
                          }
                        })
                      }
                      .layoutWeight(1)

                      Column() {
                        AppFilterChip({
                          label: t('home.createWorkspace.addPathTab'),
                          selected: this.admissionMode === 'add',
                          fullWidth: true,
                          onTap: () => {
                            this.admissionMode = 'add';
                            this.admissionError = '';
                          }
                        })
                      }
                      .layoutWeight(1)
                    }
                    .width('100%')

                    if (this.admissionError.length > 0) {
                      AppInlineBanner({
                        message: this.admissionError,
                        tone: 'error',
                        cardRadius: AppRadius.CONTROL
                      })
                    }

                    if (this.admissionMode === 'clone') {
                      AppTextField({
                        label: t('home.createWorkspace.cloneUrlLabel'),
                        value: this.cloneUrl,
                        placeholder: t('home.createWorkspace.cloneUrlPlaceholder'),
                        fieldRadius: AppRadius.CONTROL,
                        fieldBg: $r('app.color.orca_card'),
                        showClearButton: true,
                        onChange: (value: string) => {
                          this.cloneUrl = value;
                        }
                      })

                      Row({ space: AppSpacing.SM }) {
                        Column() {
                          AppTextField({
                            label: t('home.createWorkspace.cloneDestinationLabel'),
                            value: this.cloneDestination,
                            placeholder: t('home.createWorkspace.cloneDestinationPlaceholder'),
                            fieldRadius: AppRadius.CONTROL,
                            fieldBg: $r('app.color.orca_card'),
                            showClearButton: true,
                            onChange: (value: string) => {
                              this.cloneDestination = value;
                            }
                          })
                        }
                        .layoutWeight(1)

                        this.browseFolderButton('cloneDestination')
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Bottom)

                      AppTextField({
                        label: t('home.createWorkspace.cloneFolderNameLabel'),
                        value: this.cloneFolderName,
                        placeholder: t('home.createWorkspace.cloneFolderNamePlaceholder'),
                        fieldRadius: AppRadius.CONTROL,
                        fieldBg: $r('app.color.orca_card'),
                        showClearButton: true,
                        onChange: (value: string) => {
                          this.cloneFolderName = value;
                        }
                      })
                    } else {
                      Row({ space: AppSpacing.SM }) {
                        Column() {
                          AppTextField({
                            label: t('home.createWorkspace.addRepoPathLabel'),
                            value: this.addRepoPath,
                            placeholder: t('home.createWorkspace.addRepoPathPlaceholder'),
                            fieldRadius: AppRadius.CONTROL,
                            fieldBg: $r('app.color.orca_card'),
                            showClearButton: true,
                            onChange: (value: string) => {
                              this.addRepoPath = value;
                            }
                          })
                        }
                        .layoutWeight(1)

                        this.browseFolderButton('addRepoPath')
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Bottom)
                    }

                    Row({ space: AppSpacing.SM }) {
                      if (this.admittingRepo && this.admissionMode === 'clone' && this.activeCloneOpId.length > 0) {
                        Column() {
                          AppSecondaryButton({
                            label: t('home.createWorkspace.cancelClone'),
                            destructive: true,
                            onTap: () => {
                              void this.cancelActiveClone();
                            }
                          })
                        }
                        .layoutWeight(1)
                      }
                      Column() {
                        AppPrimaryButton({
                          label: this.admittingRepo
                            ? (this.admissionMode === 'clone'
                              ? t('home.createWorkspace.cloningAction')
                              : t('home.createWorkspace.addingRepoAction'))
                            : (this.admissionMode === 'clone'
                              ? t('home.createWorkspace.cloneAction')
                              : t('home.createWorkspace.addRepoAction')),
                          isEnabled: this.canSubmitAdmission(),
                          loading: this.admittingRepo,
                          onTap: () => {
                            void this.submitRepoAdmission();
                          }
                        })
                      }
                      .layoutWeight(1)
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(AppSpacing.MD)
                  .backgroundColor($r('app.color.orca_sheet_group'))
                  .borderRadius(AppRadius.SURFACE)
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                }

                if (this.loadingRepos) {
                  AppLoadingBanner({ compact: true, inline: true })
                }

                if (this.gitRepos().length === 0 && !this.loadingRepos) {
                  Text(t('home.createWorkspace.noGitRepos'))
                    .fontSize($r('app.float.orca_footnote_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                } else {
                  AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardColor: $r('app.color.orca_sheet_group'), showBorder: false }) {
                    ForEach(this.gitRepos(), (repo: RepoCatalogOption, idx: number) => {
                      AppSelectRow({
                        title: repo.value,
                        subtitle: repo.path,
                        selected: this.selectedGitRepoId === repo.id,
                        grouped: true,
                        showDivider: idx < this.gitRepos().length - 1,
                        onTap: () => {
                          this.selectedGitRepoId = repo.id;
                          void this.refreshHooksSummary();
                        }
                      })
                    }, (repo: RepoCatalogOption) => `git-repo:${repo.id}`)
                  }
                }
              } else {
                Text(t('home.createWorkspace.folderLocation'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')

                if (this.loadingRepos) {
                  AppLoadingBanner({ compact: true, inline: true })
                }

                if (this.folderRepos().length > 0) {
                  AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardColor: $r('app.color.orca_sheet_group'), showBorder: false }) {
                    ForEach(this.folderRepos(), (repo: RepoCatalogOption, idx: number) => {
                      AppSelectRow({
                        title: repo.value,
                        subtitle: repo.path,
                        selected: this.selectedFolderRepoId === repo.id,
                        leadingSymbol: $r('sys.symbol.folder'),
                        grouped: true,
                        showDivider: idx < this.folderRepos().length - 1,
                        onTap: () => {
                          this.selectedFolderRepoId = repo.id;
                          this.folderPath = repo.path;
                        }
                      })
                    }, (repo: RepoCatalogOption) => `folder-repo:${repo.id}`)
                  }
                }

                AppTextField({
                  label: t('home.createWorkspace.folderPath'),
                  value: this.folderPath,
                  placeholder: t('home.createWorkspace.folderPathPlaceholder'),
                  fieldRadius: AppRadius.SURFACE,
                  fieldBg: $r('app.color.orca_sheet_group'),
                  showClearButton: true,
                  onChange: (value: string) => {
                    this.folderPath = value;
                    const match = this.folderRepos().find((r: RepoCatalogOption) => r.path === value.trim());
                    if (match) {
                      this.selectedFolderRepoId = match.id;
                    } else if (this.folderRepos().length === 0) {
                      this.selectedFolderRepoId = '';
                    }
                  }
                })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 4. Workspace Name & Base Branch
          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: AppSpacing.MD }) {
              Text(t('home.createWorkspace.workspaceName'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')

              Row({ space: AppSpacing.SM }) {
                Column() {
                  AppTextField({
                    value: this.workspaceName,
                    placeholder: t('home.createWorkspace.workspaceNamePlaceholder'),
                    maxLength: 80,
                    fieldRadius: AppRadius.SURFACE,
                    fieldBg: $r('app.color.orca_sheet_group'),
                    onChange: (value: string) => {
                      if (value !== this.workspaceName) {
                        this.workspaceName = value;
                        this.nameWasGenerated = false;
                      }
                    }
                  })
                }
                .layoutWeight(1)

                Button({ type: ButtonType.Capsule }) {
                  Row({ space: AppSpacing.XS }) {
                    SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                      .fontSize(AppIconSize.MD)
                      .fontColor([appAccent.accent])
                    Text(t('home.createWorkspace.suggest'))
                      .fontSize($r('app.float.orca_buttoncompact_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(appAccent.accent)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .height(44)
                .padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.orca_accent'))
                .accessibilityText(t('home.createWorkspace.suggestA11y'))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  systemKits.haptics.impact('light');
                  this.applySuggestedName(this.selectedHostId);
                })
              }
              .width('100%')

              if (this.isGitMode) {
                AppTextField({
                  label: t('home.createWorkspace.baseBranch'),
                  value: this.baseBranch,
                  placeholder: t('home.createWorkspace.baseBranchPlaceholder'),
                  fieldRadius: AppRadius.SURFACE,
                  fieldBg: $r('app.color.orca_sheet_group'),
                  showClearButton: true,
                  onChange: (value: string) => {
                    this.baseBranch = value;
                  },
                  onSubmit: () => {
                    void this.refreshHooksSummary();
                  }
                })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 5. Startup Agent & Initial Prompt / Note
          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: AppSpacing.MD }) {
              Text(t('home.createWorkspace.startupAgent'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')

              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) } }) {
                ForEach(this.availableAgentIds(), (agentId: string) => {
                  AppFilterChip({
                    label: this.agentLabel(agentId),
                    selected: this.selectedAgentId === agentId,
                    onTap: () => {
                      this.selectedAgentId = agentId;
                    }
                  })
                }, (agentId: string) => `ws-agent:${agentId}`)
              }
              .width('100%')

              AppTextArea({
                label: t('home.createWorkspace.initialPrompt'),
                value: this.initialPrompt,
                placeholder: t('home.createWorkspace.initialPromptPlaceholder'),
                areaHeight: 88,
                maxLength: 2000,
                fieldRadius: AppRadius.SURFACE,
                fieldBg: $r('app.color.orca_sheet_group'),
                onChange: (value: string) => {
                  this.initialPrompt = value;
                }
              })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 6. Setup Hooks (Git Worktree)
          if (this.isGitMode) {
            AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
              Column({ space: 10 }) {
                Row() {
                  Text(t('home.createWorkspace.setupHooks'))
                    .fontSize($r('app.float.orca_sectionheader_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_muted'))
                    .layoutWeight(1)
                  if (this.loadingHooks) {
                    AppLoadingBanner({ compact: true, inline: true })
                  }
                }
                .width('100%')

                if (this.hooksSummary.hasSetup) {
                  Text(this.hooksSummary.command)
                    .width('100%')
                    .fontSize($r('app.float.orca_codedense_size'))
                    .fontFamily(AppTypography.MONO_FAMILY)
                    .fontColor($r('app.color.orca_foreground'))
                    .padding(AppSpacing.MD)
                    .backgroundColor($r('app.color.orca_panel'))
                    .borderRadius(AppRadius.CONTROL)
                    .border({ width: 0.5, color: $r('app.color.orca_border') })
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                } else {
                  Text(t('home.createWorkspace.noSetupHook'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                }

                Row({ space: AppSpacing.SM }) {
                  ForEach(SETUP_DECISION_OPTIONS, (opt: SetupOptionItem) => {
                    Column() {
                      AppFilterChip({
                        label: t(opt.labelKey),
                        selected: this.setupDecision === opt.id,
                        fullWidth: true,
                        onTap: () => {
                          this.setupDecision = opt.id;
                        }
                      })
                    }
                    .layoutWeight(1)
                  }, (opt: SetupOptionItem) => `hook:${opt.id}`)
                }
                .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
        }
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.LG, bottom: AppSpacing.LGX })
        .width('100%')
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

      Divider().color($r('app.color.orca_separator')).strokeWidth(0.5)

      Row({ space: AppSpacing.MD }) {
        Column() {
          AppSecondaryButton({
            label: t('common.cancel'),
            onTap: () => this.onClose()
          })
        }
        .layoutWeight(1)

        Column() {
          AppPrimaryButton({
            label: this.submitting ? t('home.createWorkspace.creating') : t('home.createWorkspace.create'),
            isEnabled: this.canSubmit(),
            loading: this.submitting,
            onTap: () => {
              void this.submitCreate();
            }
          })
        }
        .layoutWeight(1.4)
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.LG)
      })
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)

      Column().width(0).height(0)
        .bindSheet(
          this.folderBrowserOpen!!,
          this.folderBrowserSheetBuilder(),
          appSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE, () => {
            this.folderBrowserOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_sheet_surface'))
  }
}
