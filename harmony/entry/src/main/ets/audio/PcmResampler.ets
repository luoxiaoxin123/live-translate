/**
 * Linear resampler: PCM16 LE mono/stereo @ fromRate -> Uint8Array PCM16 LE mono @ toRate.
 */
export class PcmResampler {
  private readonly fromRate: number;
  private readonly toRate: number;
  private readonly channels: number;
  private readonly step: number;
  private position: number = 0;

  constructor(fromRate: number, toRate: number, channels: number = 1) {
    this.fromRate = fromRate;
    this.toRate = toRate;
    this.channels = channels >= 2 ? 2 : 1;
    this.step = fromRate / toRate;
  }

  resampleBytes(inputBuffer: ArrayBuffer): Uint8Array {
    const byteLen = inputBuffer.byteLength;
    if (byteLen < 2 * this.channels) {
      return new Uint8Array(0);
    }
    const view = new DataView(inputBuffer);
    const frameBytes = 2 * this.channels;
    const frameCount = Math.floor(byteLen / frameBytes);
    if (frameCount <= 0) {
      return new Uint8Array(0);
    }

    // Fast path: already mono at target rate
    if (this.channels === 1 && this.fromRate === this.toRate) {
      const exactBytes = frameCount * 2;
      const out = new Uint8Array(exactBytes);
      out.set(new Uint8Array(inputBuffer, 0, exactBytes));
      return out;
    }

    const mono = new Int16Array(frameCount);
    if (this.channels === 1) {
      for (let i = 0; i < frameCount; i++) {
        mono[i] = view.getInt16(i * 2, true);
      }
    } else {
      for (let i = 0; i < frameCount; i++) {
        const left = view.getInt16(i * 4, true);
        const right = view.getInt16(i * 4 + 2, true);
        mono[i] = Math.trunc((left + right) / 2);
      }
    }

    if (this.fromRate === this.toRate) {
      const out = new Uint8Array(frameCount * 2);
      const outView = new DataView(out.buffer);
      for (let i = 0; i < frameCount; i++) {
        outView.setInt16(i * 2, mono[i], true);
      }
      return out;
    }

    const maxOutSamples = Math.max(1, Math.floor(frameCount / this.step) + 2);
    const out = new Uint8Array(maxOutSamples * 2);
    let outIndex = 0;
    let pos = this.position;

    while (pos < frameCount - 1) {
      const idx = Math.floor(pos);
      const frac = pos - idx;
      const s0 = mono[idx];
      const s1 = mono[Math.min(idx + 1, frameCount - 1)];
      let sample = Math.trunc(s0 + (s1 - s0) * frac);
      if (sample > 32767) {
        sample = 32767;
      } else if (sample < -32768) {
        sample = -32768;
      }
      if (outIndex + 1 >= out.length) {
        break;
      }
      out[outIndex++] = sample & 0xFF;
      out[outIndex++] = (sample >> 8) & 0xFF;
      pos += this.step;
    }

    this.position = pos - frameCount;
    if (this.position < 0) {
      this.position = 0;
    }
    return outIndex === out.length ? out : out.slice(0, outIndex);
  }
}
