/**
 * SDK boundary for Mihon backup files: document picker -> staged copy -> bytes ->
 * decoded backup. Byte parsing itself lives in BackupCodec.ets (SDK-free,
 * Node-testable).
 *
 * The picked file is copied into app storage (design §10.2 step 1 "复制到临时区")
 * and identified by its SHA-256, so an interrupted import can be resumed later
 * without asking the user to pick the file again.
 */

import picker from '@ohos.file.picker';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { Context } from '@kit.AbilityKit';
import { DecodeResult, MAX_BACKUP_FILE_BYTES, decodeBackup } from './BackupCodec';
import { safeFileRename, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';

export interface BackupFileResult {
  readonly uri: string;
  /** SHA-256 of the file; also the restore session id. */
  readonly sessionId: string;
  readonly fileName: string;
  /** Copy of the file inside app storage, usable after the picker URI expires. */
  readonly stagedPath: string;
  readonly bytes: number;
  readonly result: DecodeResult;
}

export class BackupFileReaderRuntime {
  private context?: Context;
  private stageDir: string = '';

  configure(context: Context): void {
    this.context = context;
    this.stageDir = `${context.filesDir}/mihon-backups`;
  }

  async pickAndDecode(onPicked: (uri: string) => void): Promise<BackupFileResult | undefined> {
    const uri: string | undefined = await this.pick();
    if (uri === undefined) return undefined;
    onPicked(uri);
    return this.decodeUri(uri);
  }

  /** Re-decode a previously staged backup (resume path, no picker involved). */
  async decodeStaged(stagedPath: string, sessionId: string, fileName: string): Promise<BackupFileResult> {
    if (!this.stageDir || !/^[a-f0-9]{64}$/.test(sessionId) || stagedPath !== `${this.stageDir}/${sessionId}.bin`) {
      throw new Error('暂存文件路径无效');
    }
    const bytes = new Uint8Array(await readDocumentBytes(stagedPath, MAX_BACKUP_FILE_BYTES));
    if (await sha256Hex(bytes) !== sessionId) throw new Error('暂存文件校验失败');
    const result: DecodeResult = decodeBackup(bytes);
    return {
      uri: stagedPath,
      sessionId: sessionId,
      fileName: fileName,
      stagedPath: stagedPath,
      bytes: bytes.length,
      result: result
    };
  }

  private async decodeUri(uri: string): Promise<BackupFileResult> {
    const fileName: string = this.baseName(uri);
    const buffer = await readDocumentBytes(uri, MAX_BACKUP_FILE_BYTES);
    const bytes = new Uint8Array(buffer);
    const result: DecodeResult = decodeBackup(bytes);
    const sessionId: string = await sha256Hex(bytes);
    const stagedPath: string = await this.stage(buffer, sessionId, fileName);
    return {
      uri: uri,
      sessionId: sessionId,
      fileName: fileName,
      stagedPath: stagedPath,
      bytes: bytes.length,
      result: result
    };
  }

  private baseName(path: string): string {
    const index: number = path.lastIndexOf('/');
    return index >= 0 ? path.substring(index + 1) : path;
  }


  /** Copy into app storage under the content hash so a re-pick reuses the copy. */
  private async stage(buffer: ArrayBuffer, sessionId: string, fileName: string): Promise<string> {
    const dir: string = this.stageDir;
    const target: string = `${dir}/${sessionId}.bin`;
    try {
      await fs.mkdir(dir, true);
    } catch (_) { /* directory may already exist */ }
    try {
      const existing: fs.Stat = await fs.stat(target);
      if (existing.size === buffer.byteLength &&
        await sha256Hex(new Uint8Array(await readDocumentBytes(target, MAX_BACKUP_FILE_BYTES))) === sessionId) return target;
    } catch (_) { /* not staged yet */ }
    const temporary = `${target}.${util.generateRandomUUID()}.tmp`;
    try {
      await safeFileWrite(temporary, buffer);
      const stored = await fs.stat(temporary);
      if (stored.size !== buffer.byteLength) throw new Error('备份文件写入不完整');
      await safeFileRename(temporary, target);
    } catch (error) {
      throw new Error(`备份文件暂存失败（${fileName}）：${error instanceof Error ? error.message : String(error)}`);
    } finally {
      await safeFileUnlink(temporary);
    }
    return target;
  }

  /** Remove the staged copy once an import finishes or is abandoned. */
  async discardStaged(stagedPath: string): Promise<void> {
    if (stagedPath.length === 0) return;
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
