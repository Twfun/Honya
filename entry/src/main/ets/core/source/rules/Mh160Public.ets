import util from '@ohos.util';

export const MH160_ORIGIN: string = 'https://m.mh160mh.com';
const TITLE: RegExp = /^\/kanmanhua\/[a-z0-9]+\/$/i;
const READER: RegExp = /^\/kanmanhua\/[a-z0-9]+\/[a-z0-9_]+\.html$/i;
const CDN: string[] = [
  'https://mhpic5er.tgmhfc.uk', 'https://mhpic789-5.tgmhfc.uk', 'https://mhpic7fr.tgmhfc.uk',
  'https://mhpicwt.tgmhfc.uk', 'https://mhpicwx.tgmhfc.uk'
];

export function readMh160Pages(body: string, remoteId: string, chapterRemoteId: string, address: string): string[] {
  if (!TITLE.test(remoteId) || !READER.test(chapterRemoteId) || !chapterRemoteId.startsWith(remoteId) ||
    address !== MH160_ORIGIN + chapterRemoteId) throw new Error('漫画160 章节与作品不匹配');
  const encoded: string = /(?:^|[;\n])\s*(?:var\s+)?qTcms_S_m_murl_e\s*=\s*"([A-Za-z0-9+/=]+)"/.exec(body)?.[1] ?? '';
  const chapterId: number = Number(/(?:^|[;\n])\s*(?:var\s+)?qTcms_S_p_id\s*=\s*"([1-9]\d*)"/.exec(body)?.[1] ?? '');
  if (!encoded || encoded.length > 1024 * 1024 || !Number.isSafeInteger(chapterId) || chapterId < 1) throw new Error('漫画160 公开读图数据未返回');
  const bytes: Uint8Array = new util.Base64Helper().decodeSync(encoded);
  const decoded: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
  if (decoded.includes('+http://') || decoded.includes('+https://')) throw new Error('漫画160 本章已下架');
  const host: string = chapterId > 542724 ? CDN[chapterId % CDN.length] : 'https://mhpic6.tgmhfc.uk';
  const paths: string[] = decoded.split('$qingtiandy$').filter((path: string): boolean => path.trim().length > 0);
  if (paths.length === 0 || paths.length > 2000) throw new Error('漫画160 公开章节没有图片');
  return paths.map((path: string): string => {
    if (path.length > 2048 || /(?:^|\/)\.{1,2}(?:\/|$)/.test(path)) throw new Error('漫画160 图片路径无效');
    if (/^https:\/\/mhpic[a-z0-9-]+\.tgmhfc\.uk\/[^\s\\]+$/.test(path)) return path;
    if (/^\/[^/\\][^\\]*$/.test(path)) {
      return host + path.split('/').map((segment: string): string => encodeURIComponent(segment)).join('/');
    }
    throw new Error('漫画160 页图地址格式未验证');
  });
}
