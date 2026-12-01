export class TranscriptBuffer {
  private static readonly CLOSERS: string = '”’"\'」』）)】》>';

  static append(current: string, chunk: string, maxChars: number): string {
    if (chunk.length === 0) {
      return current;
    }
    let next: string;
    if (chunk.length >= current.length && chunk.startsWith(current)) {
      next = chunk;
    } else if (current.endsWith(chunk)) {
      next = current;
    } else {
      if (TranscriptBuffer.shouldInsertJoinSpace(current, chunk)) {
        next = current + ' ' + chunk;
      } else {
        next = current + chunk;
      }
    }

    if (maxChars > 0 && next.length > maxChars) {
      let cut = next.length - maxChars;
      if (cut < next.length && TranscriptBuffer.isLowSurrogate(next.charCodeAt(cut))) {
        cut++;
      }
      cut = TranscriptBuffer.alignCutToSentenceBoundary(next, cut);
      if (cut > 0) {
        next = next.substring(cut);
      }
    }
    return next;
  }

  static alignCutToSentenceBoundary(buffer: string, startCut: number): number {
    if (startCut <= 0 || startCut >= buffer.length) {
      return startCut;
    }
    const windowSize = 64;
    const limit = Math.min(startCut + windowSize, buffer.length);
    for (let i = startCut; i < limit; i++) {
      if (TranscriptBuffer.isSentenceEnd(buffer.charAt(i))) {
        let end = i + 1;
        while (end < buffer.length && TranscriptBuffer.CLOSERS.indexOf(buffer.charAt(end)) >= 0) {
          end++;
        }
        if (end < buffer.length && buffer.charAt(end) === ' ') {
          end++;
        }
        return Math.min(end, buffer.length);
      }
    }
    return startCut;
  }

  /**
   * Returns the most recent tail of a transcript (up to maxChars), starting on a
   * clean sentence boundary when possible (or a clause/word boundary prefixed with
   * an ellipsis) so previews always show coherent latest captions.
   */
  static tailPreview(text: string, maxChars: number): string {
    const cleaned = TranscriptBuffer.collapseCjkInteriorSpaces(text).trim();
    if (cleaned.length === 0 || maxChars <= 0 || cleaned.length <= maxChars) {
      return cleaned;
    }
    let startCut = cleaned.length - maxChars;
    if (startCut < cleaned.length && TranscriptBuffer.isLowSurrogate(cleaned.charCodeAt(startCut))) {
      startCut++;
    }
    const minRemaining = Math.min(48, Math.floor(maxChars / 3));
    const sentenceCut = TranscriptBuffer.alignCutToSentenceBoundary(cleaned, startCut);
    if (sentenceCut > startCut && cleaned.length - sentenceCut >= minRemaining) {
      return cleaned.substring(sentenceCut).trim();
    }
    const wordLimit = Math.min(startCut + 36, cleaned.length - minRemaining);
    let cut = startCut;
    for (let i = startCut; i < wordLimit; i++) {
      const ch = cleaned.charAt(i);
      if (ch === ' ' || ch === '，' || ch === ',' || ch === '、' || ch === '；' || ch === ';') {
        cut = i + 1;
        while (cut < cleaned.length && cleaned.charAt(cut) === ' ') {
          cut++;
        }
        break;
      }
    }
    const snippet = cleaned.substring(cut).trim();
    return snippet.length > 0 ? `…${snippet}` : cleaned.substring(startCut).trim();
  }

  static collapseCjkInteriorSpaces(text: string): string {
    if (text.length < 3) {
      return text;
    }
    let out = '';
    let i = 0;
    while (i < text.length) {
      const c = text.charAt(i);
      if (TranscriptBuffer.isBreakableSpace(c)) {
        const prev = out.length > 0 ? out.charAt(out.length - 1) : '';
        let j = i;
        while (j < text.length && TranscriptBuffer.isBreakableSpace(text.charAt(j))) {
          j++;
        }
        const next = j < text.length ? text.charAt(j) : '';
        if (
          prev.length > 0 &&
          next.length > 0 &&
          TranscriptBuffer.isCjkWriting(prev) &&
          TranscriptBuffer.isCjkWriting(next)
        ) {
          i = j;
          continue;
        }
      }
      out += c;
      i++;
    }
    return out;
  }

  static shouldInsertJoinSpace(buffer: string, chunk: string): boolean {
    if (buffer.length === 0 || chunk.length === 0) {
      return false;
    }
    const left = buffer.charAt(buffer.length - 1);
    const right = chunk.charAt(0);
    if (TranscriptBuffer.isWhitespace(left) || TranscriptBuffer.isWhitespace(right)) {
      return false;
    }
    if (TranscriptBuffer.isCjkWriting(left) || TranscriptBuffer.isCjkWriting(right)) {
      return false;
    }
    return true;
  }

  static isCjkWriting(c: string): boolean {
    const code = c.charCodeAt(0);
    if (code === 0x3000) {
      return false;
    }
    if (code >= 0x2E80 && code <= 0x9FFF) {
      return true;
    }
    if (code >= 0xF900 && code <= 0xFAFF) {
      return true;
    }
    if (code >= 0xFF00 && code <= 0xFFEF) {
      return true;
    }
    if (code >= 0xAC00 && code <= 0xD7AF) {
      return true;
    }
    return false;
  }

  private static isSentenceEnd(c: string): boolean {
    return c === '。' || c === '．' || c === '！' || c === '？' ||
      c === '.' || c === '!' || c === '?' || c === '…' || c === '\n';
  }

  private static isBreakableSpace(c: string): boolean {
    return c === ' ' || c === '\u00A0' || c === '\u3000';
  }

  private static isWhitespace(c: string): boolean {
    return c.trim().length === 0;
  }

  private static isLowSurrogate(code: number): boolean {
    return code >= 0xDC00 && code <= 0xDFFF;
  }
}
