import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AudioSourceMode, audioSourceNeedsMicrophone, audioSourceNeedsPlaybackCapture } from '../model/AudioSourceMode';
import { SupportedLanguages } from '../model/SupportedLanguages';
import { UserSettings } from '../model/UserSettings';
import { ApiKeyStore } from '../data/ApiKeyStore';
import { UserSettingsRepository } from '../data/UserSettingsRepository';
import { SystemAudioCapturer } from '../audio/SystemAudioCapturer';
import { MicAudioCapturer } from '../audio/MicAudioCapturer';
import { PcmMixer } from '../audio/PcmMixer';
import { TranslatedAudioPlayer } from '../audio/TranslatedAudioPlayer';
import { ConnectionStatus, LiveTranslateClient, SessionConfig } from '../live/LiveTranslateClient';
import { FloatingSubtitleController } from '../overlay/FloatingSubtitleController';
import { BackgroundKeepAlive } from './BackgroundKeepAlive';
import { AppStrings } from '../util/AppStrings';
import { SameLanguageCaptionMode } from '../util/SameLanguageCaptionMode';
import { TranscriptBuffer } from '../util/TranscriptBuffer';
import { TranscriptLineBreaker } from '../util/TranscriptLineBreaker';

const DOMAIN: number = 0x0001;
const TAG: string = 'SubtitleSessionMgr';

export enum SessionStatus {
  IDLE = 'IDLE',
  STARTING = 'STARTING',
  RUNNING = 'RUNNING',
  ERROR = 'ERROR',
  STOPPED = 'STOPPED'
}

export class SessionUiState {
  status: SessionStatus = SessionStatus.IDLE;
  message: string = '';
  inputPreview: string = '';
  outputPreview: string = '';
  lastInputFull: string = '';
  lastOutputFull: string = '';
  canExport: boolean = false;

  clone(): SessionUiState {
    const copy = new SessionUiState();
    copy.status = this.status;
    copy.message = this.message;
    copy.inputPreview = this.inputPreview;
    copy.outputPreview = this.outputPreview;
    copy.lastInputFull = this.lastInputFull;
    copy.lastOutputFull = this.lastOutputFull;
    copy.canExport = this.canExport;
    return copy;
  }
}

export type SessionStateListener = (state: SessionUiState) => void;

/**
 * End-to-end real-time translation session orchestrator:
 * permissions -> continuous background task -> floating subtitle window ->
 * Gemini Live Translate WebSocket (with session resumption, ~10m goAway rotation,
 * multi-key failover & backoff reconnect) -> system playback / mic capture ->
 * translated voice playback & Markdown export retention.
 */
export class SubtitleSessionManager {
  private static readonly MAX_RECONNECTS: number = 6;
  private static readonly RECONNECT_BASE_DELAY_MS: number = 1500;
  private static readonly PREVIEW_THROTTLE_MS: number = 200;

  private static instance: SubtitleSessionManager | null = null;

  private readonly settingsRepo: UserSettingsRepository = UserSettingsRepository.getInstance();
  private readonly apiKeyStore: ApiKeyStore = ApiKeyStore.getInstance();
  private readonly overlay: FloatingSubtitleController = FloatingSubtitleController.getInstance();
  private readonly keepAlive: BackgroundKeepAlive = new BackgroundKeepAlive();

  private context: common.UIAbilityContext | null = null;
  private uiState: SessionUiState = new SessionUiState();
  private listeners: Array<SessionStateListener> = [];

  private currentSettings: UserSettings = new UserSettings();
  private audioSourceMode: AudioSourceMode = AudioSourceMode.MEDIA;
  private sessionSystemInstruction: string = '';
  private sessionVoiceName: string = '';
  private unsubscribeSettings: (() => void) | null = null;

  private liveClient: LiveTranslateClient | null = null;
  private systemCapturer: SystemAudioCapturer | null = null;
  private micCapturer: MicAudioCapturer | null = null;
  private pcmMixer: PcmMixer | null = null;
  private audioPlayer: TranslatedAudioPlayer | null = null;

