/**
 * Orchestration for the opt-in "check for chapter updates when the app returns
 * to the foreground" feature. Pure ArkTS (no @ohos.*), so the Node harness can
 * verify the persistence rule without an ability lifecycle.
 *
 * See UpdateSchedule.ets for what this is NOT: no background timer, no promise
 * that updates run while the app is closed, no silent network access.
 */

import { LibraryRepository } from '../library/LibraryRepository';
import type { LibraryUpdateAllowed, LibraryUpdateOutcome } from './LibraryUpdateRuntime';
import { decideForegroundCheck } from './UpdateSchedule';

export type ForegroundUpdateRunner = (allowed?: LibraryUpdateAllowed) => Promise<LibraryUpdateOutcome[]>;

export interface UpdateCheckResult {
  /** A check ran, including one already in progress when requested. */
  readonly attempted: boolean;
  /** Why it ran or did not run. */
  readonly reason: string;
  /**
   * The runner resolved AND did not fail on every single manga. A partial
   * failure still counts: the sources were reached, and retrying on every
   * foreground would hammer them. A total failure must not be recorded as a
   * success, so `completed` is false there too.
   */
  readonly completed: boolean;
  readonly paused?: boolean;
  /** Human-readable summary of the attempt and any schedule record error. */
  readonly summary: string;
  readonly recordError?: string;
  readonly failed: number;
  readonly newChapters: number;
  readonly outcomes: LibraryUpdateOutcome[];
}

interface ActiveUpdateCheck {
  readonly result: Promise<UpdateCheckResult>;
  readonly recordsGlobalResult: boolean;
}

const inFlight = new Map<LibraryRepository, ActiveUpdateCheck>();

export function activeUpdateCheck(repository: LibraryRepository): Promise<UpdateCheckResult> | undefined {
  return inFlight.get(repository)?.result;
}

export function runForegroundUpdateCheck(
  repository: LibraryRepository,
  runner: ForegroundUpdateRunner,
  now: number,
  allowed?: LibraryUpdateAllowed
): Promise<UpdateCheckResult> {
  return startUpdateCheck(repository, runner, now, false, true, allowed);
}

export function runManualUpdateCheck(
  repository: LibraryRepository,
  runner: ForegroundUpdateRunner,
  now: number,
  recordGlobalResult: boolean = true
): Promise<UpdateCheckResult> {
  return startUpdateCheck(repository, runner, now, true, recordGlobalResult);
}

function startUpdateCheck(
  repository: LibraryRepository,
  runner: ForegroundUpdateRunner,
  now: number,
  manual: boolean,
  recordGlobalResult: boolean = true,
  allowed?: LibraryUpdateAllowed
): Promise<UpdateCheckResult> {
  const active = inFlight.get(repository);
  if (active) {
    const resume = (): Promise<UpdateCheckResult> =>
      startUpdateCheck(repository, runner, now, manual, recordGlobalResult, allowed);
    if (!recordGlobalResult || !active.recordsGlobalResult) {
      return active.result.then(resume, resume);
    }
    return active.result.then((result: UpdateCheckResult): Promise<UpdateCheckResult> | UpdateCheckResult =>
      result.paused || (manual && !result.attempted) ? resume() : result,
      (error: Error): Promise<UpdateCheckResult> => {
        if (manual) return resume();
        throw error;
      });
  }

  const pending = Promise.resolve().then(async (): Promise<UpdateCheckResult> => {
    if (manual) return runUpdateCheck(repository, runner, now, '用户手动触发', recordGlobalResult);
    const decision = decideForegroundCheck(await repository.getUpdateSchedule(), now, true);
    if (decision.run) {
      if (allowed && !await allowed().catch((): boolean => false)) {
        return { attempted: false, reason: '自动检查条件已变化', completed: false, paused: true,
          summary: '', failed: 0, newChapters: 0, outcomes: [] };
      }
      return runUpdateCheck(repository, runner, now, decision.reason, true, allowed);
    }
    return { attempted: false, reason: decision.reason, completed: false, summary: '', failed: 0, newChapters: 0, outcomes: [] };
  }).finally(() => {
    inFlight.delete(repository);
  });
  inFlight.set(repository, { result: pending, recordsGlobalResult: recordGlobalResult });
  return pending;
}

async function runUpdateCheck(
  repository: LibraryRepository,
  runner: ForegroundUpdateRunner,
  now: number,
  reason: string,
  recordGlobalResult: boolean,
  allowed?: LibraryUpdateAllowed
): Promise<UpdateCheckResult> {
  let paused = false;
  const guard: LibraryUpdateAllowed | undefined = allowed ? async (): Promise<boolean> => {
    if (!paused && !await allowed().catch((): boolean => false)) paused = true;
    return !paused;
  } : undefined;
  let outcomes: LibraryUpdateOutcome[] = [];
  let failure: string | undefined;
  try {
    outcomes = await runner(guard);
  } catch (error) {
    failure = error instanceof Error ? error.message : String(error);
  }

  let failed: number = 0;
  let newChapters: number = 0;
  for (const outcome of outcomes) {
    if (outcome.error.length > 0) failed++;
    newChapters += outcome.newChapters;
  }
  let summary: string = failure === undefined
    ? `${paused ? '已暂停，已检查' : '检查'} ${outcomes.length} 部，新增 ${newChapters} 章，失败 ${failed} 部`
    : `检查未完成：${failure}`;
  // If EVERY manga failed (e.g. offline, sources removed), do NOT record a
  // successful timestamp: throttling a totally failed run for 12h would hide
  // the problem and fabricate success. Keep the previous lastCheckAt so the
  // next foreground retries; still persist the visible failure summary.
  // An empty library is a legitimate no-op success (nothing to check).
  const allFailed: boolean = outcomes.length > 0 && failed === outcomes.length;
  const completed = failure === undefined && !allFailed && !paused;
  let recordError: string | undefined;
  if (recordGlobalResult) {
    try {
      await repository.saveUpdateCheckResult(completed ? now : undefined, summary);
    } catch (_) {
      recordError = '检查记录未保存';
      summary += `（${recordError}）`;
    }
  }
  return { attempted: true, reason, completed, paused, summary, recordError, failed, newChapters, outcomes };
}
