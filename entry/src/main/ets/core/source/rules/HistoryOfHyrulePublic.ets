import { SourceChapter, SourceMangaDetails, SourceMangaResult } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, querySelectorAll } from './HtmlDocument';
import { originOf, resolveUrl } from './LegadoHttp';
import { collapseWhitespace } from './LegadoRuleSyntax';

export const HYRULE_ORIGIN: string = 'https://historyofhyrule.com';
const PUBLICATION: RegExp = /^\/publications\/([a-z0-9_-]+)(?:\/(?:[a-z0-9_.-]+\.html)?)?$/i;
const NUMBERED_IMAGE: RegExp = /^(\d{1,6})([a-z]?)\.(jpe?g|png|gif)$/i;

export function isHyruleIndex(path: string): boolean {
  return /^\/publications\/(?:manga|doujinshi|comics|4koma|book|zines|guide|misc)_index\.php$/.test(path);
}

function publicationPath(base: string, link: string): string {
  const address: string = resolveUrl(base, link).replace(/^https?:\/\/(?:www\.)?historyofhyrule\.com\//, HYRULE_ORIGIN + '/');
  if (originOf(address) !== HYRULE_ORIGIN) return '';
  const match: RegExpExecArray | null = PUBLICATION.exec(address.substring(HYRULE_ORIGIN.length));
  return match ? `/publications/${match[1]}/` : '';
}

function nextElement(node: HtmlNode): HtmlNode | undefined {
  const siblings: HtmlNode[] = node.parent?.children ?? [];
  return siblings.slice(siblings.indexOf(node) + 1).find((candidate: HtmlNode): boolean => candidate.isElement());
}

export function readHyruleCatalog(document: HtmlDocument, address: string, sourceId: string): SourceMangaResult[] {
  const unavailable: Set<HtmlNode> = new Set<HtmlNode>();
  for (const marker of document.selectAll('p > a[name=unobtained]')) {
    if (!marker.parent) continue;
    const boundary: HtmlNode | undefined = nextElement(marker.parent);
    if (boundary?.tag === 'table') unavailable.add(boundary);
  }
  const works: Map<string, SourceMangaResult> = new Map<string, SourceMangaResult>();
  for (const cover of document.selectAll('a[href] img[src*=thumb]')) {
    let ancestor: HtmlNode | undefined = cover.parent;
    let remoteId: string = '';
    let row: HtmlNode | undefined;
    let excluded: boolean = false;
    while (ancestor) {
      if (unavailable.has(ancestor)) excluded = true;
      if (!remoteId && ancestor.tag === 'a') remoteId = publicationPath(address, ancestor.attr('href') ?? '');
      if (!row && ancestor.tag === 'tr') row = ancestor;
      ancestor = ancestor.parent;
    }
    if (excluded || !row || !remoteId || works.has(remoteId)) continue;
    const title: string = collapseWhitespace(nextElement(row)?.textContent() ?? '');
    if (!title) continue;
    const coverUri: string = resolveUrl(address, cover.attr('src') ?? '').replace(/^http:\/\/historyofhyrule\.com\//, HYRULE_ORIGIN + '/');
    works.set(remoteId, { remoteId, sourceId, title, coverUri: originOf(coverUri) === HYRULE_ORIGIN ? coverUri : undefined,
      detailUrl: HYRULE_ORIGIN + remoteId + 'index.html' });
  }
  return Array.from(works.values());
}

export function hyrulePublicationUrl(remoteId: string): string {
  if (!/^\/publications\/[a-z0-9_-]+\/$/i.test(remoteId)) throw new Error('History of Hyrule 出版物地址无效');
  return HYRULE_ORIGIN + remoteId + 'index.html';
}

export function readHyruleDetails(document: HtmlDocument, remoteId: string, sourceId: string): SourceMangaDetails {
  const fields: Map<string, string> = new Map<string, string>();
  for (const section of ['#info p', '#contrib p']) {
    for (const paragraph of document.selectAll(section)) {
      let label: string = '';
      let value: string = '';
      for (const node of paragraph.children) {
        if (node.tag === 'strong') {
          if (label && value.trim()) fields.set(label, collapseWhitespace(value));
          label = collapseWhitespace(node.textContent()).replace(/:$/, '');
          value = '';
        } else {
          value += node.textContent();
        }
      }
      if (label && value.trim()) fields.set(label, collapseWhitespace(value));
    }
  }
  const title: string = fields.get('Title') ?? '';
  if (!title) throw new Error('History of Hyrule 出版物缺少公开详情');
  const description: string[] = [];
  let author: string | undefined;
  fields.forEach((value: string, label: string): void => {
    if (label === 'Title') return;
    if (!author && /^(?:Artist or Circle|Artist|Author|Circle)\b/.test(label)) author = value;
    else description.push(`${label}：${value}`);
  });
  const detailUrl: string = hyrulePublicationUrl(remoteId);
  const cover: string = document.selectAll('img[src^="pages/"]')[0]?.attr('src') ?? '';
  return { remoteId, sourceId, title, author, description: description.join('\n'),
    coverUri: cover ? resolveUrl(detailUrl, cover) : undefined, detailUrl, status: 'completed' };
}

export function readHyruleChapters(document: HtmlDocument, remoteId: string): SourceChapter[] {
  const address: string = hyrulePublicationUrl(remoteId);
  const version: HtmlNode | undefined = document.selectAll('#info p strong').find((node: HtmlNode): boolean =>
    /\bversion\b/i.test(node.textContent()));
  const title: string = collapseWhitespace(version?.textContent() ?? '').replace(/^(?:The|An)\s+|[!.]+$/g, '');
  const chapters: SourceChapter[] = hasHyruleReader(document, remoteId) ?
    [{ remoteId, name: title || '出版物', chapterNumber: 1, url: address }] : [];
  const seen: Set<string> = new Set<string>([remoteId]);
  for (const link of document.selectAll('a[href]')) {
    if (querySelectorAll(link, 'img[src*="/extras/flags/"]').length === 0) continue;
    const path: string = publicationPath(address, link.attr('href') ?? '');
    const language: RegExpExecArray | null = /(?:in|for the) ([A-Z][a-z]+)/.exec(link.parent?.textContent() ?? link.textContent());
    if (!path || !language || seen.has(path)) continue;
    seen.add(path);
    chapters.push({ remoteId: path, name: `${language[1]} Language Version`, chapterNumber: chapters.length + 1,
      url: hyrulePublicationUrl(path) });
  }
  return chapters;
}

export function hasHyruleReader(document: HtmlDocument, remoteId: string): boolean {
  const address = hyrulePublicationUrl(remoteId);
  const base = HYRULE_ORIGIN + remoteId;
  for (const link of document.selectAll('a[href]')) {
    const resolved = resolveUrl(address, link.attr('href') ?? '');
    if (!resolved.startsWith(base)) continue;
    const path = resolved.substring(base.length);
    if (path === 'pages/pages.zip' ||
      (/^\d{1,6}[a-z]?\.html$/i.test(path) && querySelectorAll(link, 'img[alt=Next]').length > 0)) return true;
  }
  return false;
}

interface HyrulePageFile {
  filename: string;
  number: number;
  suffix: string;
  png: boolean;
}

export function readHyrulePages(document: HtmlDocument, address: string): string[] {
  const prefix: RegExpExecArray | null = /^https:\/\/historyofhyrule\.com(\/publications\/[a-z0-9_-]+\/pages)\/$/i.exec(address);
  if (!prefix || collapseWhitespace(document.selectAll('h1')[0]?.textContent() ?? '') !== 'Index of ' + prefix[1]) {
    throw new Error('History of Hyrule 图片目录与出版物不匹配');
  }
  const files: string[] = document.selectAll('a[href]').map((link: HtmlNode): string => link.attr('href') ?? '');
  const numbered: HyrulePageFile[] = [];
  for (const filename of files) {
    const match: RegExpExecArray | null = NUMBERED_IMAGE.exec(filename);
    if (match) numbered.push({ filename, number: Number(match[1]), suffix: match[2].toLowerCase(), png: match[3].toLowerCase() === 'png' });
  }
  if (numbered.length === 0) throw new Error('History of Hyrule 未提供公开正文图片');
  numbered.sort((a: HyrulePageFile, b: HyrulePageFile): number =>
    a.number - b.number || a.suffix.localeCompare(b.suffix) || Number(a.png) - Number(b.png));
  const pages: string[] = [];
  const cover: string | undefined = files.find((name: string): boolean => /^cover\.(?:jpe?g|png|gif)$/i.test(name));
  const back: string | undefined = files.find((name: string): boolean => /^back\.(?:jpe?g|png|gif)$/i.test(name));
  if (cover) pages.push(address + cover);
  let previous: string = '';
  for (const file of numbered) {
    const key: string = `${file.number}:${file.suffix}`;
    if (key !== previous) pages.push(address + file.filename);
    previous = key;
  }
  if (back) pages.push(address + back);
  return pages;
}
