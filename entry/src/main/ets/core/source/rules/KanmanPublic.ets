export const KANMAN_ORIGIN: string = 'https://www.kanman.com';
const WORK = /^\/([1-9]\d{0,8})\/$/;
const CHAPTER = /^\/([1-9]\d{0,8})\/([a-z0-9_-]{1,128})\.html$/i;
const MEDIA = /^https:\/\/hw-chapter2\.kaimanhua\.com\/comic\/[A-Za-z0-9_%+.-]+(?:\/[A-Za-z0-9_%+().-]+)+\.(?:jpe?g|png|webp)\?auth_key=\d{10}-[0-9a-z-]{1,160}$/i;

export function readKanmanPublicPages(workId: string, chapterId: string, body: string): string[] {
  const work = WORK.exec(workId)?.[1];
  const chapter = CHAPTER.exec(chapterId);
  const scriptAt = body.lastIndexOf('window.comicInfo=');
  if (!work || chapter?.[1] !== work || scriptAt < 0) throw new Error('看漫画公开章节归属无效');
  const script = body.slice(scriptAt, body.indexOf('</script>', scriptAt));
  const record = /\bcurrent_chapter:\{([^{}]*?)\bchapter_img_list:(\[(?:"(?:[^"\\]|\\.)*",?\s*)*\])/.exec(script);
  const props = record?.[1] ?? '';
  if (/^window\.comicInfo=\{comic_id:(\d+),/.exec(script)?.[1] !== work ||
    /\bchapter_newid:"([a-z0-9_-]+)"/i.exec(props)?.[1] !== chapter[2]) {
    throw new Error('看漫画当前章节归属无效');
  }
  if (!/\bcharge_status:"10{19,20}"/.test(props) || !/\bis_vip:0,/.test(props) || !/\bprice:0,/.test(props) ||
    !/\bis_limit_days:0,/.test(props)) throw new Error('看漫画当前章节未向游客免费开放');
  const start = Number(/\bstart_num:(\d+),/.exec(props)?.[1]);
  const end = Number(/\bend_num:(\d+),/.exec(props)?.[1]);
  const pages = JSON.parse(record?.[2] ?? '[]') as string[];
  if (start !== 1 || pages.length !== end || pages.length === 0 || pages.length > 800 ||
    pages.some((address: string): boolean => typeof address !== 'string' || !MEDIA.test(address) || /%2f|%5c/i.test(address)) ||
    new Set<string>(pages).size !== pages.length) throw new Error('看漫画游客页序或图片来源无效');
  return pages;
}