  private captureStarted: boolean = false;
  private hasEverConnected: boolean = false;
  private startInProgress: boolean = false;
  private stopping: boolean = false;
  private reconnectAttempts: number = 0;
  private reconnectTimer: number = -1;
  private currentApiKey: string = '';
  private failedKeys: Set<string> = new Set<string>();
  private resumePending: boolean = false;

  private accumulatedInput: string = '';
  private accumulatedOutput: string = '';
  private fullInput: string = '';
  private fullOutput: string = '';

  private lastPreviewAtMs: number = 0;
  private pendingPreviewInput: string | null = null;
  private pendingPreviewOutput: string | null = null;
  private previewTimer: number = -1;

  private readonly sameLanguageMode: SameLanguageCaptionMode = new SameLanguageCaptionMode();

  static getInstance(): SubtitleSessionManager {
    if (SubtitleSessionManager.instance === null) {
      SubtitleSessionManager.instance = new SubtitleSessionManager();
    }
    return SubtitleSessionManager.instance;
  }

  getState(): SessionUiState {
    return this.uiState.clone();
  }

  subscribe(listener: SessionStateListener): () => void {
    this.listeners.push(listener);
    listener(this.uiState.clone());
    return (): void => {
      const idx = this.listeners.indexOf(listener);
      if (idx >= 0) {
        this.listeners.splice(idx, 1);
      }
    };
  }

