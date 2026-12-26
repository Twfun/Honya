/**
 * Throttling policy for the "check for chapter updates on returning to the
 * foreground" feature. Pure ArkTS (no @ohos.*), so the Node harness can pin the
 * decision rules without an ability lifecycle.
 *
 * IMPORTANT — what this is NOT (design §9 / §200):
 *   This is NOT a background timer, NOT a WorkManager/WorkScheduler substitute,
 *   and NOT a promise that updates happen while the app is closed. HarmonyOS
 *   background execution needs real system-task capability + permissions +
 *   on-device verification that we do not have. The honest MVP is: a user
 *   opt-in switch, observed ONLY in UIAbility.onForeground, persisted last-run
 *   timestamp, and visible results. No setInterval, no fake "running in
 *   background" state, no silent network access.
 */

import { UpdateScheduleState } from '../domain/Models';

/** Self-chosen interval, not derived from Mihon or a product requirement. */
export const DEFAULT_UPDATE_INTERVAL_MS: number = 12 * 60 * 60 * 1000;
/** Guard against a user-supplied interval that would hammer the sources. */
export const MIN_UPDATE_INTERVAL_MS: number = 15 * 60 * 1000;
export const MAX_UPDATE_INTERVAL_MS: number = 7 * 24 * 60 * 60 * 1000;

export type { UpdateScheduleState };

export interface UpdateScheduleDecision {
  readonly run: boolean;
  readonly reason: string;
}

/** Clamp an arbitrary persisted number into the supported interval range. */
export function normalizeInterval(value: number): number {
  if (!Number.isFinite(value) || value <= 0) return DEFAULT_UPDATE_INTERVAL_MS;
  const rounded: number = Math.floor(value);
  if (rounded < MIN_UPDATE_INTERVAL_MS) return MIN_UPDATE_INTERVAL_MS;
  if (rounded > MAX_UPDATE_INTERVAL_MS) return MAX_UPDATE_INTERVAL_MS;
  return rounded;
}

export function updateIntervalLabel(value: number): string {
  const interval: number = normalizeInterval(value);
  if (interval % 86400000 === 0) return `${interval / 86400000} 天`;
  if (interval % 3600000 === 0) return `${interval / 3600000} 小时`;
  if (interval % 60000 === 0) return `${interval / 60000} 分钟`;
  return `${interval / 1000} 秒`;
}

/** Clamp a persisted timestamp: negative / non-finite / future → 0 (unknown). */
export function normalizeLastCheckAt(value: number, now: number): number {
  if (!Number.isFinite(value) || value <= 0) return 0;
  if (value > now) return 0;   // clock rolled back or corrupt row: treat as never
  return Math.floor(value);
}

/**
 * Decide whether a foreground event should trigger a check.
 * `foreground` is explicit so the caller can never accidentally run this from
 * a background/terminated path. A failed previous run leaves lastCheckAt at
 * its old value, so the next foreground retries instead of suppressing.
 */
export function decideForegroundCheck(
  state: UpdateScheduleState,
  now: number,
  foreground: boolean
): UpdateScheduleDecision {
  if (!foreground) return { run: false, reason: '不在前台，不触发检查' };
  if (!state.enabled) return { run: false, reason: '自动检查未开启' };
  const interval: number = normalizeInterval(state.intervalMs);
  const last: number = normalizeLastCheckAt(state.lastCheckAt, now);
  if (last === 0) return { run: true, reason: '开启后首次回到前台' };
  const elapsed: number = now - last;
  if (elapsed < interval) {
    return { run: false, reason: `距上次成功检查 ${Math.floor(elapsed / 60000)} 分钟，未达到 ${Math.floor(interval / 60000)} 分钟间隔` };
  }
  return { run: true, reason: `距上次成功检查已超过 ${Math.floor(interval / 60000)} 分钟` };
}

/** Human-readable description of the schedule for the settings page. */
export function scheduleDescription(state: UpdateScheduleState, now: number, formatter?: Intl.DateTimeFormat): string {
  if (!state.enabled) return '自动检查未开启；仍可在「更新」页手动检查。';
  const last: number = normalizeLastCheckAt(state.lastCheckAt, now);
  const lastText: string = last === 0 ? '尚未成功检查过' :
    `上次成功检查 ${formatter?.format(last) ?? new Date(last).toLocaleString()}`;
  return `已开启：应用回到前台时，若距上次成功检查已满 ${updateIntervalLabel(state.intervalMs)}，则检查一次。${lastText}。仅在应用处于前台时触发，不是后台定时任务，也不会在关闭应用后运行。`;
}
