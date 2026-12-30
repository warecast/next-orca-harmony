import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import {
  classifyHerdrAttention,
  herdrDisplayCwd,
  herdrDisplayTitle,
  herdrLiveStateForTerminal,
  HerdrTerminalInfo
} from '../../backends/herdr/herdr-protocol';
import { herdrStore } from '../../backends/herdr/herdr-session-store';
import { abbreviateHerdrCwd } from '../../backends/herdr/herdr-host-config';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { PickedAttachment } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { toBase64 } from '../../security/byte-codec';
import { showToastMessage } from '../../ui/Feedback';
import {
  OrcaIconButton,
  OrcaPillTone,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import { OrcaLiveState } from '../../ui/OrcaStatusIndicator';
import { OrcaIconSize, OrcaRadius, OrcaSpacing, OrcaTypography } from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { TerminalPane } from '../terminal/TerminalPane';

const MAX_HERDR_PUT_BYTES = 8 * 1024 * 1024;

function attentionLabel(term: HerdrTerminalInfo | undefined): string {
  if (!term) {
    return t('herdr.host.badgeIdle');
  }
  const bucket = classifyHerdrAttention(term);
  if (bucket === 'needs_you') {
    if (term.status?.kind) {
      return `${t('herdr.host.badgeNeedsYou')} · ${term.status.kind}`;
    }
    return t('herdr.host.badgeNeedsYou');
  }
  if (bucket === 'working') {
    return t('herdr.host.badgeWorking');
  }
  if (bucket === 'error') {
    return t('herdr.host.badgeError');
  }
  if (bucket === 'done') {
    return t('herdr.host.badgeDone');
  }
  return t('herdr.host.badgeIdle');
}

function attentionTone(term: HerdrTerminalInfo | undefined): OrcaPillTone {
  if (!term) {
    return 'muted';
  }
  const bucket = classifyHerdrAttention(term);
  if (bucket === 'needs_you') {
    return 'question';
  }
  if (bucket === 'working') {
    return 'working';
  }
  if (bucket === 'error') {
    return 'destructive';
  }
  if (bucket === 'done') {
    return 'done';
  }
  return 'muted';
}

function mapLiveState(term: HerdrTerminalInfo | undefined): OrcaLiveState {
  if (!term) {
    return 'idle';
  }
  const raw = herdrLiveStateForTerminal(term);
  if (raw === 'needs_you') {
    return 'needs_you';
  }
  if (raw === 'working') {
    return 'working';
  }
  if (raw === 'error') {
    return 'error';
  }
  if (raw === 'completed') {
    return 'completed';
  }
  return 'idle';
}

@ComponentV2
export struct HerdrTerminalContent {
  @Param hostId: string = '';
  @Param terminalAddress: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.0;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = true;
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onKilled: () => void = () => {};

  @Local private draftText: string = '';
  @Local private sending: boolean = false;
  @Local private attaching: boolean = false;
  @Local private immersive: boolean = false;

  private get term(): HerdrTerminalInfo | undefined {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.getTerminal(this.hostId, this.terminalAddress);
  }

  private async sendText(text: string, enter: boolean): Promise<void> {
    if (!text && !enter) {
      return;
    }
    this.sending = true;
    try {
      const driver = herdrStore.getStreamDriver(this.hostId);
      const payload = enter ? `${text}\r` : text;
      await driver.sendInput(this.terminalAddress, payload, false);
    } finally {
      this.sending = false;
    }
  }

  private async sendSequence(bytes: string): Promise<void> {
    const driver = herdrStore.getStreamDriver(this.hostId);
    await driver.sendInput(this.terminalAddress, bytes, false);
  }

  private async sendMarkdownDraft(rawDraft: string, payload: string, enter: boolean): Promise<boolean> {
    void rawDraft;
    this.sending = true;
    try {
      const driver = herdrStore.getStreamDriver(this.hostId);
      const out = enter ? `${payload}\r` : payload;
      return await driver.sendInput(this.terminalAddress, out, false);
    } finally {
      this.sending = false;
    }
  }

  private async handleInterrupt(): Promise<void> {
    systemKits.haptics.impact('medium');
    try {
      await herdrStore.interruptTerminal(this.hostId, this.terminalAddress);
      showToastMessage(t('herdr.terminal.interrupted'), 1600, this.getUIContext());
    } catch (err) {
      showToastMessage(err instanceof Error ? err.message : String(err), 2000, this.getUIContext());
    }
  }

  private confirmKill(): void {
    try {
      this.getUIContext().showAlertDialog({
        title: t('herdr.host.killConfirmTitle'),
        message: t('herdr.host.killConfirmBody'),
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: { value: t('common.cancel'), action: () => {} },
        secondaryButton: {
          value: t('herdr.host.actionKill'),
          fontColor: $r('app.color.orca_destructive'),
          action: () => {
            void herdrStore.killTerminal(this.hostId, this.terminalAddress).then(() => {
              showToastMessage(t('herdr.terminal.killed'), 1600, this.getUIContext());
              this.onKilled();
            }).catch((err: Error) => {
              showToastMessage(err.message, 2000, this.getUIContext());
            });
          }
        }
      });
    } catch {
      // Ignore dialog error
    }
  }

  private async attachPhoto(): Promise<void> {
    if (this.attaching) {
      return;
    }
    this.attaching = true;
    try {
      const picked: PickedAttachment[] = await systemKits.photos.pickMedia({ allowVideo: false, maxSelectNumber: 1 });
      if (picked.length === 0) {
        return;
      }
      const item: PickedAttachment = picked[0];
      if (item.sizeBytes > MAX_HERDR_PUT_BYTES) {
        showToastMessage(t('herdr.terminal.photoTooLarge'), 2200, this.getUIContext());
        return;
      }
      const file = fileIo.openSync(item.uri, fileIo.OpenMode.READ_ONLY);
      let rawBytes = new Uint8Array(0);
      try {
        const size = fileIo.statSync(file.fd).size;
        if (size > MAX_HERDR_PUT_BYTES) {
          showToastMessage(t('herdr.terminal.photoTooLarge'), 2200, this.getUIContext());
          return;
        }
        const buf = new ArrayBuffer(size);
        fileIo.readSync(file.fd, buf);
        rawBytes = new Uint8Array(buf);
      } finally {
        fileIo.closeSync(file);
      }
      const remotePath = await herdrStore.putTerminalFile(
        this.hostId,
        this.terminalAddress,
        item.name || 'image.png',
        toBase64(rawBytes)
      );
      if (remotePath.length > 0) {
        const nextDraft = this.draftText.length > 0 ? `${this.draftText} ${remotePath}` : remotePath;
        this.draftText = nextDraft;
        showToastMessage(
          t('herdr.terminal.photoUploaded', buildI18nParams('path', remotePath)),
          2200,
          this.getUIContext()
        );
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      showToastMessage(
        t('herdr.terminal.photoFailed', buildI18nParams('message', msg)),
        2400,
        this.getUIContext()
      );
    } finally {
      this.attaching = false;
    }
  }

  private copyText(text: string): void {
    try {
      pasteboard.getSystemPasteboard()
        .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
        .catch(() => {});
    } catch {
      // Ignore copy error
    }
  }

  build() {
    Column({ space: 0 }) {
      // Lightweight OSC 7501 status bar (never scrapes PTY into chat cards)
      if (!this.immersive) {
        Row({ space: OrcaSpacing.SM }) {
          OrcaStatusPill({
            label: attentionLabel(this.term),
            tone: attentionTone(this.term)
          })
          if (this.term?.status?.msg) {
            Text(this.term.status.msg)
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          } else {
            Blank()
          }
          OrcaIconButton({
            symbol: $r('sys.symbol.paperclip'),
            iconSize: OrcaIconSize.MD,
            buttonSize: 32,
            isEnabled: !this.attaching,
            a11yLabel: t('herdr.terminal.attachPhoto'),
            onTap: () => { void this.attachPhoto(); }
          })
          OrcaIconButton({
            symbol: $r('sys.symbol.stop_circle'),
            iconSize: OrcaIconSize.MD,
            buttonSize: 32,
            a11yLabel: t('herdr.host.actionInterrupt'),
            onTap: () => { void this.handleInterrupt(); }
          })
          OrcaIconButton({
            symbol: $r('sys.symbol.trash'),
            iconSize: OrcaIconSize.MD,
            buttonSize: 32,
            iconColor: $r('app.color.orca_destructive'),
            a11yLabel: t('herdr.host.actionKill'),
            onTap: () => this.confirmKill()
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.SM, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
        .backgroundColor(
          this.term && classifyHerdrAttention(this.term) === 'needs_you'
            ? $r('app.color.orca_question_tint')
            : $r('app.color.orca_surface_raised')
        )
        .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
        .alignItems(VerticalAlign.Center)
      }

      TerminalPane({
        customStream: herdrStore.getStreamDriver(this.hostId),
        hostId: this.hostId,
        handle: this.terminalAddress,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
        draftText: this.draftText,
        sending: this.sending,
        attaching: this.attaching,
        immersive: this.immersive,
        liveState: mapLiveState(this.term),
        canOpenSourceControl: false,
        canSwitchToChat: false,
        onFontSizeChange: this.onFontSizeChange,
        onToggleImmersive: () => {
          this.immersive = !this.immersive;
        },
        onSendText: (text: string, enter: boolean) => {
          void this.sendText(text, enter);
        },
        onSendSequence: (bytes: string) => {
          void this.sendSequence(bytes);
        },
        onDraftChange: (text: string) => {
          this.draftText = text;
        },
        sendMarkdownDraft: (rawDraft: string, payload: string, enter: boolean): Promise<boolean> => {
          return this.sendMarkdownDraft(rawDraft, payload, enter);
        },
        onAttachImage: () => {
          void this.attachPhoto();
        },
        onCopyText: (text: string) => this.copyText(text),
        onOpenLink: this.onOpenLink,
        onError: (msg: string) => {
          showToastMessage(msg, 2200, this.getUIContext());
        }
      })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}

@ComponentV2
export struct HerdrTerminalScreen {
  @Param hostId: string = '';
  @Param terminalAddress: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.0;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = true;
  @Event onBack: () => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  private get headerTitle(): string {
    const _rev = herdrStore.rev;
    void _rev;
    const term = herdrStore.getTerminal(this.hostId, this.terminalAddress);
    return term ? herdrDisplayTitle(term) : this.terminalAddress;
  }

  private get headerSubtitle(): string {
    const _rev = herdrStore.rev;
    void _rev;
    const term = herdrStore.getTerminal(this.hostId, this.terminalAddress);
    if (!term) {
      return '';
    }
    const cwd = abbreviateHerdrCwd(herdrDisplayCwd(term));
    return cwd.length > 0 ? `${term.address} · ${cwd}` : term.address;
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: this.headerTitle,
        subtitle: this.headerSubtitle,
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack()
      })

      HerdrTerminalContent({
        hostId: this.hostId,
        terminalAddress: this.terminalAddress,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
        onFontSizeChange: this.onFontSizeChange,
        onOpenLink: this.onOpenLink,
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
