import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit';
import { AUTOMATIC_BACKUP_WORK_ID, backupIntervalMs, getAutomaticBackupLabel, writeAutomaticBackup } from '../core/backup/AutomaticBackup';
import { ArkDataLibraryRepository, MihonDatabase } from '../core/data/MihonDatabase';

export default class AutomaticBackupAbility extends WorkSchedulerExtensionAbility {
  private running: number = 0;
  private pending: boolean = false;

  onWorkStart(work: workScheduler.WorkInfo): void {
    const intervalMs = work.repeatCycleTime;
    if (work.workId !== AUTOMATIC_BACKUP_WORK_ID || !intervalMs || this.pending) return;
    this.pending = true;
    const request = ++this.running;
    getAutomaticBackupLabel(this.context, true).then(async (label: string): Promise<void> => {
      if (backupIntervalMs(label) !== intervalMs || request !== this.running) return;
      const database = new MihonDatabase();
      await database.open(this.context);
      await writeAutomaticBackup(this.context, new ArkDataLibraryRepository(database), intervalMs,
        () => request === this.running, true);
    })
      .catch(() => { console.warn('Scheduled Honya backup failed'); })
      .finally(() => {
        this.pending = false;
        if (request !== this.running) return;
        try {
          workScheduler.stopWork({
            workId: work.workId,
            bundleName: work.bundleName,
            abilityName: work.abilityName,
            isRepeat: true,
            repeatCycleTime: intervalMs
          }, false);
        } catch (_) {
          console.warn('Could not release scheduled Honya backup run');
        }
      });
  }

  onWorkStop(work: workScheduler.WorkInfo): void {
    if (work.workId === AUTOMATIC_BACKUP_WORK_ID) this.running++;
  }
}
