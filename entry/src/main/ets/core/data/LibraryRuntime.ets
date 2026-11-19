import { Context } from '@kit.AbilityKit';
import { LibraryRepository, InMemoryLibraryRepository } from '../library/LibraryRepository';
import { ArkDataLibraryRepository, MihonDatabase } from './MihonDatabase';

class LibraryRuntime {
  private readonly fallback: InMemoryLibraryRepository = new InMemoryLibraryRepository();
  private database?: MihonDatabase;
  private repository: LibraryRepository = this.fallback;
  private initPromise?: Promise<void>;

  initialize(context: Context): Promise<void> {
    if (this.initPromise) return this.initPromise;
    this.initPromise = this.open(context);
    return this.initPromise;
  }

  async waitUntilReady(): Promise<void> {
    if (this.initPromise) await this.initPromise;
  }

  getRepository(): LibraryRepository {
    return this.repository;
  }

  getDatabase(): MihonDatabase | undefined {
    return this.database;
  }

  private async open(context: Context): Promise<void> {
    try {
      const database = new MihonDatabase();
      await database.open(context);
      this.database = database;
      this.repository = new ArkDataLibraryRepository(database);
    } catch (error) {
      console.error(`ArkData initialization failed; using in-memory fallback: ${JSON.stringify(error)}`);
    }
  }
}

export const libraryRuntime: LibraryRuntime = new LibraryRuntime();
