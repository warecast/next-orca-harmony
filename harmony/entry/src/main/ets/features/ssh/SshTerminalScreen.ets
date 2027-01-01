import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { OverviewLiveState, OverviewSessionItem } from '../../application/terminal-overview-model';
import { UnifiedInboxItem } from '../../application/unified-inbox';
import { toBase64 } from '../../security/byte-codec';
import { SshTerminalHeaderSnapshot } from '../../backends/core/backend-plugin-runtime';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { PickedAttachment } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { appSheetOptions } from '../../ui/AppSheet';
import { showToastMessage } from '../../ui/Feedback';
import { AppLiveState } from '../../ui/AppStatusIndicator';
import { TerminalOverviewSheet } from '../terminal/TerminalOverviewSheet';
import { TerminalPane } from '../terminal/TerminalPane';

const MAX_UPLOAD_BYTES = 8 * 1024 * 1024;

function toLiveState(state: string): AppLiveState {
  if (state === 'needs_you') {
    return 'needs_you';
  }
  if (state === 'working') {
    return 'working';
  }
  if (state === 'error') {
    return 'error';
  }
  if (state === 'completed') {
    return 'completed';
  }
  return 'idle';
}

function toOverviewLiveState(state: string): OverviewLiveState {
  if (state === 'needs_you') {
    return 'needs_you';
  }
  if (state === 'working') {
    return 'working';
  }
  if (state === 'error') {
    return 'error';
  }
  if (state === 'completed') {
    return 'completed';
  }
  return 'idle';
}

/**
 * Shared SSH terminal screen hosting any BackendPlugin with getTerminalDriver()
 * and optional getSshTerminalActions() (interrupt, kill, file upload, sibling pane chips).
 */
@ComponentV2
export struct SshTerminalContent {
  @Param shell: ShellStore = new ShellStore();
  @Param backend: string = '';
  @Param hostId: string = '';
  @Param targetId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.15;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = true;
  @Param showBack: boolean = false;
  @Param hideHeader: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onKilled: () => void = () => {};
  @Event onImmersiveChange: (immersive: boolean) => void = () => {};

  @Local private draftText: string = '';
  @Local private sending: boolean = false;
  @Local private attaching: boolean = false;
  @Local private immersive: boolean = false;
  @Local private currentTargetId: string = '';
  @Local private overviewOpen: boolean = false;

  aboutToAppear(): void {
    this.currentTargetId = this.targetId;
    if (this.shell.settingsState.terminalMarkdownComposer) {
      this.shell.settingsState.setTerminalMarkdownComposer(false);
    }
  }

  aboutToDisappear(): void {
    if (this.immersive) {
      this.onImmersiveChange(false);
    }
  }

  @Monitor('targetId')
  private onTargetIdChanged(): void {
    if (this.targetId.length > 0 && this.targetId !== this.currentTargetId) {
      this.currentTargetId = this.targetId;
    }
  }

  private effectiveTargetId(): string {
    return this.currentTargetId || this.targetId;
  }

  private get snapshot(): SshTerminalHeaderSnapshot {
    const _rev = this.shell.rev;
    void _rev;
    const actions = this.shell.getPlugin(this.backend)?.getSshTerminalActions?.();
    if (!actions) {
      return {
        title: this.effectiveTargetId(),
        subtitle: '',
        badgeText: '',
        badgeTone: 'muted',
        liveState: 'idle',
        siblingTargets: [],
        canInterrupt: false,
        canKill: false,
        canUploadFile: false
      };
    }
    return actions.getSnapshot(this.hostId, this.effectiveTargetId());
  }

  private async sendText(text: string, enter: boolean): Promise<void> {
    if (!text && !enter) {
      return;
    }
    const driver = this.shell.getTerminalDriver(this.backend, this.hostId);
    if (!driver) {
      return;
    }
    this.sending = true;
    try {
      const payload = enter ? `${text}\r` : text;
      const ok = await driver.sendInput(this.effectiveTargetId(), payload, false);
      if (ok) {
        this.draftText = '';
      }
    } finally {
      this.sending = false;
    }
  }

