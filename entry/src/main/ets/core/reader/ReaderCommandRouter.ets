import { ReaderCommand } from '../domain/Models';

export interface ReaderCommandResult {
  readonly accepted: boolean;
  readonly reason?: string;
}

/**
 * Centralizes touch/key arbitration.
 *
 * The 眼动翻页 (gaze-turning) enhancement was removed, so `gaze` is no longer a
 * valid `ReaderCommandSource`. The runtime check below still guards against a
 * value arriving from outside the type system (a restored preference, a decoded
 * payload), and reports a distinct reason so the removal is diagnosable rather
 * than looking like a generic rejection.
 */
export class ReaderCommandRouter {
  private modalOpen: boolean = false;
  private gestureActive: boolean = false;

  setModalOpen(open: boolean): void {
    this.modalOpen = open;
  }

  setGestureActive(active: boolean): void {
    this.gestureActive = active;
  }

  accept(command: ReaderCommand): ReaderCommandResult {
    const source: string = command.source;
    if (source === 'gaze') return { accepted: false, reason: 'gaze_removed' };
    if (source !== 'touch' && source !== 'key' && source !== 'system') {
      return { accepted: false, reason: 'unsupported_source' };
    }
    return { accepted: true };
  }
}