  async startSession(context: common.UIAbilityContext): Promise<boolean> {
    if (this.startInProgress) {
      return false;
    }
    this.startInProgress = true;
    try {
      this.context = context;
      if (this.uiState.status === SessionStatus.STARTING || this.uiState.status === SessionStatus.RUNNING) {
        await this.stopSession(AppStrings.get('status_restarting'), false);
      }

      if (!this.apiKeyStore.hasApiKey()) {
        this.setStatus(SessionStatus.ERROR, AppStrings.get('msg_need_api_key'));
        return false;
      }

      this.currentSettings = this.settingsRepo.getSettings();
      this.audioSourceMode = this.currentSettings.audioSourceMode;
      this.sessionSystemInstruction = UserSettings.normalizeSystemInstruction(this.currentSettings.systemInstruction);
      const rawVoice = this.currentSettings.voiceName.trim();
      this.sessionVoiceName = UserSettings.isUnsupportedCustomVoiceId(rawVoice) ? '' : rawVoice;

      this.stopping = false;
      this.captureStarted = false;
      this.hasEverConnected = false;
      this.reconnectAttempts = 0;
      this.currentApiKey = '';
      this.failedKeys.clear();
      this.resumePending = false;
      this.accumulatedInput = '';
      this.accumulatedOutput = '';
      this.fullInput = '';
      this.fullOutput = '';
      this.lastPreviewAtMs = 0;
      this.pendingPreviewInput = null;
      this.pendingPreviewOutput = null;
      this.clearPreviewTimer();
      this.sameLanguageMode.reset();

      this.uiState.canExport = false;
      this.setStatus(
        SessionStatus.STARTING,
        audioSourceNeedsPlaybackCapture(this.audioSourceMode)
          ? AppStrings.get('status_requesting_capture')
          : AppStrings.get('status_starting')
      );

      if (audioSourceNeedsMicrophone(this.audioSourceMode)) {
        const micGranted = await this.ensureMicrophonePermission(context);
        if (this.stopping) {
          return false;
        }
        if (!micGranted) {
          this.setStatus(SessionStatus.ERROR, AppStrings.get('msg_need_mic_permission'));
          return false;
        }
      }

      const client = new LiveTranslateClient();
      this.liveClient = client;
      client.setCallbacks({
        onStateChange: (state: ConnectionStatus, errorMsg: string): void => {
          if (state === ConnectionStatus.READY) {
            this.onConnectionReady(client);
          } else if (state === ConnectionStatus.FAILED) {
            this.handleConnectionLoss(errorMsg.length > 0 ? errorMsg : AppStrings.get('error_disconnected'));
          } else if (state === ConnectionStatus.CLOSED) {
            this.handleConnectionLoss(AppStrings.get('error_disconnected'));
          }
        },
        onSetupComplete: (): void => {
          this.onConnectionReady(client);
        },
        onInputTranscript: (text: string, langCode: string | null): void => {
          this.accumulatedInput = TranscriptBuffer.append(this.accumulatedInput, text, 800);
          this.fullInput = TranscriptBuffer.append(this.fullInput, text, 200000);
          const target = this.currentSettings.targetLanguageCode;
          const toggled = (langCode === null || langCode.trim().length === 0)
            ? this.sameLanguageMode.onInputTextFallback(
              this.accumulatedInput,
              target,
              this.accumulatedOutput.length === 0
            )
            : this.sameLanguageMode.onDetectedInputLanguage(langCode, target);
          if (toggled !== null) {
            this.applyCaptionMode(toggled);
          } else {
            this.publishCaptionUpdate(true, false);
          }
        },
        onOutputTranscript: (text: string, _langCode: string | null): void => {
          this.accumulatedOutput = TranscriptBuffer.append(this.accumulatedOutput, text, 800);
          this.fullOutput = TranscriptBuffer.append(this.fullOutput, text, 200000);
          this.publishCaptionUpdate(false, true);
        },
        onAudioChunk: (pcm: Uint8Array, mimeType: string | null): void => {
          if (this.sameLanguageMode.shouldPlayTranslatedAudio(this.currentSettings.playTranslatedAudio)) {
            this.audioPlayer?.playPcm(pcm, mimeType);
          }
        },
        onGoAway: (timeLeftMs: number | null): void => {
          this.rotateConnection(timeLeftMs);
        },
        onError: (message: string): void => {
          hilog.warn(DOMAIN, TAG, 'LiveClient error: %{public}s', message);
        }
      });

      // Request system playback capture / mic capture immediately BEFORE showing
      // the floating overlay or opening the WebSocket so the OS authorization
      // dialog appears right away instead of surprising the user mid-interaction.
      const captureOk = await this.startCapturePipeline(client);
      if (!captureOk || this.stopping) {
        return false;
      }

      // Clear previous session's preview once capture actually begins.
      this.uiState.inputPreview = '';
      this.uiState.outputPreview = '';
      this.setStatus(SessionStatus.STARTING, AppStrings.get('status_starting'));
      await this.keepAlive.start(context);
      if (this.stopping) {
        return false;
      }

      try {
        await this.overlay.show(
          context,
          this.currentSettings,
          (x: number, y: number, wVp: number, hVp: number) => {
            this.settingsRepo.update((draft: UserSettings) => {
              draft.overlayX = x;
              draft.overlayY = y;
              draft.overlayWidthVp = wVp;
              draft.overlayHeightVp = hVp;
            });
          },
          () => {
            this.stopSession(AppStrings.get('status_closed_by_user'), false);
          }
        );
      } catch (err) {
        const msg = AppStrings.format('error_float_window_failed', String(err));
        hilog.error(DOMAIN, TAG, '%{public}s', msg);
        await this.stopSession(msg, true);
        return false;
      }

      if (this.stopping) {
        return false;
      }

      const player = new TranslatedAudioPlayer();
      this.audioPlayer = player;
      this.applyTranslatedAudioEnabled();
      player.setVolume(this.currentSettings.translatedVolume);

      this.unsubscribeSettings = this.settingsRepo.subscribe((next: UserSettings) => {
        const prev = this.currentSettings;
        this.currentSettings = next;
        const changed =
          prev.fontSizeFp !== next.fontSizeFp ||
          prev.backgroundAlpha !== next.backgroundAlpha ||
          prev.immersiveOverlay !== next.immersiveOverlay ||
          prev.bilingual !== next.bilingual ||
          prev.playTranslatedAudio !== next.playTranslatedAudio ||
          prev.translatedVolume !== next.translatedVolume;
        if (!changed) {
          return;
        }
        this.overlay.updateSettings(next);
        this.applyTranslatedAudioEnabled();
        this.audioPlayer?.setVolume(next.translatedVolume);
      });

      this.connectLive();
      return true;
    } finally {
      this.startInProgress = false;
    }
  }

