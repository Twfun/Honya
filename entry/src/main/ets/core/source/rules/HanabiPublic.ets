import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';

export const HANABI_ORIGIN = 'https://web.hanabimanga.com';
export const HANABI_MEDIA_ORIGIN = 'https://cdn.hanabimanga.top';
export const HANABI_PAGE = 'hanabi-public:';
const API_ORIGIN = 'https://uhkvqrxmcapgtpspglrp.moedot.net';
const WEB_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVoa3ZxcnhtY2FwZ3Rwc3BnbHJwIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjM5NjgzMjksImV4cCI6MjA3OTU0NDMyOX0.uuHr888lp14ObW5eWowJrHPJGgQf3sF2l7NPmFN84g4';
const WORK = /^\/zh-CN\/comic\/([1-9]\d{0,8})$/;
const CHAPTER = /^\/zh-CN\/comic\/([1-9]\d{0,8})\/((?:chapter|volume)-\d{1,5}(?:[.-]\d{1,4})?)$/;
const PAGE = /^hanabi-public:([1-9]\d{0,8}):((?:chapter|volume)-\d{1,5}(?:[.-]\d{1,4})?):(\d{1,4})$/;
const CDN = /^https:\/\/cdn\.hanabimanga\.top\/web-res\/([a-z0-9_%-]+)\/([a-z0-9_.%-]+)\/(\d{3,4})\.webp\?t=(\d{10})&sign=[a-f0-9]{32}$/i;
const SEARCH_PAGE_SIZE = 24;
const QUOTA_MESSAGE = '花火漫画今日游客阅读额度已用完';

interface HanabiSearchItem {
  readonly total_count: number;
}

interface HanabiChapter {
  readonly comicId: number;
  readonly chapterId: number;
  readonly chapterSlug: string;
  readonly totalPages: number;
}

interface HanabiManifestPage {
  readonly index: number;
  readonly page: string;
  readonly url: string;
}

interface HanabiScramble {
  readonly ticket: string;
  readonly nonce: string;
  readonly cols: number;
  readonly rows: number;
}

interface HanabiMetadata {
  readonly expiresIn: number;
  readonly scrambleInfo: HanabiScramble;
}

interface HanabiManifest {
  readonly chapter: HanabiChapter;
  readonly pages: HanabiManifestPage[];
  readonly metadata: HanabiMetadata;
}

class CachedManifest {
  readonly manifest: HanabiManifest;
  readonly expiresAt: number;

  constructor(manifest: HanabiManifest, expiresAt: number) {
    this.manifest = manifest;
    this.expiresAt = expiresAt;
  }
}

export interface HanabiPublicImage {
  readonly url: string;
  readonly ticket: string;
  readonly nonce: string;
}

const manifests = new Map<string, CachedManifest>();
const pending = new Map<string, Promise<CachedManifest>>();
let quotaUntil = 0;

export async function searchHanabi(query: string, page: number): Promise<string> {
  if (!query || query.length > 150 || !Number.isSafeInteger(page) || page < 1) throw new Error('花火漫画检索条件无效');
  const url = API_ORIGIN + '/rest/v1/rpc/search_comics_pgroonga';
  const headers: Record<string, string> = { 'Content-Type': 'application/json', 'Accept': 'application/json',
    'Origin': HANABI_ORIGIN, 'Referer': HANABI_ORIGIN + '/', 'apikey': WEB_ANON_KEY, 'Authorization': 'Bearer ' + WEB_ANON_KEY };
  const body = JSON.stringify({ search_term: query, page_number: page, items_per_page: SEARCH_PAGE_SIZE });
  const result = await fetchText(new LegadoRequestSpec(url, 'POST', headers, body), undefined,
    (origin: string): boolean => origin === API_ORIGIN);
  if (result.url !== url || !Array.isArray(JSON.parse(result.body))) throw new Error('花火漫画官方检索无效');
  return result.body;
}

export function hanabiSearchHasMore(body: string, page: number): boolean {
  const data = JSON.parse(body) as HanabiSearchItem[];
  const total = data[0]?.total_count ?? 0;
  return Number.isSafeInteger(total) && total > page * SEARCH_PAGE_SIZE;
}

interface HanabiDirectoryEntry {
  readonly id: number;
  readonly idx: number;
  readonly title: string;
  readonly updated_at: string;
}

