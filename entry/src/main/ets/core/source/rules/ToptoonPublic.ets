import { SourceChapter, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, querySelectorAll } from './HtmlDocument';
import { fetchText, LegadoRequestSpec, resolveUrl } from './LegadoHttp';
import { collapseWhitespace } from './LegadoRuleSyntax';

export const TOPTOON_ORIGIN = 'https://www.toptoon.net';
const INDEX_ORIGIN = 'https://d1dkh1tjti8mih.cloudfront.net';
const COVER_ORIGIN = 'https://tw-contents-image.toptoon.net';
const WORK = /^\/comic\/epList\/([A-Za-z0-9_]{1,60})$/;
const EPISODE = /^\/comic\/epView\/([A-Za-z0-9_]{1,60})\/([1-9]\d{0,10})$/;
const INDEX = /\/\/d1dkh1tjti8mih\.cloudfront\.net\/www_v1\/jsonComic\/tw\/(comicTotal|top100)\/[a-f0-9]{64}\.json(?:\?v=\d+)?/g;
const CDN_PAGE = /^https:\/\/tw-contents-image\.toptoon\.net\/www_v1\/imgComic\/ep_content\/(\d+)_(\d+)_[a-z0-9._-]+\.(?:jpe?g|webp|png)\?key=[a-f0-9]{32}&time=\d{10}$/i;

interface ToptoonMeta {
  readonly title: string;
  readonly adult: number;
  readonly author?: ToptoonAuthor;
}

interface ToptoonAuthor {
  readonly authorString?: string;
}

interface ToptoonThumbnail {
  readonly standard?: string | string[];
}

interface ToptoonUpdate {
  readonly pubDate?: string;
}

interface ToptoonEntry {
  readonly id: string;
  readonly idx: number;
  readonly meta: ToptoonMeta;
  readonly thumbnail?: ToptoonThumbnail;
  readonly lastUpdated?: ToptoonUpdate;
}

interface ToptoonRanking {
  readonly non_adult?: ToptoonEntry[];
}

class ToptoonCatalog {
  readonly items: ToptoonEntry[];
  readonly fetchedAt: number;

  constructor(items: ToptoonEntry[]) {
    this.items = items;
    this.fetchedAt = Date.now();
  }
}

const cache = new Map<string, ToptoonCatalog>();

