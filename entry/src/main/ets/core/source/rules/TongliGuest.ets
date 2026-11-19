import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { fetchText, getSourceUserAgent, LegadoRequestSpec, parseHttpUrl } from './LegadoHttp';

const API_ORIGIN: string = 'https://api.tongli.tw';
const SITE_ORIGIN: string = 'https://ebook.tongli.com.tw';
const PUBLIC_API_KEY: string = 'AIzaSyAJbYmo7KyhM_7CDXjjFXnp8bdRTNgbUIE';
const SIGNUP_URL: string = 'https://www.googleapis.com/identitytoolkit/v3/relyingparty/signupNewUser?key=' + PUBLIC_API_KEY;
const REFRESH_URL: string = 'https://securetoken.googleapis.com/v1/token?key=' + PUBLIC_API_KEY;
const UUID: string = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const BOOK_URL: RegExp = new RegExp('^https://api\\.tongli\\.tw/Book\\?bookGroupID=(' + UUID + ')&isSerial=(true|false)$', 'i');
const SAS_URL: RegExp = new RegExp('^https://api\\.tongli\\.tw/Comic/sas/(' + UUID + ')$', 'i');
const BOOK_ID: RegExp = new RegExp('^' + UUID + '$', 'i');

interface GuestToken {
  readonly idToken?: string;
  readonly refreshToken?: string;
  readonly expiresIn?: string;
  readonly id_token?: string;
  readonly refresh_token?: string;
  readonly expires_in?: string;
}
interface Chapter {
  readonly BookID?: string;
  readonly Vol?: string;
  readonly IsFree?: boolean;
  readonly IsUpcoming?: boolean;
}
interface Image {
  readonly ImageURL: string;
  readonly PageNumber: number;
}
interface ChapterPages {
  readonly BookGroupID: string;
  readonly BookID: string;
  readonly IsSerial: boolean;
  readonly TotalPages: number;
  readonly ExpiresAt: string;
  readonly Pages: Image[];
}

export class TongliGuestClient {
  private idToken: string = '';
  private refreshToken: string = '';
  private expiresAt: number = 0;
  private renewing?: Promise<string>;

  async getChapters(remoteId: string): Promise<SourceChapter[]> {
    const book: RegExpExecArray | null = BOOK_URL.exec(remoteId);
    if (!book) throw new Error('東立作品地址无效');
    const body: string = await this.request(API_ORIGIN + '/Book/BookVol/' + book[1] +
      '?bookID=null&isSerial=' + book[2].toLowerCase());
    const chapters = JSON.parse(body) as Chapter[];
    if (!Array.isArray(chapters)) throw new Error('東立目录响应无效');
    return chapters.filter((chapter: Chapter): boolean => chapter.IsFree === true &&
      chapter.IsUpcoming !== true && typeof chapter.BookID === 'string' && BOOK_ID.test(chapter.BookID))
      .map((chapter: Chapter, index: number): SourceChapter => {
        const address: string = API_ORIGIN + '/Comic/sas/' + chapter.BookID;
        return { remoteId: address, name: chapter.Vol ?? '免费章节', chapterNumber: index + 1, url: address };
      });
  }

  async getPages(remoteId: string, chapterId: string): Promise<PageDescriptor[]> {
    const book: RegExpExecArray | null = BOOK_URL.exec(remoteId);
    const chapter: RegExpExecArray | null = SAS_URL.exec(chapterId);
    if (!book || !chapter) throw new Error('東立章节地址无效');
    const freeChapters: SourceChapter[] = await this.getChapters(remoteId);
    if (!freeChapters.some((item: SourceChapter): boolean => item.remoteId.toLowerCase() === chapterId.toLowerCase())) {
      throw new Error('東立匿名阅读仅支持明确标记免费的已发布章节');
    }
    const token: string = await this.token();
    const data = JSON.parse(await this.request(chapterId, '', token)) as ChapterPages;
    if (data.BookGroupID?.toLowerCase() !== book[1].toLowerCase() ||
      data.BookID?.toLowerCase() !== chapter[1].toLowerCase() || data.IsSerial !== (book[2].toLowerCase() === 'true') ||
      !Array.isArray(data.Pages) || data.Pages.length === 0 || data.Pages.length !== data.TotalPages) {
      throw new Error('東立免费章节页图响应与请求不匹配');
    }
    if (!Number.isFinite(Date.parse(data.ExpiresAt)) || Date.parse(data.ExpiresAt) <= Date.now()) {
      throw new Error('東立图片地址已过期，请重新加载章节');
    }
    return data.Pages.map((image: Image, index: number): PageDescriptor => {
      const address = parseHttpUrl(image.ImageURL);
      if (address.origin !== 'https://tongli-ebook-cdn.azureedge.net' ||
        address.pathname.toLowerCase() !== '/comic/' + chapter[1].replace(/-/g, '').toLowerCase() + '/' + (index + 1) ||
        image.PageNumber !== index + 1) throw new Error('東立页图来源或页序无效');
      const headers: Record<string, string> = {};
      headers['Referer'] = SITE_ORIGIN + '/';
      const page: PageDescriptor = { index, url: address.href, headers };
      return page;
    });
  }

  private token(): Promise<string> {
    if (this.idToken.length > 0 && this.expiresAt > Date.now() + 60000) return Promise.resolve(this.idToken);
    if (this.renewing) return this.renewing;
    this.renewing = this.renew().finally((): void => { this.renewing = undefined; });
    return this.renewing;
  }

  private async renew(): Promise<string> {
    const refresh: boolean = this.refreshToken.length > 0;
    const body: string = refresh
      ? JSON.stringify({ grant_type: 'refresh_token', refresh_token: this.refreshToken })
      : JSON.stringify({ returnSecureToken: true });
    const response = JSON.parse(await this.request(refresh ? REFRESH_URL : SIGNUP_URL, body)) as GuestToken;
    const token: string = (refresh ? response.id_token : response.idToken) ?? '';
    const refreshToken: string = (refresh ? response.refresh_token : response.refreshToken) ?? '';
    const seconds: number = Number((refresh ? response.expires_in : response.expiresIn) ?? '');
    if (token.length === 0 || refreshToken.length === 0 || !Number.isFinite(seconds) || seconds < 60 || seconds > 86400) {
      throw new Error('東立匿名会话响应无效');
    }
    this.idToken = token;
    this.refreshToken = refreshToken;
    this.expiresAt = Date.now() + seconds * 1000;
    return token;
  }

  private async request(address: string, body: string = '', token: string = ''): Promise<string> {
    const target = parseHttpUrl(address);
    const isApi: boolean = target.origin === API_ORIGIN;
    if (!isApi && address !== SIGNUP_URL && address !== REFRESH_URL) throw new Error('東立请求来源无效');
    if (token.length > 0 && !isApi) throw new Error('東立会话令牌请求来源无效');
    const headers: Record<string, string> = {};
    headers['User-Agent'] = getSourceUserAgent();
    headers['Origin'] = SITE_ORIGIN;
    headers['Referer'] = SITE_ORIGIN + '/';
    if (body.length > 0) headers['Content-Type'] = 'application/json';
    if (token.length > 0) headers['Authorization'] = 'Bearer ' + token;
    const response = await fetchText(new LegadoRequestSpec(address, body.length > 0 ? 'POST' : 'GET', headers, body),
      undefined, (origin: string): boolean => origin === target.origin);
    return response.body;
  }
}