  private async sendSequence(bytes: string): Promise<void> {
    const driver = this.shell.getTerminalDriver(this.backend, this.hostId);
    if (!driver) {
      return;
    }
    await driver.sendInput(this.effectiveTargetId(), bytes, false);
  }

  private async sendMarkdownDraft(rawDraft: string, payload: string, enter: boolean): Promise<boolean> {
    void rawDraft;
    const driver = this.shell.getTerminalDriver(this.backend, this.hostId);
    if (!driver) {
      return false;
    }
    this.sending = true;
    try {
      const out = enter ? `${payload}\r` : payload;
      return await driver.sendInput(this.effectiveTargetId(), out, false);
    } finally {
      this.sending = false;
    }
  }

  private async handleInterrupt(): Promise<void> {
    const actions = this.shell.getPlugin(this.backend)?.getSshTerminalActions?.();
    if (!actions?.interrupt) {
      return;
    }
    systemKits.haptics.impact('medium');
    try {
      await actions.interrupt(this.hostId, this.effectiveTargetId());
      showToastMessage(t('ssh.terminal.interrupted'), 1600, this.getUIContext());
    } catch (err) {
      showToastMessage(err instanceof Error ? err.message : String(err), 2000, this.getUIContext());
    }
  }

  private confirmKill(): void {
    const actions = this.shell.getPlugin(this.backend)?.getSshTerminalActions?.();
    if (!actions?.kill) {
      return;
    }
    try {
      this.getUIContext().showAlertDialog({
        title: t('ssh.host.killConfirmTitle'),
        message: t('ssh.host.killConfirmBody'),
        primaryButton: {
          value: t('common.cancel'),
          action: () => {}
        },
        secondaryButton: {
          value: t('ssh.host.actionKill'),
          fontColor: $r('app.color.orca_destructive'),
          action: () => {
            void actions.kill?.(this.hostId, this.effectiveTargetId()).then(() => {
              this.onKilled();
            }).catch((err: Error) => {
              showToastMessage(err.message, 2000, this.getUIContext());
            });
          }
        }
      });
    } catch {
      // Ignore dialog errors
    }
  }

  private overviewItems(): OverviewSessionItem[] {
    const items: OverviewSessionItem[] = [];
    const seen = new Set<string>();
    const snap = this.snapshot;
    const currentKey = `${this.backend}:${this.hostId}:${this.effectiveTargetId()}`;
    seen.add(currentKey);
    items.push({
      key: currentKey,
      kind: 'terminal',
      backend: this.backend,
      hostId: this.hostId,
      hostName: snap.subtitle,
      workspaceId: '',
      workspaceName: snap.title,
      targetId: this.effectiveTargetId(),
      title: snap.title || this.effectiveTargetId(),
      subtitle: snap.subtitle,
      agentType: '',
      liveState: toOverviewLiveState(snap.liveState),
      statusLabel: snap.badgeText || t('terminal.pane.statusIdle'),
      isActive: true,
      previewLines: [],
      activityAt: Date.now()
    });
    for (let i = 0; i < snap.siblingTargets.length; i++) {
      const chip = snap.siblingTargets[i];
      const key = `${this.backend}:${this.hostId}:${chip.targetId}`;
      if (seen.has(key)) {
        continue;
      }
      seen.add(key);
      items.push({
        key,
        kind: 'terminal',
        backend: this.backend,
        hostId: this.hostId,
        hostName: snap.subtitle,
        workspaceId: '',
        workspaceName: chip.label,
        targetId: chip.targetId,
        title: chip.label,
        subtitle: snap.subtitle,
        agentType: '',
        liveState: chip.needsYou ? 'needs_you' : (chip.working ? 'working' : 'idle'),
        statusLabel: chip.needsYou
          ? t('terminal.pane.statusNeedsYou')
          : (chip.working ? t('terminal.pane.statusWorking') : t('terminal.pane.statusIdle')),
        isActive: chip.active,
        previewLines: [],
        activityAt: 0
      });
    }
    const extItems: UnifiedInboxItem[] = this.shell.collectUnifiedInbox();
    for (let i = 0; i < extItems.length; i++) {
      const ext = extItems[i];
      const target = ext.terminalAddress || ext.pane;
      const key = `${ext.backend}:${ext.hostId}:${target}`;
      if (seen.has(key) || ext.isFinished) {
        continue;
      }
      seen.add(key);
      items.push({
        key,
        kind: ext.agentType && ext.agentType.length > 0 ? 'agent' : 'terminal',
        backend: ext.backend,
        hostId: ext.hostId,
        hostName: ext.hostName,
        workspaceId: ext.workspace,
        workspaceName: ext.groupName || ext.directory || ext.workspace,
        targetId: target,
        title: ext.title,
        subtitle: ext.subtitle,
        agentType: ext.agentType ?? '',
        liveState: toOverviewLiveState(ext.attention === 'done' ? 'completed' : ext.attention),
        statusLabel: ext.attention === 'needs_you'
          ? t('terminal.pane.statusNeedsYou')
          : (ext.attention === 'working'
            ? t('terminal.pane.statusWorking')
            : (ext.attention === 'error'
              ? t('terminal.pane.statusError')
              : (ext.attention === 'done' ? t('terminal.pane.statusDone') : t('terminal.pane.statusIdle')))),
        isActive: false,
        previewLines: ext.preview ? [ext.preview] : [],
        activityAt: ext.activityAt
      });
    }
    return items;
  }

