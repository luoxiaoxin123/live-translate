import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'TranslatedAudioPlayer';

/**
 * Plays translated PCM from Gemini Live Translate in parallel with other media.
 *
 * Key design points:
 * - Marks output privacyType = PRIVACY_TYPE_PRIVATE and usage = STREAM_USAGE_ACCESSIBILITY
 *   so system playback capture cannot re-ingest it and other videos are not paused.
 * - Activates CONCURRENCY_MIX_WITH_OTHERS audio session while enabled.
 * - Supports 0–200% logical volume: 0–100% via hardware setVolume, >100% via clamped PCM digital gain.
 */
export class TranslatedAudioPlayer {
  static readonly MAX_VOLUME: number = 2.0;
  private static readonly DEFAULT_SAMPLE_RATE: number = 24000;
  private static readonly MAX_QUEUE_CHUNKS: number = 128;

  private enabled: boolean = false;
  private released: boolean = false;
  private volume: number = 0.8;
  private sampleRate: number = TranslatedAudioPlayer.DEFAULT_SAMPLE_RATE;

  private renderer: audio.AudioRenderer | null = null;
  private creating: boolean = false;
  private pendingRecreate: boolean = false;

  private queue: Array<Uint8Array> = [];
  private headOffset: number = 0;

  setEnabled(value: boolean): void {
    if (this.released) {
      return;
    }
    const was = this.enabled;
    this.enabled = value;
    if (!value && was) {
      this.clearQueue();
      this.pauseRenderer();
    } else if (value && !was) {
      this.ensureAudioMixSession();
      this.ensureRenderer();
    }
  }

  setVolume(value: number): void {
    this.volume = Math.max(0, Math.min(TranslatedAudioPlayer.MAX_VOLUME, value));
    const hwVol = Math.max(0, Math.min(1.0, this.volume));
    const r = this.renderer;
    if (r !== null) {
      r.setVolume(hwVol).catch((_err: Error) => {
      });
    }
  }

  playPcm(chunk: Uint8Array, mimeType: string | null): void {
    if (!this.enabled || this.released || chunk.length === 0) {
      return;
    }
    const parsedRate = this.parseSampleRate(mimeType);
    if (parsedRate !== null && parsedRate !== this.sampleRate && parsedRate >= 8000 && parsedRate <= 48000) {
      this.sampleRate = parsedRate;
      this.clearQueue();
      this.recreateRenderer();
    }

    const processed = this.applyDigitalGainIfNeeded(chunk);
    while (this.queue.length >= TranslatedAudioPlayer.MAX_QUEUE_CHUNKS) {
      this.queue.shift();
      this.headOffset = 0;
    }
    this.queue.push(processed);

    if (this.renderer === null && !this.creating) {
      this.ensureRenderer();
    } else if (this.renderer !== null && this.renderer.state === audio.AudioState.STATE_PAUSED) {
      this.renderer.start().catch((_err: Error) => {
      });
    }
  }

  async release(): Promise<void> {
    if (this.released) {
      return;
    }
    this.released = true;
    this.enabled = false;
    this.clearQueue();
    await this.releaseRenderer();
    this.deactivateAudioMixSession();
  }

  private clearQueue(): void {
    this.queue = [];
    this.headOffset = 0;
  }

  private pauseRenderer(): void {
    const r = this.renderer;
    if (r === null) {
      return;
    }
    if (r.state === audio.AudioState.STATE_RUNNING) {
      r.pause().then(() => {
        r.flush().catch((_err: Error) => {
        });
      }).catch((_err: Error) => {
      });
    }
  }

  private recreateRenderer(): void {
    if (this.creating) {
      this.pendingRecreate = true;
      return;
    }
    this.releaseRenderer().then(() => {
      if (this.enabled && !this.released) {
        this.ensureRenderer();
      }
    });
  }

  private ensureRenderer(): void {
    if (this.creating || this.released || !this.enabled) {
      return;
    }
    if (this.renderer !== null) {
      if (this.renderer.state !== audio.AudioState.STATE_RUNNING) {
        this.renderer.start().catch((_err: Error) => {
        });
      }
      return;
    }

    this.creating = true;
    const rateEnum = this.toSampleRateEnum(this.sampleRate);
    const options: audio.AudioRendererOptions = {
      streamInfo: {
        samplingRate: rateEnum,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      },
      rendererInfo: {
        usage: audio.StreamUsage.STREAM_USAGE_ACCESSIBILITY,
        rendererFlags: 0
      },
      privacyType: audio.AudioPrivacyType.PRIVACY_TYPE_PRIVATE
    };

    audio.createAudioRenderer(options).then((r: audio.AudioRenderer) => {
      this.creating = false;
      if (this.released || !this.enabled || this.pendingRecreate) {
        const shouldRetry = this.pendingRecreate && !this.released && this.enabled;
        this.pendingRecreate = false;
        r.release().catch((_err: Error) => {
        });
        if (shouldRetry) {
          this.ensureRenderer();
        }
        return;
      }

      this.renderer = r;
      r.on('writeData', (buffer: ArrayBuffer): audio.AudioDataCallbackResult => {
        return this.fillAudioBuffer(buffer);
      });
      const hwVol = Math.max(0, Math.min(1.0, this.volume));
      r.setVolume(hwVol).catch((_err: Error) => {
      });
      r.start().catch((err: Error) => {
        hilog.error(DOMAIN, TAG, 'AudioRenderer start failed: %{public}s', String(err));
      });
      hilog.info(DOMAIN, TAG, 'AudioRenderer ready at %{public}d Hz', this.sampleRate);
    }).catch((err: Error) => {
      this.creating = false;
      hilog.error(DOMAIN, TAG, 'createAudioRenderer failed: %{public}s', String(err));
    });
  }

