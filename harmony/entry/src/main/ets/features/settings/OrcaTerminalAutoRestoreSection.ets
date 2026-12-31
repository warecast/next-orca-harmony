import {
  readTerminalAutoRestoreFitMs,
  saveTerminalAutoRestoreFitMs
} from '../../backends/orca/services/session-options-service';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { t } from '../../i18n/harmony-i18n';
import { PairedHost } from '../../persistence/host-store';
import { AppSettingsDivider, AppSettingsSection } from '../../ui/AppSettingsShell';
import { AppIconSize, AppSpacing } from '../../ui/AppTheme';

interface AutoRestorePreset {
  ms: number | null;
  labelKey: 'phoneSize' | 'restoreAfter1m' | 'restoreAfter5m' | 'restoreAfter30m';
}

const AUTO_RESTORE_PRESETS: AutoRestorePreset[] = [
  { ms: null, labelKey: 'phoneSize' },
  { ms: 60000, labelKey: 'restoreAfter1m' },
  { ms: 300000, labelKey: 'restoreAfter5m' },
  { ms: 1800000, labelKey: 'restoreAfter30m' }
];

@ComponentV2
export struct OrcaTerminalAutoRestoreSection {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;

  @Local private hostRestoreMs: Record<string, number | null | undefined> = {};
  @Local private unsupportedHostIds: string[] = [];

  aboutToAppear(): void {
    this.loadHostAutoRestoreSettings();
  }

  private safeHostClient(hostId: string) {
    if (!this.store.service || !this.store.connectedIds.includes(hostId)) {
      return null;
    }
    try {
      return this.store.service.client(hostId);
    } catch {
      return null;
    }
  }

  private loadHostAutoRestoreSettings(): void {
    const hosts = this.store.hosts;
    for (let i = 0; i < hosts.length; i++) {
      const host = hosts[i];
      const client = this.safeHostClient(host.id);
      if (!client) {
        continue;
      }
      const hostId = host.id;
      void readTerminalAutoRestoreFitMs(client).then((ms: number | null) => {
        const next: Record<string, number | null | undefined> = {};
        const keys = Object.keys(this.hostRestoreMs);
        for (let k = 0; k < keys.length; k++) {
          next[keys[k]] = this.hostRestoreMs[keys[k]];
        }
        next[hostId] = ms;
        this.hostRestoreMs = next;
      }).catch(() => {
        if (!this.unsupportedHostIds.includes(hostId)) {
          this.unsupportedHostIds = this.unsupportedHostIds.concat(hostId);
        }
      });
    }
  }

  private setHostRestoreCache(hostId: string, ms: number | null): void {
    const next: Record<string, number | null | undefined> = {};
    const keys = Object.keys(this.hostRestoreMs);
    for (let k = 0; k < keys.length; k++) {
      next[keys[k]] = this.hostRestoreMs[keys[k]];
    }
    next[hostId] = ms;
    this.hostRestoreMs = next;
  }

  private isHostOnline(hostId: string): boolean {
    return this.safeHostClient(hostId) !== null;
  }

  private formatAutoRestoreLabel(hostId: string): string {
    if (!this.isHostOnline(hostId)) {
      return t('settings.harmony.terminal.offline');
    }
    if (this.unsupportedHostIds.includes(hostId)) {
      return '—';
    }
    const ms = this.hostRestoreMs[hostId];
    if (ms === undefined) {
      return '…';
    }
    if (ms === null) {
      return t('settings.harmony.terminal.phoneSize');
    }
    for (let i = 0; i < AUTO_RESTORE_PRESETS.length; i++) {
      if (AUTO_RESTORE_PRESETS[i].ms === ms) {
        return t(`settings.harmony.terminal.${AUTO_RESTORE_PRESETS[i].labelKey}`);
      }
    }
    return t('settings.harmony.terminal.restoreAfter5m');
  }

  private async selectAutoRestorePreset(hostId: string, ms: number | null): Promise<void> {
    const client = this.safeHostClient(hostId);
    if (!client) {
      return;
    }
    const previous = this.hostRestoreMs[hostId];
    this.setHostRestoreCache(hostId, ms);
    try {
      const saved = await saveTerminalAutoRestoreFitMs(client, ms);
      this.setHostRestoreCache(hostId, saved);
    } catch {
      if (previous !== undefined) {
        this.setHostRestoreCache(hostId, previous);
      }
    }
  }

  @Builder
  private autoRestoreMenu(hostId: string) {
    Menu() {
      ForEach(AUTO_RESTORE_PRESETS, (preset: AutoRestorePreset) => {
        MenuItem({
          content: t(`settings.harmony.terminal.${preset.labelKey}`)
        })
          .onClick(() => {
            this.store.kits?.haptics.impact('selection');
            void this.selectAutoRestorePreset(hostId, preset.ms);
          })
      }, (preset: AutoRestorePreset) => `${hostId}:${preset.labelKey}`)
    }
  }

  build() {
    AppSettingsSection({
      title: t('settings.harmony.terminal.leaveAppHeading'),
      footer: t('settings.harmony.terminal.leaveAppFooter')
    }) {
      ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
        Column() {
          if (idx > 0) {
            AppSettingsDivider()
          }
          Row({ space: AppSpacing.SM }) {
            Text(this.store.displayHostName(host.id, host.name))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor(
                this.isHostOnline(host.id)
                  ? $r('app.color.orca_foreground')
                  : $r('app.color.orca_muted')
              )
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Text(this.formatAutoRestoreLabel(host.id))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (this.isHostOnline(host.id) && !this.unsupportedHostIds.includes(host.id)) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(AppIconSize.SM)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([$r('app.color.orca_muted')])
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
          .enabled(this.isHostOnline(host.id) && !this.unsupportedHostIds.includes(host.id))
          .bindMenu(
            this.isHostOnline(host.id) && !this.unsupportedHostIds.includes(host.id)
              ? this.autoRestoreMenu(host.id)
              : undefined
          )
        }
        .width('100%')
      }, (host: PairedHost) => `ar:${host.id}:${this.isHostOnline(host.id) ? 1 : 0}`)
    }
  }
}
