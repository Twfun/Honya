import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, querySelectorAll } from './HtmlDocument';
import { resolveUrl } from './LegadoHttp';
import { collapseWhitespace } from './LegadoRuleSyntax';

const ORIGIN: string = 'https://comicfury.com';
const PROFILE_ADDRESS: RegExp = /^https:\/\/comicfury\.com\/comicprofile\.php\?url=([a-z0-9_-]{1,100})$/i;

function comicSlug(remoteId: string): string {
  const address = resolveUrl(ORIGIN, remoteId);
  const slug: string = PROFILE_ADDRESS.exec(address)?.[1] ?? '';
  if (!slug) throw new Error('Comic Fury 作品地址无效');
  return slug;
}

interface ComicFuryProfile {
  readonly description: string;
  readonly genres: string[];
}

function synopsisText(node: HtmlNode): string {
  if (node.tag === 'script' || node.tag === 'style' || node.classes().includes('description-tags')) return '';
  if (!node.isElement()) return node.text;
  const text = node.children.map(synopsisText).join('');
  return ['br', 'div', 'p', 'li'].includes(node.tag) ? ' ' + text + ' ' : text;
}

export function readComicFuryProfile(document: HtmlDocument, address: string): ComicFuryProfile | undefined {
  if (!PROFILE_ADDRESS.test(address)) return undefined;
  const heading = document.selectAll('.profilecategory > .pchead').find(
    (node: HtmlNode): boolean => collapseWhitespace(node.textContent()).toLowerCase() === 'webcomic description');
  const content = heading?.parent?.children.find((node: HtmlNode): boolean => node.classes().includes('pccontent'));
  if (!content) return { description: '', genres: [] };
  const genres = querySelectorAll(content, '.description-tags .webcomic-profile-tag')
    .map((node: HtmlNode): string => collapseWhitespace(node.textContent()))
    .filter((text: string): boolean => text.length > 0);
  return { description: collapseWhitespace(synopsisText(content)), genres: Array.from(new Set<string>(genres)) };
}

function archiveEntries(document: HtmlDocument, selector: string): HtmlNode[] {
  return document.selectAll(selector).filter((node: HtmlNode): boolean => node.parent?.tag === 'a');
}