  private async uploadPickedAttachment(item: PickedAttachment): Promise<void> {
    const actions = this.shell.getPlugin(this.backend)?.getSshTerminalActions?.();
    if (!actions?.uploadFile) {
      return;
    }
    if (item.sizeBytes > MAX_UPLOAD_BYTES) {
      showToastMessage(t('ssh.terminal.photoTooLarge'), 2200, this.getUIContext());
      return;
    }
    const file = fileIo.openSync(item.uri, fileIo.OpenMode.READ_ONLY);
    let rawBytes = new Uint8Array(0);
    try {
      const size = fileIo.statSync(file.fd).size;
      if (size > MAX_UPLOAD_BYTES) {
        showToastMessage(t('ssh.terminal.photoTooLarge'), 2200, this.getUIContext());
        return;
      }
      const buf = new ArrayBuffer(size);
      fileIo.readSync(file.fd, buf);
      rawBytes = new Uint8Array(buf);
    } finally {
      fileIo.closeSync(file);
    }
    const remotePath = await actions.uploadFile(
      this.hostId,
      this.effectiveTargetId(),
      item.name || 'image.png',
      toBase64(rawBytes)
    );
    if (remotePath.length > 0) {
      this.draftText = this.draftText.length > 0 ? `${this.draftText} ${remotePath}` : remotePath;
      showToastMessage(
        t('ssh.terminal.photoUploaded', buildI18nParams('path', remotePath)),
        2200,
        this.getUIContext()
      );
    }
  }