  async stopSession(message: string = AppStrings.get('status_stopped'), isError: boolean = false): Promise<void> {
    if (this.stopping) {
      return;
    }
    this.stopping = true;
    this.clearReconnectTimer();
    this.reconnectAttempts = 0;
    this.flushPreview();

    if (this.unsubscribeSettings !== null) {
      this.unsubscribeSettings();
      this.unsubscribeSettings = null;
    }

    const inFull = this.fullInput;
    const rawOut = this.fullOutput;
    const outFull = rawOut.trim().length > 0
      ? rawOut
      : (this.sameLanguageMode.enabled ? inFull : rawOut);

    if (inFull.trim().length > 0 || outFull.trim().length > 0) {
      this.uiState.status = isError ? SessionStatus.ERROR : SessionStatus.STOPPED;
      this.uiState.message = message;
      const inClean = inFull.trim();
      const outClean = outFull.trim();
      const showSeparateSource =
        !this.sameLanguageMode.enabled &&
        inClean.length > 0 &&
        outClean.length > 0 &&
        inClean !== outClean;
      this.uiState.inputPreview = showSeparateSource ? this.formatPreviewText(inFull, 200) : '';
      this.uiState.outputPreview = this.formatPreviewText(outClean.length > 0 ? outFull : inFull, 240);
      this.uiState.lastInputFull = inFull;
      this.uiState.lastOutputFull = outFull;
      this.uiState.canExport = true;
      this.emitState();
    } else {
      this.setStatus(isError ? SessionStatus.ERROR : SessionStatus.STOPPED, message);
    }

    const sysCap = this.systemCapturer;
    this.systemCapturer = null;
    if (sysCap !== null) {
      await sysCap.stop();
    }

    const micCap = this.micCapturer;
    this.micCapturer = null;
    if (micCap !== null) {
      await micCap.stop();
    }

    const mixer = this.pcmMixer;
    this.pcmMixer = null;
    if (mixer !== null) {
      mixer.close();
    }

    const client = this.liveClient;
    this.liveClient = null;
    if (client !== null) {
      client.close();
    }

    const player = this.audioPlayer;
    this.audioPlayer = null;
    if (player !== null) {
      await player.release();
    }

    await this.overlay.hide();

    if (this.context !== null) {
      await this.keepAlive.stop(this.context);
    }

    this.captureStarted = false;
    this.hasEverConnected = false;
  }

  private connectLive(): void {
    const client = this.liveClient;
    if (client === null || this.stopping) {
      return;
    }
    if (this.currentApiKey.trim().length === 0) {
      this.currentApiKey = this.apiKeyStore.activeKey();
    }
    if (this.currentApiKey.trim().length === 0) {
      this.stopSession(AppStrings.get('msg_need_api_key'), true);
      return;
    }
    const handle = client.lastResumptionHandle;
    this.resumePending = handle !== null;
    client.connect(new SessionConfig(
      this.currentSettings.endpoint,
      this.currentApiKey,
      this.currentSettings.modelId,
      SupportedLanguages.canonicalOrDefault(this.currentSettings.targetLanguageCode),
      true,
      handle,
      this.sessionSystemInstruction,
      this.sessionVoiceName
    ));
  }

  private onConnectionReady(client: LiveTranslateClient): void {
    if (this.stopping || client !== this.liveClient) {
      return;
    }
    this.hasEverConnected = true;
    this.reconnectAttempts = 0;
    this.failedKeys.clear();
    if (this.resumePending) {
      this.resumePending = false;
      hilog.info(DOMAIN, TAG, 'Gemini Live session resumed');
    }
    this.setStatus(
      SessionStatus.RUNNING,
      this.fullOutput.length > 0 || this.fullInput.length > 0
        ? AppStrings.get('status_translating')
        : AppStrings.get('status_waiting_audio')
    );
  }

