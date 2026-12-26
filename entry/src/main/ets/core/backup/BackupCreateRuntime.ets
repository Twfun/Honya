/**
 * Collects the LOCAL library into a MihonBackup that BackupEncoder.ets can
 * serialize into a real .tachibk file. Pure ArkTS (no @ohos.* imports) so the
 * Node harness can exercise it with InMemoryLibraryRepository.
 *
 * This is an EXPORT, not a verbatim re-export of an imported backup: the local
 * schema intentionally keeps less than upstream Mihon. Every field we cannot
 * reproduce is reported in `warnings` rather than fabricated. See design §14
 * ("不伪造") and §10 ("不导入登录令牌").
 *
 * Fidelity contract (verified against mihon-main backup/create/creators/*):
 *   - Only favourites + non-favourites that have reading history are exported
 *     (upstream: getFavorites.await() + getReadMangaNotInLibrary()).
 *   - manga.source / manga.url are reconstructed from the local manga id
 *     `${source}:${url}` so re-import rebuilds exactly the same ids.
 *   - manga.categories holds category ORDERS, not local ids (upstream
 *     MangaBackupCreator: categoriesForManga.map { it.order }). The emitted
 *     order is the local sort index; upstream uses order only as a sort/linkage
 *     key, never as identity.
 *   - Per-chapter `dateFetch` / `dateUpload` are emitted as exact Long strings
 *     when available and default to 0 otherwise. Tracking, extension repo
 *     addresses, app/source preferences
 *     are not stored locally and are reported/absent.
 */

import {
  BackupCategory, BackupChapter, BackupHistory, BackupManga,
  BackupSource, MihonBackup
} from './BackupCodec';
import { LibraryRepository } from '../library/LibraryRepository';
import {
  ChapterSummary, LibraryCategory, MangaReaderSettings, MangaSortMeta, MangaSummary,
  ReaderProgress, ReadingHistoryItem, readerModeToViewerFlag
} from '../domain/Models';

/** Resolve a source id to a human name for BackupSource.name ('' when unknown). */
export type SourceNameResolver = (sourceId: string) => Promise<string>;

export interface CreateStats {
  readonly mangaCount: number;
  readonly chapterCount: number;
  readonly historyCount: number;
  readonly categoryCount: number;
  readonly sourceCount: number;
  /** Manga rows skipped because their id cannot be mapped to `${source}:${url}`. */
  readonly skippedManga: number;
  /** History rows skipped because the owning manga was skipped / url unparseable. */
  readonly skippedHistory: number;
}

export interface CreateResult {
  readonly backup: MihonBackup;
  readonly stats: CreateStats;
  readonly warnings: string[];
}

export interface BackupCreateOptions {
  readonly libraryEntries: boolean;
  readonly categories: boolean;
  readonly chapters: boolean;
  readonly tracking: boolean;
  readonly history: boolean;
  readonly readEntries: boolean;
}

export const DEFAULT_BACKUP_CREATE_OPTIONS: BackupCreateOptions = {
  libraryEntries: true,
  categories: true,
  chapters: true,
  tracking: true,
  history: true,
  readEntries: true
};

export function canCreateBackupOptions(options: BackupCreateOptions): boolean {
  return options.libraryEntries || options.categories;
}

/** History is bounded (ArkData retains 100 rows); ask for a generous page. */
const HISTORY_LIMIT: number = 100000;

/** Split `${source}:${url}` at the FIRST colon: url may itself contain colons. */
function mangaSourceAndUrl(manga: MangaSummary): string[] | undefined {
  const colon: number = manga.id.indexOf(':');
  if (colon <= 0) return undefined;
  const source: string = manga.id.substring(0, colon);
  const url: string = manga.id.substring(colon + 1);
  if (url.length === 0) return undefined;
  return [source, url];
}

