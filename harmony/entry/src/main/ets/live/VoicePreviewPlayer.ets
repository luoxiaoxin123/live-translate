import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { webSocket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { UserSettings } from '../model/UserSettings';
import { GeminiEndpoint } from './GeminiEndpoint';
import { LiveTranslateClient } from './LiveTranslateClient';

const DOMAIN: number = 0x0001;
const TAG: string = 'VoicePreviewPlayer';

export enum VoicePreviewStatus {
  IDLE = 'IDLE',
  LOADING = 'LOADING',
  PLAYING = 'PLAYING',
  ERROR = 'ERROR'
}

export class VoicePreviewState {
  readonly status: VoicePreviewStatus;
  readonly voiceId: string;
  readonly message: string;

  constructor(status: VoicePreviewStatus, voiceId: string = '', message: string = '') {
    this.status = status;
    this.voiceId = voiceId;
    this.message = message;
  }

  static idle(): VoicePreviewState {
    return new VoicePreviewState(VoicePreviewStatus.IDLE);
  }
}

export class VoiceSamplePrompt {
  readonly languageKey: string;
  readonly userPrompt: string;

  constructor(languageKey: string, userPrompt: string) {
    this.languageKey = languageKey;
    this.userPrompt = userPrompt;
  }
}

export class DecodedWavPcm {
  readonly sampleRate: number;
  readonly pcm: Uint8Array;

  constructor(sampleRate: number, pcm: Uint8Array) {
    this.sampleRate = sampleRate;
    this.pcm = pcm;
  }
}

class CacheEntryInfo {
  readonly path: string;
  readonly size: number;
  readonly mtime: number;

  constructor(path: string, size: number, mtime: number) {
    this.path = path;
    this.size = size;
    this.mtime = mtime;
  }
}

interface PreviewPrebuiltVoiceConfig {
  voiceName: string;
}

interface PreviewVoiceConfig {
  prebuiltVoiceConfig: PreviewPrebuiltVoiceConfig;
}

interface PreviewSpeechConfig {
  voiceConfig: PreviewVoiceConfig;
}

interface PreviewGenerationConfig {
  responseModalities: Array<string>;
  speechConfig: PreviewSpeechConfig;
}

interface PreviewTextPart {
  text: string;
}

interface PreviewSystemInstruction {
  parts: Array<PreviewTextPart>;
}

interface PreviewSetupBody {
  model: string;
  generationConfig: PreviewGenerationConfig;
  systemInstruction: PreviewSystemInstruction;
}

interface PreviewSetupEnvelope {
  setup: PreviewSetupBody;
}

interface PreviewTurn {
  role: string;
  parts: Array<PreviewTextPart>;
}

interface PreviewClientContentBody {
  turns: Array<PreviewTurn>;
  turnComplete: boolean;
}

interface PreviewClientContentEnvelope {
  clientContent: PreviewClientContentBody;
}

interface PreviewServerError {
  status?: string;
  message?: string;
}

interface PreviewInlineData {
  data?: string;
  mimeType?: string;
  mime_type?: string;
}

interface PreviewPart {
  inlineData?: PreviewInlineData;
  inline_data?: PreviewInlineData;
}

interface PreviewModelTurn {
  parts?: Array<PreviewPart>;
}

interface PreviewServerContent {
  modelTurn?: PreviewModelTurn;
  model_turn?: PreviewModelTurn;
  turnComplete?: boolean;
  turn_complete?: boolean;
  generationComplete?: boolean;
  generation_complete?: boolean;
}

interface PreviewServerRoot {
  setupComplete?: Object;
  setup_complete?: Object;
  error?: PreviewServerError;
  serverContent?: PreviewServerContent;
  server_content?: PreviewServerContent;
}

interface StreamResult {
  ok: boolean;
  message: string;
  cached: boolean;
}

export class VoicePreviewSamples {
  private static sentences: Map<string, string> | null = null;

  private static getMap(): Map<string, string> {
    if (VoicePreviewSamples.sentences === null) {
      const m: Map<string, string> = new Map<string, string>();
      m.set('zh-hans', '你好，这是实时翻译的预设音色试听效果。');
      m.set('zh-hant', '你好，這是即時翻譯的預設音色試聽效果。');
      m.set('en', 'Hello, this is a preview of the translated voice.');
      m.set('ja', 'こんにちは、こちらはリアルタイム翻訳の音声プレビューです。');
      m.set('ko', '안녕하세요, 실시간 번역 음성 미리듣기입니다.');
      m.set('es', 'Hola, esta es una muestra de la voz de traducción en vivo.');
      m.set('fr', 'Bonjour, voici un aperçu de la voix de traduction en direct.');
      m.set('de', 'Hallo, dies ist eine Vorschau der Übersetzungsstimme.');
      m.set('ru', 'Привет, это образец голоса для живого перевода.');
      m.set('pt-br', 'Olá, esta é uma prévia da voz de tradução ao vivo.');
      m.set('pt-pt', 'Olá, esta é uma pré-visualização da voz de tradução em direto.');
      m.set('it', 'Ciao, questa è un\'anteprima della voce di traduzione dal vivo.');
      m.set('ar', 'مرحبًا، هذه معاينة لصوت الترجمة الفورية.');
      m.set('hi', 'नमस्ते, यह लाइव अनुवाद की आवाज़ का पूर्वावलोकन है।');
      m.set('th', 'สวัสดี นี่คือตัวอย่างเสียงสำหรับการแปลแบบเรียลไทม์');
      m.set('vi', 'Xin chào, đây là bản nghe thử giọng dịch trực tiếp.');
      m.set('id', 'Halo, ini adalah pratinjau suara terjemahan langsung.');
      m.set('tr', 'Merhaba, bu canlı çeviri sesinin bir önizlemesidir.');
      m.set('pl', 'Cześć, to jest próbka głosu tłumaczenia na żywo.');
      m.set('nl', 'Hallo, dit is een voorbeeld van de vertaalstem.');
      m.set('uk', 'Привіт, це приклад голосу для живого перекладу.');
      VoicePreviewSamples.sentences = m;
    }
    return VoicePreviewSamples.sentences;
  }

  static forTargetLanguage(targetLanguageCode: string): VoiceSamplePrompt {
    const cleaned = targetLanguageCode.trim().replace(/_/g, '-').toLowerCase();
    const normalized = cleaned.length > 0 ? cleaned : 'en';
    const map = VoicePreviewSamples.getMap();
    const exact = map.get(normalized);
    if (exact !== undefined) {
      return new VoiceSamplePrompt(
        normalized,
        `Read this exact sentence aloud once, naturally and clearly, with nothing before or after it: ${exact}`
      );
    }
    const dash = normalized.indexOf('-');
    const primary = dash >= 0 ? normalized.substring(0, dash) : normalized;
    const primarySentence = map.get(primary);
    if (primarySentence !== undefined) {
      return new VoiceSamplePrompt(
        primary,
        `Read this exact sentence aloud once, naturally and clearly, with nothing before or after it: ${primarySentence}`
      );
    }
    return new VoiceSamplePrompt(
      normalized,
      `Say one short, natural greeting (about 8 words) in BCP-47 language '${normalized}' introducing yourself as a live translation voice preview. Say only that sentence.`
    );
  }
}

export class PcmWavCodec {
  static readonly HEADER_SIZE: number = 44;

  static encode(pcm: Uint8Array, sampleRate: number): Uint8Array {
    const dataSize = pcm.byteLength;
    const byteRate = sampleRate * 2;
    const out = new Uint8Array(PcmWavCodec.HEADER_SIZE + dataSize);
    const view = new DataView(out.buffer);
    PcmWavCodec.writeAscii(out, 0, 'RIFF');
    view.setUint32(4, 36 + dataSize, true);
    PcmWavCodec.writeAscii(out, 8, 'WAVE');
    PcmWavCodec.writeAscii(out, 12, 'fmt ');
    view.setUint32(16, 16, true);
    view.setUint16(20, 1, true);
    view.setUint16(22, 1, true);
    view.setUint32(24, sampleRate, true);
    view.setUint32(28, byteRate, true);
    view.setUint16(32, 2, true);
    view.setUint16(34, 16, true);
    PcmWavCodec.writeAscii(out, 36, 'data');
    view.setUint32(40, dataSize, true);
    out.set(pcm, PcmWavCodec.HEADER_SIZE);
    return out;
  }

  static decode(wav: Uint8Array): DecodedWavPcm | null {
    if (wav.byteLength <= PcmWavCodec.HEADER_SIZE) {
      return null;
    }
    if (
      wav[0] !== 0x52 || wav[1] !== 0x49 || wav[2] !== 0x46 || wav[3] !== 0x46 ||
      wav[8] !== 0x57 || wav[9] !== 0x41 || wav[10] !== 0x56 || wav[11] !== 0x45
    ) {
      return null;
    }
    const view = new DataView(wav.buffer, wav.byteOffset, PcmWavCodec.HEADER_SIZE);
    const format = view.getUint16(20, true);
    const channels = view.getUint16(22, true);
    const sampleRate = view.getUint32(24, true);
    const bitsPerSample = view.getUint16(34, true);
    if (format !== 1 || channels !== 1 || bitsPerSample !== 16 || sampleRate < 8000 || sampleRate > 48000) {
      return null;
    }
    const available = wav.byteLength - PcmWavCodec.HEADER_SIZE;
    const declared = Math.min(view.getUint32(40, true), available);
    if (declared <= 0) {
      return null;
    }
    return new DecodedWavPcm(sampleRate, wav.slice(PcmWavCodec.HEADER_SIZE, PcmWavCodec.HEADER_SIZE + declared));
  }

  private static writeAscii(target: Uint8Array, offset: number, text: string): void {
    for (let i = 0; i < text.length; i++) {
      target[offset + i] = text.charCodeAt(i) & 0xFF;
    }
  }
}

export type VoicePreviewStateListener = (state: VoicePreviewState) => void;

/**
 * On-demand voice audition player ("Plan A") backed by gemini-4-live WebSocket
 * with local .wav disk caching (LRU cap: 36 files / 8 MB) and capture-excluded
 * AudioRenderer playback (PRIVACY_TYPE_PRIVATE + STREAM_USAGE_ACCESSIBILITY).
 */
export class VoicePreviewPlayer {
  static readonly PREVIEW_MODEL_ID: string = 'gemini-4-live';
  private static readonly DEFAULT_SAMPLE_RATE: number = 24000;
  private static readonly MAX_PREVIEW_PCM_BYTES: number = 24000 * 2 * 12; // ~12 s cap
  private static readonly PREVIEW_TIMEOUT_MS: number = 25000;
  private static readonly CACHE_VERSION: string = 'v1';
  private static readonly MAX_CACHE_FILES: number = 36;
  private static readonly MAX_CACHE_BYTES: number = 8 * 1024 * 1024;

  private readonly cacheDir: string;
  private readonly onStateChange: VoicePreviewStateListener;
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private readonly textDecoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  private state: VoicePreviewState = VoicePreviewState.idle();
  private runSeq: number = 0;
  private ws: webSocket.WebSocket | null = null;
  private renderer: audio.AudioRenderer | null = null;
  private rendererRate: number = 0;
  private creatingRenderer: boolean = false;
  private queue: Array<Uint8Array> = [];
  private headOffset: number = 0;
  private streamDone: boolean = false;
  private drainWaiter: (() => void) | null = null;
  private drainTimer: number = -1;
  private released: boolean = false;

  constructor(cacheDir: string, onStateChange: VoicePreviewStateListener) {
    this.cacheDir = cacheDir;
    this.onStateChange = onStateChange;
  }

  static buildSetupMessage(voiceName: string): string {
    const payload: PreviewSetupEnvelope = {
      setup: {
        model: `models/${VoicePreviewPlayer.PREVIEW_MODEL_ID}`,
        generationConfig: {
          responseModalities: ['AUDIO'],
          speechConfig: {
            voiceConfig: {
              prebuiltVoiceConfig: {
                voiceName: voiceName.trim()
              }
            }
          }
        },
        systemInstruction: {
          parts: [
            {
              text: 'You are a voice preview narrator. Read the requested short sentence aloud once, naturally and clearly, with no extra commentary or preface.'
            }
          ]
        }
      }
    };
    return JSON.stringify(payload);
  }

  static buildPromptMessage(sample: VoiceSamplePrompt): string {
    const payload: PreviewClientContentEnvelope = {
      clientContent: {
        turns: [
          {
            role: 'user',
            parts: [{ text: sample.userPrompt }]
          }
        ],
        turnComplete: true
      }
    };
    return JSON.stringify(payload);
  }

  getState(): VoicePreviewState {
    return this.state;
  }

  isCached(voiceId: string, targetLanguageCode: string): boolean {
    const cleaned = voiceId.trim();
    if (cleaned.length === 0) {
      return false;
    }
    const sample = VoicePreviewSamples.forTargetLanguage(targetLanguageCode);
    const path = this.cacheFilePath(cleaned, sample.languageKey);
    try {
      if (!fileIo.accessSync(path)) {
        return false;
      }
      const stat = fileIo.statSync(path);
      return stat.size > PcmWavCodec.HEADER_SIZE;
    } catch (_err) {
      return false;
    }
  }

  togglePreview(
    voiceId: string,
    targetLanguageCode: string,
    wsEndpoint: string,
    apiKeys: Array<string>,
    volume: number,
    emptyKeyMessage: string,
    unsupportedVoiceMessage: string,
    onKeyFailed?: (key: string) => void,
    onCached?: () => void
  ): void {
    if (this.released) {
      return;
    }
    const cleanedId = voiceId.trim();
    if (cleanedId.length === 0) {
      return;
    }
    const sameVoice = this.state.voiceId.toLowerCase() === cleanedId.toLowerCase();
    if (sameVoice &&
      (this.state.status === VoicePreviewStatus.LOADING || this.state.status === VoicePreviewStatus.PLAYING)) {
      this.stop();
      return;
    }
    if (UserSettings.isUnsupportedCustomVoiceId(cleanedId)) {
      this.stop();
      this.emit(new VoicePreviewState(VoicePreviewStatus.ERROR, cleanedId, unsupportedVoiceMessage));
      return;
    }

    this.stop();
    const mySeq = ++this.runSeq;
    const effectiveVol = volume <= 0.05 ? 0.8 : Math.max(0.1, Math.min(1.0, volume));
    const sample = VoicePreviewSamples.forTargetLanguage(targetLanguageCode);
    const cachePath = this.cacheFilePath(cleanedId, sample.languageKey);

    this.runPreview(
      mySeq,
      cleanedId,
      sample,
      cachePath,
      wsEndpoint,
      apiKeys,
      effectiveVol,
      emptyKeyMessage,
      onKeyFailed,
      onCached
    ).catch((err: Error) => {
      if (this.runSeq === mySeq && !this.released) {
        this.emit(new VoicePreviewState(VoicePreviewStatus.ERROR, cleanedId, err.message || 'Preview failed'));
      }
    });
  }

  clearError(): void {
    if (this.state.status === VoicePreviewStatus.ERROR) {
      this.emit(VoicePreviewState.idle());
    }
  }

  stop(): void {
    this.runSeq++;
    this.closeSocket();
    this.clearDrainTimer();
    const waiter = this.drainWaiter;
    this.drainWaiter = null;
    if (waiter !== null) {
      waiter();
    }
    this.queue = [];
    this.headOffset = 0;
    this.streamDone = false;
    this.releaseRenderer();
    this.emit(VoicePreviewState.idle());
  }

  release(): void {
    this.released = true;
    this.stop();
  }

  private async runPreview(
    mySeq: number,
    voiceId: string,
    sample: VoiceSamplePrompt,
    cachePath: string,
    wsEndpoint: string,
    apiKeys: Array<string>,
    volume: number,
    emptyKeyMessage: string,
    onKeyFailed?: (key: string) => void,
    onCached?: () => void
  ): Promise<void> {
    const cached = this.readWavCache(cachePath);
    if (cached !== null) {
      if (this.isStale(mySeq)) {
        return;
      }
      this.emit(new VoicePreviewState(VoicePreviewStatus.PLAYING, voiceId));
      await this.playFullPcm(mySeq, cached.pcm, cached.sampleRate, volume);
      if (!this.isStale(mySeq)) {
        this.releaseRenderer();
        this.emit(VoicePreviewState.idle());
      }
      return;
    }

    const keys: Array<string> = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < apiKeys.length; i++) {
      const k = apiKeys[i].trim();
      if (k.length > 0 && !seen.has(k)) {
        seen.add(k);
        keys.push(k);
      }
    }
    if (keys.length === 0) {
      if (!this.isStale(mySeq)) {
        this.emit(new VoicePreviewState(VoicePreviewStatus.ERROR, voiceId, emptyKeyMessage));
      }
      return;
    }

    this.emit(new VoicePreviewState(VoicePreviewStatus.LOADING, voiceId));
    let lastError = 'Preview failed';

    for (let i = 0; i < keys.length; i++) {
      if (this.isStale(mySeq)) {
        return;
      }
      const key = keys[i];
      const outcome = await this.streamAndCache(mySeq, voiceId, sample, wsEndpoint, key, volume, cachePath);
      if (this.isStale(mySeq)) {
        return;
      }
      if (outcome.ok) {
        if (outcome.cached && onCached !== undefined) {
          onCached();
        }
        this.releaseRenderer();
        this.emit(VoicePreviewState.idle());
        return;
      }
      lastError = outcome.message;
      if (LiveTranslateClient.isKeyError(lastError)) {
        if (onKeyFailed !== undefined) {
          onKeyFailed(key);
        }
        continue;
      }
      break;
    }

    if (!this.isStale(mySeq)) {
      this.releaseRenderer();
      this.emit(new VoicePreviewState(VoicePreviewStatus.ERROR, voiceId, lastError));
    }
  }

  private async playFullPcm(mySeq: number, pcm: Uint8Array, sampleRate: number, volume: number): Promise<void> {
    this.queue = [pcm];
    this.headOffset = 0;
    this.streamDone = true;
    await this.ensureRenderer(mySeq, sampleRate, volume);
    if (this.isStale(mySeq)) {
      return;
    }
    await this.waitForDrain(mySeq, Math.round((pcm.byteLength / 2 / sampleRate) * 1000) + 1200);
  }

  private async streamAndCache(
    mySeq: number,
    voiceId: string,
    sample: VoiceSamplePrompt,
    wsEndpoint: string,
    apiKey: string,
    volume: number,
    cachePath: string
  ): Promise<StreamResult> {
    this.closeSocket();
    this.queue = [];
    this.headOffset = 0;
    this.streamDone = false;

    const recordedChunks: Array<Uint8Array> = [];
    let recordedBytes = 0;
    let recordedRate = VoicePreviewPlayer.DEFAULT_SAMPLE_RATE;
    let startedPlaying = false;

    const wsUrl = GeminiEndpoint.buildWebSocketUrl(wsEndpoint, apiKey);
    const socket = webSocket.createWebSocket();
    this.ws = socket;

    const terminalErr = await new Promise<string | null>((resolve) => {
      let settled = false;
      const done = (errMsg: string | null): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timeoutId);
        this.closeSocket();
        resolve(errMsg);
      };

      const timeoutId = setTimeout(() => {
        done(`Timed out after ${Math.round(VoicePreviewPlayer.PREVIEW_TIMEOUT_MS / 1000)}s`);
      }, VoicePreviewPlayer.PREVIEW_TIMEOUT_MS);

      socket.on('open', (err: BusinessError, _val: Object) => {
        if (this.isStale(mySeq)) {
          done('cancelled');
          return;
        }
        if (err !== undefined && err !== null && err.code !== 0) {
          done(err.message || `WebSocket open error (${err.code})`);
          return;
        }
        socket.send(VoicePreviewPlayer.buildSetupMessage(voiceId), (sendErr: BusinessError, _ok: boolean) => {
          if (this.isStale(mySeq)) {
            done('cancelled');
            return;
          }
          if (sendErr !== undefined && sendErr !== null && sendErr.code !== 0) {
            done('Failed to send setup');
          }
        });
      });

      socket.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
        if (this.isStale(mySeq)) {
          done('cancelled');
          return;
        }
        if (err !== undefined && err !== null && err.code !== 0) {
          return;
        }
        const text = typeof value === 'string'
          ? value
          : this.textDecoder.decodeToString(new Uint8Array(value));
        if (text.trim().length === 0) {
          return;
        }
        try {
          const root = JSON.parse(text) as PreviewServerRoot;
          if (root.setupComplete !== undefined || root.setup_complete !== undefined) {
            socket.send(VoicePreviewPlayer.buildPromptMessage(sample), (sendErr: BusinessError, _ok: boolean) => {
              if (sendErr !== undefined && sendErr !== null && sendErr.code !== 0) {
                done('Failed to send preview prompt');
              }
            });
            return;
          }
          if (root.error !== undefined) {
            const st = root.error.status !== undefined ? root.error.status.trim() : '';
            const msg = root.error.message !== undefined ? root.error.message.trim() : '';
            const combined = st.length > 0 && msg.length > 0 ? `${st}: ${msg}` : (st.length > 0 ? st : msg);
            done(combined.length > 0 ? combined : text);
            return;
          }
          const sc = root.serverContent ?? root.server_content;
          if (sc === undefined) {
            return;
          }
          const mt = sc.modelTurn ?? sc.model_turn;
          if (mt !== undefined && mt.parts !== undefined) {
            for (let i = 0; i < mt.parts.length; i++) {
              const inline = mt.parts[i].inlineData ?? mt.parts[i].inline_data;
              if (inline === undefined || inline.data === undefined || inline.data.trim().length === 0) {
                continue;
              }
              const mime = inline.mimeType ?? inline.mime_type ?? null;
              const rate = this.parseSampleRate(mime) ?? VoicePreviewPlayer.DEFAULT_SAMPLE_RATE;
              let pcm = this.base64.decodeSync(inline.data);
              if (pcm.byteLength === 0) {
                continue;
              }
              const remaining = VoicePreviewPlayer.MAX_PREVIEW_PCM_BYTES - recordedBytes;
              if (remaining <= 0) {
                done(null);
                return;
              }
              if (pcm.byteLength > remaining) {
                const even = remaining - (remaining % 2);
                if (even <= 0) {
                  done(null);
                  return;
                }
                pcm = pcm.slice(0, even);
              }
              recordedRate = rate;
              recordedChunks.push(pcm);
              recordedBytes += pcm.byteLength;
              this.queue.push(pcm);
              if (!startedPlaying) {
                startedPlaying = true;
                this.emit(new VoicePreviewState(VoicePreviewStatus.PLAYING, voiceId));
              }
              this.ensureRenderer(mySeq, rate, volume).catch(() => {});
              if (recordedBytes >= VoicePreviewPlayer.MAX_PREVIEW_PCM_BYTES) {
                done(null);
                return;
              }
            }
          }
          const turnDone = sc.turnComplete === true || sc.turn_complete === true;
          const genDone = sc.generationComplete === true || sc.generation_complete === true;
          if (turnDone || genDone) {
            done(null);
          }
        } catch (parseErr) {
          hilog.warn(DOMAIN, TAG, 'preview frame parse error: %{public}s', String(parseErr));
        }
      });

      socket.on('close', (_err: BusinessError, value: webSocket.CloseResult) => {
        if (settled) {
          return;
        }
        const code = value !== undefined && value !== null ? value.code : 0;
        const reason = value !== undefined && value !== null && value.reason ? value.reason : `code ${code}`;
        done(reason);
      });

      socket.on('error', (err: BusinessError) => {
        if (settled) {
          return;
        }
        const msg = err !== undefined && err !== null
          ? (err.message ? `${err.message} (${err.code})` : `WebSocket error (${err.code})`)
          : 'WebSocket error';
        done(msg);
      });

      socket.connect(wsUrl, (err: BusinessError, _ok: boolean) => {
        if (settled) {
          return;
        }
        if (err !== undefined && err !== null && err.code !== 0) {
          done(err.message ? `${err.message} (${err.code})` : `Connect failed (${err.code})`);
        }
      });
    });

    if (this.isStale(mySeq)) {
      return { ok: false, message: 'cancelled', cached: false };
    }
    if (recordedBytes === 0) {
      return {
        ok: false,
        message: terminalErr !== null ? terminalErr : `No audio returned for voice "${voiceId}"`,
        cached: false
      };
    }

    let didCache = false;
    if (terminalErr === null) {
      const merged = this.concatChunks(recordedChunks, recordedBytes);
      didCache = this.writeWavCache(cachePath, merged, recordedRate);
    }

    this.streamDone = true;
    const maxWait = Math.round((recordedBytes / 2 / recordedRate) * 1000) + 1200;
    await this.waitForDrain(mySeq, maxWait);
    return { ok: true, message: '', cached: didCache };
  }

  private async ensureRenderer(mySeq: number, sampleRate: number, volume: number): Promise<void> {
    if (this.isStale(mySeq)) {
      return;
    }
    if (this.renderer !== null && this.rendererRate === sampleRate) {
      if (this.renderer.state === audio.AudioState.STATE_PAUSED) {
        this.renderer.start().catch(() => {});
      }
      return;
    }
    if (this.creatingRenderer) {
      return;
    }
    this.releaseRenderer();
    this.creatingRenderer = true;
    this.activateMixSession();

    const options: audio.AudioRendererOptions = {
      streamInfo: {
        samplingRate: this.toSampleRateEnum(sampleRate),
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

    try {
      const r = await audio.createAudioRenderer(options);
      this.creatingRenderer = false;
      if (this.isStale(mySeq)) {
        r.release().catch(() => {});
        return;
      }
      this.renderer = r;
      this.rendererRate = sampleRate;
      r.on('writeData', (buffer: ArrayBuffer): audio.AudioDataCallbackResult => {
        return this.fillAudioBuffer(buffer);
      });
      await r.setVolume(Math.max(0, Math.min(1.0, volume)));
      await r.start();
    } catch (err) {
      this.creatingRenderer = false;
      hilog.warn(DOMAIN, TAG, 'preview AudioRenderer init failed: %{public}s', String(err));
    }
  }

  private fillAudioBuffer(buffer: ArrayBuffer): audio.AudioDataCallbackResult {
    const target = new Uint8Array(buffer);
    if (this.released || this.queue.length === 0) {
      target.fill(0);
      if (this.streamDone && this.drainWaiter !== null && this.drainTimer === -1) {
        this.drainTimer = setTimeout(() => {
          this.drainTimer = -1;
          const waiter = this.drainWaiter;
          this.drainWaiter = null;
          if (waiter !== null) {
            waiter();
          }
        }, 220);
      }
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

  private waitForDrain(mySeq: number, maxWaitMs: number): Promise<void> {
    if (this.isStale(mySeq)) {
      return Promise.resolve();
    }
    if (this.queue.length === 0 && this.renderer === null) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve) => {
      let finished = false;
      const done = (): void => {
        if (finished) {
          return;
        }
        finished = true;
        clearTimeout(guard);
        this.clearDrainTimer();
        if (this.drainWaiter === done) {
          this.drainWaiter = null;
        }
        resolve();
      };
      this.drainWaiter = done;
      const guard = setTimeout(done, Math.max(400, maxWaitMs));
    });
  }

  private activateMixSession(): void {
    try {
      const sm = audio.getAudioManager().getSessionManager();
      const strategy: audio.AudioSessionStrategy = {
        concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS
      };
      sm.activateAudioSession(strategy).catch(() => {});
    } catch (_err) {
    }
  }

  private releaseRenderer(): void {
    const r = this.renderer;
    this.renderer = null;
    this.rendererRate = 0;
    if (r === null) {
      return;
    }
    try {
      r.off('writeData');
    } catch (_err) {
    }
    try {
      if (r.state === audio.AudioState.STATE_RUNNING || r.state === audio.AudioState.STATE_PAUSED) {
        r.stop().then(() => {
          r.release().catch(() => {});
        }).catch(() => {
          r.release().catch(() => {});
        });
        return;
      }
    } catch (_err) {
    }
    r.release().catch(() => {});
  }

  private closeSocket(): void {
    const s = this.ws;
    this.ws = null;
    if (s === null) {
      return;
    }
    try {
      s.off('open');
      s.off('message');
      s.off('close');
      s.off('error');
    } catch (_err) {
    }
    try {
      s.close({ code: 1000, reason: 'preview done' }, (_err: BusinessError, _ok: boolean) => {});
    } catch (_err) {
    }
  }

  private clearDrainTimer(): void {
    if (this.drainTimer !== -1) {
      clearTimeout(this.drainTimer);
      this.drainTimer = -1;
    }
  }

  private isStale(seq: number): boolean {
    return this.released || seq !== this.runSeq;
  }

  private emit(next: VoicePreviewState): void {
    this.state = next;
    this.onStateChange(next);
  }

  private concatChunks(chunks: Array<Uint8Array>, totalBytes: number): Uint8Array {
    const out = new Uint8Array(totalBytes);
    let offset = 0;
    for (let i = 0; i < chunks.length; i++) {
      out.set(chunks[i], offset);
      offset += chunks[i].byteLength;
    }
    return out;
  }

  private cacheFilePath(voiceId: string, languageKey: string): string {
    const input = `${VoicePreviewPlayer.CACHE_VERSION}|${voiceId.toLowerCase()}|${languageKey.toLowerCase()}`;
    const digest = this.hashHex24(input);
    return `${this.cacheDir}/vp_${digest}.wav`;
  }

  private hashHex24(input: string): string {
    const h1 = this.fnv1a32(input, 0x811c9dc5);
    const h2 = this.fnv1a32(`#${input}`, 0x9e3779b9);
    const h3 = this.fnv1a32(`${input}$`, 0x85ebca6b);
    return `${this.hex8(h1)}${this.hex8(h2)}${this.hex8(h3)}`;
  }

  private fnv1a32(input: string, seed: number): number {
    let h = seed >>> 0;
    for (let i = 0; i < input.length; i++) {
      h ^= input.charCodeAt(i) & 0xFFFF;
      h = Math.imul(h, 0x01000193) >>> 0;
    }
    h ^= h >>> 16;
    h = Math.imul(h, 0x7feb352d) >>> 0;
    h ^= h >>> 15;
    return h >>> 0;
  }

  private hex8(val: number): string {
    const raw = (val >>> 0).toString(16);
    return raw.length >= 8 ? raw.substring(raw.length - 8) : '0'.repeat(8 - raw.length) + raw;
  }

  private readWavCache(path: string): DecodedWavPcm | null {
    try {
      if (!fileIo.accessSync(path)) {
        return null;
      }
      const stat = fileIo.statSync(path);
      if (stat.size <= PcmWavCodec.HEADER_SIZE || stat.size > 2 * 1024 * 1024) {
        return null;
      }
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      try {
        const buf = new ArrayBuffer(stat.size);
        const readLen = fileIo.readSync(file.fd, buf);
        const decoded = PcmWavCodec.decode(new Uint8Array(buf, 0, readLen));
        if (decoded === null) {
          try {
            fileIo.unlinkSync(path);
          } catch (_uErr) {
          }
        }
        return decoded;
      } finally {
        fileIo.closeSync(file.fd);
      }
    } catch (_err) {
      return null;
    }
  }

  private writeWavCache(path: string, pcm: Uint8Array, sampleRate: number): boolean {
    try {
      if (!fileIo.accessSync(this.cacheDir)) {
        fileIo.mkdirSync(this.cacheDir, true);
      }
      const wav = PcmWavCodec.encode(pcm, sampleRate);
      const tmpPath = `${path}.tmp`;
      const file = fileIo.openSync(
        tmpPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      try {
        fileIo.writeSync(file.fd, wav.buffer.slice(wav.byteOffset, wav.byteOffset + wav.byteLength));
      } finally {
        fileIo.closeSync(file.fd);
      }
      try {
        fileIo.renameSync(tmpPath, path);
      } catch (_rErr) {
        const direct = fileIo.openSync(
          path,
          fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
        );
        try {
          fileIo.writeSync(direct.fd, wav.buffer.slice(wav.byteOffset, wav.byteOffset + wav.byteLength));
        } finally {
          fileIo.closeSync(direct.fd);
        }
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_uErr) {
        }
      }
      this.pruneCache();
      return true;
    } catch (_err) {
      return false;
    }
  }

  private pruneCache(): void {
    try {
      const names = fileIo.listFileSync(this.cacheDir);
      const entries: Array<CacheEntryInfo> = [];
      let totalBytes = 0;
      for (let i = 0; i < names.length; i++) {
        if (!names[i].endsWith('.wav')) {
          continue;
        }
        const fullPath = `${this.cacheDir}/${names[i]}`;
        try {
          const st = fileIo.statSync(fullPath);
          entries.push(new CacheEntryInfo(fullPath, st.size, st.mtime));
          totalBytes += st.size;
        } catch (_sErr) {
        }
      }
      if (entries.length <= VoicePreviewPlayer.MAX_CACHE_FILES &&
        totalBytes <= VoicePreviewPlayer.MAX_CACHE_BYTES) {
        return;
      }
      entries.sort((a: CacheEntryInfo, b: CacheEntryInfo): number => a.mtime - b.mtime);
      let count = entries.length;
      for (let i = 0; i < entries.length; i++) {
        if (count <= VoicePreviewPlayer.MAX_CACHE_FILES &&
          totalBytes <= VoicePreviewPlayer.MAX_CACHE_BYTES) {
          break;
        }
        try {
          fileIo.unlinkSync(entries[i].path);
          count--;
          totalBytes -= entries[i].size;
        } catch (_uErr) {
        }
      }
    } catch (_err) {
    }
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
    if (Number.isNaN(parsed) || parsed < 8000 || parsed > 48000) {
      return null;
    }
    return parsed;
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
