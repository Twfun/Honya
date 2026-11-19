import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';
import { fetchText, LegadoRequestSpec, resolveUrl } from './LegadoHttp';
import { evaluateText, collapseWhitespace } from './LegadoRuleSyntax';

export const AHRI_ORIGIN: string = 'https://ahri-gallery.com';
const ARTICLE: RegExp = /^(?:https:\/\/ahri-gallery\.com)?\/?index\.php\?route=comic\/article&comic_id=([1-9]\d{0,9})&c_id=([a-f0-9]{32})$/;
const READER: RegExp = /^https:\/\/ahri-gallery\.com\/index\.php\?route=comic\/reader&gk_id=([A-Za-z0-9%+\/=]{20,512})&c_id=([a-f0-9]{32})$/;
const SERVER: RegExp = /^\/\/a\d{1,2}-\d{1,2}\.imghentai\d{4}-\d{2}-\d{2}\.top\/image\/$/;
const FOLDER: RegExp = /^thumbnail\/\d{1,10}\/([1-9]\d{0,9})\/$/;
const COVER: RegExp = /^https:\/\/c\d{1,2}\.imkhan\d{4}-\d{2}-\d{2}\.top\/image\/cover\/h\d+\/[a-f0-9]{2}\/[a-f0-9]{2}\/([1-9]\d{0,9})\.(?:jpg|jpeg|webp|avif)$/;
const MAX_PAGES: number = 2000;

interface AhriName {
  name: string;
}

interface AhriTag extends AhriName {
  type: string;
}

interface AhriArticle {
  comic_id: string;
  c_id: string;
  title: string;
  title_jp?: string;
  post_date?: string;
  imgs: Object[];
  tags?: AhriTag[];
  category?: AhriName[];
  language?: AhriName[];
  is_dmca?: string;
  is_lolicon?: string;
  is_shotacon?: string;
  is_deleted?: string;
}

interface AhriPage {
  sort: string;
  extension: string;
}

export function ahriArticleAddress(remoteId: string): string {
  const match: RegExpExecArray | null = ARTICLE.exec(remoteId);
  if (!match) throw new Error('Ahri Gallery 公开图集地址无效');
  return AHRI_ORIGIN + '/index.php?route=comic/article&comic_id=' + match[1] + '&c_id=' + match[2];
}

export function readAhriDetails(document: HtmlDocument, address: string, remoteId: string, sourceId: string): SourceMangaDetails {
  const data: AhriArticle = readArticle(document, address);
  const cover: string = readCover(document, address);
  const artist: string = tagNames(data, 'artist');
  const group: string = tagNames(data, 'group');
  const title: string = readTitle(document, data);
  const languages: string = (data.language ?? []).map((item: AhriName): string => item.name).join(', ');
  const genres: string[] = (data.category ?? []).map((item: AhriName): string => item.name);
  for (const tag of data.tags ?? []) {
    if (['female', 'male', 'mixed', 'other'].includes(tag.type) && tag.name && !genres.includes(tag.name)) genres.push(tag.name);
  }
  return {
    remoteId, sourceId, title, author: group || artist || undefined, artist: artist || undefined,
    coverUri: cover || undefined, detailUrl: address,
    status: 'completed', genres,
    description: languages ? `${languages} · ${data.imgs.length} pages` : `${data.imgs.length} pages`
  };
}

export function readAhriChapters(document: HtmlDocument, address: string, remoteId: string): SourceChapter[] {
  const data: AhriArticle = readArticle(document, address);
  const date: number = data.post_date ? Date.parse(data.post_date.replace(' ', 'T') + 'Z') : NaN;
  return [{
    remoteId, name: readTitle(document, data), chapterNumber: 1, url: address,
    dateUploaded: Number.isFinite(date) ? date : undefined
  }];
}

