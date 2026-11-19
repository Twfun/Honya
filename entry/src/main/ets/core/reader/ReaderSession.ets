import { PageDescriptor, ReaderCommand, ReaderProgress } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';
import { ReaderCommandRouter } from './ReaderCommandRouter';

export interface ReaderSessionState {
  readonly mangaId: string;
  readonly chapterId: string;
  readonly pages: PageDescriptor[];
  readonly currentPage: number;
  readonly controlsVisible: boolean;
  readonly loading: boolean;
  readonly error?: string;
}

export class ReaderSession {
  private state: ReaderSessionState;
  private readonly repository: LibraryRepository;
  private readonly router: ReaderCommandRouter = new ReaderCommandRouter();

  constructor(repository: LibraryRepository, mangaId: string, chapterId: string, pages: PageDescriptor[]) {
    this.repository = repository;
    this.state = { mangaId, chapterId, pages, currentPage: 0, controlsVisible: true, loading: false };
  }

  getState(): ReaderSessionState { return this.state; }

  setModalOpen(open: boolean): void { this.router.setModalOpen(open); }
  setGestureActive(active: boolean): void { this.router.setGestureActive(active); }

  async restore(): Promise<void> {
    const progress = await this.repository.getProgress(this.state.mangaId);
    if (!progress || progress.chapterId !== this.state.chapterId) return;
    const clampedPage = Math.min(Math.max(progress.pageIndex, 0), Math.max(this.state.pages.length - 1, 0));
    this.state = {
      mangaId: this.state.mangaId,
      chapterId: this.state.chapterId,
      pages: this.state.pages,
      currentPage: clampedPage,
      controlsVisible: this.state.controlsVisible,
      loading: this.state.loading,
      error: this.state.error
    };
  }

  async dispatch(command: ReaderCommand): Promise<boolean> {
    const result = this.router.accept(command);
    if (!result.accepted) return false;
    if (command.kind === 'toggleControls') {
      this.state = {
        mangaId: this.state.mangaId,
        chapterId: this.state.chapterId,
        pages: this.state.pages,
        currentPage: this.state.currentPage,
        controlsVisible: !this.state.controlsVisible,
        loading: this.state.loading,
        error: this.state.error
      };
    } else if (command.kind === 'next') {
      const nextPage = Math.min(this.state.currentPage + 1, Math.max(this.state.pages.length - 1, 0));
      this.state = {
        mangaId: this.state.mangaId,
        chapterId: this.state.chapterId,
        pages: this.state.pages,
        currentPage: nextPage,
        controlsVisible: this.state.controlsVisible,
        loading: this.state.loading,
        error: this.state.error
      };
    } else if (command.kind === 'previous') {
      const prevPage = Math.max(this.state.currentPage - 1, 0);
      this.state = {
        mangaId: this.state.mangaId,
        chapterId: this.state.chapterId,
        pages: this.state.pages,
        currentPage: prevPage,
        controlsVisible: this.state.controlsVisible,
        loading: this.state.loading,
        error: this.state.error
      };
    }
    await this.persistProgress();
    return true;
  }

  private async persistProgress(): Promise<void> {
    const progress: ReaderProgress = {
      mangaId: this.state.mangaId,
      chapterId: this.state.chapterId,
      pageIndex: this.state.currentPage,
      scrollRatio: 0,
      updatedAt: Date.now()
    };
    await this.repository.saveProgress(progress);
  }
}
