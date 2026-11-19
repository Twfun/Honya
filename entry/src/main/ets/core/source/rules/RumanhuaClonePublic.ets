import util from '@ohos.util';
import { decryptPublicReaderAes128Cbc } from './PublicReaderAes';

export const RUMANHUA_CLONE_ORIGIN: string = 'https://m.rumanhua.org';
const WORK: RegExp = /^\/news\/([1-9]\d*)$/;
const CHAPTER: RegExp = /^\/show\/[a-z0-9]{8,20}\.html$/i;
const PARAMS: RegExp = /\bparams\s*=\s*'([a-z0-9+/=]+)'/i;
const MEDIA: RegExp = /^https:\/\/dmw\.546457\.xyz\/[a-f0-9]{2}\/[a-f0-9]{2}\/[a-f0-9]{32}\.webp$/;
const BROWSER_KEY: string = 'OVM4JHZKblUyQU5lU1JvRg==';

interface RumanhuaMediaParams {
  readonly host: string;
  readonly comic_id: string;
  readonly chapter_id: string;
  readonly comic_down: number;
  readonly lazy: boolean;
  readonly images: string[];
}

export async function readRumanhuaClonePages(body: string, remoteId: string, chapterRemoteId: string,
  address: string): Promise<string[]> {
  const work: string = WORK.exec(remoteId)?.[1] ?? '';
  if (!work || !CHAPTER.test(chapterRemoteId) || address !== RUMANHUA_CLONE_ORIGIN + chapterRemoteId) {
    throw new Error('如漫画官方章节地址无效');
  }
  const token: string = PARAMS.exec(body)?.[1] ?? '';
  if (!token) throw new Error('如漫画未返回公开阅读数据');
  const bytes: Uint8Array = new util.Base64Helper().decodeSync(token);
  const key: Uint8Array = new util.Base64Helper().decodeSync(BROWSER_KEY);
  const decoded: Uint8Array = await decryptPublicReaderAes128Cbc(bytes.slice().buffer as ArrayBuffer, key);
  const data = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(decoded)) as RumanhuaMediaParams;
  if (data.host !== 'm.rumanhua.org' || data.comic_id !== work || !/^[1-9]\d*$/.test(data.chapter_id)) {
    throw new Error('如漫画章节与作品不匹配');
  }
  if (data.comic_down !== 0 || data.lazy !== false || !Array.isArray(data.images) || data.images.length === 0 ||
    data.images.some((url: string): boolean => typeof url !== 'string' || !MEDIA.test(url))) {
    throw new Error('如漫画公开页图数据无效');
  }
  return data.images;
}
