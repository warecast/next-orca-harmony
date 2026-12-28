import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import {
  formatByteSize,
  formatMediaDurationMs
} from './preview-types';

const PLAYBACK_SPEED_VALUES: media.PlaybackSpeed[] = [
  media.PlaybackSpeed.SPEED_FORWARD_0_75_X,
  media.PlaybackSpeed.SPEED_FORWARD_1_00_X,
  media.PlaybackSpeed.SPEED_FORWARD_1_25_X,
  media.PlaybackSpeed.SPEED_FORWARD_1_75_X,
  media.PlaybackSpeed.SPEED_FORWARD_2_00_X
];

const PLAYBACK_SPEED_LABELS: string[] = ['0.75×', '1.0×', '1.25×', '1.75×', '2.0×'];

@ComponentV2
export struct MediaPlayerView {
  @Param mediaKind: 'audio' | 'video' = 'audio';
  @Param localPath: string = '';
  @Param fileUri: string = '';
  @Param fileName: string = '';
  @Param mimeType: string = '';
  @Param byteLength: number = 0;
  @Event onOpenSystemPreview: () => void = () => {};
  @Event onSaveFile: () => void = () => {};
  @Event onShareFile: () => void = () => {};

  private readonly videoController: VideoController = new VideoController();
  private avPlayer: media.AVPlayer | null = null;
  private openAudioFile: fileIo.File | null = null;
  private playerSeq: number = 0;
  private scrubbing: boolean = false;

  @Local private audioReady: boolean = false;
  @Local private audioPlaying: boolean = false;
  @Local private audioCurrentMs: number = 0;
  @Local private audioDurationMs: number = 0;
  @Local private speedIndex: number = 1;
  @Local private playbackError: string = '';

  aboutToAppear(): void {
    if (this.mediaKind === 'audio' && this.localPath) {
      void this.initAudioPlayer(this.localPath);
    }
  }

  aboutToDisappear(): void {
    this.playerSeq += 1;
    if (this.mediaKind === 'video') {
      try {
        this.videoController.pause();
      } catch {
        // Ignore teardown pause failure
      }
    }
    void this.releaseAudioPlayer();
  }

  @Monitor('localPath', 'mediaKind')
  private onMediaSourceChanged(): void {
    this.playbackError = '';
    void this.releaseAudioPlayer().then(() => {
      if (this.mediaKind === 'audio' && this.localPath) {
        void this.initAudioPlayer(this.localPath);
      }
    });
  }

  private async releaseAudioPlayer(): Promise<void> {
    const player = this.avPlayer;
    this.avPlayer = null;
    this.audioReady = false;
    this.audioPlaying = false;
    this.audioCurrentMs = 0;
    this.audioDurationMs = 0;
    this.speedIndex = 1;

    if (player !== null) {
      try {
        player.off('stateChange');
        player.off('timeUpdate');
        player.off('durationUpdate');
        player.off('error');
      } catch {
        // Ignore listener removal errors
      }
      try {
        await player.release();
      } catch {
        // Ignore release errors
      }
    }

    const file = this.openAudioFile;
    this.openAudioFile = null;
    if (file !== null) {
      try {
        fileIo.closeSync(file);
      } catch {
        // Ignore fd close errors
      }
    }
  }

