import util from '@ohos.util';
import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument } from './HtmlDocument';
import { resolveUrl } from './LegadoHttp';
import { evaluateText } from './LegadoRuleSyntax';

export const TOONLOOK_ORIGIN: string = 'https://toonlook.com';
export const TOONLOOK_STRIP_MARKER: string = '#toonlook-strip-v1';
export const TOONLOOK_STRIP_HEIGHT: number = 500;
export const TOONLOOK_STRIP_SALT: string = 'toonlook-mangora-scramble-v1';
const SERIES: RegExp = /^https:\/\/toonlook\.com\/manhwa\/[a-z0-9][a-z0-9-]{0,170}\/$/;
const CHAPTER: RegExp = /^(https:\/\/toonlook\.com\/manhwa\/[a-z0-9][a-z0-9-]{0,170}\/)(\d{1,12})-[a-z0-9][a-z0-9.-]{0,110}\/$/;
const BASE: RegExp = /^https:\/\/img\.toonlook\.com\/images\/([a-z]{2,3})\/(\d{1,12})\/([a-z0-9.-]{1,30})$/;
const MEDIA: RegExp = /^https:\/\/img\.toonlook\.com\/images\/([a-z]{2,3}\/\d{1,12}\/[a-z0-9.-]{1,30}\/[a-z0-9_-]+\.(?:jpe?g|png|avif|webp))$/i;

interface ToonLookScramble {
  enabled: boolean;
  stripHeight: number;
  salt: string;
}

interface ToonLookViewer {
  mangaUrl: string;
  mangaId: string;
  lang: string;
  isLoggedIn: string | boolean;
  base: string;
  data: string;
  imageScramble?: ToonLookScramble;
}

interface ToonLookPage {
  src: string;
  w: number;
  h: number;
}

export function readToonLookChapters(document: HtmlDocument, seriesUrl: string, language?: string): SourceChapter[] {
  if (!SERIES.test(seriesUrl)) throw new Error('ToonLook 官方作品地址无效');
  const chapters: SourceChapter[] = [];
  const seen: Set<string> = new Set<string>();
  const vars: Map<string, string> = new Map<string, string>();
  for (const node of document.selectAll('a.chapter-item[data-id][data-langs]')) {
    const address: string = resolveUrl(seriesUrl, node.attr('href') ?? '');
    if (CHAPTER.exec(address)?.[1] !== seriesUrl) continue;
    for (const lang of (node.attr('data-langs') ?? '').trim().split(/\s+/)) {
      if (!/^[a-z]{2,3}$/.test(lang) || (language !== undefined && lang !== language)) continue;
      const remoteId: string = address + '?lang=' + lang;
      if (seen.has(remoteId)) continue;
      const name: string = node.attr('data-title-' + lang) ?? evaluateText([node], '@css:.chapter-item__name@text', vars);
      if (!name) continue;
      seen.add(remoteId);
      chapters.push({ remoteId, name, chapterNumber: Number(/chapter-(\d+(?:\.\d+)?)\/$/.exec(address)?.[1] ?? -1),
        url: remoteId, scanlator: lang });
    }
  }
  return chapters;
}

export function readToonLookPages(document: HtmlDocument, seriesUrl: string, chapterUrl: string, language?: string): PageDescriptor[] {
  const paths: string[] = chapterUrl.split('?lang=');
  const chapter: RegExpExecArray | null = CHAPTER.exec(paths[0]);
  if (paths.length !== 2 || !chapter || chapter[1] !== seriesUrl || !/^[a-z]{2,3}$/.test(paths[1]) ||
    (language !== undefined && paths[1] !== language)) {
    throw new Error('ToonLook 官方章节归属无效');
  }
  let raw: string = '';
  for (const node of document.selectAll('script')) {
    raw = /\bchapterData\s*=\s*(\{[^\r\n]+\})\s*;/.exec(node.textContent())?.[1] ?? '';
    if (raw) break;
  }
  if (!raw) throw new Error('ToonLook 未返回访客章节数据');
  const data: ToonLookViewer = JSON.parse(raw) as ToonLookViewer;
  const base: RegExpExecArray | null = BASE.exec(data?.base ?? '');
  if (!base || data.mangaUrl !== seriesUrl || data.mangaId !== base[2] || data.mangaId !== chapter[2] || base[1] !== paths[1] || data.lang !== paths[1] ||
    (data.isLoggedIn !== '' && data.isLoggedIn !== false) || typeof data.data !== 'string' || data.data.length > 500000 ||
    !/^[A-Za-z0-9+/]+={0,2}$/.test(data.data)) throw new Error('ToonLook 游客页图清单无效');
  const scramble: ToonLookScramble | undefined = data.imageScramble;
  if (scramble?.enabled && (scramble.stripHeight !== TOONLOOK_STRIP_HEIGHT || scramble.salt !== TOONLOOK_STRIP_SALT)) {
    throw new Error('ToonLook 访客图片重排参数不受支持');
  }
  const encoded: Uint8Array = new util.Base64Helper().decodeSync(data.data);
  const pages: ToonLookPage[] = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(encoded)) as ToonLookPage[];
  if (!Array.isArray(pages) || pages.length === 0 || pages.length > 2000) throw new Error('ToonLook 公开页数无效');
  const seen: Set<string> = new Set<string>();
  return pages.map((page: ToonLookPage, index: number): PageDescriptor => {
    const media: string = data.base + '/' + page.src;
    if (!MEDIA.test(media) || !Number.isSafeInteger(page.w) || !Number.isSafeInteger(page.h) ||
      page.w < 1 || page.h < 1 || page.w * page.h > 8388608 || seen.has(media)) throw new Error('ToonLook 访客图片无效');
    seen.add(media);
    return { index, url: media + (scramble?.enabled ? TOONLOOK_STRIP_MARKER : ''), headers: { 'Referer': TOONLOOK_ORIGIN + '/' } };
  });
}

export function toonLookSeed(media: string): string {
  const path: string = MEDIA.exec(media)?.[1] ?? '';
  if (!path) throw new Error('ToonLook 图片重排来源无效');
  return TOONLOOK_STRIP_SALT + '|' + TOONLOOK_STRIP_HEIGHT + '|' + path.toLowerCase();
}
