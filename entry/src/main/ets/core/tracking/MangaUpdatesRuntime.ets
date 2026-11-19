import http from '@ohos.net.http';
import asset from '@ohos.security.asset';
import util from '@ohos.util';
import { BusinessError } from '@kit.BasicServicesKit';
import { BackupTracking } from '../backup/BackupCodec';
import { libraryRuntime } from '../data/LibraryRuntime';
import { ChapterSummary } from '../domain/Models';
import { MANGA_UPDATES_TRACKER_ID } from '../library/LibraryRepository';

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
  list_id?: number;
  status?: RemoteProgress;
}
interface RemoteProgress {
  chapter: number;
}
interface RemoteRating {
  rating?: number;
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
  private sessionGeneration: number = 0;

  async isLoggedIn(): Promise<boolean> {
    return (await this.readSession()) !== undefined;
  }

  async getUsername(): Promise<string> {
    return (await this.readSession())?.username ?? '';
  }

  async login(username: string, password: string): Promise<string> {
    const credentials: Credentials = { username: username.trim(), password };
    const response = await this.request(http.RequestMethod.PUT, '/account/login', JSON.stringify(credentials));
    const context = this.parse<LoginResponse>(response.body).context;
    const token = context?.session_token;
    if (!token || !context?.uid || !Number.isSafeInteger(context.uid)) throw new Error('MangaUpdates 未返回登录会话');
    const profile = await this.request(http.RequestMethod.GET, '/account/profile', undefined, token);
    const displayName = this.parse<Profile>(profile.body).username;
    if (!displayName) throw new Error('MangaUpdates 未返回用户名');
    const session: Session = { token, username: displayName, accountId: String(context.uid) };
    const record: asset.AssetMap = new Map();
    record.set(asset.Tag.ALIAS, ALIAS);
    record.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(JSON.stringify(session)));
    record.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    this.sessionGeneration++;
    await asset.add(record);
    return displayName;
  }

  async logout(): Promise<void> {
    this.sessionGeneration++;
    const record: asset.AssetMap = new Map();
    record.set(asset.Tag.ALIAS, ALIAS);
    try {
      await asset.remove(record);
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new Error('无法删除 MangaUpdates 会话');
    }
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
    await libraryRuntime.waitUntilReady();
    const track = await libraryRuntime.getRepository().getTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
    if (!track) return undefined;
    const session = await this.readSession();
    return !session || track.localAccountId === session.accountId ? track : undefined;
  }

  async bind(mangaId: string, series: MangaUpdatesSeries): Promise<BackupTracking> {
    return this.serialize(mangaId, async () => {
      const session = await this.requireSession();
      await libraryRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const chapters = await repository.listChapters(mangaId);
      const status = chapters.some((chapter: ChapterSummary) => chapter.read) ? 0 : 1;
      let track: BackupTracking = {
        syncId: MANGA_UPDATES_TRACKER_ID, libraryId: '0', mediaIdInt: 0, mediaId: series.id, trackingUrl: series.url,
        title: series.title, lastChapterRead: 0, totalChapters: 0, score: 0, status,
        startedReadingDate: '0', finishedReadingDate: '0', private: false, localAccountId: session.accountId
      };
      const remote = await this.readRemote(track, session, true);
      if (remote) track = remote;
      else {
        const entry: ListItemWrite = { series: { id: this.remoteId(track) }, list_id: status };
        await this.request(http.RequestMethod.POST, '/lists/series', JSON.stringify([entry]), session.token);
        track.lastChapterRead = 1;
      }
      await repository.saveTracking(mangaId, MANGA_UPDATES_TRACKER_ID, track);
      return track;
    });
  }

  async refresh(mangaId: string): Promise<BackupTracking> {
    return this.serialize(mangaId, async () => {
      const session = await this.requireSession();
      const track = await this.requireBinding(mangaId);
      const updated = await this.readRemote(track, session, false);
      if (!updated) throw new Error('MangaUpdates 阅读列表中没有该漫画');
      await libraryRuntime.getRepository().saveTracking(mangaId, MANGA_UPDATES_TRACKER_ID, updated);
      return updated;
    });
  }

  async update(mangaId: string, status: number, chapter: number, score: number): Promise<BackupTracking> {
    return this.serialize(mangaId, async () => {
      const session = await this.requireSession();
      const track = await this.requireBinding(mangaId);
      if (!Number.isInteger(status) || status < 0 || !Number.isFinite(chapter) || chapter < 0 ||
        !Number.isFinite(score) || score < 0 || score > 10) throw new Error('无效的进度记录状态、章节或评分');
      const updateRating = score !== track.score;
      track.status = status;
      track.lastChapterRead = chapter;
      track.score = score;
      await this.writeRemote(track, session, updateRating);
      await libraryRuntime.getRepository().saveTracking(mangaId, MANGA_UPDATES_TRACKER_ID, track);
      return track;
    });
  }

  async unbind(mangaId: string, removeRemote: boolean): Promise<void> {
    return this.serialize(mangaId, async () => {
      if (removeRemote) {
        const session = await this.requireSession();
        const track = await this.requireBinding(mangaId);
        await this.request(http.RequestMethod.POST, '/lists/series/delete',
          JSON.stringify([this.remoteId(track)]), session.token);
      }
      await libraryRuntime.waitUntilReady();
      await libraryRuntime.getRepository().saveTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
    });
  }

  async syncProgress(mangaId: string, chapter: number): Promise<void> {
    if (!Number.isFinite(chapter) || chapter <= 0) return;
    const generation = this.sessionGeneration;
    return this.serialize(mangaId, async () => {
      if (generation !== this.sessionGeneration) return;
      const session = await this.readSession();
      if (!session || generation !== this.sessionGeneration) return;
      await libraryRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const track = await repository.getTracking(mangaId, MANGA_UPDATES_TRACKER_ID);
      if (!track || track.localAccountId !== session.accountId || track.lastChapterRead >= chapter ||
        generation !== this.sessionGeneration) return;
      const remote = await this.readRemote(track, session, false);
      const active = await this.readSession();
      if (!remote || active?.token !== session.token || active?.accountId !== session.accountId ||
        generation !== this.sessionGeneration) return;
      if (remote.lastChapterRead < chapter) {
        remote.lastChapterRead = chapter;
        if (remote.status !== 2) remote.status = 0;
        await this.writeRemote(remote, session, false);
      }
      if (generation === this.sessionGeneration) await repository.saveTracking(mangaId, MANGA_UPDATES_TRACKER_ID, remote);
    });
  }

  private async readSession(): Promise<Session | undefined> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, ALIAS);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const records = await asset.query(query);
      const secret = records[0]?.get(asset.Tag.SECRET);
      if (!(secret instanceof Uint8Array)) return undefined;
      const session = JSON.parse(new util.TextDecoder('utf-8').decodeToString(secret)) as Session;
      return session.token && session.username && session.accountId ? session : undefined;
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) return undefined;
      throw new Error('无法读取 MangaUpdates 会话');
    }
  }

  private async requireSession(): Promise<Session> {
    const session = await this.readSession();
    if (!session) throw new Error('请先登录 MangaUpdates');
    return session;
  }

  private async requireBinding(mangaId: string): Promise<BackupTracking> {
    const track = await this.getBinding(mangaId);
    if (!track) throw new Error('漫画未绑定 MangaUpdates');
    return track;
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

  private async readRemote(track: BackupTracking, session: Session, allowMissing: boolean): Promise<BackupTracking | undefined> {
    const id = this.remoteId(track);
    const response = await this.request(http.RequestMethod.GET, `/lists/series/${id}`, undefined, session.token, allowMissing);
    if (response.code === 404) return undefined;
    const item = this.parse<RemoteListItem>(response.body);
    const rating = await this.request(http.RequestMethod.GET, `/series/${id}/rating`, undefined, session.token, true);
    const score = rating.code === 404 ? 0 : this.parse<RemoteRating>(rating.body).rating ?? 0;
    track.status = item.list_id ?? 0;
    track.lastChapterRead = item.status?.chapter ?? 0;
    track.score = score;
    return track;
  }

  private async writeRemote(track: BackupTracking, session: Session, updateRating: boolean): Promise<void> {
    const id = this.remoteId(track);
    const entry: ListItemWrite = { series: { id }, list_id: track.status,
      status: { chapter: Math.trunc(track.lastChapterRead) } };
    await this.request(http.RequestMethod.POST, '/lists/series/update', JSON.stringify([entry]), session.token);
    if (!updateRating) return;
    const path = `/series/${id}/rating`;
    if (track.score === 0) await this.request(http.RequestMethod.DELETE, path, undefined, session.token, true);
    else {
      const rating: RatingWrite = { rating: track.score };
      await this.request(http.RequestMethod.PUT, path, JSON.stringify(rating), session.token);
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
    allowMissing: boolean = false): Promise<Response> {
    const client = http.createHttp();
    const header: Record<string, string> = { 'Content-Type': 'application/json' };
    if (token) header['Authorization'] = `Bearer ${token}`;
    try {
      const response = await client.request(API + path, {
        method, extraData: body, expectDataType: http.HttpDataType.STRING, connectTimeout: 10000, readTimeout: 10000,
        header
      });
      const code = response.responseCode;
      if ((code < 200 || code >= 300) && !(allowMissing && code === 404)) {
        throw new Error(`MangaUpdates 请求失败（HTTP ${code}）`);
      }
      return { code, body: typeof response.result === 'string' ? response.result : '' };
    } catch (error) {
      const message = (error as Error).message;
      if (message?.startsWith('MangaUpdates 请求失败（HTTP ')) throw new Error(message);
      throw new Error('无法连接 MangaUpdates');
    } finally {
      client.destroy();
    }
  }
}

export const mangaUpdatesRuntime: MangaUpdatesRuntime = new MangaUpdatesRuntime();