  private async initAudioPlayer(path: string): Promise<void> {
    const seq = ++this.playerSeq;
    await this.releaseAudioPlayer();
    if (seq !== this.playerSeq) {
      return;
    }

    this.playbackError = '';
    let openedFile: fileIo.File | null = null;
    let player: media.AVPlayer | null = null;

    try {
      openedFile = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(path);
      player = await media.createAVPlayer();
      if (seq !== this.playerSeq) {
        try { await player.release(); } catch {}
        try { fileIo.closeSync(openedFile); } catch {}
        return;
      }

      this.openAudioFile = openedFile;
      this.avPlayer = player;

      player.on('stateChange', (state: string) => {
        if (seq !== this.playerSeq) {
          return;
        }
        if (state === 'initialized') {
          if (this.avPlayer) {
            void this.avPlayer.prepare().catch(() => {
              if (seq === this.playerSeq) {
                this.playbackError = t('files.harmony.mediaPlayFailed');
              }
            });
          }
        } else if (state === 'prepared') {
          this.audioReady = true;
          this.audioPlaying = false;
          if (this.avPlayer && this.avPlayer.duration > 0) {
            this.audioDurationMs = this.avPlayer.duration;
          }
        } else if (state === 'playing') {
          this.audioPlaying = true;
        } else if (state === 'paused') {
          this.audioPlaying = false;
        } else if (state === 'completed') {
          this.audioPlaying = false;
          if (this.audioDurationMs > 0) {
            this.audioCurrentMs = this.audioDurationMs;
          }
        } else if (state === 'stopped' || state === 'released') {
          this.audioPlaying = false;
        } else if (state === 'error') {
          this.audioPlaying = false;
          this.playbackError = t('files.harmony.mediaPlayFailed');
        }
      });

      player.on('durationUpdate', (duration: number) => {
        if (seq === this.playerSeq && duration > 0) {
          this.audioDurationMs = duration;
        }
      });

      player.on('timeUpdate', (time: number) => {
        if (seq === this.playerSeq && !this.scrubbing && time >= 0) {
          this.audioCurrentMs = time;
        }
      });

      player.on('error', (_err: BusinessError) => {
        if (seq === this.playerSeq) {
          this.audioPlaying = false;
          this.playbackError = t('files.harmony.mediaPlayFailed');
        }
      });

      const fdSrc: media.AVFileDescriptor = {
        fd: openedFile.fd,
        offset: 0,
        length: stat.size
      };
      player.fdSrc = fdSrc;
    } catch {
      if (player !== null) {
        try { await player.release(); } catch {}
      }
      if (openedFile !== null) {
        try { fileIo.closeSync(openedFile); } catch {}
      }
      this.avPlayer = null;
      this.openAudioFile = null;
      if (seq === this.playerSeq) {
        this.playbackError = t('files.harmony.mediaPlayFailed');
      }
    }
  }

  private async toggleAudioPlayback(): Promise<void> {
    if (!this.avPlayer || !this.audioReady) {
      return;
    }
    systemKits.haptics.impact('selection');
    try {
      if (this.audioPlaying) {
        await this.avPlayer.pause();
      } else {
        if (this.audioDurationMs > 0 && this.audioCurrentMs >= this.audioDurationMs - 200) {
          this.avPlayer.seek(0);
          this.audioCurrentMs = 0;
        }
        await this.avPlayer.play();
      }
    } catch {
      this.playbackError = t('files.harmony.mediaPlayFailed');
    }
  }

  private cyclePlaybackSpeed(): void {
    if (!this.avPlayer || !this.audioReady) {
      return;
    }
    systemKits.haptics.impact('selection');
    const nextIdx = (this.speedIndex + 1) % PLAYBACK_SPEED_VALUES.length;
    try {
      this.avPlayer.setSpeed(PLAYBACK_SPEED_VALUES[nextIdx]);
      this.speedIndex = nextIdx;
    } catch {
      // Some codecs may not support speed changes
    }
  }