/** Reconstruct the remote chapter url from `${mangaId}#${chapterUrl}`. */
function chapterUrlOf(chapterId: string, mangaId: string): string | undefined {
  const prefix: string = `${mangaId}#`;
  if (chapterId.startsWith(prefix)) return chapterId.substring(prefix.length);
  const hash: number = chapterId.indexOf('#');
  if (hash >= 0 && hash + 1 < chapterId.length) return chapterId.substring(hash + 1);
  return undefined;
}

function isHttpUrl(value: string): boolean {
  return value.startsWith('http://') || value.startsWith('https://');
}

function decimal(value: number): string {
  if (!Number.isFinite(value) || value <= 0) return '0';
  return String(Math.floor(value));
}

export class BackupCreateRuntime {
  private readonly repository: LibraryRepository;
  private readonly sourceName: SourceNameResolver | undefined;

  constructor(repository: LibraryRepository, sourceName?: SourceNameResolver) {
    this.repository = repository;
    this.sourceName = sourceName;
  }

  async build(options: BackupCreateOptions = DEFAULT_BACKUP_CREATE_OPTIONS): Promise<CreateResult> {
    if (!canCreateBackupOptions(options)) {
      throw new Error('请至少选择一项要备份的书架数据');
    }
    const warnings: string[] = [];
    const allManga: MangaSummary[] = options.libraryEntries
      ? await this.repository.listManga(undefined, undefined, false) : [];
    const history: ReadingHistoryItem[] = options.libraryEntries && (options.history || options.readEntries || options.chapters)
      ? await this.repository.listHistory(HISTORY_LIMIT) : [];
    const categories: LibraryCategory[] = options.categories ? await this.repository.listCategories() : [];
    const categoryLinks = options.libraryEntries && options.categories
      ? await this.repository.listMangaCategories() : new Map<string, string[]>();
    const sortMeta: Map<string, MangaSortMeta> = options.libraryEntries
      ? await this.repository.listMangaSortMeta() : new Map<string, MangaSortMeta>();

    // Upstream exports favourites plus "read entries not in library".
    const readMangaIds: Set<string> = new Set<string>();
    const historyByChapter: Map<string, ReadingHistoryItem> = new Map<string, ReadingHistoryItem>();
    const historyByManga: Map<string, ReadingHistoryItem[]> = new Map<string, ReadingHistoryItem[]>();
    for (const item of history) {
      readMangaIds.add(item.mangaId);
      const previous = historyByChapter.get(item.chapterId);
      if (previous === undefined || item.readAt > previous.readAt) historyByChapter.set(item.chapterId, item);
      if (options.history) {
        const items = historyByManga.get(item.mangaId);
        if (items) items.push(item);
        else historyByManga.set(item.mangaId, [item]);
      }
    }

    // Stable category order -> emitted `order` (a sort/linkage key, not identity).
    const sortedCategories: LibraryCategory[] = categories.slice();
    sortedCategories.sort((a: LibraryCategory, b: LibraryCategory): number => a.sortOrder - b.sortOrder);
    const orderByCategoryId: Map<string, string> = new Map<string, string>();
    const backupCategories: BackupCategory[] = [];
    for (let i: number = 0; i < sortedCategories.length; i++) {
      const local: LibraryCategory = sortedCategories[i];
      const order: string = String(i);
      orderByCategoryId.set(local.id, order);
      backupCategories.push({
        name: local.name,
        order: order,
        // Upstream ignores this on restore (categories are matched by name and
        // get a fresh id), so the local string id is not representable here.
        id: '0',
        flags: local.flags
      });
    }

    const backupManga: BackupManga[] = [];
    const sourceIds: string[] = [];
    let skippedManga: number = 0;
    let skippedReaderOverrides: number = 0;
    let chapterCount: number = 0;
    let historyCount: number = 0;

    for (let i: number = 0; i < allManga.length; i++) {
      const manga: MangaSummary = allManga[i];
      if (!manga.favorite && (!options.readEntries || !readMangaIds.has(manga.id))) continue;
      const split: string[] | undefined = mangaSourceAndUrl(manga);
      if (split === undefined) {
        skippedManga++;
        continue;
      }
      const source: string = split[0];
      const url: string = split[1];
      if (sourceIds.indexOf(source) < 0) sourceIds.push(source);

      const meta: MangaSortMeta | undefined = sortMeta.get(manga.id);
      const progress: ReaderProgress | undefined = options.chapters ? await this.repository.getProgress(manga.id) : undefined;
      const mangaHistory: ReadingHistoryItem[] = historyByManga.get(manga.id) ?? [];

      // Chapters ------------------------------------------------------------
      const chapters: ChapterSummary[] = options.chapters || mangaHistory.length > 0
        ? await this.repository.listChapters(manga.id) : [];
      const backupChapters: BackupChapter[] = [];
      const chapterUrls: Map<string, string> = new Map<string, string>();
      let unparsedChapters: number = 0;
      for (let k: number = 0; k < chapters.length; k++) {
        const local: ChapterSummary = chapters[k];
        const chapterHistory = historyByChapter.get(local.id);
        if (!options.chapters && chapterHistory === undefined) continue;
        const chapterUrl: string | undefined = chapterUrlOf(local.id, manga.id);
        if (chapterUrl === undefined) { unparsedChapters++; continue; }
        chapterUrls.set(local.id, chapterUrl);
        const resume = progress?.chapterId === local.id ? progress : undefined;
        const pageIndex = resume?.pageIndex ?? chapterHistory?.pageIndex ?? local.lastPageRead ?? 0;
        backupChapters.push({
          url: chapterUrl,
          name: local.name,
          scanlator: options.chapters ? local.scanlator : undefined,
          read: options.chapters && local.read,
          bookmark: options.chapters && local.bookmark === true,
          lastPageRead: decimal(pageIndex),
          resumeUpdatedAt: resume ? decimal(options.history && chapterHistory ? resume.updatedAt : 0) : undefined,
          resumeScrollRatio: resume && resume.scrollRatio > 0 && resume.scrollRatio <= 1 ? resume.scrollRatio : undefined,
          dateFetch: options.chapters ? local.dateFetch ?? '0' : '0',
          dateUpload: options.chapters ? local.dateUpload ?? '0' : '0',
          chapterNumber: local.chapterNumber,
          sourceOrder: options.chapters && local.sourceOrder !== undefined && Number.isSafeInteger(local.sourceOrder) &&
            local.sourceOrder >= 0 ? String(local.sourceOrder) : undefined,
          lastModifiedAt: '0',
          version: '0',
          memo: undefined
        });
      }
      if (unparsedChapters > 0) {
        warnings.push(`${unparsedChapters} 条章节无法解析出来源 URL，未导出（漫画 ${manga.title}）`);
      }
      chapterCount += backupChapters.length;

      // History -------------------------------------------------------------
      const backupHistory: BackupHistory[] = [];
      for (const item of mangaHistory) {
        const chapterUrl = chapterUrls.get(item.chapterId);
        if (chapterUrl === undefined) continue;
        backupHistory.push({
          url: chapterUrl,
          lastRead: decimal(item.readAt),
          readDuration: '0'
        });
      }
      historyCount += backupHistory.length;

      // Category links ------------------------------------------------------
      const linkedIds: string[] = categoryLinks.get(manga.id) ?? [];
      const categoryOrders: string[] = [];
      for (let k: number = 0; k < linkedIds.length; k++) {
        const order: string | undefined = orderByCategoryId.get(linkedIds[k]);
        if (order !== undefined && categoryOrders.indexOf(order) < 0) categoryOrders.push(order);
      }

      let thumbnailUrl: string | undefined = undefined;
      if (manga.coverUri !== undefined && isHttpUrl(manga.coverUri)) thumbnailUrl = manga.coverUri;
      const rawChapterFlags: string = await this.repository.getChapterFlags(manga.id);
      const chapterFlags: number = /^[0-9]+$/.test(rawChapterFlags) ? Number(rawChapterFlags) : 0;
      const reader: MangaReaderSettings | undefined = await this.repository.getMangaReaderSettings(manga.id);
      let viewerFlags: number | undefined = undefined;
      if (reader) {
        viewerFlags = readerModeToViewerFlag(reader);
        if (viewerFlags === undefined) skippedReaderOverrides++;
      }

      backupManga.push({
        source: source,
        url: url,
        title: manga.title,
        artist: manga.backupDetails?.artist,
        author: manga.backupDetails?.author,
        description: manga.backupDetails?.description,
        genre: manga.backupDetails?.genre ?? [],
        status: manga.backupDetails?.status ?? 0,
        thumbnailUrl: thumbnailUrl,
        dateAdded: meta !== undefined && meta.dateAdded !== undefined ? decimal(meta.dateAdded) : '0',
        viewer: viewerFlags ?? 0,
        chapters: backupChapters,
        categories: categoryOrders,
        tracking: options.tracking ? (manga.backupDetails?.tracking ?? []) : [],
        favorite: manga.favorite,
        chapterFlags: chapterFlags <= 0x7fffffff ? chapterFlags : 0,
        viewerFlags,
        history: backupHistory,
        updateStrategy: 0,
        lastModifiedAt: '0',
        favoriteModifiedAt: undefined,
        excludedScanlators: await this.repository.listExcludedScanlators(manga.id),
        version: '0',
        notes: manga.backupDetails?.notes ?? '',
        initialized: false,
        memo: undefined
      });
    }

    const skippedHistory: number = options.history ? history.length - historyCount : 0;

    // Sources ---------------------------------------------------------------
    const backupSources: BackupSource[] = [];
    for (let i: number = 0; i < sourceIds.length; i++) {
      let name: string = '';
      if (this.sourceName !== undefined) {
        try { name = await this.sourceName(sourceIds[i]); } catch (_) { name = ''; }
      }
      backupSources.push({ name: name, sourceId: sourceIds[i] });
    }

    if (skippedManga > 0) {
      warnings.push(`${skippedManga} 条书架条目缺少 \`来源:URL\` 格式的本机 ID（无法可靠还原为 Mihon 条目），未导出`);
    }
    if (skippedHistory > 0) {
      warnings.push(`${skippedHistory} 条阅读历史对应的漫画未被导出或缺少对应章节，已跳过`);
    }
    if (skippedReaderOverrides > 0) {
      warnings.push(`${skippedReaderOverrides} 部漫画的双页阅读设置无法对应 Mihon 阅读模式，未导出`);
    }
    warnings.push('进度记录随漫画导出，服务登录凭据留在本机。扩展仓库地址、应用与来源设置按默认值或空列表导出');
    warnings.push('导出使用 stored DEFLATE 块（未压缩），文件体积大于上游 okio 压缩结果，但格式与 Mihon 0.20.4 兼容');

    // Upstream BackupCreator.kt throws `empty_backup_error` when the encoded
    // array is empty. An all-default Backup encodes to 0 bytes, which our own
    // decodeBackup rejects (< 2 bytes) — so don't even offer to write it.
    if (backupManga.length === 0 && backupCategories.length === 0) {
      if (skippedManga > 0) {
        throw new Error(`${skippedManga} 部漫画缺少可还原的图源地址，无法生成 Mihon 备份。本地导入的漫画请另存原文件。`);
      }
      throw new Error('本机没有可导出的书架条目（收藏或含阅读历史的漫画）');
    }

    const backup: MihonBackup = {
      manga: backupManga,
      categories: backupCategories,
      sources: backupSources,
      preferences: 0,
      sourcePreferences: 0,
      extensionStores: [],
      explicitChapterSourceOrder: true,
      historyChaptersOnly: options.history && !options.chapters,
      unknownFields: [],
      warnings: []
    };
    const stats: CreateStats = {
      mangaCount: backupManga.length,
      chapterCount: chapterCount,
      historyCount: historyCount,
      categoryCount: backupCategories.length,
      sourceCount: backupSources.length,
      skippedManga: skippedManga,
      skippedHistory: skippedHistory
    };
    return { backup: backup, stats: stats, warnings: warnings };
  }
}
