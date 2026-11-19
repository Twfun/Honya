import { PageDescriptor, ResolvedImageSource } from '../domain/Models';

export interface ImageSourceResolver {
  resolve(page: PageDescriptor): Promise<ResolvedImageSource>;
}

/** URL-first resolver. Network and disk cache implementations can replace it without changing ReaderPage. */
export class DirectImageSourceResolver implements ImageSourceResolver {
  private readonly cache: Map<string, ResolvedImageSource> = new Map();

  async resolve(page: PageDescriptor): Promise<ResolvedImageSource> {
    const cached: ResolvedImageSource | undefined = this.cache.get(page.url);
    if (cached) return cached;
    const resolved: ResolvedImageSource = { url: page.url, headers: page.headers, cacheKey: page.url };
    this.cache.set(page.url, resolved);
    return resolved;
  }

  clear(): void { this.cache.clear(); }
}
