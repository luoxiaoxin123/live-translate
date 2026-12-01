import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PcmResampler } from './PcmResampler';
import { AppStrings } from '../util/AppStrings';

const DOMAIN: number = 0x0001;
const TAG: string = 'SystemAudioCapturer';

interface CaptureAttemptConfig {
  sampleRate: audio.AudioSamplingRate;
  channels: audio.AudioChannel;
  rateNum: number;
  channelCount: number;
}

/**
 * Captures other apps' media playback using HarmonyOS 7 (API 26) native
 * AudioCapturer playbackCaptureMode + requestPlaybackCaptureStart, excluding
 * this app's own translated voice output to prevent feedback loops.
 */
export class SystemAudioCapturer {
  private capturer: audio.AudioCapturer | null = null;
  private resampler: PcmResampler | null = null;
  private running: boolean = false;
  private stopping: boolean = false;
  private pendingStartResolve: ((state: audio.PlaybackCaptureStartState) => void) | null = null;

  async start(
    onPcm16k: (chunk: Uint8Array) => void,
    onError: (message: string) => void
  ): Promise<void> {
    await this.stop();
    this.stopping = false;

    if (!canIUse('SystemCapability.Multimedia.Audio.PlaybackCapture')) {
      throw new Error(AppStrings.get('error_playback_unsupported'));
    }

    const attempts: Array<CaptureAttemptConfig> = [
      {
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        channels: audio.AudioChannel.CHANNEL_1,
        rateNum: 16000,
        channelCount: 1
      },
      {
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
        channels: audio.AudioChannel.CHANNEL_2,
        rateNum: 48000,
        channelCount: 2
      },
      {
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_44100,
        channels: audio.AudioChannel.CHANNEL_2,
        rateNum: 44100,
        channelCount: 2
      }
    ];

    let created: audio.AudioCapturer | null = null;
    let chosenConfig: CaptureAttemptConfig | null = null;
    let lastError: string = '';

    const modeValue: number =
      audio.AudioPlaybackCaptureMode.MODE_MEDIA | audio.AudioPlaybackCaptureMode.MODE_EXCLUDING_SELF;

    for (let i = 0; i < attempts.length; i++) {
      const cfg = attempts[i];
      const options: audio.AudioCapturerOptions = {
        streamInfo: {
          samplingRate: cfg.sampleRate,
          channels: cfg.channels,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
        },
        capturerInfo: {
          source: audio.SourceType.SOURCE_TYPE_PLAYBACK_CAPTURE,
          capturerFlags: 0
        },
        playbackCaptureMode: modeValue as audio.AudioPlaybackCaptureMode
      };
      try {
        created = await audio.createAudioCapturer(options);
        chosenConfig = cfg;
        break;
      } catch (err) {
        lastError = String(err);
        hilog.warn(DOMAIN, TAG, 'createAudioCapturer(%{public}d Hz, %{public}d ch) failed: %{public}s',
          cfg.rateNum, cfg.channelCount, lastError);
      }
    }

    if (created === null || chosenConfig === null) {
      throw new Error(lastError.length > 0 ? lastError : AppStrings.get('error_playback_failed'));
    }

    this.capturer = created;
    this.resampler = new PcmResampler(chosenConfig.rateNum, 16000, chosenConfig.channelCount);

    created.on('readData', (buffer: ArrayBuffer) => {
      if (!this.running || this.stopping) {
        return;
      }
      const resampler = this.resampler;
      if (resampler === null) {
        return;
      }
      const pcm16k = resampler.resampleBytes(buffer);
      if (pcm16k.length > 0) {
        onPcm16k(pcm16k);
      }
    });

    const startState = await new Promise<audio.PlaybackCaptureStartState>((resolve) => {
      const finish = (state: audio.PlaybackCaptureStartState): void => {
        if (this.pendingStartResolve === finish) {
          this.pendingStartResolve = null;
          resolve(state);
        }
      };
      this.pendingStartResolve = finish;
      try {
        created!.requestPlaybackCaptureStart((state: audio.PlaybackCaptureStartState) => {
          finish(state);
        });
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'requestPlaybackCaptureStart threw: %{public}s', String(err));
        finish(audio.PlaybackCaptureStartState.STATE_FAILED);
      }
    });

    if (this.stopping) {
      await this.stop();
      return;
    }

    if (startState === audio.PlaybackCaptureStartState.STATE_NOT_AUTHORIZED) {
      await this.stop();
      throw new Error(AppStrings.get('error_playback_denied'));
    }
    if (startState !== audio.PlaybackCaptureStartState.STATE_SUCCESS) {
      await this.stop();
      throw new Error(AppStrings.get('error_playback_failed'));
    }

    this.running = true;
    hilog.info(DOMAIN, TAG, 'System playback capture started at %{public}d Hz / %{public}d ch',
      chosenConfig.rateNum, chosenConfig.channelCount);

    created.on('stateChange', (state: audio.AudioState) => {
      if (!this.stopping && this.running && state === audio.AudioState.STATE_STOPPED) {
        onError(AppStrings.get('error_playback_failed'));
      }
    });
  }

  async stop(): Promise<void> {
    this.stopping = true;
    this.running = false;
    const pending = this.pendingStartResolve;
    if (pending !== null) {
      pending(audio.PlaybackCaptureStartState.STATE_NOT_AUTHORIZED);
    }
    const cap = this.capturer;
    this.capturer = null;
    this.resampler = null;
    if (cap === null) {
      return;
    }
    try {
      cap.off('readData');
    } catch (_err) {
    }
    try {
      cap.off('stateChange');
    } catch (_err) {
    }
    try {
      if (cap.state === audio.AudioState.STATE_RUNNING) {
        await cap.stop();
      }
    } catch (_err) {
    }
    try {
      await cap.release();
    } catch (_err) {
    }
  }
}
