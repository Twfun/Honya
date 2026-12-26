import { ReaderProgress } from '../domain/Models';
import type { RequestCancellation } from '../source/rules/LegadoHttp';

/** Persists one progress snapshot; may reject, which the journal surfaces once. */
export type ProgressWriter = (progress: ReaderProgress, canWrite?: () => boolean) => Promise<void>;

/**
 * Serialises progress writes so the last page the user saw is the last value in
 * the database.
 *
 * The reader fires a save on every page turn. Those calls were fire-and-forget,
 * so several `saveProgress` promises could be in flight at once and SQLite was
 * free to commit them out of order — flipping quickly could leave the progress
 * row pointing at an earlier page than the one on screen, and closing the
 * reader right after a flip could lose the final page entirely.
 *
 * This journal keeps one write in flight and the last pending value per book.
 */
export class ProgressJournal {
  private readonly writer: ProgressWriter;
  private readonly retryWriter: ProgressWriter;
  private readonly onFailureChanged?: (unsaved: boolean) => void;
  private readonly pending: Map<string, ReaderProgress> = new Map();
  private readonly failed: Map<string, ReaderProgress> = new Map();
  private readonly cancellations = new WeakMap<ReaderProgress, RequestCancellation>();
  private writing?: ReaderProgress;
  private lastError: Error | undefined = undefined;
  private written: number = 0;
  private idleResolve: (() => void) | undefined = undefined;
  private idleWait?: Promise<void>;

  constructor(writer: ProgressWriter, retryWriter: ProgressWriter = writer,
    onFailureChanged?: (unsaved: boolean) => void) {
    this.writer = writer;
    this.retryWriter = retryWriter;
    this.onFailureChanged = onFailureChanged;
  }

  /** Queue a snapshot. Safe to call as often as the UI likes. */
  push(progress: ReaderProgress, cancellation?: RequestCancellation): void {
    if (cancellation?.cancelled) return;
    if (cancellation) this.cancellations.set(progress, cancellation);
    this.pending.set(progress.mangaId, progress);
    this.drain();
  }

  discardCancelled(): void {
    for (const progress of this.pending.values()) {
      if (this.cancellations.get(progress)?.cancelled) this.pending.delete(progress.mangaId);
    }
    for (const progress of this.failed.values()) {
      if (this.cancellations.get(progress)?.cancelled) this.clearFailed(progress.mangaId);
    }
  }

  latest(mangaId: string): ReaderProgress | undefined {
    return this.pending.get(mangaId) ?? (this.writing?.mangaId === mangaId ? this.writing : this.failed.get(mangaId));
  }

  failedProgress(mangaId: string): ReaderProgress | undefined {
    return this.failed.get(mangaId);
  }

  discardFailed(progress: ReaderProgress): void {
    if (this.failed.get(progress.mangaId) === progress) this.clearFailed(progress.mangaId);
  }

  hasFailed(): boolean {
    return this.failed.size > 0;
  }

  retryFailed(): void {
    this.failed.forEach((progress: ReaderProgress, mangaId: string) => {
      if (this.writing?.mangaId !== mangaId && !this.pending.has(mangaId)) this.pending.set(mangaId, progress);
    });
    this.drain();
  }

  /** Resolves when active writes settle, including those retained for later retry. */
  flush(): Promise<void> {
    if (!this.isBusy()) return Promise.resolve();
    if (!this.idleWait) {
      this.idleWait = new Promise<void>((resolve: () => void) => { this.idleResolve = resolve; });
    }
    return this.idleWait;
  }

  /** How many snapshots actually reached the writer. */
  writeCount(): number {
    return this.written;
  }

  /** Last writer error, or undefined when the latest write succeeded. */
  error(): Error | undefined {
    return this.lastError;
  }

  /** True while a write is in flight or a value is waiting. */
  isBusy(): boolean {
    return this.writing !== undefined || this.pending.size > 0;
  }

  private drain(): void {
    if (this.writing) return;
    const next: ReaderProgress | undefined = this.pending.values().next().value;
    if (next === undefined) return;
    this.pending.delete(next.mangaId);
    this.writing = next;
    const writer = this.failed.get(next.mangaId) === next ? this.retryWriter : this.writer;
    const cancellation = this.cancellations.get(next);
    writer(next, cancellation ? (): boolean => !cancellation.cancelled : undefined).then((): void => {
      this.written += 1;
      this.lastError = undefined;
      this.clearFailed(next.mangaId);
    }).catch((error: Error): void => {
      if (cancellation?.cancelled) return;
      this.lastError = error instanceof Error ? error : new Error(String(error));
      this.failed.set(next.mangaId, next);
      this.onFailureChanged?.(true);
    }).then((): void => {
      this.writing = undefined;
      this.drain();
      if (!this.isBusy()) this.settleIdle();
    });
  }

  private clearFailed(mangaId: string): void {
    if (this.failed.delete(mangaId) && !this.hasFailed()) this.onFailureChanged?.(false);
  }

  private settleIdle(): void {
    const resolve: (() => void) | undefined = this.idleResolve;
    this.idleResolve = undefined;
    this.idleWait = undefined;
    if (resolve !== undefined) resolve();
  }
}
