import { TranscriptBuffer } from './TranscriptBuffer';

export class TranscriptLineBreaker {
  static readonly DEFAULT_MIN_LINE_CHARS: number = 20;

  private static readonly CLOSERS: string = '”’"\'」』）)】》>';

  private static readonly ABBREVIATIONS: Set<string> = new Set<string>([
    'mr', 'mrs', 'ms', 'dr', 'jr', 'sr', 'vs', 'etc', 'inc', 'ltd',
    'prof', 'st', 'approx', 'est', 'dept', 'fig', 'vol', 'pp', 'ch',
    'no', 'nos', 'al', 'eg', 'ie', 'ave', 'blvd', 'rd',
    'jan', 'feb', 'mar', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept',
    'oct', 'nov', 'dec'
  ]);

  static format(text: string, minLineChars: number = TranscriptLineBreaker.DEFAULT_MIN_LINE_CHARS): string {
    if (text.length === 0 || minLineChars <= 0) {
      return text;
    }
    const cleaned = TranscriptBuffer.collapseCjkInteriorSpaces(text);
    let out = '';
    let i = 0;
    let lineLen = 0;

    while (i < cleaned.length) {
      const c = cleaned.charAt(i);
      if (c === '\n') {
        out += '\n';
        lineLen = 0;
        i++;
        continue;
      }

      const end = TranscriptLineBreaker.sentenceEndExtent(cleaned, i);
      if (end !== -1) {
        out += cleaned.substring(i, end + 1);
        lineLen += end - i + 1;
        i = end + 1;
        const hasSpace = i < cleaned.length && cleaned.charAt(i) === ' ';
        const afterSpace = hasSpace ? i + 1 : i;
        const lastChar = out.length > 0 ? out.charAt(out.length - 1) : '';
        const canBreak = lineLen >= minLineChars &&
          afterSpace < cleaned.length &&
          cleaned.charAt(afterSpace) !== '\n' &&
          lastChar !== '\n';
        if (canBreak) {
          if (hasSpace) {
            i++;
          }
          out += '\n';
          lineLen = 0;
        } else if (hasSpace) {
          out += ' ';
          lineLen++;
          i++;
        }
        continue;
      }

      out += c;
      lineLen++;
      i++;
    }
    return out;
  }

  static formatForMarkdown(text: string, minLineChars: number = TranscriptLineBreaker.DEFAULT_MIN_LINE_CHARS): string {
    const lined = TranscriptLineBreaker.format(text, minLineChars);
    if (lined.length === 0) {
      return lined;
    }
    return lined.replace(/\n+/g, '\n\n').trim();
  }

  private static sentenceEndExtent(text: string, start: number): number {
    const c = text.charAt(start);
    let end = -1;
    if (c === '。' || c === '．' || c === '！' || c === '？' || c === '!' || c === '?') {
      end = start;
    } else if (c === '…') {
      let j = start;
      while (j + 1 < text.length && text.charAt(j + 1) === '…') {
        j++;
      }
      end = j;
    } else if (c === '.') {
      if (start + 1 < text.length && text.charAt(start + 1) === '.') {
        let j = start;
        while (j + 1 < text.length && text.charAt(j + 1) === '.') {
          j++;
        }
        end = j;
      } else if (TranscriptLineBreaker.isAsciiPeriodSentenceEnd(text, start)) {
        end = start;
      }
    }

    if (end === -1) {
      return -1;
    }
    while (end + 1 < text.length && TranscriptLineBreaker.CLOSERS.indexOf(text.charAt(end + 1)) >= 0) {
      end++;
    }
    return end;
  }

  private static isAsciiPeriodSentenceEnd(text: string, index: number): boolean {
    const prev = index > 0 ? text.charAt(index - 1) : '';
    const next = index + 1 < text.length ? text.charAt(index + 1) : '';
    if (prev === '.' || next === '.') {
      return false;
    }
    if (next.length > 0 && TranscriptLineBreaker.isAsciiDigit(next)) {
      return false;
    }
    if (TranscriptLineBreaker.isCommonAbbreviation(text, index)) {
      return false;
    }
    if (prev.length > 0 && TranscriptLineBreaker.isAsciiUpper(prev)) {
      const prev2 = index >= 2 ? text.charAt(index - 2) : '';
      if (prev2.length === 0 || !TranscriptLineBreaker.isAsciiLetter(prev2)) {
        if (next.length > 0 && TranscriptLineBreaker.isAsciiUpper(next)) {
          return false;
        }
        if (next === ' ') {
          const afterSpace = index + 2 < text.length ? text.charAt(index + 2) : '';
          if (afterSpace.length > 0 && TranscriptLineBreaker.isAsciiLower(afterSpace)) {
            return false;
          }
        }
      }
    }
    return true;
  }

  private static isCommonAbbreviation(text: string, periodIndex: number): boolean {
    let start = periodIndex - 1;
    while (start >= 0 && TranscriptLineBreaker.isAsciiLetter(text.charAt(start))) {
      start--;
    }
    start++;
    if (start >= periodIndex) {
      return false;
    }
    return TranscriptLineBreaker.ABBREVIATIONS.has(text.substring(start, periodIndex).toLowerCase());
  }

  private static isAsciiLetter(c: string): boolean {
    const code = c.charCodeAt(0);
    return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
  }

  private static isAsciiUpper(c: string): boolean {
    const code = c.charCodeAt(0);
    return code >= 0x41 && code <= 0x5A;
  }

  private static isAsciiLower(c: string): boolean {
    const code = c.charCodeAt(0);
    return code >= 0x61 && code <= 0x7A;
  }

  private static isAsciiDigit(c: string): boolean {
    const code = c.charCodeAt(0);
    return code >= 0x30 && code <= 0x39;
  }
}