  private async handleCapturePhoto(): Promise<void> {
    const actions = this.shell.getPlugin(this.backend)?.getSshTerminalActions?.();
    if (this.attaching || !actions?.uploadFile || !systemKits.photos.capturePhoto) {
      return;
    }
    this.attaching = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const item = await systemKits.photos.capturePhoto(ctx);
      if (item) {
        await this.uploadPickedAttachment(item);
      }
    } catch (err) {
      showToastMessage(err instanceof Error ? err.message : String(err), 2000, this.getUIContext());
    } finally {
      this.attaching = false;
    }
  }

  @Builder
  private overviewSheetBuilder() {
    TerminalOverviewSheet({
      items: this.overviewItems(),
      subtitle: this.snapshot.subtitle,
      isDark: this.isDark,
      breakpoint: getWindowMetrics().windowBreakpoint,
      canCreateAgent: false,
      canCreateTerminal: false,
      onSelectItem: (item: OverviewSessionItem) => {
        this.overviewOpen = false;
        if (item.backend === this.backend && item.hostId === this.hostId) {
          this.currentTargetId = item.targetId;
        } else {
          this.shell.onRouteCommand?.({
            kind: 'protocol-terminal',
            backend: item.backend,
            hostId: item.hostId,
            targetId: item.targetId
          });
        }
      },
      onClose: () => {
        this.overviewOpen = false;
      },
      onHapticTap: () => {
        systemKits.haptics.impact('selection');
      }
    })
  }

  private async handleAttachFile(): Promise<void> {
    const actions = this.shell.getPlugin(this.backend)?.getSshTerminalActions?.();
    if (this.attaching || !actions?.uploadFile) {
      return;
    }
    this.attaching = true;
    try {
      const picked: PickedAttachment[] = await systemKits.photos.pickMedia({ allowVideo: false, maxSelectNumber: 1 });
      if (picked.length === 0) {
        return;
      }
      const item: PickedAttachment = picked[0];
      if (item.sizeBytes > MAX_UPLOAD_BYTES) {
        showToastMessage(t('ssh.terminal.photoTooLarge'), 2200, this.getUIContext());
        return;
      }
      const file = fileIo.openSync(item.uri, fileIo.OpenMode.READ_ONLY);
      let rawBytes = new Uint8Array(0);
      try {
        const size = fileIo.statSync(file.fd).size;
        if (size > MAX_UPLOAD_BYTES) {
          showToastMessage(t('ssh.terminal.photoTooLarge'), 2200, this.getUIContext());
          return;
        }
        const buf = new ArrayBuffer(size);
        fileIo.readSync(file.fd, buf);
        rawBytes = new Uint8Array(buf);
      } finally {
        fileIo.closeSync(file);
      }
      const remotePath = await actions.uploadFile(
        this.hostId,
        this.effectiveTargetId(),
        item.name || 'image.png',
        toBase64(rawBytes)
      );
      if (remotePath.length > 0) {
        this.draftText = this.draftText.length > 0 ? `${this.draftText} ${remotePath}` : remotePath;
        showToastMessage(
          t('ssh.terminal.photoUploaded', buildI18nParams('path', remotePath)),
          2200,
          this.getUIContext()
        );
      }
    } catch (err) {
      showToastMessage(err instanceof Error ? err.message : String(err), 2200, this.getUIContext());
    } finally {
      this.attaching = false;
    }
  }

  build() {
    Column() {
      TerminalPane({
        stream: this.shell.getTerminalDriver(this.backend, this.hostId) ?? undefined,
        hostId: this.hostId,
        handle: this.effectiveTargetId(),
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
        showKeyDock: !this.immersive,
        topSafeInsetVp: this.hideHeader
          ? (this.immersive ? getWindowMetrics().statusBarHeightVp : 0)
          : getWindowMetrics().statusBarHeightVp,
        headerTitle: this.hideHeader ? '' : this.snapshot.title,
        headerSubtitle: this.hideHeader ? '' : this.snapshot.subtitle,
        headerHostName: this.hideHeader ? '' : (this.snapshot.hostName ?? ''),
        headerPath: this.hideHeader ? '' : (this.snapshot.cwdPath ?? ''),
        showHeaderBack: this.hideHeader ? false : this.showBack,
        canHeaderInterrupt: this.hideHeader ? false : this.snapshot.canInterrupt,
        canHeaderKill: this.hideHeader ? false : this.snapshot.canKill,
        onHeaderBack: () => this.onBack(),
        onHeaderInterrupt: () => {
          void this.handleInterrupt();
        },
        onHeaderKill: () => this.confirmKill(),
        markdownComposerEnabled: this.shell.settingsState.terminalMarkdownComposer,
        hiddenKeys: this.shell.settingsState.hiddenKeys,
        wideDockExpanded: this.shell.settingsState.wideDockExpanded,
        wideDockKeys: this.shell.settingsState.wideDockKeys,
        customKeys: this.shell.settingsState.customTerminalKeys,
        draftText: this.draftText,
        sending: this.sending,
        attaching: this.attaching,
        immersive: this.immersive,
        liveState: toLiveState(this.snapshot.liveState),
        toolbarConfig: this.shell.settingsState.getComposerToolbarForHost(`${this.backend}:${this.hostId}`),
        composerCapabilities: {
          canAdd: this.snapshot.canUploadFile,
          canTerminalLink: this.snapshot.siblingTargets.length > 1,
          canModel: false,
          canEffort: false,
          canVoice: false
        },
        linkedTerminalCount: this.snapshot.siblingTargets.length,
        showOverviewHandle: true,
        surfaceSnapshotId: `ssh-term-snap-${this.backend}-${this.hostId}`,
        overviewSnapshotKey: `${this.backend}:${this.hostId}:${this.effectiveTargetId()}`,
        canOpenSourceControl:
          this.shell.getPlugin(this.backend)?.canOpenSourceControl?.(
            this.hostId,
            this.effectiveTargetId()
          ) === true,
        onOpenOverview: () => {
          this.overviewOpen = true;
        },
        onOpenTerminalLink: () => {
          this.overviewOpen = true;
        },
        onOpenSourceControl: () => {
          this.shell.onRouteCommand?.({
            kind: 'protocol-source-control',
            backend: this.backend,
            hostId: this.hostId,
            targetId: this.effectiveTargetId(),
            title: this.snapshot.title
          });
        },
        onFontSizeChange: (nextSize: number) => this.onFontSizeChange(nextSize),
        onFontFamilyChange: (family: string) => {
          this.shell.settingsState.setTerminalFontFamily(family);
        },
        onToggleImmersive: () => {
          this.immersive = !this.immersive;
          this.onImmersiveChange(this.immersive);
        },
        onToggleMarkdownComposer: (enabled: boolean) => {
          this.shell.settingsState.setTerminalMarkdownComposer(enabled);
        },
        onAddCustomKey: (label: string, sequence: string, enter: boolean) => {
          this.shell.settingsState.addCustomTerminalKey(label, sequence, enter);
        },
        onRemoveCustomKey: (id: string) => {
          this.shell.settingsState.removeCustomTerminalKey(id);
        },
        onSendText: (text: string, enter: boolean) => {
          void this.sendText(text, enter);
        },
        onSendSequence: (bytes: string) => {
          void this.sendSequence(bytes);
        },
        onDraftChange: (val: string) => {
          this.draftText = val;
        },
        sendMarkdownDraft: (rawDraft: string, payload: string, enter: boolean) =>
          this.sendMarkdownDraft(rawDraft, payload, enter),
        onCopyText: (text: string) => {
          try {
            const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
            pasteboard.getSystemPasteboard().setDataSync(data);
            showToastMessage(t('ssh.terminal.copySuccess'), 1600, this.getUIContext());
          } catch {
            // Ignore clipboard errors
          }
        },
        onOpenLink: (url: string) => this.onOpenLink(url),
        onAttachImage: () => {
          void this.handleAttachFile();
        },
        onCapturePhoto: () => {
          void this.handleCapturePhoto();
        },
        onAttachFile: () => {
          void this.handleAttachFile();
        },
        onError: (msg: string) => {
          showToastMessage(msg, 2000, this.getUIContext());
        }
      })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .bindSheet(
      this.overviewOpen!!,
      this.overviewSheetBuilder(),
      appSheetOptions(getWindowMetrics().windowBreakpoint, SheetSize.LARGE, () => {
        this.overviewOpen = false;
      })
    )
  }
}

@ComponentV2
export struct SshTerminalScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param backend: string = '';
  @Param hostId: string = '';
  @Param targetId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.15;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = true;
  @Event onBack: () => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onImmersiveChange: (immersive: boolean) => void = () => {};

  build() {
    Column() {
      SshTerminalContent({
        shell: this.shell,
        backend: this.backend,
        hostId: this.hostId,
        targetId: this.targetId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
        showBack: true,
        onBack: () => this.onBack(),
        onFontSizeChange: (size: number) => this.onFontSizeChange(size),
        onOpenLink: (url: string) => this.onOpenLink(url),
        onKilled: () => this.onBack(),
        onImmersiveChange: (immersive: boolean) => this.onImmersiveChange(immersive)
      })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