  private rotateConnection(timeLeftMs: number | null): void {
    if (this.stopping || this.reconnectTimer !== -1) {
      return;
    }
    hilog.info(DOMAIN, TAG, 'goAway (timeLeft=%{public}s ms): rotating WS connection', String(timeLeftMs));
    this.connectLive();
  }

  private handleConnectionLoss(message: string): void {
    if (this.stopping || this.reconnectTimer !== -1) {
      return;
    }
    if (this.resumePending) {
      this.resumePending = false;
      this.liveClient?.forgetResumptionHandle();
      hilog.warn(DOMAIN, TAG, 'Resume failed before setup; starting fresh session next');
    }
    if (LiveTranslateClient.isKeyError(message) && this.failOverKey(message)) {
      return;
    }
    if (
      this.liveClient === null ||
      !this.hasEverConnected ||
      this.reconnectAttempts >= SubtitleSessionManager.MAX_RECONNECTS
    ) {
      this.stopSession(message, true);
      return;
    }
    this.scheduleReconnect(message);
  }

  private failOverKey(message: string): boolean {
    this.failedKeys.add(this.currentApiKey);
    const next = this.apiKeyStore.failoverFrom(this.currentApiKey);
    if (next === null || this.failedKeys.has(next)) {
      return false;
    }
    hilog.warn(DOMAIN, TAG, 'API key failed; switching to next key');
    this.currentApiKey = next;
    this.liveClient?.forgetResumptionHandle();
    this.setStatus(SessionStatus.STARTING, AppStrings.format('status_switching_key', message));
    this.connectLive();
    return true;
  }

