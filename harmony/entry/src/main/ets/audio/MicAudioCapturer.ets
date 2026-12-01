import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PcmResampler } from './PcmResampler';
import { AppStrings } from '../util/AppStrings';

const DOMAIN: number = 0x0001;
const TAG: string = 'MicAudioCapturer';

interface MicAttemptConfig {
  source: audio.SourceType;
  sampleRate: audio.AudioSamplingRate;
  rateNum: number;
}

export class MicAudioCapturer {
  private capturer: audio.AudioCapturer | null = null;
  private resampler: PcmResampler | null = null;
  private running: boolean = false;
  private stopping: boolean = false;

  async start(
    onPcm16k: (chunk: Uint8Array) => void,
    onError: (message: string) => void
  ): Promise<void> {
    await this.stop();
    this.stopping = false;

    const attempts: Array<MicAttemptConfig> = [
      {
        source: audio.SourceType.SOURCE_TYPE_VOICE_RECOGNITION,
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        rateNum: 16000
      },
      {
        source: audio.SourceType.SOURCE_TYPE_MIC,
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        rateNum: 16000
      },
      {
        source: audio.SourceType.SOURCE_TYPE_MIC,
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_44100,
        rateNum: 44100
      },
      {
        source: audio.SourceType.SOURCE_TYPE_MIC,
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
        rateNum: 48000
      }
    ];

    let created: audio.AudioCapturer | null = null;
    let chosenRate: number = 16000;
    let lastError: string = '';

    for (let i = 0; i < attempts.length; i++) {
      const cfg = attempts[i];
      const options: audio.AudioCapturerOptions = {
        streamInfo: {
          samplingRate: cfg.sampleRate,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
        },
        capturerInfo: {
          source: cfg.source,
          capturerFlags: 0
        }
      };
      try {
        created = await audio.createAudioCapturer(options);
        chosenRate = cfg.rateNum;
        break;
      } catch (err) {
        lastError = String(err);
        hilog.warn(DOMAIN, TAG, 'mic capturer attempt failed: %{public}s', lastError);
      }
    }

    if (created === null) {
      throw new Error(lastError.length > 0 ? lastError : AppStrings.get('error_capture_start_failed'));
    }

    this.capturer = created;
    this.resampler = new PcmResampler(chosenRate, 16000, 1);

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

    await created.start();
    if (this.stopping) {
      await this.stop();
      return;
    }

    this.running = true;
    hilog.info(DOMAIN, TAG, 'Mic capturer started at %{public}d Hz mono', chosenRate);

    created.on('stateChange', (state: audio.AudioState) => {
      if (!this.stopping && this.running && state === audio.AudioState.STATE_STOPPED) {
        onError(AppStrings.get('error_capture_start_failed'));
      }
    });
  }

  async stop(): Promise<void> {
    this.stopping = true;
    this.running = false;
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
