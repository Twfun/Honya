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
import fileUri from '@ohos.file.fileuri';
import { Context } from '@kit.AbilityKit';
import { safeFileWrite } from '../platform/PlatformIo';
import { encodeBackupFile } from './BackupTasks';
import {
  BackupCreateOptions, BackupCreateRuntime, CreateResult, CreateStats, DEFAULT_BACKUP_CREATE_OPTIONS
} from './BackupCreateRuntime';
import { LibraryRepository } from '../library/LibraryRepository';
import { libraryRuntime } from '../data/LibraryRuntime';
import { ArkDataLibraryRepository } from '../data/MihonDatabase';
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

/** `com.twfun.honya_2026-11-10_08-20.tachibk` (upstream uses its APPLICATION_ID). */
function defaultFileName(now: Date): string {
  const stamp: string = `${now.getFullYear()}-${pad2(now.getMonth() + 1)}-${pad2(now.getDate())}` +
    `_${pad2(now.getHours())}-${pad2(now.getMinutes())}`;
  return `com.twfun.honya_${stamp}.tachibk`;
}

export class BackupFileWriterRuntime {
  private context?: Context;

  configure(context: Context): void { this.context = context; }

  async export(onChoosing?: () => void, onWriting?: () => void,
    createOptions: BackupCreateOptions = DEFAULT_BACKUP_CREATE_OPTIONS): Promise<BackupExportResult | undefined> {
    if (!this.context) throw new Error('文件选择器尚未配置 UIAbilityContext');
    await libraryRuntime.waitUntilReady();
    const repository = libraryRuntime.getRepository();
    if (!(repository instanceof ArkDataLibraryRepository)) {
      throw new Error('书架数据库暂不可用，请重启 Honya 后重试。');
    }
    const build = (snapshot: LibraryRepository): Promise<CreateResult> => new BackupCreateRuntime(snapshot,
      async (sourceId: string): Promise<string> => {
        try {
          const entry: SourceCatalogEntry | undefined = await sourceRuntime.findCatalogEntry(sourceId);
          return entry !== undefined ? entry.name : '';
        } catch (_) {
          return '';
        }
      }).build(createOptions);
    const created: CreateResult = await repository.runInReadSnapshot(build);
    const buffer = await encodeBackupFile(created.backup);

    const fileName: string = defaultFileName(new Date());
    const viewPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(this.context);
    const options: picker.DocumentSaveOptions = {
      newFileNames: [fileName],
      fileSuffixChoices: ['Mihon 备份|.tachibk']
    };
    if (canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection')) {
      options.autoCreateEmptyFile = false;
    }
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
    try {
      // fs.open accepts a document URI (API 9+); the picker grants write access.
      await safeFileWrite(uri, buffer, true, true);
    } catch (error) {
      throw new Error(`备份文件写入失败：${error instanceof Error ? error.message : String(error)}`);
    }
    let savedFileName = '';
    try { savedFileName = new fileUri.FileUri(uri).name; } catch (_) {}
    const result: BackupExportResult = {
      uri: uri,
      fileName: savedFileName,
      bytes: buffer.byteLength,
      stats: created.stats,
      warnings: created.warnings
    };
    return result;
  }
}

export const backupFileWriterRuntime: BackupFileWriterRuntime = new BackupFileWriterRuntime();
