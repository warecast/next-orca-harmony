import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { toBase64 } from '../../security/byte-codec';
import {
  SshTerminalHeaderSnapshot,
  SshTerminalPaneChip
} from '../../backends/core/backend-plugin-runtime';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { PickedAttachment } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { showToastMessage } from '../../ui/Feedback';
import {
  AppFilterChip,
  AppIconButton,
  AppPillTone,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { AppLiveState } from '../../ui/AppStatusIndicator';
import { AppIconSize, AppSpacing } from '../../ui/AppTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { TerminalPane } from '../terminal/TerminalPane';

const MAX_UPLOAD_BYTES = 8 * 1024 * 1024;

function toPillTone(tone: string): AppPillTone {
  if (tone === 'question') {
    return 'question';
  }
  if (tone === 'working') {
    return 'working';
  }
  if (tone === 'destructive') {
    return 'destructive';
  }
  if (tone === 'done') {
    return 'done';
  }
  return 'muted';
}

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

  @Local private draftText: string = '';
  @Local private sending: boolean = false;
  @Local private attaching: boolean = false;
  @Local private immersive: boolean = false;
  @Local private currentTargetId: string = '';

  aboutToAppear(): void {
    this.currentTargetId = this.targetId;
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

  @Builder
  private headerActions() {
    Row({ space: AppSpacing.XS }) {
      if (this.snapshot.badgeText.length > 0) {
        AppStatusPill({
          label: this.snapshot.badgeText,
          tone: toPillTone(this.snapshot.badgeTone)
        })
      }

      if (this.snapshot.canInterrupt) {
        AppIconButton({
          symbol: $r('sys.symbol.stop_circle'),
          iconSize: AppIconSize.SM,
          buttonSize: 36,
          a11yLabel: t('ssh.host.actionInterrupt'),
          onTap: () => {
            void this.handleInterrupt();
          }
        })
      }

      if (this.snapshot.canKill) {
        AppIconButton({
          symbol: $r('sys.symbol.trash'),
          iconSize: AppIconSize.SM,
          buttonSize: 36,
          iconColor: $r('app.color.orca_destructive'),
          a11yLabel: t('ssh.host.actionKill'),
          onTap: () => this.confirmKill()
        })
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      if (!this.immersive && !this.hideHeader) {
        if (this.showBack) {
          PageHeaderBar({
            title: this.snapshot.title,
            subtitle: this.snapshot.subtitle,
            showBack: true,
            backA11y: t('common.back'),
            onBack: () => this.onBack(),
            trailing: () => {
              this.headerActions();
            }
          })
        } else {
          Row({ space: AppSpacing.XS }) {
            Column({ space: 1 }) {
              Text(this.snapshot.title)
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.snapshot.subtitle.length > 0) {
                Text(this.snapshot.subtitle)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            this.headerActions()
          }
          .width('100%')
          .padding({ left: AppSpacing.MD, right: AppSpacing.SM, top: AppSpacing.XS, bottom: AppSpacing.XS })
          .backgroundColor(
            this.snapshot.badgeTone === 'question'
              ? $r('app.color.orca_question_tint')
              : $r('app.color.orca_surface_raised')
          )
          .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
          .alignItems(VerticalAlign.Center)
        }

        if (this.snapshot.siblingTargets.length > 1) {
          Scroll() {
            Row({ space: AppSpacing.XS }) {
              ForEach(
                this.snapshot.siblingTargets,
                (chip: SshTerminalPaneChip) => {
                  AppFilterChip({
                    label: chip.label,
                    selected: chip.active,
                    onTap: () => {
                      this.currentTargetId = chip.targetId;
                    }
                  })
                },
                (chip: SshTerminalPaneChip) => `${chip.targetId}:${chip.active}:${chip.needsYou}:${chip.working}`
              )
            }
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XS, bottom: AppSpacing.XS })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .backgroundColor($r('app.color.orca_surface_raised'))
          .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
            .edgeEffect(EdgeEffect.Spring)
        }
      }

      TerminalPane({
        stream: this.shell.getTerminalDriver(this.backend, this.hostId) ?? undefined,
        hostId: this.hostId,
        handle: this.effectiveTargetId(),
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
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
        canOpenSourceControl:
          this.shell.getPlugin(this.backend)?.canOpenSourceControl?.(
            this.hostId,
            this.effectiveTargetId()
          ) === true,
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
        onToggleImmersive: () => {
          this.immersive = !this.immersive;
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
        onKilled: () => this.onBack()
      })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
