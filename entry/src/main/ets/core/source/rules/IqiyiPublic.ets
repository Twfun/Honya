import { mihonMd5Hex } from '../MihonSourceIdentity';
import { SourceChapter } from '../SourceAdapterContracts';
import { LegadoRequestSpec } from './LegadoHttp';

const ORIGIN = 'https://comic.iqiyi.com';
const WEB_ORIGIN = 'https://bud.m.iqiyi.com';
// This client identifier is in the official guest H5 vendor bundle.
const H5_CLIENT = '3sj8xof48xjf4tk9f4tk9ypgk9ypg5up';
const DETAIL = /^\/views\/1\.0\/comicDetail\?comicId=([1-9]\d{0,15})$/;
const READ = /^\/read\/pcw\/1\.0\/read\?episodeId=([1-9]\d{0,15})$/;
const SEARCH = /^\/views\/1\.0\/search\?key=[^&#]*&page_num=1$/;
const RANK = '/views/1.0/classify/popularity_list?type=1&pageSize=100&pageNo=1';

interface IqiyiEpisode {
  readonly comicId: number;
  readonly episodeId: number;
  readonly episodeOrder: number;
  readonly episodeTitle: string;
  readonly onlineStatus: number;
  readonly firstOnlineTime: number;
}

interface IqiyiTitle {
  readonly comicId: number;
  readonly episodeCount: number;
  readonly episodes?: IqiyiEpisode[];
}

interface IqiyiDetails {
  readonly code: string;
  readonly data?: IqiyiTitle;
}

interface IqiyiPage {
  readonly imageUrl: string;
  readonly pageOrder: number;
}

interface IqiyiPages {
  readonly authPass: number;
  readonly pageCount: number;
  readonly episodeOrder: number;
  readonly content?: IqiyiPage[];
}

interface IqiyiPageReply {
  readonly code: string;
  readonly data?: IqiyiPages;
}

export function newIqiyiGuestId(): string {
  let id = '';
  for (let i = 0; i < 32; i++) id += Math.floor(Math.random() * 16).toString(16);
  return id;
}

export function signIqiyiGuest(spec: LegadoRequestSpec, guestId: string): LegadoRequestSpec {
  const endpoint = spec.url.startsWith(ORIGIN + '/') ? spec.url.substring(ORIGIN.length) : '';
  if (spec.method !== 'GET' || (!DETAIL.test(endpoint) && !READ.test(endpoint) && !SEARCH.test(endpoint) && endpoint !== RANK)) {
    throw new Error('爱奇艺叭嗒官方游客接口无效');
  }
  const split = endpoint.indexOf('?');
  const path = endpoint.substring(0, split);
  const query = endpoint.substring(split + 1) + `&qiyiId=${guestId}&timeStamp=${Date.now()}&srcPlatform=15&appVer=3.0.0&agentVersion=h5&agentType=115`;
  const headers: Record<string, string> = {};
  headers['md5'] = mihonMd5Hex(path + query + H5_CLIENT);
  headers['Referer'] = WEB_ORIGIN + '/';
  headers['Origin'] = WEB_ORIGIN;
  headers['Accept'] = 'application/json';
  headers['Accept-Encoding'] = 'identity';
  headers['X-Requested-With'] = 'XMLHttpRequest';
  return new LegadoRequestSpec(`${ORIGIN}${path}?${query}`, 'GET', headers, '');
}

export function readIqiyiChapters(body: string, address: string): SourceChapter[] {
  const match = address.startsWith(ORIGIN + '/') ? DETAIL.exec(address.substring(ORIGIN.length)) : null;
  const reply = JSON.parse(body) as IqiyiDetails;
  const data = reply.data;
  if (!match || !data || (reply.code !== 'A00000' && reply.code !== 'A00001') || data.comicId !== Number(match[1]) ||
    !Array.isArray(data.episodes) || data.episodes.length !== data.episodeCount || data.episodes.length > 8000) {
    throw new Error('爱奇艺叭嗒官方作品章目无效');
  }
  const result: SourceChapter[] = [];
  const ids = new Set<number>();
  for (const episode of data.episodes) {
    if (!episode || episode.comicId !== data.comicId || !Number.isSafeInteger(episode.episodeId) || episode.episodeId < 1 ||
      !Number.isSafeInteger(episode.episodeOrder) || episode.episodeOrder < 1 || ids.has(episode.episodeId)) {
      throw new Error('爱奇艺叭嗒作品与章节标识不一致');
    }
    ids.add(episode.episodeId);
    if (episode.onlineStatus !== 1 || typeof episode.episodeTitle !== 'string') continue;
    result.push({
      remoteId: `/read/pcw/1.0/read?episodeId=${episode.episodeId}`,
      name: `${episode.episodeOrder} ${episode.episodeTitle.trim()}`,
      chapterNumber: episode.episodeOrder,
      url: `${WEB_ORIGIN}/detail/${data.comicId}`,
      dateUploaded: Number.isSafeInteger(episode.firstOnlineTime) && episode.firstOnlineTime > 0 ? episode.firstOnlineTime : undefined
    });
  }
  return result.reverse();
}

export function readIqiyiPages(body: string, episodeOrder: number): string[] {
  const reply = JSON.parse(body) as IqiyiPageReply;
  const data = reply.data;
  if (!data || reply.code !== 'A00000' || data.authPass !== 1) {
    throw new Error('爱奇艺叭嗒本章需授权或游客不可阅读');
  }
  if (!Array.isArray(data.content) || data.episodeOrder !== episodeOrder || data.content.length !== data.pageCount ||
    data.content.length === 0 || data.content.length > 2000) {
    throw new Error('爱奇艺叭嗒本章归属或公开页数无效');
  }
  const urls: string[] = [];
  for (const page of data.content) {
    if (!page || page.pageOrder !== urls.length + 1 || typeof page.imageUrl !== 'string' ||
      !/^https?:\/\/(?:manhua|pic\d+)\.iqiyipic\.com\/image\/[A-Za-z0-9_./-]+\.(?:jpe?g|png|webp|gif)$/i.test(page.imageUrl) ||
      page.imageUrl.split('/').some((part: string): boolean => part === '.' || part === '..')) {
      throw new Error('爱奇艺叭嗒公开页图顺序或来源无效');
    }
    urls.push(page.imageUrl.replace(/^http:/, 'https:'));
  }
  return urls;
}
