/**
 * Holds PCM captured while no WebSocket connection is ready (planned ~10-minute
 * connection rotation or reconnect backoff) and replays coalesced frames after
 * the next setupComplete so speech in the gap is not dropped.
 */
export class PendingAudioBuffer {
  private readonly maxBytes: number;
  private readonly maxFrameBytes: number;
  private chunks: Array<Uint8Array> = [];
  private _sizeBytes: number = 0;
  private _droppedBytes: number = 0;

  constructor(maxBytes: number, maxFrameBytes: number) {
    this.maxBytes = maxBytes;
    this.maxFrameBytes = maxFrameBytes;
  }

  get sizeBytes(): number {
    return this._sizeBytes;
  }

  get droppedBytes(): number {
    return this._droppedBytes;
  }

  add(chunk: Uint8Array): void {
    if (chunk.length === 0) {
      return;
    }
    this.chunks.push(chunk);
    this._sizeBytes += chunk.length;
    while (this._sizeBytes > this.maxBytes && this.chunks.length > 0) {
      const oldest = this.chunks.shift();
      if (oldest !== undefined) {
        this._sizeBytes -= oldest.length;
        this._droppedBytes += oldest.length;
      }
    }
  }

  drain(): Array<Uint8Array> {
    const frames: Array<Uint8Array> = [];
    let currentParts: Array<Uint8Array> = [];
    let currentLen = 0;

    for (let i = 0; i < this.chunks.length; i++) {
      const chunk = this.chunks[i];
      if (currentLen > 0 && currentLen + chunk.length > this.maxFrameBytes) {
        frames.push(this.concatParts(currentParts, currentLen));
        currentParts = [];
        currentLen = 0;
      }
      currentParts.push(chunk);
      currentLen += chunk.length;
    }
    if (currentLen > 0) {
      frames.push(this.concatParts(currentParts, currentLen));
    }
    this.clear();
    return frames;
  }

  clear(): void {
    this.chunks = [];
    this._sizeBytes = 0;
    this._droppedBytes = 0;
  }

  private concatParts(parts: Array<Uint8Array>, totalLen: number): Uint8Array {
    if (parts.length === 1) {
      return parts[0];
    }
    const merged = new Uint8Array(totalLen);
    let offset = 0;
    for (let i = 0; i < parts.length; i++) {
      merged.set(parts[i], offset);
      offset += parts[i].length;
    }
    return merged;
  }
}
