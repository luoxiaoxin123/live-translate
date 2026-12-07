import { webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { GeminiEndpoint } from './GeminiEndpoint';
import { PendingAudioBuffer } from './PendingAudioBuffer';
import { AppStrings } from '../util/AppStrings';

const DOMAIN: number = 0x0001;
const TAG: string = 'LiveTranslateClient';

export enum ConnectionStatus {
  IDLE = 'IDLE',
  CONNECTING = 'CONNECTING',
  READY = 'READY',
  FAILED = 'FAILED',
  CLOSED = 'CLOSED'
}

export class SessionConfig {
  endpoint: string;
  apiKey: string;
  modelId: string;
  targetLanguageCode: string;
  echoTargetLanguage: boolean;
  resumptionHandle: string | null;
  systemInstruction: string;
  voiceName: string;

  constructor(
    endpoint: string,
    apiKey: string,
    modelId: string,
    targetLanguageCode: string,
    echoTargetLanguage: boolean = true,
    resumptionHandle: string | null = null,
    systemInstruction: string = '',
    voiceName: string = ''
  ) {
    this.endpoint = endpoint;
    this.apiKey = apiKey;
    this.modelId = modelId;
    this.targetLanguageCode = targetLanguageCode;
    this.echoTargetLanguage = echoTargetLanguage;
    this.resumptionHandle = resumptionHandle;
    this.systemInstruction = systemInstruction;
    this.voiceName = voiceName;
  }
}

export class ConnectionTestResult {
  readonly ok: boolean;
  readonly message: string;

  constructor(ok: boolean, message: string) {
    this.ok = ok;
    this.message = message;
  }
}

export interface LiveClientCallbacks {
  onStateChange?: (state: ConnectionStatus, errorMessage: string) => void;
  onSetupComplete?: () => void;
  onInputTranscript?: (text: string, languageCode: string | null) => void;
  onOutputTranscript?: (text: string, languageCode: string | null) => void;
  onAudioChunk?: (pcm: Uint8Array, mimeType: string | null) => void;
  onGoAway?: (timeLeftMs: number | null) => void;
  onError?: (message: string) => void;
}

interface PrebuiltVoiceConfigPayload {
  voiceName: string;
}

interface VoiceConfigPayload {
  prebuiltVoiceConfig: PrebuiltVoiceConfigPayload;
}

interface SpeechConfigPayload {
  voiceConfig: VoiceConfigPayload;
}

interface SystemInstructionPartPayload {
  text: string;
}

interface SystemInstructionPayload {
  parts: Array<SystemInstructionPartPayload>;
}

interface TranslationConfigPayload {
  targetLanguageCode: string;
  echoTargetLanguage: boolean;
}

interface GenerationConfigPayload {
  responseModalities: Array<string>;
  translationConfig: TranslationConfigPayload;
  speechConfig?: SpeechConfigPayload;
}

interface EmptyObjectPayload {}

interface ResumptionPayload {
  handle?: string;
}

interface ContextCompressionPayload {
  slidingWindow: EmptyObjectPayload;
}

interface SetupBodyPayload {
  model: string;
  generationConfig: GenerationConfigPayload;
  inputAudioTranscription: EmptyObjectPayload;
  outputAudioTranscription: EmptyObjectPayload;
  sessionResumption: ResumptionPayload;
  contextWindowCompression: ContextCompressionPayload;
  systemInstruction?: SystemInstructionPayload;
}

interface SetupEnvelopePayload {
  setup: SetupBodyPayload;
}

interface RealtimeAudioPayload {
  data: string;
  mimeType: string;
}

interface RealtimeInputPayload {
  audio: RealtimeAudioPayload;
}

interface RealtimeInputEnvelope {
  realtimeInput: RealtimeInputPayload;
}

interface ServerErrorBody {
  code?: number | string;
  status?: string;
  message?: string;
}

interface ServerGoAwayBody {
  timeLeft?: string;
  time_left?: string;
}

interface ServerResumptionBody {
  resumable?: boolean;
  newHandle?: string;
  new_handle?: string;
}

interface ServerTranscriptionBody {
  text?: string;
  languageCode?: string;
  language_code?: string;
}

interface ServerInlineDataBody {
  data?: string;
  mimeType?: string;
  mime_type?: string;
}

interface ServerTurnPartBody {
  inlineData?: ServerInlineDataBody;
  inline_data?: ServerInlineDataBody;
}

interface ServerModelTurnBody {
  parts?: Array<ServerTurnPartBody>;
}

interface ServerContentBody {
  inputTranscription?: ServerTranscriptionBody;
  input_transcription?: ServerTranscriptionBody;
  outputTranscription?: ServerTranscriptionBody;
  output_transcription?: ServerTranscriptionBody;
  modelTurn?: ServerModelTurnBody;
  model_turn?: ServerModelTurnBody;
}

interface ServerRootPayload {
  setupComplete?: Object;
  setup_complete?: Object;
  error?: ServerErrorBody;
  goAway?: ServerGoAwayBody;
  go_away?: ServerGoAwayBody;
  sessionResumptionUpdate?: ServerResumptionBody;
  session_resumption_update?: ServerResumptionBody;
  serverContent?: ServerContentBody;
  server_content?: ServerContentBody;
}

export class LiveTranslateClient {
  private static readonly BYTES_PER_MS_16K: number = 32;
  private static readonly MAX_PENDING_AUDIO_MS: number = 10000;
  private static readonly REPLAY_FRAME_MS: number = 1000;
  private static readonly KEY_ERROR_MARKERS: Array<string> = [
    'RESOURCE_EXHAUSTED', 'quota', '429',
    'API_KEY_INVALID', 'API key not valid', 'invalid api key',
    'UNAUTHENTICATED', 'PERMISSION_DENIED'
  ];

  private ws: webSocket.WebSocket | null = null;
  private socketSeq: number = 0;
  private setupComplete: boolean = false;
  private connectionWasReady: boolean = false;
  private intentionalClose: boolean = false;
  private state: ConnectionStatus = ConnectionStatus.IDLE;
  private lastError: string = '';
  private callbacks: LiveClientCallbacks = {};
  private _lastResumptionHandle: string | null = null;

  private readonly pendingAudio: PendingAudioBuffer = new PendingAudioBuffer(
    LiveTranslateClient.MAX_PENDING_AUDIO_MS * LiveTranslateClient.BYTES_PER_MS_16K,
    LiveTranslateClient.REPLAY_FRAME_MS * LiveTranslateClient.BYTES_PER_MS_16K
  );
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private readonly textDecoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  static isKeyError(message: string): boolean {
    const lower = message.toLowerCase();
    for (let i = 0; i < LiveTranslateClient.KEY_ERROR_MARKERS.length; i++) {
      if (lower.indexOf(LiveTranslateClient.KEY_ERROR_MARKERS[i].toLowerCase()) >= 0) {
        return true;
      }
    }
    return false;
  }

  get lastResumptionHandle(): string | null {
    return this._lastResumptionHandle;
  }

  get connectionState(): ConnectionStatus {
    return this.state;
  }

  setCallbacks(callbacks: LiveClientCallbacks): void {
    this.callbacks = callbacks;
  }

  forgetResumptionHandle(): void {
    this._lastResumptionHandle = null;
  }

  connect(config: SessionConfig): void {
    this.closeInternal(true, false);
    this.intentionalClose = false;
    this.setupComplete = false;
    this.connectionWasReady = false;
    this.lastError = '';
    this.updateState(ConnectionStatus.CONNECTING, '');

    const key = config.apiKey.trim();
    if (key.length === 0) {
      this.fail(AppStrings.get('client_error_api_key_empty'));
      return;
    }
    if (config.endpoint.trim().length === 0) {
      this.fail(AppStrings.get('client_error_endpoint_empty'));
      return;
    }

    const url = GeminiEndpoint.buildWebSocketUrl(config.endpoint, key);
    hilog.info(DOMAIN, TAG, 'Connecting: %{public}s', GeminiEndpoint.redactUrl(url));

    const socket = webSocket.createWebSocket();
    const mySeq = ++this.socketSeq;
    this.ws = socket;

    socket.on('open', (err: BusinessError, _value: Object) => {
      if (this.isStale(mySeq)) {
        return;
      }
      if (err !== undefined && err !== null && err.code !== 0) {
        this.fail(err.message || `WebSocket open error (${err.code})`);
        return;
      }
      const setupPayload = this.buildSetupMessage(config);
      const promptLen = config.systemInstruction.trim().length;
      const voice = config.voiceName.trim();
      hilog.info(
        DOMAIN,
        TAG,
        'WebSocket open, sending setup (target=%{public}s, voice=%{public}s, promptChars=%{public}d)',
        config.targetLanguageCode,
        voice.length > 0 ? voice : 'default',
        promptLen
      );
      socket.send(setupPayload, (sendErr: BusinessError, _ok: boolean) => {
        if (this.isStale(mySeq)) {
          return;
        }
        if (sendErr !== undefined && sendErr !== null && sendErr.code !== 0) {
          this.fail(AppStrings.get('client_error_send_setup'));
        }
      });
    });

    socket.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
      if (this.isStale(mySeq)) {
        return;
      }
      if (err !== undefined && err !== null && err.code !== 0) {
        return;
      }
      if (typeof value === 'string') {
        this.handleMessage(value);
      } else {
        const text = this.textDecoder.decodeToString(new Uint8Array(value));
        this.handleMessage(text);
      }
    });

    socket.on('close', (_err: BusinessError, value: webSocket.CloseResult) => {
      if (this.isStale(mySeq)) {
        return;
      }
      this.setupComplete = false;
      const code = value !== undefined && value !== null ? value.code : 0;
      const reason = value !== undefined && value !== null && value.reason ? value.reason : '(no reason)';
      hilog.info(DOMAIN, TAG, 'WebSocket closed: %{public}d %{public}s', code, reason);
      if (this.intentionalClose) {
        this.updateState(ConnectionStatus.IDLE, '');
        return;
      }
      if (!this.connectionWasReady && this.state !== ConnectionStatus.FAILED) {
        this.fail(AppStrings.format('client_error_closed_before_setup', code, reason));
      } else if (this.state !== ConnectionStatus.FAILED) {
        this.updateState(ConnectionStatus.CLOSED, AppStrings.format('client_error_closed', code, reason));
      }
    });

    socket.on('error', (err: BusinessError) => {
      if (this.isStale(mySeq) || this.intentionalClose) {
        return;
      }
      const msg = err !== undefined && err !== null
        ? (err.message ? `${err.message} (${err.code})` : `WebSocket error (${err.code})`)
        : 'WebSocket error';
      hilog.error(DOMAIN, TAG, 'WebSocket error: %{public}s', msg);
      this.fail(msg);
    });

    socket.connect(url, (err: BusinessError, _ok: boolean) => {
      if (this.isStale(mySeq) || this.intentionalClose) {
        return;
      }
      if (err !== undefined && err !== null && err.code !== 0) {
        const msg = err.message ? `${err.message} (${err.code})` : `Connect failed (${err.code})`;
        this.fail(msg);
      }
    });
  }

  async testConnection(config: SessionConfig, timeoutMs: number = 25000): Promise<ConnectionTestResult> {
    return new Promise<ConnectionTestResult>((resolve) => {
      let settled = false;
      const finish = (ok: boolean, msg: string): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timerId);
        this.close();
        resolve(new ConnectionTestResult(ok, msg));
      };

      const timerId = setTimeout(() => {
        if (this.state === ConnectionStatus.READY) {
          finish(true, AppStrings.get('test_ok'));
        } else if (this.state === ConnectionStatus.FAILED) {
          finish(false, this.lastError);
        } else if (this.state === ConnectionStatus.CONNECTING) {
          finish(false, AppStrings.get('test_connecting_hint'));
        } else {
          finish(false, AppStrings.format('test_timeout', timeoutMs));
        }
      }, timeoutMs);

      this.setCallbacks({
        onStateChange: (nextState: ConnectionStatus, errorMsg: string): void => {
          if (nextState === ConnectionStatus.READY) {
            finish(true, AppStrings.get('test_ok_setup'));
          } else if (nextState === ConnectionStatus.FAILED) {
            finish(false, errorMsg);
          } else if (nextState === ConnectionStatus.CLOSED) {
            finish(false, AppStrings.get('test_closed_no_setup'));
          }
        }
      });

      this.connect(config);
    });
  }

  sendPcm16le(chunk: Uint8Array, sampleRate: number = 16000): void {
    if (chunk.length === 0) {
      return;
    }
    const socket = this.ws;
    if (socket === null || !this.setupComplete) {
      this.pendingAudio.add(chunk);
      return;
    }
    this.sendAudio(socket, chunk, sampleRate);
  }

  close(): void {
    this.closeInternal(true, true);
    this.pendingAudio.clear();
  }

  private sendAudio(socket: webSocket.WebSocket, chunk: Uint8Array, sampleRate: number): void {
    try {
      const b64 = this.base64.encodeToStringSync(chunk);
      const envelope: RealtimeInputEnvelope = {
        realtimeInput: {
          audio: {
            data: b64,
            mimeType: `audio/pcm;rate=${sampleRate}`
          }
        }
      };
      socket.send(JSON.stringify(envelope), (_err: BusinessError, _ok: boolean) => {
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'sendAudio failed: %{public}s', String(err));
    }
  }

  private closeInternal(intentional: boolean, notify: boolean): void {
    this.intentionalClose = intentional;
    this.setupComplete = false;
    this.socketSeq++;
    const socket = this.ws;
    this.ws = null;
    if (socket !== null) {
      try {
        socket.off('open');
        socket.off('message');
        socket.off('close');
        socket.off('error');
      } catch (_err) {
      }
      try {
        socket.close({ code: 1000, reason: 'client close' }, (_err: BusinessError, _ok: boolean) => {
        });
      } catch (_err) {
      }
    }
    if (notify && this.state !== ConnectionStatus.FAILED) {
      this.updateState(ConnectionStatus.IDLE, '');
    }
  }

  private isStale(seq: number): boolean {
    return seq !== this.socketSeq || this.ws === null;
  }

  private updateState(next: ConnectionStatus, errorMessage: string): void {
    this.state = next;
    if (errorMessage.length > 0) {
      this.lastError = errorMessage;
    }
    if (this.callbacks.onStateChange !== undefined) {
      this.callbacks.onStateChange(next, errorMessage);
    }
  }

  private fail(message: string): void {
    this.setupComplete = false;
    this.lastError = message;
    this.updateState(ConnectionStatus.FAILED, message);
    if (this.callbacks.onError !== undefined) {
      this.callbacks.onError(message);
    }
  }

  private handleMessage(text: string): void {
    if (text.trim().length === 0) {
      return;
    }
    try {
      const root = JSON.parse(text) as ServerRootPayload;

      if (root.setupComplete !== undefined || root.setup_complete !== undefined) {
        this.completeSetup();
        this.updateState(ConnectionStatus.READY, '');
        if (this.callbacks.onSetupComplete !== undefined) {
          this.callbacks.onSetupComplete();
        }
        return;
      }

      if (root.error !== undefined) {
        const err = root.error;
        let msg = '';
        if (err.code !== undefined) {
          msg += `[${err.code}] `;
        }
        if (err.status !== undefined && err.status.trim().length > 0) {
          msg += `${err.status}: `;
        }
        msg += err.message !== undefined && err.message.trim().length > 0 ? err.message : text;
        this.fail(msg);
        return;
      }

      const goAway = root.goAway ?? root.go_away;
      if (goAway !== undefined) {
        const rawTimeLeft = goAway.timeLeft ?? goAway.time_left ?? '';
        const timeLeftMs = this.parseDurationMs(rawTimeLeft);
        hilog.info(DOMAIN, TAG, 'goAway received, timeLeftMs=%{public}s', String(timeLeftMs));
        if (this.callbacks.onGoAway !== undefined) {
          this.callbacks.onGoAway(timeLeftMs);
        }
      }

      const resumption = root.sessionResumptionUpdate ?? root.session_resumption_update;
      if (resumption !== undefined) {
        const resumable = resumption.resumable === true;
        const newHandle = resumption.newHandle ?? resumption.new_handle ?? '';
        if (resumable && newHandle.trim().length > 0) {
          this._lastResumptionHandle = newHandle.trim();
        }
      }

      const serverContent = root.serverContent ?? root.server_content;
      if (serverContent === undefined) {
        return;
      }

      const input = serverContent.inputTranscription ?? serverContent.input_transcription;
      if (input !== undefined && input.text !== undefined && input.text.trim().length > 0) {
        const lang = input.languageCode ?? input.language_code ?? null;
        if (this.callbacks.onInputTranscript !== undefined) {
          this.callbacks.onInputTranscript(input.text, lang !== null && lang.trim().length > 0 ? lang : null);
        }
      }

      const output = serverContent.outputTranscription ?? serverContent.output_transcription;
      if (output !== undefined && output.text !== undefined && output.text.trim().length > 0) {
        const lang = output.languageCode ?? output.language_code ?? null;
        if (this.callbacks.onOutputTranscript !== undefined) {
          this.callbacks.onOutputTranscript(output.text, lang !== null && lang.trim().length > 0 ? lang : null);
        }
      }

      const modelTurn = serverContent.modelTurn ?? serverContent.model_turn;
      if (modelTurn !== undefined && modelTurn.parts !== undefined) {
        for (let i = 0; i < modelTurn.parts.length; i++) {
          const part = modelTurn.parts[i];
          const inline = part.inlineData ?? part.inline_data;
          if (inline === undefined || inline.data === undefined || inline.data.trim().length === 0) {
            continue;
          }
          const mime = inline.mimeType ?? inline.mime_type ?? null;
          const bytes = this.base64.decodeSync(inline.data);
          if (this.callbacks.onAudioChunk !== undefined) {
            this.callbacks.onAudioChunk(bytes, mime);
          }
        }
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'Failed to parse WS message: %{public}s', String(err));
    }
  }

  private completeSetup(): void {
    const socket = this.ws;
    if (socket !== null && this.pendingAudio.sizeBytes > 0) {
      hilog.info(DOMAIN, TAG, 'Replaying %{public}d ms buffered audio',
        Math.round(this.pendingAudio.sizeBytes / LiveTranslateClient.BYTES_PER_MS_16K));
      const frames = this.pendingAudio.drain();
      for (let i = 0; i < frames.length; i++) {
        this.sendAudio(socket, frames[i], 16000);
      }
    }
    this.setupComplete = true;
    this.connectionWasReady = true;
  }

  private buildSetupMessage(config: SessionConfig): string {
    let model = config.modelId.trim();
    if (model.startsWith('models/')) {
      model = model.substring('models/'.length);
    }
    const target = config.targetLanguageCode.trim().length > 0 ? config.targetLanguageCode.trim() : 'zh-Hans';
    const resumption: ResumptionPayload = config.resumptionHandle !== null
      ? { handle: config.resumptionHandle }
      : {};

    const genConfig: GenerationConfigPayload = {
      responseModalities: ['AUDIO'],
      translationConfig: {
        targetLanguageCode: target,
        echoTargetLanguage: config.echoTargetLanguage
      }
    };
    const voice = config.voiceName.trim();
    if (voice.length > 0) {
      genConfig.speechConfig = {
        voiceConfig: {
          prebuiltVoiceConfig: {
            voiceName: voice
          }
        }
      };
    }

    const setupBody: SetupBodyPayload = {
      model: `models/${model}`,
      generationConfig: genConfig,
      inputAudioTranscription: {},
      outputAudioTranscription: {},
      sessionResumption: resumption,
      contextWindowCompression: {
        slidingWindow: {}
      }
    };
    const instruction = config.systemInstruction.trim();
    if (instruction.length > 0) {
      setupBody.systemInstruction = {
        parts: [{ text: instruction }]
      };
    }

    const envelope: SetupEnvelopePayload = {
      setup: setupBody
    };
    return JSON.stringify(envelope);
  }

  private parseDurationMs(value: string): number | null {
    const trimmed = value.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const withoutUnit = trimmed.endsWith('s') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
    const sec = Number.parseFloat(withoutUnit);
    if (Number.isNaN(sec)) {
      return null;
    }
    return Math.round(sec * 1000);
  }
}
