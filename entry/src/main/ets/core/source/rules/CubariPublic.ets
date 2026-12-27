import { SourceChapter, SourceMangaDetails } from '../SourceAdapterContracts';
import { parseHttpUrl } from './LegadoHttp';

export const CUBARI_ORIGIN: string = 'https://cubari.moe';
const MAX_CHAPTERS: number = 3000;
const MAX_IMAGES: number = 2000;
const PROVIDER: string = '(gist|imgur|imgchest)';
const CUBARI_SERIES: RegExp = new RegExp('^/read/' + PROVIDER + '/([A-Za-z0-9_-]{1,512})/?$');
const PROXY_CHAPTER: RegExp = /^\/(?:read|proxy)\/api\/(imgur|imgchest)\/chapter\/([A-Za-z0-9_-]{1,96})\/?$/;
const MEDIA_HOSTS: string[] = ['i.imgur.com', 'cdn.imgchest.com', 'files.catbox.moe'];

interface CubariPage {
  src?: string;
}

interface CubariChapter {
  title?: string;
  volume?: string | number;
  groups?: Record<string, Object | string>;
  release_date?: Record<string, string | number>;
}

interface CubariSeries {
  slug?: string;
  title?: string;
  series_name?: string;
  cover?: string;
  coverUrl?: string;
  author?: string;
  artist?: string;
  description?: string;
  groups?: Record<string, string>;
  chapters?: Record<string, CubariChapter>;
}

