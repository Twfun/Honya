/**
 * SDK boundary for EXPORTING a Mihon backup: collect local data -> encode ->
 * DocumentViewPicker.save -> write bytes to the returned URI.
 *
 * Encoding/collection live in pure modules (BackupEncoder / BackupCreateRuntime)
 * so the Node harness can test them without @ohos.*. This file only does the
 * platform I/O and filename formatting.
 *
 * Design §10 forbids exporting login tokens / unverified settings; the pure
 * runtime already omits preferences and extension-store addresses.
 */

import picker from '@ohos.file.picker';
import { Context } from '@kit.AbilityKit';
import { safeFileWrite } from '../platform/PlatformIo';
import { encodeBackup } from './BackupEncoder';
import {
  BackupCreateOptions, BackupCreateRuntime, CreateResult, CreateStats, DEFAULT_BACKUP_CREATE_OPTIONS
} from './BackupCreateRuntime';
import { LibraryRepository } from '../library/LibraryRepository';
import { libraryRuntime } from '../data/LibraryRuntime';
import { sourceRuntime } from '../source/SourceRuntime';
import { SourceCatalogEntry } from '../source/SourceCatalog';

export interface BackupExportResult {
  readonly uri: string;
  readonly fileName: string;
  readonly bytes: number;
  readonly stats: CreateStats;
  readonly warnings: string[];
}

function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

/** `com.mihon.harmony_2026-11-10_08-20.tachibk` (upstream uses its APPLICATION_ID). */
function defaultFileName(now: Date): string {
  const stamp: string = `${now.getFullYear()}-${pad2(now.getMonth() + 1)}-${pad2(now.getDate())}` +
    `_${pad2(now.getHours())}-${pad2(now.getMinutes())}`;
  return `com.mihon.harmony_${stamp}.tachibk`;
}

export class BackupFileWriterRuntime {
  private context?: Context;

  configure(context: Context): void { this.context = context; }

  async export(onChoosing?: () => void, onWriting?: () => void,
    createOptions: BackupCreateOptions = DEFAULT_BACKUP_CREATE_OPTIONS): Promise<BackupExportResult | undefined> {
    if (!this.context) throw new Error('文件选择器尚未配置 UIAbilityContext');
    await libraryRuntime.waitUntilReady();
    const repository: LibraryRepository = libraryRuntime.getRepository();
    const runtime: BackupCreateRuntime = new BackupCreateRuntime(repository,
      async (sourceId: string): Promise<string> => {
        try {
          const entry: SourceCatalogEntry | undefined = await sourceRuntime.findCatalogEntry(sourceId);
          return entry !== undefined ? entry.name : '';
        } catch (_) {
          return '';
        }
      });
    const created: CreateResult = await runtime.build(createOptions);
    const bytes: Uint8Array = encodeBackup(created.backup, true);

    const fileName: string = defaultFileName(new Date());
    const viewPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(this.context);
    const options: picker.DocumentSaveOptions = {
      newFileNames: [fileName],
      fileSuffixChoices: ['Mihon 备份|.tachibk']
    };
    let uris: string[];
    try {
      onChoosing?.();
      uris = await viewPicker.save(options);
    } catch (error) {
      throw new Error(`备份保存位置选择失败：${error instanceof Error ? error.message : String(error)}`);
    }
    if (uris.length === 0) return undefined;   // user cancelled

    onWriting?.();
    const uri: string = uris[0];
    const buffer: ArrayBuffer = new ArrayBuffer(bytes.length);
    const view: Uint8Array = new Uint8Array(buffer);
    for (let i: number = 0; i < bytes.length; i++) view[i] = bytes[i];
    try {
      // fs.open accepts a document URI (API 9+); the picker grants write access.
      await safeFileWrite(uri, buffer);
    } catch (error) {
      throw new Error(`备份文件写入失败：${error instanceof Error ? error.message : String(error)}`);
    }
    const result: BackupExportResult = {
      uri: uri,
      fileName: fileName,
      bytes: bytes.length,
      stats: created.stats,
      warnings: created.warnings
    };
    return result;
  }
}

export const backupFileWriterRuntime: BackupFileWriterRuntime = new BackupFileWriterRuntime();
