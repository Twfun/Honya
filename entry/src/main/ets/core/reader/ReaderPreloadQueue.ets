import type { RequestCancellation } from '../source/rules/LegadoHttp';
import { PageDescriptor, ResolvedImageSource } from '../domain/Models';

export interface PreloadImageResolver {
  resolve(page: PageDescriptor, cancellation?: RequestCancellation): Promise<ResolvedImageSource>;
}

export interface PreloadResult {
  readonly index: number;
  readonly source?: ResolvedImageSource;
  readonly error?: string;
}

/** Bounded preloader. It keeps at most `radius` pages around the current page. */
export class ReaderPreloadQueue {
  private readonly running: Map<number, Promise<PreloadResult>> = new Map();
  private pages: PageDescriptor[] | undefined = undefined;
  private cancellation?: RequestCancellation;
  private readonly resolver: PreloadImageResolver;
  private readonly radius: number;

  constructor(resolver: PreloadImageResolver, radius: number = 2) {
    this.resolver = resolver;
    this.radius = radius;
  }

  schedule(pages: PageDescriptor[], currentIndex: number, cancellation?: RequestCancellation): void {
    if (this.pages !== pages || this.cancellation !== cancellation) {
      this.running.clear();
      this.pages = pages;
      this.cancellation = cancellation;
    }
    const start: number = Math.max(0, currentIndex - this.radius);
    const end: number = Math.min(pages.length - 1, currentIndex + this.radius);
    for (let index: number = start; index <= end; index++) {
      if (!this.running.has(index) && pages[index].url.length > 0) {
        const page: PageDescriptor = pages[index];
        const task: Promise<PreloadResult> = this.load(index, page, cancellation);
        this.running.set(index, task);
        task.finally(() => {
          if (this.running.get(index) === task) this.running.delete(index);
        });
      }
    }
  }

  cancelOutside(pages: PageDescriptor[], currentIndex: number): void {
    const start: number = Math.max(0, currentIndex - this.radius);
    const end: number = Math.min(pages.length - 1, currentIndex + this.radius);
    for (const index of this.running.keys()) {
      if (index < start || index > end) this.running.delete(index);
    }
  }

  private async load(index: number, page: PageDescriptor, cancellation?: RequestCancellation): Promise<PreloadResult> {
    try {
      return { index, source: await this.resolver.resolve(page, cancellation) };
    } catch (error) {
      return { index, error: error instanceof Error ? error.message : String(error) };
    }
  }
}