export async function readAhriPages(document: HtmlDocument, address: string, chapterId: string): Promise<PageDescriptor[]> {
  const data: AhriArticle = readArticle(document, address);
  const chapter: RegExpExecArray | null = ARTICLE.exec(chapterId);
  if (!chapter || chapter[1] !== data.comic_id || chapter[2] !== data.c_id) throw new Error('Ahri Gallery 公开章节归属无效');
  const urls: string[] = document.selectAll('a[href*="route=comic/reader"]').map((node: HtmlNode): string =>
    resolveUrl(address, node.attr('href') ?? ''));
  const reader: string = urls[0] ?? '';
  const match: RegExpExecArray | null = READER.exec(reader);
  if (!match || match[2] !== data.c_id) throw new Error('Ahri Gallery 访客阅读链接无效');
  const reply = await fetchText(new LegadoRequestSpec(reader, 'GET', { 'Referer': address }, ''), undefined,
    (origin: string): boolean => origin === AHRI_ORIGIN);
  if (reply.url !== reader) throw new Error('Ahri Gallery 访客阅读重定向无效');
  const parsed: HtmlDocument = parseHtml(reply.body);
  const script: string = findScript(parsed, 'Image_List = ');
  const identifier: number = scriptValue(script, 'postID') as number;
  const selected: number = scriptValue(script, 'var image_server_id') as number;
  const servers: Record<string, string[]> = scriptValue(script, 'var IMAGE_SERVER') as Record<string, string[]>;
  const folder: string = scriptValue(script, 'var IMAGE_FOLDER') as string;
  const items: AhriPage[] = scriptValue(script, 'Image_List') as AhriPage[];
  const choices: string[] = servers?.[String(selected)];
  const mediaFolder: RegExpExecArray | null = FOLDER.exec(folder);
  const cover: RegExpExecArray | null = COVER.exec(readCover(document, address));
  if (String(identifier) !== data.comic_id || !mediaFolder || !cover || cover[1] !== mediaFolder[1] ||
    !Array.isArray(choices) || choices.length === 0 || choices.length > 30 || choices.some((server: string): boolean => typeof server !== 'string' || !SERVER.test(server)) ||
    !Array.isArray(items) || items.length !== data.imgs.length) throw new Error('Ahri Gallery 公开媒体清单无效');
  const seen: Set<string> = new Set<string>();
  return items.map((page: AhriPage, index: number): PageDescriptor => {
    if (!page || !/^[1-9]\d{0,5}$/.test(page.sort) || seen.has(page.sort) ||
      typeof page.extension !== 'string' || !/^[a-z0-9]{1,6}$/i.test(page.extension)) throw new Error('Ahri Gallery 公开页序无效');
    seen.add(page.sort);
    const extension: string = page.extension.toLowerCase();
    const format: string = ['gif', 'webp', 'avif'].includes(extension) ? extension : 'jpg';
    return {
      index, url: 'https:' + choices[index % choices.length] + folder + page.sort + '.' + format,
      headers: { 'Referer': AHRI_ORIGIN + '/' }
    };
  });
}

function readArticle(document: HtmlDocument, address: string): AhriArticle {
  const match: RegExpExecArray | null = ARTICLE.exec(address);
  const data: AhriArticle = scriptValue(findScript(document, 'var comic_data = '), 'var comic_data') as AhriArticle;
  if (!match || !data || data.comic_id !== match[1] || data.c_id !== match[2] || !data.title ||
    data.is_dmca !== '0' || data.is_lolicon !== '0' || data.is_shotacon !== '0' || data.is_deleted !== '0' ||
    !Array.isArray(data.imgs) || data.imgs.length === 0 || data.imgs.length > MAX_PAGES) {
    throw new Error('Ahri Gallery 作品无法确认可公开读取');
  }
  return data;
}

function readCover(document: HtmlDocument, address: string): string {
  const source: string = document.selectAll('.gallery_card img')[0]?.attr('src') ?? '';
  const cover: string = resolveUrl(address, source);
  return COVER.test(cover) ? cover : '';
}

function readTitle(document: HtmlDocument, data: AhriArticle): string {
  const fromPage: string = evaluateText([document.root], '@css:.gallery_card .gallery_title@text', new Map<string, string>());
  return collapseWhitespace(fromPage || data.title_jp || data.title);
}

function tagNames(data: AhriArticle, type: string): string {
  return Array.from(new Set((data.tags ?? []).filter((tag: AhriTag): boolean => tag.type === type && !!tag.name)
    .map((tag: AhriTag): string => tag.name))).join(', ');
}

function findScript(document: HtmlDocument, marker: string): string {
  for (const node of document.selectAll('script')) {
    const script: string = node.textContent();
    if (script.includes(marker)) return script;
  }
  throw new Error('Ahri Gallery 未找到公开阅读数据');
}

function scriptValue(script: string, key: string): Object {
  const prefix: string = key + ' = ';
  for (const line of script.split('\n')) {
    const clean: string = line.trim();
    if (clean.startsWith(prefix) && clean.endsWith(';')) return JSON.parse(clean.substring(prefix.length, clean.length - 1)) as Object;
  }
  throw new Error('Ahri Gallery 缺少公开阅读字段');
}
