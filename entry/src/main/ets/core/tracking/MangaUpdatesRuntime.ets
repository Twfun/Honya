import http from '@ohos.net.http';
import asset from '@ohos.security.asset';
import util from '@ohos.util';
import { BusinessError } from '@kit.BasicServicesKit';
import { BackupTracking } from '../backup/BackupCodec';
import { libraryRuntime } from '../data/LibraryRuntime';
import { updatesPreferences } from '../data/UpdatesPreferences';
import { sourcePreferences } from '../data/SourcePreferences';
import { ChapterSummary } from '../domain/Models';
import { MANGA_UPDATES_TRACKER_ID } from '../library/LibraryRepository';
import { sourceRuntime } from '../source/SourceRuntime';

const API: string = 'https://api.mangaupdates.com/v1';
const ALIAS: Uint8Array = new util.TextEncoder().encodeInto('mihon.mangaupdates.session');

export interface MangaUpdatesSeries {
  id: string;
  title: string;
  url: string;
  description: string;
  coverUrl: string;
}

interface Session {
  accountId: string;
  token: string;
  username: string;
}

interface LoginResponse {
  context?: LoginContext;
}
interface LoginContext {
  session_token?: string;
  uid?: number;
}
interface Profile {
  username?: string;
}
interface SearchResult {
  results?: SearchItem[];
}
interface SearchItem {
  record?: SeriesRecord;
}
interface SeriesRecord {
  series_id?: number;
  title?: string;
  url?: string;
  description?: string;
  image?: SeriesImage;
}
interface SeriesImage {
  url?: ImageUrl;
}
interface ImageUrl {
  original?: string;
}
interface RemoteListItem {
  series?: SeriesId | null;
  list_id?: number | null;
  status?: RemoteProgress | null;
}
interface RemoteProgress {
  chapter: number;
}
interface RemoteRating {
  rating?: number | null;
}
interface SeriesId {
  id: number;
}
interface ListItemWrite {
  series: SeriesId;
  list_id: number;
  status?: RemoteProgress;
}
interface SearchQuery {
  search: string;
  filter_types: string[];
}
interface Credentials {
  username: string;
  password: string;
}
interface RatingWrite {
  rating: number;
}
interface Response {
  code: number;
  body: string;
}

class MangaUpdatesRuntime {
  private readonly writes: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  private readonly sessionRequests = new Map<http.HttpRequest, () => void>();
  private sessionGeneration: number = 0;
  private sessionChanging: boolean = false;
  private sessionWriteTail: Promise<void> = Promise.resolve();

  async isLoggedIn(): Promise<boolean> {
    return (await this.readSession()) !== undefined;
  }

  async getUsername(): Promise<string> {
    return (await this.readSession())?.username ?? '';
  }

  async getAccountId(): Promise<string> {
    return (await this.readSession())?.accountId ?? '';
  }

  getSessionGeneration(): number {
    return this.sessionChanging ? -1 : this.sessionGeneration;
  }

