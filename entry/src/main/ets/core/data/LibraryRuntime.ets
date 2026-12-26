import { Context } from '@kit.AbilityKit';
import { LibraryRepository } from '../library/LibraryRepository';
import { ArkDataLibraryRepository, MihonDatabase } from './MihonDatabase';
import { ChapterSummary, ReaderProgress } from '../domain/Models';
import { ProgressJournal } from '../reader/ProgressJournal';

export const RETRY_LIBRARY_STARTUP_EVENT: string = 'honya.retryLibraryStartup';

export interface ChapterReadTarget {
  readonly mangaId: string;
  readonly chapterId: string;
}

class LibraryRuntime {
  private database?: MihonDatabase;
  private repository?: LibraryRepository;
  private initPromise?: Promise<void>;
  private historyWork: Promise<void> = Promise.resolve();
  private progressReset: Promise<void> = Promise.resolve();
  readonly readerProgressJournal: ProgressJournal = new ProgressJournal(
    async (progress: ReaderProgress, canWrite?: () => boolean): Promise<void> =>
      this.getRepository().saveProgress(progress, canWrite),
    (progress: ReaderProgress, canWrite?: () => boolean): Promise<void> => this.replayReaderProgress(progress, canWrite),
    (unsaved: boolean): void => { AppStorage.setOrCreate<boolean>('readerProgressUnsaved', unsaved); }
  );

  initialize(context: Context): Promise<void> {
    if (this.initPromise) return this.initPromise;
    this.initPromise = this.open(context).catch((error: Error) => {
      this.initPromise = undefined;
      throw error;
    });
    return this.initPromise;
  }

  async waitUntilReady(): Promise<void> {
    if (this.initPromise) await this.initPromise;
    this.getRepository();
  }

  getRepository(): LibraryRepository {
    if (!this.repository) throw new Error('书架数据库暂不可用');
    return this.repository;
  }

  runHistoryOperation<T>(operation: () => Promise<T>): Promise<T> {
    const pending = this.historyWork.then(operation);
    this.historyWork = pending.then(() => {}, () => {});
    return pending;
  }

  markChaptersUnread(chapters: ChapterReadTarget[]): Promise<void> {
    const pending = this.runHistoryOperation(async () => {
      await this.readerProgressJournal.flush();
      const repository = this.getRepository();
      const discarded: ReaderProgress[] = [];
      await repository.runInTransaction(async (writer: LibraryRepository) => {
        for (const chapter of chapters) {
          const failed = this.readerProgressJournal.failedProgress(chapter.mangaId);
          if (failed && failed.chapterId === chapter.chapterId) discarded.push(failed);
          const progress = await writer.getProgress(chapter.mangaId);
          if (progress && progress.chapterId === chapter.chapterId && (progress.pageIndex > 0 || progress.scrollRatio > 0)) {
            await writer.saveProgress({ mangaId: progress.mangaId, chapterId: progress.chapterId,
              pageIndex: 0, scrollRatio: 0, updatedAt: progress.updatedAt });
          }
          const history = await writer.getChapterHistoryPosition(chapter.mangaId, chapter.chapterId);
          if (history && history.pageIndex > 0) {
            await writer.recordHistory(chapter.mangaId, chapter.chapterId, 0, history.readAt);
          }
          await writer.markChapterRead(chapter.chapterId, false);
        }
      });
      for (const progress of discarded) this.readerProgressJournal.discardFailed(progress);
    });
    this.progressReset = pending.then(() => {}, () => {});
    return pending;
  }

  async getReaderProgress(mangaId: string): Promise<ReaderProgress | undefined> {
    await this.progressReset;
    const journal = this.readerProgressJournal;
    const pending = journal.latest(mangaId);
    if (pending && pending !== journal.failedProgress(mangaId)) return pending;
    try {
      const saved = await this.getRepository().getProgress(mangaId);
      const latest = journal.latest(mangaId);
      if (latest && latest === journal.failedProgress(mangaId) && saved && saved.updatedAt > latest.updatedAt) {
        return saved;
      }
      return latest ?? saved;
    } catch (error) {
      const unsaved = journal.latest(mangaId);
      if (unsaved) return unsaved;
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  retryReaderProgress(): Promise<void> {
    if (!this.readerProgressJournal.hasFailed()) return Promise.resolve();
    return this.runHistoryOperation(async (): Promise<void> => {
      await this.readerProgressJournal.flush();
      this.readerProgressJournal.retryFailed();
      await this.readerProgressJournal.flush();
    });
  }

  private replayReaderProgress(progress: ReaderProgress, canWrite?: () => boolean): Promise<void> {
    return this.getRepository().runInTransaction(async (writer: LibraryRepository): Promise<void> => {
      const saved = await writer.getProgress(progress.mangaId);
      if (saved && saved.updatedAt > progress.updatedAt) return;
      const chapter = (await writer.listChapters(progress.mangaId)).find((item: ChapterSummary): boolean =>
        item.id === progress.chapterId);
      if (!chapter || chapter.pageCount <= 0) return;
      const pageIndex = Math.min(progress.pageIndex, chapter.pageCount - 1);
      await writer.saveProgress(pageIndex === progress.pageIndex ? progress : {
        mangaId: progress.mangaId, chapterId: progress.chapterId, pageIndex: pageIndex,
        scrollRatio: 0, updatedAt: progress.updatedAt
      }, canWrite);
    });
  }

  getDatabase(): MihonDatabase | undefined {
    return this.database;
  }

  private async open(context: Context): Promise<void> {
    const database = new MihonDatabase();
    await database.open(context);
    this.database = database;
    this.repository = new ArkDataLibraryRepository(database);
  }
}

export const libraryRuntime: LibraryRuntime = new LibraryRuntime();