  private fillAudioBuffer(buffer: ArrayBuffer): audio.AudioDataCallbackResult {
    const target = new Uint8Array(buffer);
    if (!this.enabled || this.released || this.queue.length === 0) {
      target.fill(0);
      return audio.AudioDataCallbackResult.VALID;
    }
    let written = 0;
    while (written < target.length && this.queue.length > 0) {
      const head = this.queue[0];
      const remain = head.length - this.headOffset;
      const toCopy = Math.min(target.length - written, remain);
      target.set(head.subarray(this.headOffset, this.headOffset + toCopy), written);
      written += toCopy;
      this.headOffset += toCopy;
      if (this.headOffset >= head.length) {
        this.queue.shift();
        this.headOffset = 0;
      }
    }
    if (written < target.length) {
      target.fill(0, written);
    }
    return audio.AudioDataCallbackResult.VALID;
  }

  private async releaseRenderer(): Promise<void> {
    const r = this.renderer;
    this.renderer = null;
    if (r === null) {
      return;
    }
    try {
      r.off('writeData');
    } catch (_err) {
    }
    try {
      if (r.state === audio.AudioState.STATE_RUNNING || r.state === audio.AudioState.STATE_PAUSED) {
        await r.stop();
      }
    } catch (_err) {
    }
    try {
      await r.release();
    } catch (_err) {
    }
  }

  private ensureAudioMixSession(): void {
    try {
      const sessionManager = audio.getAudioManager().getSessionManager();
      const strategy: audio.AudioSessionStrategy = {
        concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS
      };
      sessionManager.activateAudioSession(strategy).catch((_err: Error) => {
      });
    } catch (_err) {
    }
  }

  private deactivateAudioMixSession(): void {
    try {
      const sessionManager = audio.getAudioManager().getSessionManager();
      sessionManager.deactivateAudioSession().catch((_err: Error) => {
      });
    } catch (_err) {
    }
  }

  private applyDigitalGainIfNeeded(chunk: Uint8Array): Uint8Array {
    const gain = this.volume > 1.0 ? this.volume : 1.0;
    if (gain <= 1.0001 || chunk.length < 2) {
      return chunk;
    }
    const out = new Uint8Array(chunk.length);
    let i = 0;
    while (i + 1 < chunk.length) {
      const raw = chunk[i] | (chunk[i + 1] << 8);
      const signed = raw >= 0x8000 ? raw - 0x10000 : raw;
      let boosted = Math.trunc(signed * gain);
      if (boosted > 32767) {
        boosted = 32767;
      } else if (boosted < -32768) {
        boosted = -32768;
      }
      out[i] = boosted & 0xFF;
      out[i + 1] = (boosted >> 8) & 0xFF;
      i += 2;
    }
    if (i < chunk.length) {
      out[i] = chunk[i];
    }
    return out;
  }

  private parseSampleRate(mimeType: string | null): number | null {
    if (mimeType === null || mimeType.trim().length === 0) {
      return null;
    }
    const match = /rate=(\d+)/.exec(mimeType);
    if (match === null || match.length < 2) {
      return null;
    }
    const parsed = Number.parseInt(match[1], 10);
    return Number.isNaN(parsed) ? null : parsed;
  }

  private toSampleRateEnum(rate: number): audio.AudioSamplingRate {
    if (rate <= 8000) {
      return audio.AudioSamplingRate.SAMPLE_RATE_8000;
    }
    if (rate <= 16000) {
      return audio.AudioSamplingRate.SAMPLE_RATE_16000;
    }
    if (rate <= 22050) {
      return audio.AudioSamplingRate.SAMPLE_RATE_22050;
    }
    if (rate <= 24000) {
      return audio.AudioSamplingRate.SAMPLE_RATE_24000;
    }
    if (rate <= 32000) {
      return audio.AudioSamplingRate.SAMPLE_RATE_32000;
    }
    if (rate <= 44100) {
      return audio.AudioSamplingRate.SAMPLE_RATE_44100;
    }
    return audio.AudioSamplingRate.SAMPLE_RATE_48000;
  }
}