  async login(username: string, password: string): Promise<string> {
    const generation = this.beginSessionChange();
    try {
      const credentials: Credentials = { username: username.trim(), password };
      const response = await this.request(http.RequestMethod.PUT, '/account/login', JSON.stringify(credentials),
        undefined, false, generation);
      const context = this.parse<LoginResponse>(response.body).context;
      const token = context?.session_token;
      if (typeof token !== 'string' || !token || !context?.uid || context.uid <= 0 || !Number.isSafeInteger(context.uid)) {
        throw new Error('MangaUpdates 未返回登录会话');
      }
      const profile = await this.request(http.RequestMethod.GET, '/account/profile', undefined, token, false, generation);
      const displayName = this.parse<Profile>(profile.body).username;
      if (typeof displayName !== 'string' || !displayName) throw new Error('MangaUpdates 未返回用户名');
      const session: Session = { token, username: displayName, accountId: String(context.uid) };
      const record: asset.AssetMap = new Map();
      record.set(asset.Tag.ALIAS, ALIAS);
      record.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(JSON.stringify(session)));
      record.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await this.queueSessionWrite(() => {
        this.requireCurrentGeneration(generation);
        return asset.add(record);
      });
      this.requireCurrentGeneration(generation);
      return displayName;
    } finally {
      this.endSessionChange(generation);
    }
  }

  async logout(): Promise<boolean> {
    const generation = this.beginSessionChange();
    const record: asset.AssetMap = new Map();
    record.set(asset.Tag.ALIAS, ALIAS);
    try {
      const session = await this.queueSessionWrite(async (): Promise<Session | null | undefined> => {
        const stored = await this.readStoredSession().catch((): null => null);
        try {
          await asset.remove(record);
        } catch (error) {
          if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new Error('无法删除 MangaUpdates 会话');
        }
        return stored;
      });
      if (session === null) return false;
      if (!session) return true;
      try {
        await this.request(http.RequestMethod.POST, '/account/logout', undefined, session.token, false, generation);
        return true;
      } catch (_) {
        return false;
      }
    } finally {
      this.endSessionChange(generation);
    }
  }

  private beginSessionChange(): number {
    this.sessionChanging = true;
    const generation = ++this.sessionGeneration;
    for (const cancel of this.sessionRequests.values()) cancel();
    this.sessionRequests.clear();
    AppStorage.setOrCreate<number>('mangaUpdatesSessionRevision', generation * 2);
    return generation;
  }

  private endSessionChange(generation: number): void {
    if (generation !== this.sessionGeneration) return;
    this.sessionChanging = false;
    AppStorage.setOrCreate<number>('mangaUpdatesSessionRevision', generation * 2 + 1);
  }

  private requireCurrentGeneration(generation: number): void {
    if (generation !== this.sessionGeneration) throw new Error('MangaUpdates 登录状态已变更，请重试');
  }

  private operationGeneration(): number {
    if (this.sessionChanging) throw new Error('MangaUpdates 登录状态已变更，请重试');
    return this.sessionGeneration;
  }

  private queueSessionWrite<T>(write: () => Promise<T>): Promise<T> {
    const result = this.sessionWriteTail.then(write);
    this.sessionWriteTail = result.then(() => {}, () => {});
    return result;
  }

  async search(query: string): Promise<MangaUpdatesSeries[]> {
    const search = query.trim();
    if (!search) return [];
    if (search.startsWith('id:')) {
      const key = search.slice(3).trim();
      if (!/^[0-9a-z]+$/i.test(key)) return [];
      const id = parseInt(key, /^\d+$/.test(key) ? 10 : 36);
      if (!Number.isSafeInteger(id) || id <= 0) return [];
      const response = await this.request(http.RequestMethod.GET, `/series/${id}`, undefined, undefined, true);
      if (response.code === 404) return [];
      const result = this.toSeries(this.parse<SeriesRecord>(response.body));
      return result ? [result] : [];
    }
    const body: SearchQuery = { search, filter_types: ['drama cd', 'novel'] };
    const response = await this.request(http.RequestMethod.POST, '/series/search', JSON.stringify(body));
    const results: MangaUpdatesSeries[] = [];
    for (const item of this.parse<SearchResult>(response.body).results ?? []) {
      const series = item.record ? this.toSeries(item.record) : undefined;
      if (series) results.push(series);
    }
    return results;
  }

  async getBinding(mangaId: string): Promise<BackupTracking | undefined> {
    const generation = this.sessionGeneration;
    await libraryRuntime.waitUntilReady();
    const track = await libraryRuntime.getRepository().getTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
    if (!track) return undefined;
    const session = await this.readSession(generation);
    if (generation !== this.sessionGeneration || this.sessionChanging) return undefined;
    return !session || track.localAccountId === session.accountId ? track : undefined;
  }

  async bind(mangaId: string, series: MangaUpdatesSeries): Promise<BackupTracking> {
    const generation = this.operationGeneration();
    return this.serialize(mangaId, async () => {
      const session = await this.requireSession(generation);
      await libraryRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const chapters = await repository.listChapters(mangaId);
      const status = chapters.some((chapter: ChapterSummary) => chapter.read) ? 0 : 1;
      let track: BackupTracking = {
        syncId: MANGA_UPDATES_TRACKER_ID, libraryId: '0', mediaIdInt: 0, mediaId: series.id, trackingUrl: series.url,
        title: series.title, lastChapterRead: 0, totalChapters: 0, score: 0, status,
        startedReadingDate: '0', finishedReadingDate: '0', private: false, localAccountId: session.accountId
      };
      const remote = await this.readRemote(track, session, true, generation);
      if (remote) track = remote;
      else {
        const entry: ListItemWrite = { series: { id: this.remoteId(track) }, list_id: status };
        await this.request(http.RequestMethod.POST, '/lists/series', JSON.stringify([entry]), session.token, false, generation);
        track.lastChapterRead = 1;
      }
      await this.saveBinding(mangaId, generation, track);
      return track;
    });
  }

  async refresh(mangaId: string): Promise<BackupTracking> {
    const generation = this.operationGeneration();
    return this.serialize(mangaId, async () => {
      const session = await this.requireSession(generation);
      const track = await this.requireBinding(mangaId, session, generation);
      const updated = await this.readRemote(track, session, false, generation);
      if (!updated) throw new Error('MangaUpdates 阅读列表中没有该漫画');
      await this.saveBinding(mangaId, generation, updated);
      return updated;
    });
  }

  async update(mangaId: string, status: number, chapter: number, score: number): Promise<BackupTracking> {
    const generation = this.operationGeneration();
    return this.serialize(mangaId, async () => {
      const session = await this.requireSession(generation);
      const track = await this.requireBinding(mangaId, session, generation);
      if (!Number.isInteger(status) || status < 0 || !Number.isFinite(chapter) || chapter < 0 ||
        !Number.isFinite(score) || score < 0 || score > 10) throw new Error('无效的进度记录状态、章节或评分');
      const updateRating = score !== track.score;
      track.status = status;
      track.lastChapterRead = chapter;
      track.score = score;
      await this.writeRemote(track, session, updateRating, generation);
      await this.saveBinding(mangaId, generation, track);
      return track;
    });
  }

  async unbind(mangaId: string, removeRemote: boolean): Promise<void> {
    const generation = this.operationGeneration();
    return this.serialize(mangaId, async () => {
      const session = await this.readSession(generation);
      this.requireCurrentGeneration(generation);
      if (session) {
        const track = await this.requireBinding(mangaId, session, generation);
        if (removeRemote) await this.request(http.RequestMethod.POST, '/lists/series/delete',
          JSON.stringify([this.remoteId(track)]), session.token, false, generation);
      } else if (removeRemote) {
        throw new Error('请先登录 MangaUpdates');
      }
      await libraryRuntime.waitUntilReady();
      await this.saveBinding(mangaId, generation);
    });
  }

  async syncProgress(mangaId: string, chapter: number, generation: number = this.getSessionGeneration(),
    allowSync: () => boolean = () => true): Promise<void> {
    const canSync = (): boolean => generation === this.sessionGeneration && !this.sessionChanging &&
      !updatesPreferences.incognitoMode() && allowSync();
    const syncChapter = Math.trunc(chapter);
    if (!Number.isFinite(chapter) || !Number.isSafeInteger(syncChapter) || syncChapter <= 0 || !canSync()) return;
    try {
      await this.serialize(mangaId, async () => {
        if (!canSync()) return;
        const session = await this.readSession(generation);
        if (!session) return;
        await libraryRuntime.waitUntilReady();
        const repository = libraryRuntime.getRepository();
        const track = await repository.getTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
        if (!track || track.localAccountId !== session.accountId || track.lastChapterRead >= syncChapter || !canSync()) return;
        const remote = await this.readRemote(track, session, false, generation, canSync);
        if (!remote || !canSync()) return;
        if (remote.lastChapterRead < syncChapter) {
          remote.lastChapterRead = syncChapter;
          if (remote.status !== 2) remote.status = 0;
          await this.writeRemote(remote, session, false, generation);
        }
        if (canSync()) await this.saveBinding(mangaId, generation, remote);
      });
    } catch (error) {
      if (canSync()) throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async syncMarkedRead(mangaIds: string[], chapterIds: string[], confirm: () => Promise<boolean>): Promise<void> {
    if (chapterIds.length === 0 || this.sessionChanging || updatesPreferences.incognitoMode()) return;
    const generation = this.sessionGeneration;
    const mode = await updatesPreferences.getCustomPreference<string>('autoUpdateTrackOnMarkRead', '总是更新');
    if (!['总是更新', '仅在读完最新章时', '每次询问'].includes(mode)) return;
    const session = await this.readSession(generation);
    if (!session) return;
    await libraryRuntime.waitUntilReady();
    const repository = libraryRuntime.getRepository();
    const marked = new Set<string>(chapterIds);
    const pending = new Map<string, number>();
    for (const mangaId of new Set<string>(mangaIds)) {
      const track = await repository.getTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
      if (!track || track.localAccountId !== session.accountId) continue;
      const source = await sourceRuntime.findCatalogEntry(mangaId.split(':', 1)[0]);
      if (source?.kind === 'native' && await sourcePreferences.isExtensionIncognito(source.extensionId)) continue;
      let highestMarked = 0;
      let highestAvailable = 0;
      for (const chapter of await repository.listChapters(mangaId)) {
        if (!Number.isFinite(chapter.chapterNumber) || chapter.chapterNumber <= 0 ||
          chapter.chapterNumber > Number.MAX_SAFE_INTEGER) continue;
        highestAvailable = Math.max(highestAvailable, chapter.chapterNumber);
        if (chapter.read && marked.has(chapter.id)) highestMarked = Math.max(highestMarked, chapter.chapterNumber);
      }
      const syncChapter = Math.trunc(highestMarked);
      if (syncChapter > Math.max(0, track.lastChapterRead) &&
        (mode !== '仅在读完最新章时' || highestMarked === highestAvailable)) pending.set(mangaId, syncChapter);
    }
    if (pending.size === 0 || generation !== this.sessionGeneration || updatesPreferences.incognitoMode()) return;
    if (mode === '每次询问' && !await confirm()) return;
    let failed = false;
    for (const entry of pending.entries()) {
      if (generation !== this.sessionGeneration || updatesPreferences.incognitoMode()) break;
      try {
        await this.syncProgress(entry[0], entry[1]);
      } catch (_) {
        failed = true;
      }
    }
    if (failed) throw new Error('进度记录同步失败');
  }

  private async readSession(generation: number = this.sessionGeneration): Promise<Session | undefined> {
    if (generation !== this.sessionGeneration || this.sessionChanging) return undefined;
    try {
      const session = await this.readStoredSession();
      return generation === this.sessionGeneration && !this.sessionChanging ? session : undefined;
    } catch (error) {
      if (generation !== this.sessionGeneration || this.sessionChanging) return undefined;
      throw error instanceof Error ? error : new Error('无法读取 MangaUpdates 会话');
    }
  }

  private async readStoredSession(): Promise<Session | undefined> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, ALIAS);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const records = await asset.query(query);
      const secret = records[0]?.get(asset.Tag.SECRET);
      if (!(secret instanceof Uint8Array)) return undefined;
      const session = JSON.parse(new util.TextDecoder('utf-8').decodeToString(secret)) as Session;
      return typeof session?.token === 'string' && session.token.length > 0 &&
        typeof session.username === 'string' && session.username.length > 0 &&
        typeof session.accountId === 'string' && /^[1-9]\d*$/.test(session.accountId) ? session : undefined;
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) return undefined;
      throw new Error('无法读取 MangaUpdates 会话');
    }
  }

  private async requireSession(generation: number): Promise<Session> {
    const session = await this.readSession(generation);
    this.requireCurrentGeneration(generation);
    if (!session) throw new Error('请先登录 MangaUpdates');
    return session;
  }

  private async requireBinding(mangaId: string, session: Session, generation: number): Promise<BackupTracking> {
    await libraryRuntime.waitUntilReady();
    const track = await libraryRuntime.getRepository().getTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
    this.requireCurrentGeneration(generation);
    if (!track || track.localAccountId !== session.accountId) throw new Error('漫画未绑定当前 MangaUpdates 账号');
    return track;
  }

  private async saveBinding(mangaId: string, generation: number, track?: BackupTracking): Promise<void> {
    this.requireCurrentGeneration(generation);
    await libraryRuntime.getRepository().saveTracking(mangaId, MANGA_UPDATES_TRACKER_ID, track);
    this.requireCurrentGeneration(generation);
  }

  private toSeries(record: SeriesRecord): MangaUpdatesSeries | undefined {
    if (!record.series_id || !Number.isSafeInteger(record.series_id) || !record.title) return undefined;
    return { id: String(record.series_id), title: record.title, url: record.url ?? '',
      description: record.description ?? '', coverUrl: record.image?.url?.original ?? '' };
  }

  private remoteId(track: BackupTracking): number {
    const id = Number(track.mediaId !== '0' ? track.mediaId : track.mediaIdInt);
    if (!Number.isSafeInteger(id) || id <= 0) throw new Error('无效的 MangaUpdates 条目');
    return id;
  }

  private async readRemote(track: BackupTracking, session: Session, allowMissing: boolean,
    generation: number, canContinue?: () => boolean): Promise<BackupTracking | undefined> {
    const id = this.remoteId(track);
    const response = await this.request(http.RequestMethod.GET, `/lists/series/${id}`, undefined, session.token, allowMissing, generation);
    if (response.code === 404 || canContinue?.() === false) return undefined;
    const item = this.parse<RemoteListItem>(response.body);
    if (!item || typeof item !== 'object' || Array.isArray(item) ||
      (item.list_id == null && item.series?.id == null) ||
      (item.series != null && (typeof item.series !== 'object' || Array.isArray(item.series) ||
        (item.series.id != null && item.series.id !== id))) ||
      (item.status != null && (typeof item.status !== 'object' || Array.isArray(item.status)))) {
      throw new Error('MangaUpdates 返回了无效的阅读列表条目');
    }
    const status = item.list_id ?? track.status;
    const remoteChapter = item.status?.chapter;
    const chapter = remoteChapter ?? track.lastChapterRead;
    if (!Number.isSafeInteger(status) || status < 0 || !Number.isFinite(chapter) || chapter < 0 ||
      chapter > Number.MAX_SAFE_INTEGER || (remoteChapter != null && !Number.isInteger(chapter))) {
      throw new Error('MangaUpdates 返回了无效的阅读状态或进度');
    }
    const rating = await this.request(http.RequestMethod.GET, `/series/${id}/rating`, undefined, session.token, true, generation);
    let score = 0;
    if (rating.code !== 404) {
      const result = this.parse<RemoteRating>(rating.body);
      if (!result || typeof result !== 'object' || Array.isArray(result)) {
        throw new Error('MangaUpdates 返回了无效的评分');
      }
      score = result.rating === undefined ? track.score : result.rating ?? 0;
      if (!Number.isFinite(score) || score < 0 || score > 10) throw new Error('MangaUpdates 返回了无效的评分');
    }
    track.status = status;
    track.lastChapterRead = chapter;
    track.score = score;
    return track;
  }

  private async writeRemote(track: BackupTracking, session: Session, updateRating: boolean, generation: number): Promise<void> {
    const id = this.remoteId(track);
    const entry: ListItemWrite = { series: { id }, list_id: track.status,
      status: { chapter: Math.trunc(track.lastChapterRead) } };
    await this.request(http.RequestMethod.POST, '/lists/series/update', JSON.stringify([entry]), session.token, false, generation);
    if (!updateRating) return;
    const path = `/series/${id}/rating`;
    if (track.score === 0) await this.request(http.RequestMethod.DELETE, path, undefined, session.token, true, generation);
    else {
      const rating: RatingWrite = { rating: track.score };
      await this.request(http.RequestMethod.PUT, path, JSON.stringify(rating), session.token, false, generation);
    }
  }

  private async serialize<T>(mangaId: string, operation: () => Promise<T>): Promise<T> {
    const previous = this.writes.get(mangaId) ?? Promise.resolve();
    const result = previous.then(operation);
    const tail = result.then(() => {}, () => {});
    this.writes.set(mangaId, tail);
    try {
      return await result;
    } finally {
      if (this.writes.get(mangaId) === tail) this.writes.delete(mangaId);
    }
  }

  private parse<T>(body: string): T {
    try {
      return JSON.parse(body) as T;
    } catch (_) {
      throw new Error('MangaUpdates 返回了无效响应');
    }
  }

  private async request(method: http.RequestMethod, path: string, body?: string, token?: string,
    allowMissing: boolean = false, generation?: number): Promise<Response> {
    if (generation !== undefined) this.requireCurrentGeneration(generation);
    const client = http.createHttp();
    const header: Record<string, string> = { 'Content-Type': 'application/json' };
    if (token) header['Authorization'] = `Bearer ${token}`;
    let cancelled: boolean = false;
    try {
      const pending = client.request(API + path, {
        method, extraData: body, expectDataType: http.HttpDataType.STRING, connectTimeout: 10000, readTimeout: 10000,
        header, maxRedirects: 0, usingCache: false
      });
      const cancellation = generation === undefined ? undefined : new Promise<http.HttpResponse>((_, reject) => {
        this.sessionRequests.set(client, () => {
          cancelled = true;
          reject(new Error('MangaUpdates 登录状态已变更，请重试'));
          try { client.destroy(); } catch (_) {}
        });
      });
      const response = await (cancellation === undefined ? pending : Promise.race([pending, cancellation]));
      if (generation !== undefined) this.requireCurrentGeneration(generation);
      const code = response.responseCode;
      const alreadyLoggedOut = path === '/account/logout' && code === 401;
      if ((code < 200 || code >= 300) && !(allowMissing && code === 404) && !alreadyLoggedOut) {
        throw new Error(`MangaUpdates 请求失败（HTTP ${code}）`);
      }
      return { code, body: typeof response.result === 'string' ? response.result : '' };
    } catch (error) {
      if (generation !== undefined) this.requireCurrentGeneration(generation);
      const message = (error as Error).message;
      if (message?.startsWith('MangaUpdates 请求失败（HTTP ')) throw new Error(message);
      throw new Error('无法连接 MangaUpdates');
    } finally {
      this.sessionRequests.delete(client);
      if (!cancelled) client.destroy();
    }
  }
}

export const mangaUpdatesRuntime: MangaUpdatesRuntime = new MangaUpdatesRuntime();
