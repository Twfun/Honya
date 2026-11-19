import { ReaderProgress } from '../domain/Models';

/** Persists one progress snapshot; may reject, which the journal surfaces once. */
export type ProgressWriter = (progress: ReaderProgress) => Promise<void>;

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
 * This journal keeps at most one write in flight and at most one pending value:
 * a value queued while a write is running replaces any older queued value, so a
 * burst of page turns collapses into the latest one instead of a backlog.
 */
export class ProgressJournal {
  private readonly writer: ProgressWriter;
  private pending: ReaderProgress | undefined = undefined;
  private writing: boolean = false;
  private lastError: Error | undefined = undefined;
  private written: number = 0;
  private idleResolve: (() => void) | undefined = undefined;

  constructor(writer: ProgressWriter) {
    this.writer = writer;
  }

  /** Queue a snapshot. Safe to call as often as the UI likes. */
  push(progress: ReaderProgress): void {
    this.pending = progress;
    this.drain();
  }

  /** Resolves once the queue has emptied — used before leaving the reader. */
  flush(): Promise<void> {
    if (!this.isBusy()) return Promise.resolve();
    return new Promise<void>((resolve: () => void) => {
      this.idleResolve = resolve;
    });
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
    return this.writing || this.pending !== undefined;
  }

  private drain(): void {
    if (this.writing) return;
    const next: ReaderProgress | undefined = this.pending;
    if (next === undefined) return;
    this.pending = undefined;
    this.writing = true;
    this.writer(next).then((): void => {
      this.written += 1;
      this.lastError = undefined;
    }).catch((error: Error): void => {
      this.lastError = error instanceof Error ? error : new Error(String(error));
    }).then((): void => {
      this.writing = false;
      this.drain();
      if (!this.isBusy()) this.settleIdle();
    });
  }

  private settleIdle(): void {
    const resolve: (() => void) | undefined = this.idleResolve;
    this.idleResolve = undefined;
    if (resolve !== undefined) resolve();
  }
}
