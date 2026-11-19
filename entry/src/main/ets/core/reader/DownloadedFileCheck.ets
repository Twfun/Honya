import { PageDescriptor } from '../domain/Models';
import { isManagedDownloadPath } from '../library/LibraryRepository';
import { safeFileStat } from '../platform/PlatformIo';
import { verifyLocalImageSize } from './Api26ImageCache';
import type { CbzPage } from './CbzArchive';
import { readDownloadedCbz } from './DownloadedCbz';

/**
 * Result of auditing the local files behind a chapter's pages.
 *
 * `missing` holds the 0-based positions inside the array that was passed in
 * (not `PageDescriptor.index`), so a caller can point at the exact page it
 * loaded. Pages that never had a `localUri` are not reported as missing: they
 * were never downloaded, so nothing was lost. They do keep `complete` false.
 */
export interface DownloadedPagesCheck {
  readonly missing: number[];
  readonly complete: boolean;
}

/** Strips the `file://` scheme the download pipeline records. */
export function localUriToPath(localUri: string): string {
  if (localUri.startsWith('file://')) return localUri.substring(7);
  return localUri;
}

/**
 * True only for a non-empty regular file: `safeFileStat` already swallows I/O
 * errors, and `isFile()` itself can throw, so both layers stay defensive.
 */
export async function isUsableLocalFile(path: string): Promise<boolean> {
  const stat = await safeFileStat(path);
  if (!stat) return false;
  try {
    return stat.isFile() && stat.size > 0;
  } catch (_) {
    return false;
  }
}

/**
 * Audits the on-disk side of an already "downloaded" chapter. Read-only: it
 * never rewrites the page list, the database flags, or the files themselves.
 */
export async function checkDownloadedPages(pages: PageDescriptor[], managedDirectory?: string): Promise<DownloadedPagesCheck> {
  const missing: number[] = [];
  let usable: number = 0;
  const archives = new Map<string, CbzPage[]>();
  for (let position: number = 0; position < pages.length; position++) {
    const page: PageDescriptor = pages[position];
    const localUri: string = page.localUri ?? '';
    if (localUri.length === 0) continue;
    const path = localUriToPath(localUri);
    let ok: boolean = await isUsableLocalFile(path);
    if (ok && managedDirectory !== undefined && isManagedDownloadPath(path, managedDirectory)) {
      if (path.endsWith('.cbz')) {
        let archive = archives.get(path);
        if (!archive) {
          archive = await readDownloadedCbz(path).catch((): CbzPage[] => []);
          archives.set(path, archive);
        }
        ok = archive[page.index] !== undefined;
      } else {
        ok = await verifyLocalImageSize(path) !== null;
      }
    }
    if (ok) {
      usable++;
    } else {
      missing.push(position);
    }
  }
  const complete: boolean = pages.length > 0 && usable === pages.length;
  return { missing, complete };
}
