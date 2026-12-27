import { SourceChapter } from '../SourceAdapterContracts';

const API: string = 'https://api.twicomi.com';
const PAGE_SIZE: number = 500;
const MAX_PAGES: number = 20;
interface Author { screen_name?: string; is_hide?: boolean; }
interface Tweet { tweet_id?: string; tweet_text?: string; tweet_create_time?: string; is_ignore?: boolean; attach_image_urls?: string[]; }
interface Manga { author?: Author; tweet?: Tweet; }
interface Data { manga_list?: Manga[]; total_count?: number; }
interface Response { status_code?: number; response?: Data; }
export type TwicomiAuthorFetch = (address: string) => Promise<string>;
export async function readTwicomiAuthorChapters(firstBody: string, address: string,
  fetch: TwicomiAuthorFetch): Promise<SourceChapter[]> {
  const relative: string = address.startsWith(API + '/') ? address.substring(API.length) : address;
  const match: RegExpExecArray | null = /^\/api\/v2\/author\/manga\/list\?screen_name=([A-Za-z0-9_]{1,30})&order_by=create_time&order=asc&page_no=1&page_limit=500$/.exec(relative);
  if (!match) throw new Error('Twicomi 官方作者目录地址无效');
  const screen: string = match[1];
  const seen: Set<string> = new Set<string>();
  const chapters: SourceChapter[] = [];
  let total: number = -1;
  for (let page: number = 1; page <= MAX_PAGES; page++) {
    const body: string = page === 1 ? firstBody : await fetch(API + relative.replace('page_no=1&', `page_no=${page}&`));
    const response: Response = JSON.parse(body) as Response;
    const count: number | undefined = response.response?.total_count;
    const items: Manga[] | undefined = response.response?.manga_list;
    if (response.status_code !== 200 || typeof count !== 'number' || !Number.isSafeInteger(count) || count <= 0 ||
      count > PAGE_SIZE * MAX_PAGES || !Array.isArray(items) || (total !== -1 && total !== count)) {
      throw new Error('Twicomi 作者目录无效、变化或超过 10000 帖');
    }
    total = count;
    if (items.length !== Math.min(PAGE_SIZE, total - seen.size)) throw new Error('Twicomi 作者目录分页不完整');
    for (const item of items) {
      const tweet: Tweet | undefined = item.tweet;
      const id: string = tweet?.tweet_id ?? '';
      if (item.author?.screen_name !== screen || !/^[1-9]\d{0,20}$/.test(id) || seen.has(id)) throw new Error('Twicomi 帖子不属于作者或标识重复');
      seen.add(id);
      if (item.author.is_hide !== false || tweet?.is_ignore !== false) continue;
      const name: string = tweet.tweet_text?.split('\n')[0].trim() || `Tweet ${id}`;
      const remoteId: string = `/api/v2/author/manga/init?screen_name=${screen}&tweet_id=${id}&page_limit=1`;
      const created = Date.parse((tweet.tweet_create_time ?? '').replace(' ', 'T'));
      chapters.push({ remoteId, name, chapterNumber: seen.size, url: `https://twicomi.com/manga/${screen}/${id}`,
        dateUploaded: Number.isFinite(created) ? created : undefined });
    }
    if (seen.size === total) {
      if (chapters.length === 0) throw new Error('Twicomi 此作者没有明确公开的帖子');
      return chapters.reverse();
    }
  }
  throw new Error('Twicomi 作者目录超过 20 页');
}

interface InitData { manga?: Data; }
interface InitResponse { status_code?: number; response?: InitData; }
export function readTwicomiAuthorPages(body: string, bookAddress: string, chapterAddress: string, responseAddress: string): string[] {
  const bookPath: string = bookAddress.startsWith(API + '/') ? bookAddress.substring(API.length) : bookAddress;
  const book: RegExpExecArray | null = /^\/api\/v2\/author\/manga\/list\?screen_name=([A-Za-z0-9_]{1,30})&order_by=create_time&order=asc&page_no=1&page_limit=500$/.exec(bookPath);
  const path: string = chapterAddress.startsWith(API + '/') ? chapterAddress.substring(API.length) : chapterAddress;
  const chapter: RegExpExecArray | null = /^\/api\/v2\/author\/manga\/init\?screen_name=([A-Za-z0-9_]{1,30})&tweet_id=([1-9]\d{0,20})&page_limit=1$/.exec(path);
  if (!book || !chapter || book[1] !== chapter[1] || responseAddress !== API + path) throw new Error('Twicomi 单帖不属于作者或来源无效');
  const response: InitResponse = JSON.parse(body) as InitResponse;
  const items: Manga[] | undefined = response.response?.manga?.manga_list;
  if (response.status_code !== 200 || !Array.isArray(items) || items.length !== 1) throw new Error('Twicomi 公开单帖响应无效');
  const manga: Manga = items[0];
  const urls: string[] | undefined = manga.tweet?.attach_image_urls;
  if (manga.author?.screen_name !== book[1] || manga.author.is_hide !== false || manga.tweet?.tweet_id !== chapter[2] ||
    manga.tweet.is_ignore !== false || !Array.isArray(urls) || urls.length === 0 || urls.length > 16) throw new Error('Twicomi 此帖未明确公开或图片为空');
  return urls.map((url: string): string => {
    if (typeof url !== 'string' || !/^https:\/\/pbs\.twimg\.com\/media\/[A-Za-z0-9_-]+\.(?:jpe?g|png|webp|gif)(?::(?:orig|large))?$/.test(url)) throw new Error('Twicomi 官方附件地址无效');
    return url;
  });
}