  private scheduleReconnect(reason: string): void {
    this.reconnectAttempts++;
    const attempt = this.reconnectAttempts;
    this.setStatus(
      SessionStatus.STARTING,
      AppStrings.format('status_reconnecting', reason, attempt, SubtitleSessionManager.MAX_RECONNECTS)
    );
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      if (!this.stopping) {
        this.connectLive();
      }
    }, SubtitleSessionManager.RECONNECT_BASE_DELAY_MS * attempt);
  }

  private async startCapturePipeline(client: LiveTranslateClient): Promise<boolean> {
    if (this.captureStarted || this.stopping) {
      return false;
    }
    this.captureStarted = true;

    const onCaptureError = (msg: string): void => {
      if (!this.stopping) {
        this.stopSession(msg, true);
      }
    };

    try {
      if (this.audioSourceMode === AudioSourceMode.MEDIA) {
        const sysCap = new SystemAudioCapturer();
        this.systemCapturer = sysCap;
        await sysCap.start((pcm: Uint8Array) => {
          client.sendPcm16le(pcm, 16000);
        }, onCaptureError);
      } else if (this.audioSourceMode === AudioSourceMode.MIC) {
        const micCap = new MicAudioCapturer();
        this.micCapturer = micCap;
        await micCap.start((pcm: Uint8Array) => {
          client.sendPcm16le(pcm, 16000);
        }, onCaptureError);
      } else {
        const mixer = new PcmMixer((mixed: Uint8Array) => {
          client.sendPcm16le(mixed, 16000);
        });
        this.pcmMixer = mixer;
        const sysCap = new SystemAudioCapturer();
        this.systemCapturer = sysCap;
        await sysCap.start((pcm: Uint8Array) => {
          mixer.offerMedia(pcm);
        }, onCaptureError);
        if (this.stopping) {
          return false;
        }
        const micCap = new MicAudioCapturer();
        this.micCapturer = micCap;
        await micCap.start((pcm: Uint8Array) => {
          mixer.offerMic(pcm);
        }, onCaptureError);
      }

      return !this.stopping;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.error(DOMAIN, TAG, 'startCapturePipeline failed: %{public}s', msg);
      await this.stopSession(msg.length > 0 ? msg : AppStrings.get('error_capture_start_failed'), true);
      return false;
    }
  }

  private applyCaptionMode(enabled: boolean): void {
    this.overlay.setSameLanguageMode(enabled);
    this.applyTranslatedAudioEnabled();
    this.publishCaptionUpdate(true, true);
  }

  private applyTranslatedAudioEnabled(): void {
    this.audioPlayer?.setEnabled(
      this.sameLanguageMode.shouldPlayTranslatedAudio(this.currentSettings.playTranslatedAudio)
    );
  }

  private formatPreviewText(raw: string, maxChars: number): string {
    const tail = TranscriptBuffer.tailPreview(raw, maxChars);
    return tail.length > 0 ? TranscriptLineBreaker.format(tail) : '';
  }

  private publishCaptionUpdate(inputChanged: boolean, outputChanged: boolean): void {
    const inDisplay = TranscriptLineBreaker.format(this.accumulatedInput);
    const outDisplay = TranscriptLineBreaker.format(this.accumulatedOutput);
    if (this.sameLanguageMode.enabled) {
      const line = inDisplay.trim().length > 0 ? inDisplay : outDisplay;
      this.overlay.updateTranscripts('', line);
      const previewLine = this.formatPreviewText(
        this.accumulatedInput.trim().length > 0 ? this.accumulatedInput : this.accumulatedOutput,
        240
      );
      this.publishPreview('', previewLine);
    } else {
      this.overlay.updateTranscripts(
        inputChanged ? inDisplay : null,
        outputChanged ? outDisplay : null
      );
      this.publishPreview(
        inputChanged ? this.formatPreviewText(this.accumulatedInput, 200) : null,
        outputChanged ? this.formatPreviewText(this.accumulatedOutput, 240) : null
      );
    }
  }

  private publishPreview(input: string | null, output: string | null): void {
    if (input !== null) {
      this.pendingPreviewInput = input;
    }
    if (output !== null) {
      this.pendingPreviewOutput = output;
    }
    const now = Date.now();
    const wait = SubtitleSessionManager.PREVIEW_THROTTLE_MS - (now - this.lastPreviewAtMs);
    if (wait <= 0) {
      this.flushPreview();
      return;
    }
    if (this.previewTimer !== -1) {
      return;
    }
    this.previewTimer = setTimeout(() => {
      this.previewTimer = -1;
      this.flushPreview();
    }, wait);
  }

  private flushPreview(): void {
    this.clearPreviewTimer();
    if (this.pendingPreviewInput === null && this.pendingPreviewOutput === null) {
      return;
    }
    this.lastPreviewAtMs = Date.now();
    if (this.pendingPreviewInput !== null) {
      this.uiState.inputPreview = this.pendingPreviewInput;
    }
    if (this.pendingPreviewOutput !== null) {
      this.uiState.outputPreview = this.pendingPreviewOutput;
    }
    this.pendingPreviewInput = null;
    this.pendingPreviewOutput = null;
    this.emitState();
  }

  private async ensureMicrophonePermission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const permissions: Array<Permissions> = ['ohos.permission.MICROPHONE'];
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      return result.authResults.length > 0 && result.authResults[0] === 0;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'requestPermissionsFromUser(MICROPHONE) failed: %{public}s', String(err));
      return false;
    }
  }

  private setStatus(status: SessionStatus, message: string): void {
    this.uiState.status = status;
    this.uiState.message = message;
    this.emitState();
  }

  private emitState(): void {
    const snap = this.uiState.clone();
    for (let i = 0; i < this.listeners.length; i++) {
      try {
        this.listeners[i](snap.clone());
      } catch (_err) {
      }
    }
  }

  private clearReconnectTimer(): void {
    if (this.reconnectTimer !== -1) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
  }

  private clearPreviewTimer(): void {
    if (this.previewTimer !== -1) {
      clearTimeout(this.previewTimer);
      this.previewTimer = -1;
    }
  }
}
