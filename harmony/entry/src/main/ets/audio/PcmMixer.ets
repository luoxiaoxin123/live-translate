/**
 * Mixes two 16 kHz mono PCM16 LE streams (media + mic) by averaging samples.
 */
export class PcmMixer {
  private static readonly MAX_QUEUE_BYTES: number = 48000;

  private readonly onMixed: (chunk: Uint8Array) => void;
  private mediaQ: Array<Uint8Array> = [];
  private micQ: Array<Uint8Array> = [];
  private mediaOff: number = 0;
  private micOff: number = 0;
  private mediaBytes: number = 0;
  private micBytes: number = 0;
  private closed: boolean = false;

  constructor(onMixed: (chunk: Uint8Array) => void) {
    this.onMixed = onMixed;
  }

  offerMedia(chunk: Uint8Array): void {
    this.offer(chunk, true);
  }

  offerMic(chunk: Uint8Array): void {
    this.offer(chunk, false);
  }

  close(): void {
    this.closed = true;
    this.mediaQ = [];
    this.micQ = [];
    this.mediaOff = 0;
    this.micOff = 0;
    this.mediaBytes = 0;
    this.micBytes = 0;
  }

  private offer(chunk: Uint8Array, media: boolean): void {
    if (this.closed || chunk.length === 0) {
      return;
    }
    if (media) {
      this.mediaQ.push(chunk);
      this.mediaBytes += chunk.length;
      this.trim(true);
    } else {
      this.micQ.push(chunk);
      this.micBytes += chunk.length;
      this.trim(false);
    }
    this.drain();
  }

  private trim(media: boolean): void {
    let bytes = media ? this.mediaBytes : this.micBytes;
    let off = media ? this.mediaOff : this.micOff;
    const q = media ? this.mediaQ : this.micQ;

    while (bytes > PcmMixer.MAX_QUEUE_BYTES && q.length > 0) {
      const head = q[0];
      const remain = head.length - off;
      if (bytes - remain >= PcmMixer.MAX_QUEUE_BYTES) {
        q.shift();
        bytes -= remain;
        off = 0;
      } else {
        let drop = bytes - PcmMixer.MAX_QUEUE_BYTES;
        if (drop % 2 !== 0) {
          drop++;
        }
        drop = Math.min(drop, remain);
        off += drop;
        bytes -= drop;
        if (off >= head.length) {
          q.shift();
          off = 0;
        }
        break;
      }
    }

    if (media) {
      this.mediaBytes = bytes;
      this.mediaOff = off;
    } else {
      this.micBytes = bytes;
      this.micOff = off;
    }
  }

  private drain(): void {
    this.dropUnalignedHeads();
    const mixBytes = Math.min(this.mediaBytes, this.micBytes) & ~1;
    if (mixBytes <= 0) {
      return;
    }
    const out = new Uint8Array(mixBytes);
    let written = 0;

    while (written < mixBytes && this.mediaQ.length > 0 && this.micQ.length > 0) {
      const mediaHead = this.mediaQ[0];
      const micHead = this.micQ[0];
      const mediaRemain = mediaHead.length - this.mediaOff;
      const micRemain = micHead.length - this.micOff;
      const chunkBytes = Math.min(mixBytes - written, Math.min(mediaRemain, micRemain)) & ~1;
      if (chunkBytes <= 0) {
        this.dropUnalignedHeads();
        if (this.mediaQ.length === 0 || this.micQ.length === 0) {
          break;
        }
        if ((this.mediaQ[0].length - this.mediaOff) <= 1 || (this.micQ[0].length - this.micOff) <= 1) {
          continue;
        }
        break;
      }

      PcmMixer.mixAverage(mediaHead, this.mediaOff, micHead, this.micOff, out, written, chunkBytes);
      this.mediaOff += chunkBytes;
      this.mediaBytes -= chunkBytes;
      if (this.mediaOff >= mediaHead.length) {
        this.mediaQ.shift();
        this.mediaOff = 0;
      }
      this.micOff += chunkBytes;
      this.micBytes -= chunkBytes;
      if (this.micOff >= micHead.length) {
        this.micQ.shift();
        this.micOff = 0;
      }
      written += chunkBytes;
    }

    if (written > 0 && !this.closed) {
      this.onMixed(written === out.length ? out : out.slice(0, written));
    }
  }

  private dropUnalignedHeads(): void {
    this.dropUnalignedHead(true);
    this.dropUnalignedHead(false);
  }

  private dropUnalignedHead(media: boolean): void {
    const q = media ? this.mediaQ : this.micQ;
    let off = media ? this.mediaOff : this.micOff;
    let bytes = media ? this.mediaBytes : this.micBytes;

    while (q.length > 0) {
      const remain = q[0].length - off;
      if (remain <= 0) {
        q.shift();
        off = 0;
        continue;
      }
      if (remain === 1) {
        q.shift();
        bytes -= 1;
        off = 0;
        continue;
      }
      break;
    }

    if (media) {
      this.mediaOff = off;
      this.mediaBytes = bytes;
    } else {
      this.micOff = off;
      this.micBytes = bytes;
    }
  }

  private static mixAverage(
    media: Uint8Array,
    mediaOff: number,
    mic: Uint8Array,
    micOff: number,
    out: Uint8Array,
    outOff: number,
    bytes: number
  ): void {
    let i = 0;
    while (i < bytes) {
      const mSample = PcmMixer.sampleAt(media, mediaOff + i);
      const uSample = PcmMixer.sampleAt(mic, micOff + i);
      let mixed = Math.trunc((mSample + uSample) / 2);
      if (mixed > 32767) {
        mixed = 32767;
      } else if (mixed < -32768) {
        mixed = -32768;
      }
      out[outOff + i] = mixed & 0xFF;
      out[outOff + i + 1] = (mixed >> 8) & 0xFF;
      i += 2;
    }
  }

  private static sampleAt(buf: Uint8Array, index: number): number {
    const raw = buf[index] | (buf[index + 1] << 8);
    return raw >= 0x8000 ? raw - 0x10000 : raw;
  }
}
