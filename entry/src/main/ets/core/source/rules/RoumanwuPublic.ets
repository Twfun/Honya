import util from '@ohos.util';
import { mihonMd5Hex } from '../MihonSourceIdentity';
import { parseHtml } from './HtmlDocument';

export const ROUMANWU_ORIGIN: string = 'https://rouman5.com';
export const ROUMANWU_MARKER: string = '#roumanwu-public';
const BOOK: RegExp = /^\/books\/(c[a-z0-9]{24}|[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12})$/;
const CHAPTER_INDEX: RegExp = /^(?:0|[1-9]\d{0,3})$/;
const ARRAY: RegExp = /\bimagePaths:\$R\[\d+\]=(\[[^\]\r\n]{1,200000}\])/;
const MEDIA: RegExp = /^https:\/\/v[1-4]\.towm85\.xyz\/m\/[a-z0-9_-]{43}\/wm:[0-9]\/sr:([01])\/([a-z0-9_%+=-]{1,512})\.(?:jpe?g|png|webp)$/i;
const OBJECT_NAME: RegExp = /^s3:\/\/rouman\/images\/([a-z0-9-]+)\/[a-z0-9]+\/(\d+)\/(\d+)\.(?:jpe?g|png|webp)$/i;

export function isRoumanwuImageOrigin(origin: string): boolean {
  return /^https:\/\/v[1-4]\.towm85\.xyz$/.test(origin);
}

function imageObjectName(segment: string): string {
  const input: string = decodeURIComponent(segment).replace(/-/g, '+').replace(/_/g, '/');
  if (!/^[a-z0-9+/]+={0,2}$/i.test(input)) throw new Error('肉漫屋官方图片文件名无效');
  const bytes: Uint8Array = new util.Base64Helper().decodeSync(input.padEnd(Math.ceil(input.length / 4) * 4, '='));
  return util.TextDecoder.create('utf-8').decodeToString(bytes);
}

export function roumanwuBlockCount(url: string): number {
  const match: RegExpExecArray | null = MEDIA.exec(url);
  if (!match || match[1] !== '1') throw new Error('肉漫屋官方图片格式无效');
  const object: string = imageObjectName(match[2]);
  if (!OBJECT_NAME.test(object)) throw new Error('肉漫屋官方图片文件名无效');
  return Number.parseInt(mihonMd5Hex(object).slice(-2), 16) % 10 + 5;
}

export function readRoumanwuPages(body: string, remoteId: string, chapterRemoteId: string, address: string): string[] {
  const book: string = BOOK.exec(remoteId)?.[1] ?? '';
  if (!book || !chapterRemoteId.startsWith(remoteId + '/') ||
    !CHAPTER_INDEX.test(chapterRemoteId.substring(remoteId.length + 1)) || address !== ROUMANWU_ORIGIN + chapterRemoteId) {
    throw new Error('肉漫屋官方章节地址无效');
  }
  const document = parseHtml(body);
  const linkedBook: boolean = document.selectAll(`a[href="${remoteId}"]`).length > 0;
  const array: string = ARRAY.exec(body)?.[1] ?? '';
  if (!linkedBook || !array) throw new Error('肉漫屋未返回公开章页数据');
  const values: Object = JSON.parse(array) as Object;
  if (!Array.isArray(values) || values.length === 0 || values.length > 2000) throw new Error('肉漫屋官方页图列表无效');
  let chapterImageId: string = '';
  return (values as Object[]).map((value: Object, index: number): string => {
    if (typeof value !== 'string') throw new Error('肉漫屋官方页图地址无效');
    const match: RegExpExecArray | null = MEDIA.exec(value);
    const object: RegExpExecArray | null = match ? OBJECT_NAME.exec(imageObjectName(match[2])) : null;
    if (!match || !object || object[1] !== book || Number(object[3]) !== index + 1 ||
      (chapterImageId && chapterImageId !== object[2])) throw new Error('肉漫屋官方页图归属或页序无效');
    chapterImageId = object[2];
    return value + (match[1] === '1' ? ROUMANWU_MARKER : '');
  });
}
