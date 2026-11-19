import util from '@ohos.util';
import { SourceChapter } from '../SourceAdapterContracts';
import { evaluateJsonValue, selectJsonValues } from './JsonPathLite';

export const GODA_WEB_ORIGIN: string = 'https://baozimh.org';
const API_ORIGIN: string = 'https://api-get-v3.mgsearcher.com';
const IMAGE_ORIGIN: string = 'https://c-nd2-1.6wm.top';
const BOOK: RegExp = /^\/manga\/([a-z0-9_-]+)\/?$/i;
const TOC: RegExp = /^https:\/\/api-get-v3\.mgsearcher\.com\/api\/manga\/get\?mid=([1-9]\d*)&mode=all$/;
const READ: RegExp = /^https:\/\/api-get-v3\.mgsearcher\.com\/api\/v2\/chapter\/getinfo\?m=([1-9]\d*)&c=([1-9]\d*)$/;
const CUSTOM: string = '_-9876543210abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
const BASE64: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

interface GoDaImage {
  readonly url: string;
  readonly order: number;
}

export function readGoDaChapters(json: Object | undefined, remoteId: string, address: string): SourceChapter[] {
  const slug: string = BOOK.exec(remoteId)?.[1] ?? '';
  const mid: string = TOC.exec(address)?.[1] ?? '';
  if (!slug || !mid || !json || selectJsonValues(json, '$.code')[0] !== 200 ||
    evaluateJsonValue(json, '$.data.slug')[0] !== slug || evaluateJsonValue(json, '$.data.id')[0] !== mid) {
    throw new Error('GoDa 公开目录与作品不匹配');
  }
  const rows: Object[] = selectJsonValues(json, '$.data.chapters[*]');
  if (rows.length === 0) throw new Error('GoDa 没有公开章目');
  const seen: Set<string> = new Set<string>();
  return rows.map((row: Object, index: number): SourceChapter => {
    const id: string = evaluateJsonValue(row, '$.id')[0] ?? '';
    const path: string = evaluateJsonValue(row, '$.attributes.slug')[0] ?? '';
    const name: string = evaluateJsonValue(row, '$.attributes.title')[0] ?? '';
    if (!/^[1-9]\d*$/.test(id) || !/^[a-z0-9_-]+$/i.test(path) || !name || seen.has(id)) {
      throw new Error('GoDa 章节标识无效');
    }
    seen.add(id);
    const date: number = Date.parse(evaluateJsonValue(row, '$.attributes.updatedAt')[0] ?? '');
    return { remoteId: API_ORIGIN + '/api/v2/chapter/getinfo?m=' + mid + '&c=' + id,
      url: GODA_WEB_ORIGIN + '/manga/' + slug + '/' + path, name, chapterNumber: index + 1,
      dateUploaded: Number.isFinite(date) ? date : undefined };
  }).reverse();
}

function decodeGoDaImages(token: string): GoDaImage[] {
  if (!token.startsWith('J7r') || !token.endsWith('nQ') || token.length <= 10) {
    throw new Error('GoDa 图片列表编码无效');
  }
  const body: string = token.slice(3, -2);
  const size: number = body.length - 5;
  const a: number = Math.floor(size / 3);
  const b: number = Math.floor((size - a) / 2);
  const c: number = size - a - b;
  if (body.slice(b, b + 2) !== 'kD' || body.slice(b + c + 2, b + c + 5) !== 'W4s') {
    throw new Error('GoDa 图片列表分段无效');
  }
  const reordered: string = body.slice(b + c + 5) + body.slice(0, b) + body.slice(b + 2, b + c + 2);
  let encoded: string = '';
  for (let i: number = 0; i < reordered.length; i += 7) {
    const block: string = reordered.slice(i, i + 7);
    const reverse: boolean = Math.floor(i / 7) % 2 === 1;
    for (let j: number = 0; j < block.length; j++) {
      const value: number = CUSTOM.indexOf(block[reverse ? block.length - 1 - j : j]);
      if (value < 0) throw new Error('GoDa 图片列表字符无效');
      encoded += BASE64[value];
    }
  }
  encoded += '='.repeat((4 - encoded.length % 4) % 4);
  const bytes: Uint8Array = new util.Base64Helper().decodeSync(encoded);
  const decoded: Object = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(bytes)) as Object;
  if (!Array.isArray(decoded)) throw new Error('GoDa 图片列表不是数组');
  return decoded as GoDaImage[];
}

export function readGoDaPages(json: Object | undefined, remoteId: string, chapterUrl: string): string[] {
  const slug: string = BOOK.exec(remoteId)?.[1] ?? '';
  const address: RegExpExecArray | null = READ.exec(chapterUrl);
  if (!slug || !address || !json || selectJsonValues(json, '$.code')[0] !== 200 ||
    evaluateJsonValue(json, '$.data.info.slug')[0] !== slug ||
    evaluateJsonValue(json, '$.data.info.mid')[0] !== address[1] ||
    evaluateJsonValue(json, '$.data.info.id')[0] !== address[2]) throw new Error('GoDa 公开页图与章节不匹配');
  const rows: GoDaImage[] = decodeGoDaImages(evaluateJsonValue(json, '$.data.info.images.images')[0] ?? '');
  if (rows.length === 0) throw new Error('GoDa 没有公开页图');
  rows.sort((left: GoDaImage, right: GoDaImage): number => left.order - right.order);
  return rows.map((image: GoDaImage, index: number): string => {
    if (!image || image.order !== index + 1 || typeof image.url !== 'string' || !/^\/[^/\\#][^\\#]*$/.test(image.url)) {
      throw new Error('GoDa 图片顺序或地址无效');
    }
    return IMAGE_ORIGIN + image.url;
  });
}