export async function readComicFuryChapters(remoteId: string, load: (address: string) => Promise<HtmlDocument>): Promise<SourceChapter[]> {
  const slug: string = comicSlug(remoteId);
  const prefix: string = ORIGIN + '/read/' + slug;
  const archive: string = prefix + '/archive';
  let home: HtmlDocument | undefined;
  try {
    home = await load(archive);
  } catch (error) {
    const message: string = error instanceof Error ? error.message : 'Comic Fury 归档请求失败';
    if (!message.includes('HTTP 404')) throw new Error(message);
  }
  const groups: HtmlNode[] = home ? archiveEntries(home, '.archive-chapter') : [];
  if (groups.length > 160) throw new Error('Comic Fury 归档分组超过支持上限');
  const chapters: SourceChapter[] = [];
  const ids: Set<string> = new Set<string>();
  const seen: Set<string> = new Set<string>();
  if (!home || (groups.length === 0 && archiveEntries(home, '.archive-comic').length === 0)) {
    const customArchive: string = 'https://' + slug + '.webcomic.ws/archive/comics';
    let address: string = customArchive;
    for (let page: number = 1; page <= 30; page++) {
      const custom: HtmlDocument = await load(address);
      for (const node of custom.selectAll('div.archivecomic, div.nl-archivecomic')) {
        const link: HtmlNode | undefined = querySelectorAll(node, 'a[href]')[0];
        const title: string = collapseWhitespace(link?.textContent() ?? '');
        if (!link || !title) continue;
        const chapter: string = validatedComicFuryPage(remoteId, resolveUrl(address, link.attr('href') ?? ''));
        if (ids.has(chapter)) continue;
        ids.add(chapter);
        const date: string = querySelectorAll(node, '.comicposttime, .nl-archivecomicposttime')[0]?.textContent() ?? '';
        const timestamp: number = Date.parse(date.trim().replace(/(\d)(?:st|nd|rd|th)/g, '$1'));
        chapters.push({ remoteId: chapter, name: title, chapterNumber: chapters.length + 1, url: chapter,
          dateUploaded: Number.isFinite(timestamp) ? timestamp : undefined });
      }
      const next: string = custom.selectAll('a.pagelink.currentpage + a.pagelink')[0]?.attr('href') ?? '';
      if (!next) break;
      address = resolveUrl(address, next);
      if (address !== `${customArchive}/page/${page + 1}` || page === 30) {
        throw new Error('Comic Fury 作者布局归档分页无效或超过支持上限');
      }
    }
    if (chapters.length === 0) throw new Error('Comic Fury 作者布局未提供公开归档');
    return chapters.reverse();
  }
  for (let index: number = 0; index < Math.max(1, groups.length); index++) {
    const group: HtmlNode | undefined = groups[index];
    const name: string = collapseWhitespace(group?.textContent() ?? '');
    const start: string = group ? resolveUrl(archive, group.parent?.attr('href') ?? '') : archive;
    if (group && (!start.startsWith(archive + '/chapter/') || !/^\d+$/.test(start.substring(archive.length + 9)))) {
      throw new Error('Comic Fury 归档分组地址无效');
    }
    let address: string = start;
    for (let page: number = 1; page <= 30; page++) {
      if (seen.has(address)) throw new Error('Comic Fury 归档页重复');
      if (seen.size >= 160) throw new Error('Comic Fury 归档页数超过支持上限');
      seen.add(address);
      const document: HtmlDocument = home && address === archive ? home : await load(address);
      const entries: HtmlNode[] = archiveEntries(document, '.archive-comic');
      if (entries.length === 0) throw new Error('Comic Fury 未找到公开归档条目');
      for (const entry of entries) {
        const chapter: string = resolveUrl(address, entry.parent?.attr('href') ?? '');
        const title: string = collapseWhitespace(querySelectorAll(entry, '.archive-comic-title')[0]?.textContent() ?? '');
        if (!chapter.startsWith(prefix + '/comics/') || !/^\d+$/.test(chapter.substring(prefix.length + 8)) || !title) {
          throw new Error('Comic Fury 归档章节归属或标题无效');
        }
        if (ids.has(chapter)) continue;
        ids.add(chapter);
        const date: string = querySelectorAll(entry, '.archive-comic-date')[0]?.textContent() ?? '';
        const timestamp: number = Date.parse(date.trim().replace(/(\d)(?:st|nd|rd|th)/g, '$1'));
        chapters.push({ remoteId: chapter.substring(ORIGIN.length), name: name ? name + ' · ' + title : title,
          chapterNumber: chapters.length + 1, dateUploaded: Number.isFinite(timestamp) ? timestamp : undefined, url: chapter });
      }
      const next: string = document.selectAll('span.vfpagecurrent + a.vfpage')[0]?.attr('href') ?? '';
      if (!next) break;
      const target: string = resolveUrl(address, next);
      if (!target.startsWith(start) || !/^(?:\/(?:page\/)?|\?page=)\d+\/?$/.test(target.substring(start.length)) || page === 30) {
        throw new Error('Comic Fury 归档分页地址无效或超过支持上限');
      }
      address = target;
    }
  }
  return chapters.reverse();
}

export function validatedComicFuryPage(remoteId: string, chapter: string): string {
  const slug: string = comicSlug(remoteId);
  const address: string = resolveUrl(ORIGIN, chapter);
  const prefix: string = ORIGIN + '/read/' + slug + '/comics/';
  const custom: string = 'https://' + slug + '.webcomic.ws/comics/pl/';
  if ((address.startsWith(prefix) && /^\d+$/.test(address.substring(prefix.length))) ||
    (address.startsWith(custom) && /^\d+\/$/.test(address.substring(custom.length)))) return address;
  throw new Error('Comic Fury 阅读章节不属于此作品');
}

export function readComicFuryPages(document: HtmlDocument, address: string): string[] {
  const id: string = address.split('/').pop() ?? '';
  const selector: string = address.startsWith(ORIGIN + '/') ? `#comic-${id}[data-comicid="${id}"] .is--image-segment img` : 'img#comicimage';
  const images: HtmlNode[] = document.selectAll(selector);
  if (images.length === 0) throw new Error('Comic Fury 未提供当前章节的公开图片');
  const urls: string[] = [];
  for (const image of images) {
    const url: string = resolveUrl(address, image.attr('src') ?? '');
    if (!/^https:\/\/img\.comicfury\.com\/comics\/[a-z0-9_./-]+\.(?:jpe?g|png|webp|gif)$/i.test(url) ||
      url.split('/').some((part: string): boolean => part === '.' || part === '..')) throw new Error('Comic Fury 公开图片地址无效');
    urls.push(url);
  }
  return urls;
}
