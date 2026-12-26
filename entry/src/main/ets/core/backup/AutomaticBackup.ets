import { Context } from '@kit.AbilityKit';
import { taskpool } from '@kit.ArkTS';
import { workScheduler } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { PreferenceStore } from '../platform/PreferenceStore';
import fs from '@ohos.file.fs';
import type { ArkDataLibraryRepository } from '../data/MihonDatabase';
import { safeFileAccess, safeFileRename, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';
import { BackupCreateRuntime } from './BackupCreateRuntime';
import { encodeBackupFile } from './BackupTasks';

export const AUTOMATIC_BACKUP_WORK_ID: number = 1043;
export const AUTOMATIC_BACKUP_LABELS: string[] = ['关闭', '每 6 小时', '每 12 小时', '每天', '每 2 天', '每周'];
const BACKUP_HOURS: number[] = [0, 6, 12, 24, 48, 168];
const BACKUP_ABILITY: string = 'AutomaticBackupAbility';
const BACKUP_PREFERENCES: string = 'updates';
const BACKUP_INTERVAL_KEY: string = 'backupIntervalLabel';
let scheduleWrites: Promise<void> = Promise.resolve();

export function backupIntervalMs(label: string): number {
  return (BACKUP_HOURS[AUTOMATIC_BACKUP_LABELS.indexOf(label)] ?? 0) * 3600000;
}

export function automaticBackupPath(context: Context): string {
  return `${context.getApplicationContext().filesDir}/Honya-automatic.tachibk`;
}

async function readBackupLabel(store: PreferenceStore): Promise<string> {
  const label = await store.get(BACKUP_INTERVAL_KEY, '关闭');
  return typeof label === 'string' && AUTOMATIC_BACKUP_LABELS.includes(label) ? label : '关闭';
}

export async function getAutomaticBackupLabel(context: Context, refreshFromDisk: boolean = false): Promise<string> {
  return readBackupLabel(await PreferenceStore.open(context, BACKUP_PREFERENCES, refreshFromDisk));
}

function queueScheduleChange(change: () => Promise<void>): Promise<void> {
  const pending = scheduleWrites.then(change);
  scheduleWrites = pending.then(() => {}, () => {});
  return pending;
}

export function restoreAutomaticBackupSchedule(context: Context): Promise<void> {
  return queueScheduleChange(async () => {
    const label = await getAutomaticBackupLabel(context);
    await syncAutomaticBackupSchedule(context, backupIntervalMs(label));
  });
}

export function setAutomaticBackupLabel(context: Context, label: string): Promise<void> {
  return queueScheduleChange(async () => {
    const store = await PreferenceStore.open(context, BACKUP_PREFERENCES);
    const previous = await readBackupLabel(store);
    await syncAutomaticBackupSchedule(context, backupIntervalMs(label));
    if (previous === label) return;
    try {
      await store.put(BACKUP_INTERVAL_KEY, label);
      await store.flush();
    } catch (error) {
      await store.put(BACKUP_INTERVAL_KEY, previous).then(() => store.flush())
        .catch(() => console.warn('Could not restore Honya backup preferences'));
      await syncAutomaticBackupSchedule(context, backupIntervalMs(previous))
        .catch(() => console.warn('Could not restore Honya backup schedule'));
      throw error instanceof Error ? error : new Error(String(error));
    }
  });
}

async function syncAutomaticBackupSchedule(context: Context, intervalMs: number): Promise<void> {
  let current: workScheduler.WorkInfo | undefined;
  try {
    current = (await workScheduler.obtainAllWorks()).find((work: workScheduler.WorkInfo): boolean =>
      work.workId === AUTOMATIC_BACKUP_WORK_ID);
    if (current?.repeatCycleTime === intervalMs) return;
    if (current) workScheduler.stopWork(current, true);
  } catch (error) {
    throw error instanceof Error ? error : new Error('无法检查或更新备份任务');
  }
  if (intervalMs === 0) return;
  const work: workScheduler.WorkInfo = {
    workId: AUTOMATIC_BACKUP_WORK_ID,
    bundleName: context.applicationInfo.name,
    abilityName: BACKUP_ABILITY,
    isPersisted: true,
    isRepeat: true,
    repeatCycleTime: intervalMs
  };
  try {
    workScheduler.startWork(work);
  } catch (error) {
    if (current) {
      try { workScheduler.startWork(current); }
      catch (_) { console.warn('恢复原自动备份任务失败'); }
    }
    throw error instanceof Error ? error : new Error(String(error));
  }
}

export async function writeAutomaticBackup(context: Context, repository: ArkDataLibraryRepository, intervalMs: number,
  isCurrent: () => boolean, refreshPreferenceFromDisk: boolean = false): Promise<boolean> {
  if (!isCurrent()) return false;
  const path = automaticBackupPath(context);
  const stage = `${path}.tmp`;
  if (intervalMs === 0 && !await safeFileAccess(stage)) return false;
  let lock: fs.File | undefined;
  try {
    lock = await fs.open(`${path}.lock`, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
    try {
      lock.tryLock(true);
    } catch (error) {
      const code = (error as BusinessError).code;
      if (code === 13900010 || code === 13900034) return false;
      throw error instanceof Error ? error : new Error(String(error));
    }
    await safeFileUnlink(stage);
    if (intervalMs === 0) return false;
    const last = await safeFileStat(path);
    const age = Date.now() - (last?.mtime ?? 0) * 1000;
    if (!isCurrent() || (last && last.size > 0 && age >= 0 && age < intervalMs)) return false;
    const created = await repository.runInReadSnapshot((snapshot) => new BackupCreateRuntime(snapshot).build());
    if ((created.backup.manga.length === 0 && created.backup.categories.length === 0) || !isCurrent()) return false;
    const bytes = await encodeBackupFile(created.backup, taskpool.Priority.LOW);
    if (!isCurrent()) return false;
    try {
      await safeFileWrite(stage, bytes, true);
      const label = await getAutomaticBackupLabel(context, refreshPreferenceFromDisk);
      if (backupIntervalMs(label) !== intervalMs || !isCurrent()) return false;
      await safeFileRename(stage, path);
      return true;
    } finally {
      await safeFileUnlink(stage);
    }
  } catch (error) {
    throw error instanceof Error ? error : new Error('自动备份失败');
  } finally {
    if (lock) {
      try { await fs.close(lock); } catch (_) { console.warn('关闭备份锁文件失败'); }
    }
  }
}
