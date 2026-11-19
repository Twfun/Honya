import { mihonMd5Hex } from '../MihonSourceIdentity';
import { SourceChapter } from '../SourceAdapterContracts';
import { LegadoRequestSpec } from './LegadoHttp';

export const MANGATOON_ORIGIN = 'https://sg.mangatoon.mobi';
export const MANGATOON_WEB_ORIGIN = 'https://h5.mangatoon.mobi';
const H5_CLIENT = '66c10a61bd916c23f3b33810d3785d17';
const DETAIL = /^\/api\/content\/detail\?id=([1-9]\d{0,11})$/;
const EPISODES = /^\/api\/content\/episodes\?id=([1-9]\d{0,11})$/;
const PICTURES = /^\/api\/cartoons\/pictures\?id=([1-9]\d{0,11})$/;
const DISCOVERY = /^\/api\/content\/list\?type=1&order=(?:hot|new)&page=[1-9]\d{0,3}$/;
const SEARCH = /^\/api\/content\/(?:search|list)\?word=[^&#=]{1,1024}$/;
const IMAGE = /^https?:\/\/(?:cn|sg|us|id)[-.][ec][-.]pic\.(?:mangatoon\.mobi|itoon\.org)\/(?:[a-z0-9_-]+\/)*[a-z0-9_-]+\.(?:jpe?g|png|webp)$/i;

interface MangaToonTitle {
  readonly id: number;
  readonly title: string;
  readonly type: number;
  readonly status?: number;
  readonly is_deleted: boolean;
  readonly is_blocked?: boolean;
  readonly is_mature?: boolean;
  readonly is_end?: boolean;
  image_url?: string;
  publicationStatus?: string;
}

interface MangaToonEpisode {
  readonly id: number;
  readonly title: string;
  readonly weight: number;
  readonly open_at: number;
  readonly is_mature: number;
  readonly is_fee: boolean;
}

interface MangaToonPicture {
  readonly url: string;
}

interface MangaToonReply<T> {
  readonly status: string;
  readonly timestamp: number;
  readonly type?: number;
  readonly content_id?: number;
  readonly episode_id?: number;
  readonly is_fee?: boolean;
  readonly error_code?: number;
  data?: T;
}

export function mangaToonWebTitleUrl(address: string): string {
  const work = DETAIL.exec(address.substring(MANGATOON_ORIGIN.length));
  return work ? `${MANGATOON_WEB_ORIGIN}/contents/detail/${work[1]}?_language=cn` : address;
}

export function signMangaToonGuest(spec: LegadoRequestSpec): LegadoRequestSpec {
  const endpoint = spec.url.startsWith(MANGATOON_ORIGIN + '/') ? spec.url.substring(MANGATOON_ORIGIN.length) : '';
  const reader = PICTURES.test(endpoint);
  if (spec.method !== 'GET' || (!DETAIL.test(endpoint) && !EPISODES.test(endpoint) &&
    !reader && !DISCOVERY.test(endpoint) && !SEARCH.test(endpoint))) {
    throw new Error('漫画堂官方中文游客接口无效');
  }
  const split = endpoint.indexOf('?');
  const path = SEARCH.test(endpoint) ? '/api/content/search' : endpoint.substring(0, split);
  const params = [`_=${Math.floor(Date.now() / 1000)}`, '_language=cn', '_platform=web', '_preference=girl',
    '_v=3.07.00', '_webp=false'];
  for (const item of endpoint.substring(split + 1).split('&')) {
    const separator = item.indexOf('=');
    const name = item.substring(0, separator);
    const value = item.substring(separator + 1);
    params.push(name + '=' + encodeURIComponent(decodeURIComponent(value.replace(/\+/g, '%20'))));
  }
  if (reader) params.push('close_wait_free_tooltip=true');
  const query = params.sort().join('&');
  const signature = mihonMd5Hex(path + query + H5_CLIENT);
  const headers: Record<string, string> = {};
  headers['Referer'] = MANGATOON_WEB_ORIGIN + '/';
  headers['Origin'] = MANGATOON_WEB_ORIGIN;
  headers['Accept'] = 'application/json';
  headers['Accept-Encoding'] = 'identity';
  return new LegadoRequestSpec(`${MANGATOON_ORIGIN}${path}?sign=${signature}&${query}`, 'GET', headers, '', 'utf-8');
}

function publicCover(address?: string): string {
  return typeof address === 'string' && IMAGE.test(address) ? address.replace(/^http:/i, 'https:')
    .replace(/\.([ec])\.pic\./i, '-$1-pic.') : '';
}

export function normalizeMangaToonPublic(address: string, body: string): string {
  const endpoint = address.substring(MANGATOON_ORIGIN.length);
  if (DISCOVERY.test(endpoint) || SEARCH.test(endpoint)) {
    const reply = JSON.parse(body) as MangaToonReply<MangaToonTitle[]>;
    if (reply.status !== 'success' || !Array.isArray(reply.data)) throw new Error('漫画堂官方作品列表无效');
    reply.data = reply.data.filter((entry: MangaToonTitle): boolean => entry !== null && entry.type === 1 &&
      entry.is_deleted === false && Number.isSafeInteger(entry.id) && entry.id > 0 && typeof entry.title === 'string');
    for (const entry of reply.data) entry.image_url = publicCover(entry.image_url);
    return JSON.stringify(reply);
  }
  const match = DETAIL.exec(endpoint);
  if (match) {
    const reply = JSON.parse(body) as MangaToonReply<MangaToonTitle>;
    const data = reply.data;
    if (reply.status !== 'success' || !data || data.id !== Number(match[1]) || data.type !== 1 || data.status !== 0 ||
      data.is_deleted !== false || data.is_blocked !== false || data.is_mature !== false || typeof data.title !== 'string') {
      throw new Error('漫画堂作品无效或游客不可访问');
    }
    data.image_url = publicCover(data.image_url);
    data.publicationStatus = data.is_end === true ? '已完结' : '连载中';
    return JSON.stringify(reply);
  }
  return body;
}

export function readMangaToonChapters(body: string, address: string): SourceChapter[] {
  const match = address.startsWith(MANGATOON_ORIGIN + '/') ? EPISODES.exec(address.substring(MANGATOON_ORIGIN.length)) : null;
  const reply = JSON.parse(body) as MangaToonReply<MangaToonEpisode[]>;
  if (!match || reply.status !== 'success' || reply.type !== 1 || !Number.isSafeInteger(reply.timestamp) ||
    !Array.isArray(reply.data) || reply.data.length > 10000) throw new Error('漫画堂官方作品章目无效');
  const result: SourceChapter[] = [];
  const ids = new Set<number>();
  for (const chapter of reply.data) {
    if (!chapter || !Number.isSafeInteger(chapter.id) || chapter.id < 1 || ids.has(chapter.id) ||
      !Number.isFinite(chapter.weight) || chapter.weight < 0 || typeof chapter.title !== 'string') {
      throw new Error('漫画堂公开章节标识无效');
    }
    ids.add(chapter.id);
    if (chapter.is_fee !== false || chapter.is_mature !== 0 || !Number.isSafeInteger(chapter.open_at) ||
      chapter.open_at <= 0 || chapter.open_at > reply.timestamp) continue;
    result.push({ remoteId: `/api/cartoons/pictures?id=${chapter.id}`, name: chapter.title,
      chapterNumber: chapter.weight, dateUploaded: chapter.open_at * 1000,
      url: `${MANGATOON_WEB_ORIGIN}/cartoons/watch/${match[1]}/${chapter.id}?_language=cn` });
  }
  return result.reverse();
}

export function readMangaToonPages(body: string, seriesUrl: string, chapterUrl: string): string[] {
  const work = DETAIL.exec(seriesUrl);
  const chapter = PICTURES.exec(chapterUrl);
  const reply = JSON.parse(body) as MangaToonReply<MangaToonPicture[]>;
  if (reply.status !== 'success' || reply.is_fee !== false || reply.error_code) throw new Error('漫画堂本章游客不可阅读');
  if (!work || !chapter || reply.content_id !== Number(work[1]) || reply.episode_id !== Number(chapter[1]) ||
    !Array.isArray(reply.data) || reply.data.length === 0 || reply.data.length > 2000) {
    throw new Error('漫画堂本章归属或公开页图目录无效');
  }
  const pages: string[] = [];
  for (const picture of reply.data) {
    const url = publicCover(picture?.url);
    if (!url || (url.includes('/encrypted/') && !/\.webp$/i.test(url))) throw new Error('漫画堂公开图片来源无效');
    pages.push(url.includes('/encrypted/') ? url.replace('/encrypted/', '/watermark/').replace(/\.webp$/i, '.jpg') : url);
  }
  return pages;
}