  @Builder
  private fallbackActions() {
    Row({ space: OrcaSpacing.SM }) {
      Column() {
        OrcaPrimaryButton({
          label: t('files.harmony.openSystemPreview'),
          leadingSymbol: $r('sys.symbol.arrow_up_right'),
          onTap: () => {
            this.onOpenSystemPreview();
          }
        })
      }
      .layoutWeight(1)
      Column() {
        OrcaSecondaryButton({
          label: t('files.harmony.saveFile'),
          onTap: () => {
            this.onSaveFile();
          }
        })
      }
      .layoutWeight(1)
      Column() {
        OrcaSecondaryButton({
          label: t('files.harmony.shareFile'),
          onTap: () => {
            this.onShareFile();
          }
        })
      }
      .layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  private audioBody() {
    Scroll() {
      Column({ space: OrcaSpacing.LG }) {
        Column({ space: OrcaSpacing.MD }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(36)
              .fontColor([$r('app.color.orca_blue')])
          }
          .width(72)
          .height(72)
          .borderRadius(OrcaRadius.CARD)
          .backgroundColor($r('app.color.orca_accent'))

          OrcaStatusPill({
            label: `${formatByteSize(this.byteLength)} · ${this.mimeType}`,
            tone: 'muted'
          })

          Text(this.fileName)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(2)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        if (this.playbackError.length > 0) {
          OrcaInlineBanner({
            message: this.playbackError,
            tone: 'warning',
            cardRadius: OrcaRadius.SURFACE
          })
          this.fallbackActions()
        } else {
          Column({ space: OrcaSpacing.SM }) {
            Slider({
              value: this.audioCurrentMs,
              min: 0,
              max: Math.max(1, this.audioDurationMs),
              step: 250,
              style: SliderStyle.OutSet
            })
              .width('100%')
              .enabled(this.audioReady && this.audioDurationMs > 0)
              .selectedColor($r('app.color.orca_blue'))
              .trackColor($r('app.color.orca_composer_control'))
              .onChange((value: number, mode: SliderChangeMode) => {
                if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                  this.scrubbing = true;
                  this.audioCurrentMs = value;
                } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                  this.scrubbing = false;
                  this.audioCurrentMs = value;
                  if (this.avPlayer && this.audioReady) {
                    try {
                      this.avPlayer.seek(Math.floor(value));
                    } catch {
                      // Ignore seek failure
                    }
                  }
                }
              })

            Row() {
              Text(formatMediaDurationMs(this.audioCurrentMs))
                .fontSize($r('app.float.orca_meta_size'))
                .fontFamily(OrcaTypography.MONO_FAMILY)
                .fontColor($r('app.color.orca_text_tertiary'))
              Blank()
              Text(formatMediaDurationMs(this.audioDurationMs))
                .fontSize($r('app.float.orca_meta_size'))
                .fontFamily(OrcaTypography.MONO_FAMILY)
                .fontColor($r('app.color.orca_text_tertiary'))
            }
            .width('100%')

            Row({ space: OrcaSpacing.MD }) {
              Button(PLAYBACK_SPEED_LABELS[this.speedIndex], { type: ButtonType.Capsule })
                .height(36)
                .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .backgroundColor($r('app.color.orca_composer_control'))
                .enabled(this.audioReady)
                .onClick(() => {
                  this.cyclePlaybackSpeed();
                })

              Button({ type: ButtonType.Circle }) {
                if (!this.audioReady) {
                  LoadingProgress()
                    .width(22)
                    .height(22)
                    .color($r('app.color.orca_button_primary_fg'))
                } else {
                  SymbolGlyph($r(this.audioPlaying ? 'sys.symbol.pause_fill' : 'sys.symbol.play_fill'))
                    .fontSize(OrcaIconSize.XL)
                    .fontColor([$r('app.color.orca_button_primary_fg')])
                }
              }
              .width(56)
              .height(56)
              .backgroundColor($r('app.color.orca_button_primary_bg'))
              .enabled(this.audioReady)
              .accessibilityText(this.audioPlaying ? t('files.harmony.pauseMedia') : t('files.harmony.playMedia'))
              .onClick(() => {
                void this.toggleAudioPlayback();
              })

              Button({ type: ButtonType.Capsule }) {
                Row({ space: OrcaSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.arrow_up_right'))
                    .fontSize(OrcaIconSize.SM)
                    .fontColor([$r('app.color.orca_foreground')])
                  Text(t('files.harmony.systemViewerShort'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_foreground'))
                }
              }
              .height(36)
              .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
              .backgroundColor($r('app.color.orca_composer_control'))
              .onClick(() => {
                this.onOpenSystemPreview();
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ top: OrcaSpacing.SM })
          }
          .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding(OrcaSpacing.LGX)
      .backgroundColor($r('app.color.orca_chat_panel'))
      .borderRadius(OrcaRadius.CARD)
      .border({ width: 0.5, color: $r('app.color.orca_border') })
    }
    .align(Alignment.Center)
    .layoutWeight(1)
    .width('100%')
    .padding({
      left: OrcaSpacing.LG,
      right: OrcaSpacing.LG,
      bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LG)
    })
  }

  @Builder
  private videoBody() {
    Column({ space: OrcaSpacing.MD }) {
      if (this.playbackError.length > 0) {
        Column({ space: OrcaSpacing.MD }) {
          SymbolGlyph($r('sys.symbol.play_circle'))
            .fontSize(42)
            .fontColor([$r('app.color.orca_blue')])
          Text(this.fileName)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(2)
            .textAlign(TextAlign.Center)
          Text(this.playbackError)
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .textAlign(TextAlign.Center)
          this.fallbackActions()
        }
        .width('100%')
        .padding(OrcaSpacing.LGX)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Video({
            src: this.fileUri,
            controller: this.videoController
          })
            .controls(true)
            .autoPlay(false)
            .objectFit(ImageFit.Contain)
            .width('100%')
            .height('100%')
            .onError(() => {
              this.playbackError = t('files.harmony.videoCodecFallbackHint');
            })
        }
        .width('100%')
        .layoutWeight(1)
        .clip(true)
        .margin({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LG)
        })
        .backgroundColor('#000000')
        .borderRadius(OrcaRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    if (this.mediaKind === 'video') {
      this.videoBody()
    } else {
      this.audioBody()
    }
  }
}