async function loadToptoonCatalog(ranking: boolean): Promise<ToptoonEntry[]> {
  const key = ranking ? 'top100' : 'comicTotal';
  const known = cache.get(key);
  if (known && Date.now() - known.fetchedAt < 300000) return known.items;
  const entryUrl = TOPTOON_ORIGIN + (ranking ? '/ranking' : '/search');
  const shell = await fetchText(new LegadoRequestSpec(entryUrl, 'GET', {}, ''), undefined,
    (origin: string): boolean => origin === TOPTOON_ORIGIN);
  if (shell.url !== entryUrl) throw new Error('TOPTOON 頂通全年齡目錄地址重定向無效');
  const html = shell.body.replace(/\\\//g, '/');
  INDEX.lastIndex = 0;
  let match = INDEX.exec(html);
  while (match && match[1] !== key) match = INDEX.exec(html);
  if (!match) throw new Error('TOPTOON 頂通公開目錄資源無效');
  const address = 'https:' + match[0];
  const headers: Record<string, string> = { 'Referer': entryUrl, 'Accept': 'application/json' };
  const reply = await fetchText(new LegadoRequestSpec(address, 'GET', headers, ''), undefined,
    (origin: string): boolean => origin === INDEX_ORIGIN);
  if (reply.url !== address) throw new Error('TOPTOON 頂通公開目錄重定向無效');
  const records = ranking ? (JSON.parse(reply.body) as ToptoonRanking).non_adult :
    Object.values(JSON.parse(reply.body) as Record<string, ToptoonEntry>);
  if (!records || !Array.isArray(records) || records.length > 5000) throw new Error('TOPTOON 頂通公開目錄格式無效');
  const items = records.filter((entry: ToptoonEntry): boolean => entry?.meta?.adult === 0 &&
    typeof entry.meta.title === 'string' && Number.isSafeInteger(entry.idx) && entry.idx > 0 &&
    /^[A-Za-z0-9_]{1,60}$/.test(entry.id));
  cache.set(key, new ToptoonCatalog(items));
  return items;
}

export async function readToptoonListing(sourceId: string, ranking: boolean, query?: string): Promise<SourceMangaPage> {
  const items = await loadToptoonCatalog(ranking);
  const filter = query?.replace(/\s+/g, '').toLowerCase() ?? '';
  const selected = ranking ? items : items.filter((entry: ToptoonEntry): boolean => !filter ||
    (entry.meta.title + ' ' + (entry.meta.author?.authorString ?? '')).replace(/\s+/g, '').toLowerCase().includes(filter));
  if (!ranking) selected.sort((a: ToptoonEntry, b: ToptoonEntry): number =>
    (b.lastUpdated?.pubDate ?? '').localeCompare(a.lastUpdated?.pubDate ?? ''));
  return { items: selected.map((entry: ToptoonEntry): SourceMangaResult => {
    const remoteId = '/comic/epList/' + entry.id;
    const normal = entry.thumbnail?.standard;
    const cover = Array.isArray(normal) ? normal[0] : normal;
    return { sourceId, remoteId, title: entry.meta.title, author: entry.meta.author?.authorString,
      detailUrl: TOPTOON_ORIGIN + remoteId,
      coverUri: cover && /^\/www_v1\/imgComic\/[A-Za-z0-9_./-]+\.(?:jpe?g|webp|png)$/i.test(cover) ? COVER_ORIGIN + cover : undefined };
  }), hasNextPage: false };
}

export async function assertToptoonPublicWork(remoteId: string): Promise<number> {
  const work = WORK.exec(remoteId);
  if (!work) throw new Error('TOPTOON 頂通作品地址無效');
  const entry = (await loadToptoonCatalog(false)).find((item: ToptoonEntry): boolean => item.id === work[1]);
  if (!entry) throw new Error('TOPTOON 頂通作品未列入官方全年齡目錄');
  return entry.idx;
}

function isGuestCandidate(item: HtmlNode): boolean {
  return querySelectorAll(item, 'button.free, button.freeNonPay').length > 0 &&
    querySelectorAll(item, 'button.coin, button.gift, button.waitFree').length === 0;
}

export function readToptoonChapters(document: HtmlDocument, remoteId: string, guestChapter?: string): SourceChapter[] {
  const work = WORK.exec(remoteId);
  if (!work) throw new Error('TOPTOON 頂通作品地址無效');
  const chapters: SourceChapter[] = [];
  const seen = new Set<string>();
  for (const node of document.selectAll('section.episode_area ul.list_area li.episodeBox')) {
    const href = querySelectorAll(node, 'a[href]')[0]?.attr('href') ?? '';
    const chapter = EPISODE.exec(href);
    if (!chapter || chapter[1] !== work[1] || chapter[2] !== node.attr('data-episode_idx') || seen.has(href)) continue;
    const open = isGuestCandidate(node);
    if (guestChapter !== undefined && (href !== guestChapter || !open)) continue;
    const title = collapseWhitespace(querySelectorAll(node, '.title')[0]?.textContent() ?? '');
    const subtitle = collapseWhitespace(querySelectorAll(node, '.subTitle')[0]?.textContent() ?? '');
    if (!title) continue;
    seen.add(href);
    const label = subtitle ? `${title} ${subtitle}` : title;
    const order = Number(node.attr('data-order'));
    const date = Date.parse(querySelectorAll(node, '.pubDate')[0]?.textContent().trim() ?? '');
    chapters.push({ remoteId: href, url: TOPTOON_ORIGIN + href, name: open ? label : label + '（需解鎖）',
      chapterNumber: Number.isSafeInteger(order) && order >= 0 ? order : chapters.length,
      dateUploaded: Number.isFinite(date) ? date : undefined });
  }
  return chapters.reverse();
}

export function readToptoonPages(document: HtmlDocument, address: string, workIndex: number): string[] {
  const chapter = address.startsWith(TOPTOON_ORIGIN + '/') ? EPISODE.exec(address.substring(TOPTOON_ORIGIN.length)) : null;
  if (!chapter) throw new Error('TOPTOON 頂通章節需登入或未公開');
  const nodes = document.selectAll('article.epContent section.imgWrap div.cImg img');
  if (nodes.length === 0 || nodes.length > 1000) throw new Error('TOPTOON 頂通章節未提供公開頁圖');
  const pages: string[] = [];
  for (const item of nodes) {
    const url = resolveUrl(address, item.attr('data-src') ?? '');
    const match = CDN_PAGE.exec(url);
    if (!match || Number(match[1]) !== workIndex || match[2] !== chapter[2] || url.includes('..')) {
      throw new Error('TOPTOON 頂通頁圖歸屬或來源無效');
    }
    pages.push(url);
  }
  return pages;
}