export function cubariSeriesPath(query: string): string {
  const input: string = query.trim();
  const legacy: RegExpExecArray | null = new RegExp('^cubari:' + PROVIDER + '/([A-Za-z0-9_-]{1,512})/?$').exec(input);
  if (legacy) return '/read/' + legacy[1] + '/' + legacy[2];
  const reader: RegExpExecArray | null = new RegExp('^https://cubari\\.moe/read/' + PROVIDER +
    '/([A-Za-z0-9_-]{1,512})(?:/[0-9.]+(?:/[0-9]+)?)?/?(?:#.*)?$').exec(input);
  if (reader) return '/read/' + reader[1] + '/' + reader[2];
  const imgur: RegExpExecArray | null = /^https:\/\/(?:www\.)?imgur\.com\/(?:a|gallery)\/(?:[a-zA-Z0-9_-]{1,180}-)?([A-Za-z0-9]{1,96})\/?(?:[?#][^\s]*)?$/.exec(input);
  if (imgur) return '/read/imgur/' + imgur[1];
  const chest: RegExpExecArray | null = /^https:\/\/imgchest\.com\/p\/([A-Za-z0-9]{1,96})\/?$/.exec(input);
  if (chest) return '/read/imgchest/' + chest[1];
  return '';
}

async function loadSeries(remoteId: string, load: (address: string) => Promise<Object | undefined>): Promise<CubariSeries> {
  const match: RegExpExecArray | null = CUBARI_SERIES.exec(remoteId);
  if (!match) throw new Error('Cubari 作品链接无效');
  const series: CubariSeries = await load(CUBARI_ORIGIN + '/read/api/' + match[1] + '/series/' + match[2] + '/') as CubariSeries;
  if (!series || series.slug !== match[2] || !series.chapters || Array.isArray(series.chapters) ||
    typeof series.chapters !== 'object' || Object.keys(series.chapters).length > MAX_CHAPTERS) {
    throw new Error('Cubari 官方作品数据无效或目录超限');
  }
  return series;
}

function isCubariMedia(raw: string): boolean {
  try {
    const address = parseHttpUrl(raw);
    return address.protocol === 'https:' && !address.port && MEDIA_HOSTS.includes(address.hostname) &&
      /\.(?:jpe?g|png|gif|webp|avif)$/i.test(address.pathname);
  } catch (_) {
    return false;
  }
}

export async function readCubariDetails(remoteId: string, sourceId: string,
  load: (address: string) => Promise<Object | undefined>): Promise<SourceMangaDetails> {
  const series: CubariSeries = await loadSeries(remoteId, load);
  const title: string = series.title?.trim() || series.series_name?.trim() || 'Cubari · ' + remoteId.split('/')[3];
  const cover: string = series.coverUrl ?? series.cover ?? '';
  const description: string = series.description ?? '';
  return {
    sourceId, remoteId, title, author: series.author || undefined,
    description: description.split('Tags: ')[0].trim(),
    genres: description.split('Tags: ')[1]?.split(',').map((value: string): string => value.trim()).filter((value: string): boolean => value.length > 0),
    coverUri: isCubariMedia(cover) ? cover : undefined, detailUrl: CUBARI_ORIGIN + remoteId + '/'
  };
}

export async function readCubariChapters(remoteId: string,
  load: (address: string) => Promise<Object | undefined>): Promise<SourceChapter[]> {
  const series: CubariSeries = await loadSeries(remoteId, load);
  const chapters: Record<string, CubariChapter> = series.chapters as Record<string, CubariChapter>;
  const output: SourceChapter[] = [];
  for (const key of Object.keys(chapters)) {
    const chapter: CubariChapter = chapters[key];
    const title: string = chapter.title ?? '';
    const volume: string = chapter.volume === undefined || chapter.volume === null ? '' : String(chapter.volume);
    const number: number = Number(key);
    const groups: Record<string, Object | string> | undefined = chapter.groups;
    if (!groups || Array.isArray(groups) || !/^[a-zA-Z0-9._-]{1,80}$/.test(key)) throw new Error('Cubari 章节数据无效');
    for (const groupId of Object.keys(groups)) {
      if (output.length >= MAX_CHAPTERS) throw new Error('Cubari 章节版本超限');
      if (!/^[a-zA-Z0-9._-]{1,80}$/.test(groupId)) throw new Error('Cubari 章节版本标识无效');
      const date: number = Number(chapter.release_date?.[groupId]) * 1000;
      const prefix: string = volume && volume !== 'Uncategorized' && volume !== 'null' ? 'Vol.' + volume + ' ' : '';
      output.push({
        remoteId: remoteId + '#' + key + '/' + groupId, chapterNumber: Number.isFinite(number) ? number : -1,
        name: prefix + 'Ch.' + key + (title ? ' - ' + title : ''), scanlator: series.groups?.[groupId] || undefined,
        dateUploaded: Number.isFinite(date) && date > 0 ? date : undefined
      });
    }
  }
  return output.sort((a: SourceChapter, b: SourceChapter): number => b.chapterNumber - a.chapterNumber);
}

export async function readCubariPages(remoteId: string, chapterId: string,
  load: (address: string) => Promise<Object | undefined>): Promise<string[]> {
  const prefix: string = remoteId + '#';
  const chapter: RegExpExecArray | null = chapterId.startsWith(prefix)
    ? /^([a-zA-Z0-9._-]{1,80})\/([a-zA-Z0-9._-]{1,80})$/.exec(chapterId.substring(prefix.length)) : null;
  if (!chapter) throw new Error('Cubari 章节不属于所选作品');
  const series: CubariSeries = await loadSeries(remoteId, load);
  const groups: Record<string, Object | string> | undefined = series.chapters?.[chapter[1]]?.groups;
  if (!groups || !Object.keys(groups).includes(chapter[2])) throw new Error('Cubari 章节版本不存在');
  let pages: Object | string | undefined = groups[chapter[2]];
  if (typeof pages === 'string') {
    const proxy: RegExpExecArray | null = PROXY_CHAPTER.exec(pages);
    if (!proxy) throw new Error('Cubari 章节使用尚未支持的图片代理');
    pages = await load(CUBARI_ORIGIN + '/read/api/' + proxy[1] + '/chapter/' + proxy[2] + '/');
  }
  if (!Array.isArray(pages) || pages.length === 0 || pages.length > MAX_IMAGES) throw new Error('Cubari 正文图片为空或超限');
  return (pages as (string | CubariPage)[]).map((page: string | CubariPage): string => {
    const url: string = typeof page === 'string' ? page : page?.src ?? '';
    if (!isCubariMedia(url)) throw new Error('Cubari 章节使用尚未支持的图片地址');
    return url;
  });
}
