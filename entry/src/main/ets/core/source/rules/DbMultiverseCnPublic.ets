import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml, querySelectorAll } from './HtmlDocument';
import { fetchText, LegadoRequestSpec, RequestCancellation, resolveUrl } from './LegadoHttp';
import { collapseWhitespace } from './LegadoRuleSyntax';

export const DBM_CN_ORIGIN = 'https://www.dragonball-multiverse.com';
export const DBM_CN_PAGE = 'dbm-cn-public:';
const WORK = /^\/cn\/chapters\.html\?comic=(page|dbm-colors|hearts|chibi-son-bra|strip)$/;
const CHAPTER = /^\/cn\/chapters\.html\?comic=(page|dbm-colors|hearts|chibi-son-bra|strip)&chapter=([1-9]\d{0,3})$/;
const PAGE = /^\/cn\/(page|dbm-colors|hearts|chibi-son-bra|strip)-(\d{1,5})\.html$/;
const MEDIA = /^\/image\.php\?idp=(\d{7,8})&lg=(?:cn|ono)&ext=(?:jpe?g|png|avif|webp)&pw=[a-f0-9]{32}$/i;

const PAGE_OFFSETS: Record<string, number> = {
  'page': 1000000,
  'dbm-colors': 6000000,
  'hearts': 18000000,
  'chibi-son-bra': 5000000,
  'strip': 2000000
};

function publicPath(address: string): string {
  return address.startsWith(DBM_CN_ORIGIN + '/') ? address.substring(DBM_CN_ORIGIN.length) : address;
}

export function dbmWorkUrl(remoteId: string): string {
  const path = publicPath(remoteId);
  if (!WORK.test(path)) throw new Error('DB Multiverse 官方中文作品地址无效');
  return DBM_CN_ORIGIN + path;
}

export function dbmChapterUrl(remoteId: string, chapterRemoteId: string): string {
  const work = WORK.exec(publicPath(remoteId));
  const path = publicPath(chapterRemoteId);
  const chapter = CHAPTER.exec(path);
  if (!work || !chapter || work[1] !== chapter[1]) throw new Error('DB Multiverse 中文章目归属无效');
  return DBM_CN_ORIGIN + path;
}

export function readDbmCnDetails(document: HtmlDocument, remoteId: string, sourceId: string): SourceMangaDetails {
  const detailUrl = dbmWorkUrl(remoteId);
  const catalogUrl = DBM_CN_ORIGIN + '/cn/read.html';
  for (const card of document.selectAll('#dbm-reads .dbm-read')) {
    const link = querySelectorAll(card, 'a.illustration')[0];
    if (!link || resolveUrl(catalogUrl, link.attr('href') ?? '') !== detailUrl) continue;
    const title = collapseWhitespace(querySelectorAll(card, 'h3')[0]?.textContent() ?? '');
    const cover = querySelectorAll(link, 'img')[0]?.attr('src') ?? '';
    if (!title) break;
    return { remoteId, sourceId, title, coverUri: cover ? resolveUrl(catalogUrl, cover) : undefined,
      description: collapseWhitespace(card.children.find((node: HtmlNode): boolean => node.tag === 'div')?.textContent() ?? ''),
      detailUrl };
  }
  throw new Error('DB Multiverse 未找到官方中文作品');
}

export function readDbmCnChapters(document: HtmlDocument, remoteId: string): SourceChapter[] {
  const path = publicPath(remoteId);
  const work = WORK.exec(path);
  if (!work) throw new Error('DB Multiverse 官方中文作品地址无效');
  const chapters: SourceChapter[] = [];
  const seen = new Set<string>();
  for (const card of document.selectAll('.cadrelect.chapter')) {
    const href = querySelectorAll(card, 'a[href]')[0]?.attr('href') ?? '';
    const address = publicPath(resolveUrl(DBM_CN_ORIGIN + path, href));
    const entry = CHAPTER.exec(address);
    const title = collapseWhitespace(querySelectorAll(card, 'h4')[0]?.textContent() ?? '');
    if (!entry || entry[1] !== work[1] || !title || seen.has(address)) continue;
    seen.add(address);
    chapters.push({ remoteId: address, name: title, chapterNumber: Number(entry[2]), url: DBM_CN_ORIGIN + address });
  }
  if (chapters.length === 0) throw new Error('DB Multiverse 官方中文作品无章目');
  return chapters.reverse();
}

export function readDbmCnPages(document: HtmlDocument, remoteId: string, chapterRemoteId: string): PageDescriptor[] {
  const address = dbmChapterUrl(remoteId, chapterRemoteId);
  const work = WORK.exec(publicPath(remoteId))?.[1];
  const pages: PageDescriptor[] = [];
  const seen = new Set<string>();
  for (const link of document.selectAll('.pageslist a[href]')) {
    const path = publicPath(resolveUrl(address, link.attr('href') ?? ''));
    const page = PAGE.exec(path);
    if (!page || page[1] !== work || seen.has(path)) continue;
    seen.add(path);
    pages.push({ index: pages.length, url: DBM_CN_PAGE + path });
  }
  if (pages.length === 0 || pages.length > 1000) throw new Error('DB Multiverse 官方中文目录未提供此章页码');
  return pages;
}

export async function resolveDbmCnImage(address: string, cancellation?: RequestCancellation): Promise<string> {
  cancellation?.throwIfCancelled();
  const path = address.startsWith(DBM_CN_PAGE) ? address.substring(DBM_CN_PAGE.length) : '';
  const page = PAGE.exec(path);
  if (!page) throw new Error('DB Multiverse 官方中文页地址无效');
  const view = DBM_CN_ORIGIN + path;
  const reply = await fetchText(new LegadoRequestSpec(view, 'GET', {}, ''), undefined,
    (origin: string): boolean => origin === DBM_CN_ORIGIN, undefined, undefined, cancellation);
  cancellation?.throwIfCancelled();
  if (reply.url !== view) throw new Error('DB Multiverse 官方中文页重定向无效');
  const document = parseHtml(reply.body);
  const wrapper = document.selectAll('#balloonsimg')[0];
  if (!wrapper) throw new Error('DB Multiverse 官网未提供该页图片');
  if (querySelectorAll(wrapper, '.balloon').length > 0) throw new Error('DB Multiverse 官网此页仅提供动态对白，暂不支持');
  const image = querySelectorAll(wrapper, 'img')[0]?.attr('src') ??
    /(?:^|;)\s*background-image:url\(([^)]+)\)/.exec(wrapper.attr('style') ?? '')?.[1] ?? '';
  if (!image) throw new Error('DB Multiverse 官网未提供该页图片');
  const imageUrl = resolveUrl(view, image);
  const media = MEDIA.exec(publicPath(imageUrl));
  const expected = PAGE_OFFSETS[page[1]] + Number(page[2]);
  if (!media || Number(media[1]) !== expected) throw new Error('DB Multiverse 官方中文图片来源或页码无效');
  return imageUrl;
}