export function readHanabiChapters(html: string, remoteId: string): SourceChapter[] {
  const work = WORK.exec(remoteId);
  if (!work || html.length > 2000000) throw new Error('花火漫画作品地址无效');
  const chunks = /self\.__next_f\.push\(\[1,("(?:\\.|[^"\\])*")\]\)/g;
  let part = chunks.exec(html);
  let flight = '';
  while (part) {
    flight += JSON.parse(part[1]) as string;
    part = chunks.exec(html);
  }
  const marker = `"comicId":${work[1]},"chapters":`;
  const start = flight.indexOf(marker);
  if (start < 0 || flight.charAt(start + marker.length) !== '[') throw new Error('花火漫画官方目录无效');
  const arrayStart = start + marker.length;
  let quoted = false;
  let end = arrayStart + 1;
  for (; end < flight.length; end++) {
    const char = flight.charAt(end);
    if (quoted && char === '\\') end++;
    else if (char === '"') quoted = !quoted;
    else if (!quoted && char === ']') break;
    else if (!quoted && char === '[') throw new Error('花火漫画官方目录层级无效');
  }
  const records = JSON.parse(flight.substring(arrayStart, end + 1)) as HanabiDirectoryEntry[];
  if (!Array.isArray(records) || records.length > 10000) throw new Error('花火漫画官方目录无效');
  const chapters: SourceChapter[] = [];
  const visited = new Set<number>();
  for (const entry of records) {
    if (!entry || !Number.isSafeInteger(entry.id) || entry.id < 1 || !Number.isSafeInteger(entry.idx) ||
      entry.idx < 0 || entry.idx > 99999 || !entry.title || visited.has(entry.idx)) throw new Error('花火漫画目录章节无效');
    visited.add(entry.idx);
    const path = `${remoteId}/chapter-${entry.idx}`;
    const updated = Date.parse(entry.updated_at);
    chapters.push({ remoteId: path, name: entry.title, chapterNumber: entry.idx, url: HANABI_ORIGIN + path,
      dateUploaded: Number.isFinite(updated) ? updated : undefined });
  }
  return chapters.reverse();
}

export async function readHanabiPages(remoteId: string, chapterId: string): Promise<PageDescriptor[]> {
  const work = WORK.exec(remoteId);
  const chapter = CHAPTER.exec(chapterId);
  if (!work || !chapter || work[1] !== chapter[1]) throw new Error('花火漫画章节归属无效');
  const record = await hanabiManifest(work[1], chapter[2]);
  return record.manifest.pages.map((source: HanabiManifestPage): PageDescriptor => ({
    index: source.index, url: `${HANABI_PAGE}${work[1]}:${chapter[2]}:${source.index}`
  }));
}

export async function resolveHanabiPage(address: string, cancellation?: RequestCancellation): Promise<HanabiPublicImage> {
  cancellation?.throwIfCancelled();
  const page = PAGE.exec(address);
  if (!page) throw new Error('花火漫画公开图片标识无效');
  const record = await hanabiManifest(page[1], page[2]);
  cancellation?.throwIfCancelled();
  const data = record.manifest.pages[Number(page[3])];
  if (!data) throw new Error('花火漫画公开页码无效');
  const scramble = record.manifest.metadata.scrambleInfo;
  return { url: data.url, ticket: scramble.ticket, nonce: scramble.nonce };
}

async function hanabiManifest(id: string, slug: string): Promise<CachedManifest> {
  const key = `${id}/${slug}`;
  const current = manifests.get(key);
  if (current && current.expiresAt > Date.now()) return current;
  if (Date.now() < quotaUntil) throw new Error(QUOTA_MESSAGE);
  const active = pending.get(key);
  if (active) return active;
  const request = loadHanabiManifest(id, slug);
  pending.set(key, request);
  try {
    const next = await request;
    if (manifests.size >= 32) manifests.delete(manifests.keys().next().value as string);
    manifests.set(key, next);
    return next;
  } finally {
    pending.delete(key);
  }
}

async function loadHanabiManifest(id: string, slug: string): Promise<CachedManifest> {
  const address = `${HANABI_ORIGIN}/api/reader/comic/${id}/${slug}`;
  const referrer = `${HANABI_ORIGIN}/zh-CN/comic/${id}/${slug}`;
  const headers: Record<string, string> = { 'Accept': 'application/json', 'Referer': referrer };
  let body: string;
  try {
    const response = await fetchText(new LegadoRequestSpec(address, 'GET', headers, ''), undefined,
      (origin: string): boolean => origin === HANABI_ORIGIN);
    if (response.url !== address) throw new Error('花火漫画游客阅读地址重定向无效');
    body = response.body;
  } catch (error) {
    if (error instanceof Error && error.message.includes('HTTP 429')) {
      quotaUntil = Date.now() + 86400000;
      throw new Error(QUOTA_MESSAGE);
    }
    throw error instanceof Error ? error : new Error('花火漫画游客阅读请求失败');
  }
  const data = JSON.parse(body) as HanabiManifest;
  const meta = data.metadata;
  const scramble = meta?.scrambleInfo;
  if (!data.chapter || data.chapter.comicId !== Number(id) || data.chapter.chapterSlug !== slug ||
    !Number.isSafeInteger(data.chapter.chapterId) || data.chapter.chapterId < 1 || !Array.isArray(data.pages) ||
    data.pages.length < 1 || data.pages.length > 1500 || data.pages.length !== data.chapter.totalPages ||
    !scramble || scramble.cols !== 4 || scramble.rows !== 4 ||
    !/^[A-Za-z0-9+/]{43}=$/.test(scramble.ticket) || !/^[A-Za-z0-9+/]{16}$/.test(scramble.nonce) ||
    !Number.isSafeInteger(meta.expiresIn) || meta.expiresIn < 1 || meta.expiresIn > 86400) {
    throw new Error('花火漫画游客页图清单无效');
  }
  const now = Date.now();
  let expiresAt = now + meta.expiresIn * 1000;
  for (let index = 0; index < data.pages.length; index++) {
    const page = data.pages[index];
    const label = (index + 1).toString().padStart(3, '0');
    const url = page && typeof page.url === 'string' ? CDN.exec(page.url) : null;
    const issued = Number(url?.[4] ?? 0) * 1000;
    if (!url || page.index !== index || page.page !== label || url[3] !== label ||
      /%(?:2e|2f|5c)/i.test(url[1] + url[2]) || url[2] === '.' || url[2] === '..' ||
      issued > now + 120000 || issued + meta.expiresIn * 1000 <= now + 1000) {
      throw new Error('花火漫画游客页图顺序、有效期或官方来源无效');
    }
    expiresAt = Math.min(expiresAt, issued + meta.expiresIn * 1000);
  }
  return new CachedManifest(data, expiresAt - 1000);
}
