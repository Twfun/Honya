/**
 * SDK boundary for Mihon backup files: document picker -> staged copy -> bytes ->
 * decoded backup. Byte parsing itself lives in BackupCodec.ets (SDK-free,
 * Node-testable).
 *
 * The picked file is copied into app temporary storage for preview. A confirmed restore
 * moves the copy into filesDir with a unique name for resuming later.
 */

import picker from '@ohos.file.picker';
import fileUri from '@ohos.file.fileuri';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { Context } from '@kit.AbilityKit';
import { DecodeResult, MAX_BACKUP_FILE_BYTES } from './BackupCodec';
import { safeFileList, safeFileMkdir, safeFileRename, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';
import type { LibraryRepository } from '../library/LibraryRepository';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { automaticBackupPath } from './AutomaticBackup';
import { decodeBackupFile } from './BackupTasks';

const STAGED_BACKUP_NAME = /^([a-f0-9]{64})(?:-[a-f0-9]{32})?\.bin$/;

export interface BackupFileResult {
  readonly uri: string;
  /** SHA-256 of the file; also the restore session id. */
  readonly sessionId: string;
  /** URI-encoded file name kept in the restore journal. */
  readonly fileName: string;
  /** Copy of the file inside app storage, usable after the picker URI expires. */
  readonly stagedPath: string;
  readonly bytes: number;
  readonly result: DecodeResult;
}

export function backupDisplayName(fileName: string): string {
  try { return decodeURIComponent(fileName); } catch (_) { return fileName; }
}

export class BackupFileReaderRuntime {
  private context?: Context;
  private stageDir: string = '';
  private previewDir: string = '';
  private stagedRecovery?: Promise<void>;

  configure(context: Context): void {
    this.context = context;
    this.stageDir = `${context.filesDir}/mihon-backups`;
    this.previewDir = `${context.tempDir}/mihon-backup-preview`;
  }

  async pickAndDecode(onPicked: (uri: string, fileName: string) => void): Promise<BackupFileResult | undefined> {
    const uri: string | undefined = await this.pick();
    if (uri === undefined) return undefined;
    return this.decodeUri(uri, onPicked);
  }

  async hasAutomaticBackup(): Promise<boolean> {
    if (!this.context) return false;
    return ((await safeFileStat(automaticBackupPath(this.context)))?.size ?? 0) > 0;
  }

  async decodeAutomatic(onPicked?: (uri: string, fileName: string) => void): Promise<BackupFileResult> {
    if (!this.context) throw new Error('备份目录尚未初始化');
    return this.decodeUri(automaticBackupPath(this.context), onPicked);
  }

  /** Re-decode a previously staged backup (resume path, no picker involved). */
  async decodeStaged(stagedPath: string, sessionId: string, fileName: string): Promise<BackupFileResult> {
    if (!/^[a-f0-9]{64}$/.test(sessionId) || this.stagedSessionId(stagedPath) !== sessionId) {
      throw new Error('暂存文件路径无效');
    }
    const buffer = await readDocumentBytes(stagedPath, MAX_BACKUP_FILE_BYTES);
    if (await sha256Hex(new Uint8Array(buffer)) !== sessionId) throw new Error('暂存文件校验失败');
    const decoded = await decodeBackupFile(buffer);
    return {
      uri: stagedPath,
      sessionId: sessionId,
      fileName: fileName,
      stagedPath: stagedPath,
      bytes: decoded.file.byteLength,
      result: decoded.result
    };
  }

  private async decodeUri(uri: string, onPicked?: (uri: string, fileName: string) => void): Promise<BackupFileResult> {
    const fileName: string = this.baseName(uri);
    onPicked?.(uri, fileName);
    const buffer = await readDocumentBytes(uri, MAX_BACKUP_FILE_BYTES);
    const decoded = await decodeBackupFile(buffer);
    const sessionId: string = await sha256Hex(new Uint8Array(decoded.file));
    const stagedPath: string = await this.stagePreview(decoded.file, fileName);
    return {
      uri: uri,
      sessionId: sessionId,
      fileName: fileName,
      stagedPath: stagedPath,
      bytes: decoded.file.byteLength,
      result: decoded.result
    };
  }

  private baseName(path: string): string {
    if (path.startsWith('file://')) {
      try {
        const name = new fileUri.FileUri(path).name;
        if (name) return encodeURIComponent(name);
      } catch (_) {}
    }
    const index: number = path.lastIndexOf('/');
    return index >= 0 ? path.substring(index + 1) : path;
  }

  private stagedSessionId(path: string): string {
    const prefix = `${this.stageDir}/`;
    return this.stageDir && path.startsWith(prefix) ? STAGED_BACKUP_NAME.exec(path.slice(prefix.length))?.[1] ?? '' : '';
  }

  private async stagePreview(buffer: ArrayBuffer, fileName: string): Promise<string> {
    await safeFileMkdir(this.previewDir);
    const temporary = `${this.previewDir}/${util.generateRandomUUID()}.bin`;
    try {
      await safeFileWrite(temporary, buffer, true);
      const stored = await fs.stat(temporary);
      if (stored.size !== buffer.byteLength) throw new Error('备份文件写入不完整');
    } catch (error) {
      await safeFileUnlink(temporary);
      throw new Error(`备份文件暂存失败（${backupDisplayName(fileName)}）：${error instanceof Error ? error.message : String(error)}`);
    }
    return temporary;
  }

  recoverUnreferencedStaged(repositoryReady: Promise<LibraryRepository | undefined>): void {
    if (this.stagedRecovery) return;
    this.stagedRecovery = repositoryReady.then(async (repository: LibraryRepository | undefined): Promise<void> => {
      if (!repository || !this.stageDir) return;
      const directory = this.stageDir;
      for (const name of await safeFileList(directory)) {
        const match = STAGED_BACKUP_NAME.exec(name);
        if (!match) continue;
        const path = `${directory}/${name}`;
        if ((await repository.getRestoreSession(match[1]))?.stagedPath !== path) await safeFileUnlink(path);
      }
    }).catch(() => {
      console.warn('未完成暂存备份清理，将在下次启动时重试');
    });
  }

  async retainForRestore(stagedPath: string, sessionId: string): Promise<string> {
    await this.stagedRecovery;
    if (!this.stageDir || !/^[a-f0-9]{64}$/.test(sessionId)) throw new Error('暂存文件路径无效');
    if (this.stagedSessionId(stagedPath) === sessionId) return stagedPath;
    if (!this.previewDir || !stagedPath.startsWith(`${this.previewDir}/`)) throw new Error('暂存文件路径无效');
    const suffix = util.generateRandomUUID().replace(/-/g, '').toLowerCase();
    const target = `${this.stageDir}/${sessionId}-${suffix}.bin`;
    await safeFileMkdir(this.stageDir);
    await safeFileRename(stagedPath, target);
    return target;
  }

  async discardPreview(stagedPath: string): Promise<void> {
    if (this.previewDir && stagedPath.startsWith(`${this.previewDir}/`)) await safeFileUnlink(stagedPath);
  }

  /** Remove the staged copy once an import finishes or is abandoned. */
  async discardStaged(stagedPath: string): Promise<void> {
    if (!this.stagedSessionId(stagedPath)) return;
    try { await fs.unlink(stagedPath); } catch (_) { /* best-effort cleanup */ }
  }

  private async pick(): Promise<string | undefined> {
    if (!this.context) throw new Error('文件选择器尚未配置 UIAbilityContext');
    const viewPicker = new picker.DocumentViewPicker(this.context);
    const uris: string[] = await viewPicker.select({
      fileSuffixFilters: ['Mihon 备份|.tachibk,.proto.gz,.gz', '所有文件|.*'],
      maxSelectNumber: 1
    });
    return uris.length > 0 ? uris[0] : undefined;
  }

}

export const backupFileReaderRuntime: BackupFileReaderRuntime = new BackupFileReaderRuntime();
