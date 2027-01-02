import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { buildCodeHostAgentPrompt } from '../../application/code-host/code-host-agent-handoff';
import { codeHostStore } from '../../application/code-host/code-host-store';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { ShellStore } from '../../state/ShellStore';
import { appSheetOptions } from '../../ui/AppSheet';
import {
  CodeHostChangedFile,
  CodeHostCheckRun,
  CodeHostComment,
  CodeHostIssueDetail,
  CodeHostPullRequestDetail,
  CodeHostReviewEvent,
  redactCodeHostSecrets,
  summarizeCheckRuns
} from '../../application/code-host/code-host-types';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { buildI18nParams } from '../../state/SettingsState';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppPillTone,
  AppPrimaryButton,
  AppSecondaryButton,
  AppSkeletonCard,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import {
  AppRadius,
  AppSpacing,
  AppTypography,
  safeBottomInset
} from '../../ui/AppTheme';
import { showToastMessage } from '../../ui/Feedback';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { resolveUnifiedDiffLineKind } from '../source-control/source-control-model';

type DetailSubTab = 'overview' | 'files' | 'comments';

@ComponentV2
export struct CodeHostDetailSheet {
  @Param shell: ShellStore = new ShellStore();
  @Param repoFullName: string = '';
  @Param itemNumber: number = 0;
  @Param isPullRequest: boolean = true;
  @Param embedded: boolean = false;
  @Event onClose: () => void = () => {};

  @Local private subTab: DetailSubTab = 'overview';
  @Local private handoffPickerOpen: boolean = false;
  @Local private loading: boolean = false;
  @Local private errorText: string = '';
  @Local private prDetail: CodeHostPullRequestDetail | null = null;
  @Local private issueDetail: CodeHostIssueDetail | null = null;
  @Local private checks: CodeHostCheckRun[] = [];
  @Local private files: CodeHostChangedFile[] = [];
  @Local private comments: CodeHostComment[] = [];
  @Local private expandedFile: string = '';
  @Local private commentInput: string = '';
  @Local private submitting: boolean = false;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private loadGen: number = 0;

  @Monitor('repoFullName', 'itemNumber', 'isPullRequest')
  onTargetChanged(): void {
    this.subTab = 'overview';
    this.expandedFile = '';
    this.commentInput = '';
    this.prDetail = null;
    this.issueDetail = null;
    this.checks = [];
    this.files = [];
    this.comments = [];
    this.errorText = '';
    void this.loadAll();
  }

  aboutToAppear(): void {
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    void this.loadAll();
  }

  private async loadAll(): Promise<void> {
    if (!this.repoFullName || this.itemNumber <= 0) {
      this.loading = false;
      return;
    }
    const gen = ++this.loadGen;
    this.loading = true;
    this.errorText = '';
    try {
      if (this.isPullRequest) {
        const detail = await codeHostStore.loadPullRequestDetail(this.repoFullName, this.itemNumber);
        if (gen !== this.loadGen) {
          return;
        }
        this.prDetail = detail;
        if (detail) {
          const checks = await codeHostStore.loadCheckRuns(this.repoFullName, detail.headSha, this.itemNumber);
          if (gen !== this.loadGen) {
            return;
          }
          this.checks = checks;
        }
        const files = await codeHostStore.loadPullRequestFiles(this.repoFullName, this.itemNumber);
        if (gen !== this.loadGen) {
          return;
        }
        this.files = files;
      } else {
        const issue = await codeHostStore.loadIssueDetail(this.repoFullName, this.itemNumber);
        if (gen !== this.loadGen) {
          return;
        }
        this.issueDetail = issue;
      }
      const comments = await codeHostStore.loadComments(this.repoFullName, this.itemNumber);
      if (gen !== this.loadGen) {
        return;
      }
      this.comments = comments;
    } catch (err) {
      if (gen !== this.loadGen) {
        return;
      }
      this.errorText = redactCodeHostSecrets(err instanceof Error ? err.message : String(err));
    } finally {
      if (gen === this.loadGen) {
        this.loading = false;
      }
    }
  }

  private activeTitle(): string {
    if (this.isPullRequest && this.prDetail) {
      return this.prDetail.title;
    }
    if (!this.isPullRequest && this.issueDetail) {
      return this.issueDetail.title;
    }
    return `#${this.itemNumber}`;
  }

  private activeUrl(): string {
    return this.isPullRequest ? (this.prDetail?.htmlUrl ?? '') : (this.issueDetail?.htmlUrl ?? '');
  }

