import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';

export const TERRA_HISTORICUS_ORIGIN: string = 'https://comic.hypergryph.com';
export const TERRA_HISTORICUS_PAGE: string = 'terra-historicus-public://';
const COMIC: RegExp = /^\/api\/comic\/(\d{4})$/;
const EPISODE: RegExp = /^\/api\/comic\/(\d{4})\/episode\/(\d{4})$/;
const PAGE: RegExp = /^terra-historicus-public:\/\/(\d{4})\/(\d{4})\/([1-9]\d{0,2})$/;
const MEDIA: RegExp = /^https:\/\/res01\.hycdn\.cn\/[0-9a-f]{32}\/[0-9a-f]{8}\/comic\/pic\/\d{8}\/[0-9a-f]{32}\.(?:jpe?g|png|webp)$/i;

interface TerraEpisode {
  cid: string;
  title: string;
  type: number;
  shortTitle?: string;
  displayTime?: number;
  pageInfos?: Object[];
}

interface TerraComic {
  cid?: string;
  episodes?: TerraEpisode[];
}

interface TerraPage {
  pageNum: number;
  url: string;
}

interface TerraResponse<T> {
  code?: number;
  data?: T;
}

export function terraComicPath(remoteId: string): string {
  const path = remoteId.startsWith(TERRA_HISTORICUS_ORIGIN + '/') ? remoteId.substring(TERRA_HISTORICUS_ORIGIN.length) : remoteId;
  if (!COMIC.test(path)) throw new Error('泰拉记事社官方作品地址无效');
  return path;
}

export function terraEpisodePath(remoteId: string, chapterId: string): string {
  const work = terraComicPath(remoteId);
  const path = chapterId.startsWith(TERRA_HISTORICUS_ORIGIN + '/') ? chapterId.substring(TERRA_HISTORICUS_ORIGIN.length) : chapterId;
  const episode = EPISODE.exec(path);
  if (!episode || COMIC.exec(work)?.[1] !== episode[1]) throw new Error('泰拉记事社章节地址无效');
  return path;
}

export function readTerraChapters(remoteId: string, response: Object | undefined): SourceChapter[] {
  const path = terraComicPath(remoteId);
  const cid: string = COMIC.exec(path)?.[1] ?? '';
  const result: TerraResponse<TerraComic> | undefined = response as TerraResponse<TerraComic> | undefined;
  const episodes: TerraEpisode[] | undefined = result?.data?.episodes;
  if (!cid || result?.code !== 0 || result.data?.cid !== cid || !Array.isArray(episodes)) {
    throw new Error('泰拉记事社官方目录无效');
  }
  return episodes.filter((item: TerraEpisode): boolean => /^\d{4}$/.test(item.cid) && !!item.title)
    .map((item: TerraEpisode, index: number): SourceChapter => {
      const address: string = path + '/episode/' + item.cid;
      const kind: string = ['', '', '番外', '贺图', '公告'][item.type] ?? '';
      const prefix: string = kind || item.shortTitle || '';
      return { remoteId: address, name: prefix ? prefix + ' ' + item.title : item.title,
        chapterNumber: episodes.length - index, url: TERRA_HISTORICUS_ORIGIN + address,
        dateUploaded: item.displayTime && Number.isFinite(item.displayTime) && item.displayTime > 0
          ? item.displayTime * 1000 : undefined };
    });
}

export function readTerraPages(remoteId: string, chapterId: string, response: Object | undefined): PageDescriptor[] {
  const episode: RegExpExecArray | null = EPISODE.exec(terraEpisodePath(remoteId, chapterId));
  const result: TerraResponse<TerraEpisode> | undefined = response as TerraResponse<TerraEpisode> | undefined;
  const pages: Object[] | undefined = result?.data?.pageInfos;
  if (!episode || result?.code !== 0 ||
    !Array.isArray(pages) || pages.length < 1 || pages.length > 999) {
    throw new Error('泰拉记事社未返回所选章节的公开页图');
  }
  return pages.map((_info: Object, index: number): PageDescriptor => ({
    index, url: `${TERRA_HISTORICUS_PAGE}${episode[1]}/${episode[2]}/${index + 1}`
  }));
}

export async function resolveTerraPage(descriptor: string, cancellation: RequestCancellation): Promise<string> {
  const match: RegExpExecArray | null = PAGE.exec(descriptor);
  if (!match) throw new Error('泰拉记事社图片地址无效');
  cancellation.throwIfCancelled();
  const address: string = TERRA_HISTORICUS_ORIGIN + `/api/comic/${match[1]}/episode/${match[2]}/page?pageNum=${match[3]}`;
  const headers: Record<string, string> = {
    'Accept': 'application/json', 'Referer': TERRA_HISTORICUS_ORIGIN + '/', 'Cache-Control': 'no-cache'
  };
  const response = await fetchText(new LegadoRequestSpec(address, 'GET', headers, ''), undefined,
    (origin: string): boolean => origin === TERRA_HISTORICUS_ORIGIN, undefined, undefined, cancellation);
  cancellation.throwIfCancelled();
  const result: TerraResponse<TerraPage> = JSON.parse(response.body) as TerraResponse<TerraPage>;
  const url: string = result?.data?.url ?? '';
  if (response.url !== address || result?.code !== 0 || result.data?.pageNum !== Number(match[3]) || !MEDIA.test(url)) {
    throw new Error('泰拉记事社页码或图片来源无效');
  }
  return url;
}
