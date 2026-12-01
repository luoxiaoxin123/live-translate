import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppStrings } from './AppStrings';
import { TranscriptLineBreaker } from './TranscriptLineBreaker';

export class ExportResult {
  readonly ok: boolean;
  readonly cancelled: boolean;
  readonly detail: string;

  constructor(ok: boolean, cancelled: boolean, detail: string) {
    this.ok = ok;
    this.cancelled = cancelled;
    this.detail = detail;
  }
}

export class ExportTranslator {
  static buildMarkdown(sourceText: string, translationText: string, stoppedAt: Date = new Date()): string {
    const timeLabel = ExportTranslator.formatDateTime(stoppedAt);
    const lines: Array<string> = [
      AppStrings.get('export_title'),
      '',
      AppStrings.format('export_stopped_at', timeLabel),
      '',
      AppStrings.get('export_source'),
      '',
      ExportTranslator.formatExportBody(sourceText),
      '',
      AppStrings.get('export_translation'),
      '',
      ExportTranslator.formatExportBody(translationText),
      ''
    ];
    return lines.join('\n');
  }

  static fileName(stoppedAt: Date = new Date()): string {
    const month = stoppedAt.getMonth() + 1;
    const day = stoppedAt.getDate();
    const hh = ExportTranslator.pad2(stoppedAt.getHours());
    const mm = ExportTranslator.pad2(stoppedAt.getMinutes());
    const datePart = `${ExportTranslator.pad2(month)}${ExportTranslator.pad2(day)}`;
    const hmPart = `${hh}-${mm}`;
    return AppStrings.format('export_file_name', datePart, hmPart);
  }

  static async saveWithPicker(
    context: common.UIAbilityContext,
    suggestedName: string,
    content: string
  ): Promise<ExportResult> {
    try {
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [suggestedName];
      saveOptions.fileSuffixChoices = ['Markdown|.md'];
      const docPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await docPicker.save(saveOptions);
      if (uris.length === 0 || uris[0].length === 0) {
        return new ExportResult(false, true, AppStrings.get('subtitle_export_cancelled'));
      }
      const targetUri = uris[0];
      const file = fileIo.openSync(
        targetUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      try {
        const encoder = util.TextEncoder.create('utf-8');
        const bytes = encoder.encodeInto(content);
        fileIo.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
      } finally {
        fileIo.closeSync(file.fd);
      }
      const displayName = ExportTranslator.extractDisplayName(targetUri, suggestedName);
      return new ExportResult(true, false, displayName);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return new ExportResult(false, false, msg);
    }
  }

  private static formatExportBody(text: string): string {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      return AppStrings.get('export_empty');
    }
    return TranscriptLineBreaker.formatForMarkdown(trimmed);
  }

  private static formatDateTime(date: Date): string {
    const y = date.getFullYear();
    const m = ExportTranslator.pad2(date.getMonth() + 1);
    const d = ExportTranslator.pad2(date.getDate());
    const hh = ExportTranslator.pad2(date.getHours());
    const mm = ExportTranslator.pad2(date.getMinutes());
    return `${y}-${m}-${d} ${hh}:${mm}`;
  }

  private static pad2(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  private static extractDisplayName(uri: string, fallback: string): string {
    const slash = uri.lastIndexOf('/');
    if (slash >= 0 && slash + 1 < uri.length) {
      try {
        return decodeURIComponent(uri.substring(slash + 1));
      } catch (_err) {
        return uri.substring(slash + 1);
      }
    }
    return fallback;
  }
}