  private activeBody(): string {
    const raw = this.isPullRequest ? (this.prDetail?.body ?? '') : (this.issueDetail?.body ?? '');
    return raw.trim().length > 0 ? raw : t('codehost.noDescription');
  }

  private buildPromptText(): string {
    return buildCodeHostAgentPrompt({
      kind: this.isPullRequest ? 'pr' : 'issue',
      repoFullName: this.repoFullName,
      number: this.itemNumber,
      title: this.activeTitle(),
      url: this.activeUrl(),
      body: this.activeBody(),
      headRef: this.isPullRequest ? this.prDetail?.headRef : undefined,
      baseRef: this.isPullRequest ? this.prDetail?.baseRef : undefined
    });
  }

  private copyAgentPrompt(): void {
    const prompt = this.buildPromptText();
    try {
      pasteboard.getSystemPasteboard().setDataSync(
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, prompt)
      );
      systemKits.haptics.notify('success');
      showToastMessage(t('codehost.agentPromptCopied'), 1800, this.getUIContext());
    } catch {
      // Ignore clipboard write errors
    }
  }

  private handoffToHost(host: UnifiedHostSummary): void {
    this.copyAgentPrompt();
    this.handoffPickerOpen = false;
    this.onClose();
    if (host.backend === 'orca') {
      this.shell.onRouteCommand?.({ kind: 'host', hostId: host.hostId });
    } else {
      this.shell.onRouteCommand?.({
        kind: 'protocol-host',
        backend: host.backend,
        hostId: host.hostId
      });
    }
  }

  private openInBrowser(): void {
    const url = this.activeUrl();
    if (!url || !this.hostContext) {
      return;
    }
    this.hostContext.openLink(url).catch(() => {});
  }

  private async submitComment(): Promise<void> {
    if (!this.commentInput.trim() || this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      await codeHostStore.createComment(this.repoFullName, this.itemNumber, this.commentInput);
      this.commentInput = '';
      showToastMessage(t('codehost.commentSubmitted'), 1600, this.getUIContext());
      this.comments = await codeHostStore.loadComments(this.repoFullName, this.itemNumber);
    } catch (err) {
      this.errorText = redactCodeHostSecrets(err instanceof Error ? err.message : String(err));
    } finally {
      this.submitting = false;
    }
  }

  private confirmReview(event: CodeHostReviewEvent, label: string): void {
    this.getUIContext().showAlertDialog({
      title: t('codehost.confirmReviewTitle', buildI18nParams('action', label)),
      message: t('codehost.confirmReviewMessage', buildI18nParams('number', this.itemNumber)),
      primaryButton: {
        value: t('common.cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: label,
        action: () => {
          void this.performReview(event);
        }
      }
    });
  }

  private async performReview(event: CodeHostReviewEvent): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      await codeHostStore.submitReview(this.repoFullName, this.itemNumber, event, this.commentInput);
      this.commentInput = '';
      showToastMessage(t('codehost.reviewSubmitted'), 1800, this.getUIContext());
      this.comments = await codeHostStore.loadComments(this.repoFullName, this.itemNumber);
    } catch (err) {
      this.errorText = redactCodeHostSecrets(err instanceof Error ? err.message : String(err));
    } finally {
      this.submitting = false;
    }
  }

  private checkTone(run: CodeHostCheckRun): AppPillTone {
    if (run.status !== 'completed') {
      return 'working';
    }
    if (run.conclusion === 'success' || run.conclusion === 'skipped' || run.conclusion === 'neutral') {
      return 'done';
    }
    return 'destructive';
  }

  private diffLineColor(line: string): Resource {
    const kind = resolveUnifiedDiffLineKind(line);
    if (kind === 'add') {
      return $r('app.color.orca_git_added');
    }
    if (kind === 'del') {
      return $r('app.color.orca_git_deleted');
    }
    if (kind === 'hunk') {
      return $r('app.color.orca_muted');
    }
    return $r('app.color.orca_foreground');
  }

  @Builder
  private overviewBody() {
    Column({ space: AppSpacing.MD }) {
      AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
        Column({ space: AppSpacing.SM }) {
          Text(this.activeTitle())
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')

          if (this.isPullRequest && this.prDetail) {
            Text(`${this.prDetail.headRef} → ${this.prDetail.baseRef}  ·  +${this.prDetail.additions} -${this.prDetail.deletions}`)
              .fontSize($r('app.float.orca_meta_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .width('100%')
          }

          Row({ space: AppSpacing.SM }) {
            AppPrimaryButton({
              label: t('codehost.handoffToAgent'),
              fullWidth: false,
              buttonHeight: 34,
              onTap: () => {
                this.handoffPickerOpen = true;
              }
            })
            AppSecondaryButton({
              label: t('codehost.copyAgentPrompt'),
              fullWidth: false,
              buttonHeight: 34,
              onTap: () => this.copyAgentPrompt()
            })
            if (this.activeUrl().length > 0) {
              AppSecondaryButton({
                label: t('codehost.openInBrowser'),
                fullWidth: false,
                buttonHeight: 34,
                onTap: () => this.openInBrowser()
              })
            }
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      if (this.isPullRequest && this.checks.length > 0) {
        AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
          Column({ space: AppSpacing.XS }) {
            Text(
              `${t('codehost.checksTitle')} (${summarizeCheckRuns(this.checks).passed}/${summarizeCheckRuns(this.checks).total})`
            )
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .width('100%')

            ForEach(
              this.checks,
              (run: CodeHostCheckRun) => {
                Row({ space: AppSpacing.SM }) {
                  Text(run.name)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  AppStatusPill({
                    label: run.status === 'completed' ? (run.conclusion || 'done') : run.status,
                    tone: this.checkTone(run)
                  })
                }
                .width('100%')
              },
              (run: CodeHostCheckRun) => String(run.id)
            )
          }
          .width('100%')
        }
      }

      AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
        Text(this.activeBody())
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      }
    }
    .width('100%')
  }

  @Builder
  private filesBody() {
    Column({ space: AppSpacing.SM }) {
      ForEach(
        this.files,
        (file: CodeHostChangedFile) => {
          AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
            Column({ space: AppSpacing.XS }) {
              Row({ space: AppSpacing.SM }) {
                Text(file.filename)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontColor($r('app.color.orca_foreground'))
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`+${file.additions} -${file.deletions}`)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontColor(appAccent.accent)
              }
              .width('100%')
              .onClick(() => {
                this.expandedFile = this.expandedFile === file.filename ? '' : file.filename;
              })

              if (this.expandedFile === file.filename && file.patch.length > 0) {
                Scroll() {
                  Column({ space: 1 }) {
                    ForEach(
                      file.patch.split('\n'),
                      (line: string, idx: number) => {
                        Text(line || ' ')
                          .fontSize(11)
                          .fontFamily(AppTypography.MONO_FAMILY)
                          .fontColor(this.diffLineColor(line))
                          .width('100%')
                      },
                      (_line: string, idx: number) => `${file.filename}:${idx}`
                    )
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
                .padding(AppSpacing.XS)
                .backgroundColor($r('app.color.orca_chat_panel'))
                .borderRadius(AppRadius.TILE)
                  .edgeEffect(EdgeEffect.Spring)
              }
            }
            .width('100%')
          }
        },
        (file: CodeHostChangedFile) => file.filename
      )
    }
    .width('100%')
  }

  @Builder
  private commentsBody() {
    Column({ space: AppSpacing.SM }) {
      if (this.comments.length === 0) {
        Text(t('codehost.noComments'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .width('100%')
          .padding(AppSpacing.MD)
      } else {
        ForEach(
          this.comments,
          (c: CodeHostComment) => {
            AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
              Column({ space: AppSpacing.XS }) {
                Text(`@${c.author}`)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.accent)
                Text(c.body)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_foreground'))
                  .copyOption(CopyOptions.LocalDevice)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          },
          (c: CodeHostComment) => String(c.id)
        )
      }
    }
    .width('100%')
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      if (this.embedded) {
        Row({ space: AppSpacing.SM }) {
          Text(`${this.repoFullName} #${this.itemNumber}`)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          AppStatusPill({
            label: this.isPullRequest ? 'PR' : 'Issue',
            tone: 'accent'
          })
        }
        .width('100%')
        .padding({
          top: this.windowMetrics.statusBarHeightVp + AppSpacing.MD,
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          bottom: AppSpacing.XS
        })
        .alignItems(VerticalAlign.Center)
      } else {
        AppSheetHeader({
          title: `${this.repoFullName} #${this.itemNumber}`,
          cancelLabel: t('common.close'),
          onCancel: () => this.onClose()
        })
      }

      Row({ space: AppSpacing.XS }) {
        AppFilterChip({
          label: t('codehost.tabOverview'),
          selected: this.subTab === 'overview',
          chipHeight: 34,
          onTap: () => {
            this.subTab = 'overview';
          }
        })
        if (this.isPullRequest) {
          AppFilterChip({
            label: `${t('codehost.tabFiles')} (${this.files.length})`,
            selected: this.subTab === 'files',
            chipHeight: 34,
            onTap: () => {
              this.subTab = 'files';
            }
          })
        }
        AppFilterChip({
          label: `${t('codehost.tabComments')} (${this.comments.length})`,
          selected: this.subTab === 'comments',
          chipHeight: 34,
          onTap: () => {
            this.subTab = 'comments';
          }
        })
      }
      .width('100%')
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG })

      if (this.errorText.length > 0) {
        Column() {
          AppInlineBanner({ message: this.errorText, tone: 'error', dismissible: true, onDismiss: () => { this.errorText = ''; } })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
      }

      if (this.loading) {
        Column() {
          AppSkeletonCard({ rowCount: 4, showAvatar: false })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
        .layoutWeight(1)
      } else {
        Scroll() {
          Column() {
            if (this.subTab === 'overview') {
              this.overviewBody()
            } else if (this.subTab === 'files') {
              this.filesBody()
            } else {
              this.commentsBody()
            }
          }
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.LG })
        }
        .layoutWeight(1)
        .width('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }

      if (this.subTab === 'comments' && !codeHostStore.isReadOnlyMode()) {
        Column({ space: AppSpacing.XS }) {
          AppTextField({
            value: this.commentInput,
            placeholder: t('codehost.commentPlaceholder'),
            fieldHeight: 42,
            onChange: (val: string) => {
              this.commentInput = val;
            }
          })
          Row({ space: AppSpacing.XS }) {
            AppPrimaryButton({
              label: t('codehost.sendComment'),
              fullWidth: false,
              buttonHeight: 36,
              loading: this.submitting,
              isEnabled: !this.submitting && this.commentInput.trim().length > 0,
              onTap: () => void this.submitComment()
            })
            if (this.isPullRequest) {
              AppSecondaryButton({
                label: t('codehost.approve'),
                fullWidth: false,
                buttonHeight: 36,
                isEnabled: !this.submitting,
                onTap: () => this.confirmReview('APPROVE', t('codehost.approve'))
              })
              AppSecondaryButton({
                label: t('codehost.requestChanges'),
                fullWidth: false,
                buttonHeight: 36,
                isEnabled: !this.submitting,
                onTap: () => this.confirmReview('REQUEST_CHANGES', t('codehost.requestChanges'))
              })
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding({
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          top: AppSpacing.SM,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.MD)
        })
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: { top: 0.5 }, color: $r('app.color.orca_separator') })
      }
      Column().width(0).height(0)
        .bindSheet(
          this.handoffPickerOpen!!,
          this.handoffPickerSheet(),
          appSheetOptions(this.windowMetrics.windowBreakpoint, SheetSize.MEDIUM, () => {
            this.handoffPickerOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private handoffPickerSheet() {
    Column({ space: AppSpacing.SM }) {
      AppSheetHeader({
        title: t('codehost.selectAgentHost'),
        cancelLabel: t('common.cancel'),
        onCancel: () => {
          this.handoffPickerOpen = false;
        }
      })
      if (this.shell.listAllHosts().length === 0) {
        Text(t('codehost.noAgentHosts'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .padding(AppSpacing.LG)
      } else {
        List({ space: AppSpacing.XS }) {
          ForEach(
            this.shell.listAllHosts(),
            (host: UnifiedHostSummary) => {
              ListItem() {
                AppGroupedCard({ cardRadius: AppRadius.CONTROL, cardPadding: AppSpacing.MD }) {
                  Row({ space: AppSpacing.SM }) {
                    Column({ space: 2 }) {
                      Text(host.name)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                      Text(host.backend)
                        .fontSize($r('app.float.orca_badge_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    AppStatusPill({
                      label: host.connected ? t('settings.harmony.menu.on') : t('settings.harmony.menu.off'),
                      tone: host.connected ? 'done' : 'muted'
                    })
                  }
                  .width('100%')
                  .onClick(() => this.handoffToHost(host))
                }
              }
            },
            (host: UnifiedHostSummary) => `${host.backend}:${host.hostId}`
          )
        }
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.LG })
        .layoutWeight(1)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .height('100%')
  }
}
