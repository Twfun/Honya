import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml, querySelectorAll } from './HtmlDocument';
import { collapseWhitespace } from './LegadoRuleSyntax';
import { fetchText, LegadoRequestSpec, resolveUrl } from './LegadoHttp';

export const CMANHUA_ORIGIN: string = 'https://cmanhua.com';
const BROWSE: RegExp = /^https:\/\/cmanhua\.com\/Browse\?orderBy=(?:views_desc|updated_desc)$/;
const COMIC: RegExp = /^\/comic\/[a-z0-9-]+$/;
const CHAPTER: RegExp = /^\/ReadComic\?id=[0-9a-f]{24}$/i;
const POSTBACK: RegExp = /^javascript:__doPostBack\('(ctl00\$MainContent\$(?:rptPager|rptChapterRanges)\$ctl\d+\$(?:lnkPage|ctl00))',''\);?$/;

interface CManhuaDocument {
  readonly address: string;
  readonly body: string;
  readonly document: HtmlDocument;
}

export interface CManhuaListing {
  readonly body: string;
  readonly hasNextPage: boolean;
}

function targetOf(anchor: HtmlNode): string {
  return POSTBACK.exec(anchor.attr('href') ?? '')?.[1] ?? '';
}

function nextTarget(document: HtmlDocument): string {
  const next: HtmlNode | undefined = document.selectAll('a[id^=MainContent_rptPager_lnkPage]').find(
    (link: HtmlNode): boolean => collapseWhitespace(link.textContent()) === '>');
  return next ? targetOf(next) : '';
}

export class CManhuaPublicClient {
  private lastListing?: CManhuaDocument;
  private lastPage: number = 0;

  async getListing(address: string, page: number): Promise<CManhuaListing | undefined> {
    if (!BROWSE.test(address) || !Number.isSafeInteger(page) || page < 1) throw new Error('CManhua 发现页地址无效');
    let current: number = this.lastListing?.address === address && this.lastPage < page ? this.lastPage : 0;
    let response: CManhuaDocument = current > 0 && this.lastListing ? this.lastListing : await this.request(address);
    if (current === 0) current = 1;
    while (current < page) {
      const target: string = nextTarget(response.document);
      if (!target) return undefined;
      response = await this.postback(response, target);
      current++;
    }
    this.lastListing = response;
    this.lastPage = page;
    return { body: response.body, hasNextPage: nextTarget(response.document).length > 0 };
  }

  async getChapters(remoteId: string): Promise<SourceChapter[]> {
    if (!COMIC.test(remoteId)) throw new Error('CManhua 作品地址无效');
    const first: CManhuaDocument = await this.request(CMANHUA_ORIGIN + remoteId);
    const targets: Set<string> = new Set<string>();
    const parts: CManhuaDocument[] = [first];
    for (const link of first.document.selectAll('a[href*=rptChapterRanges]')) {
      if ((link.attr('class') ?? '').split(/\s+/).includes('btn-primary')) continue;
      const target: string = targetOf(link);
      if (!target || targets.has(target)) throw new Error('CManhua 章节范围控件无效');
      targets.add(target);
    }
    if (targets.size > 100) throw new Error('CManhua 章节范围过多');
    for (const target of targets) parts.push(await this.postback(first, target));

    const chapters: SourceChapter[] = [];
    const seen: Set<string> = new Set<string>();
    for (const part of parts) {
      const rows: HtmlNode[] = part.document.selectAll('li.cd-chapter-item');
      if (rows.length === 0) throw new Error('CManhua 章节分段为空');
      for (const row of rows) {
        const link: HtmlNode = querySelectorAll(row, 'a.cd-chapter-link')[0];
        const path: string = link?.attr('href') ?? '';
        if (!link || !CHAPTER.test(path)) throw new Error('CManhua 章节地址无效');
        if (seen.has(path)) continue;
        seen.add(path);
        const title: string = collapseWhitespace(link.textContent());
        const match: RegExpExecArray | null = /^\D*?(\d+(?:\.\d+)?)\s*:\s*(.*)$/.exec(title);
        const upload: string = collapseWhitespace(querySelectorAll(row, 'span.small')[0]?.textContent() ?? '');
        const day: RegExpExecArray | null = /^(\d\d)\/(\d\d)\/(\d{4})$/.exec(upload);
        const uploaded: number = day ? Date.parse(day[3] + '-' + day[2] + '-' + day[1] + 'T00:00:00Z') : NaN;
        chapters.push({ remoteId: path, url: CMANHUA_ORIGIN + path,
          name: match ? 'Chapter ' + match[1] + ': ' + match[2] : title,
          chapterNumber: match ? Number(match[1]) : -1,
          dateUploaded: Number.isFinite(uploaded) ? uploaded : undefined });
      }
    }
    const expected: string = collapseWhitespace(first.document.selectAll('#MainContent_lblChaptersCount')[0]?.textContent() ?? '');
    if (/^\d+$/.test(expected) && chapters.length !== Number(expected)) throw new Error('CManhua 章节目录不完整');
    return chapters.reverse();
  }

  private async postback(page: CManhuaDocument, target: string): Promise<CManhuaDocument> {
    const form: HtmlNode = page.document.selectAll('form#ctl01')[0];
    if (!form || resolveUrl(page.address, form.attr('action') ?? '') !== page.address ||
      (form.attr('method') ?? '').toLowerCase() !== 'post') throw new Error('CManhua 回发表单来源无效');
    const fields: string[] = ['__EVENTTARGET=' + encodeURIComponent(target)];
    for (const node of querySelectorAll(form, 'input[name]')) {
      const name: string = node.attr('name') ?? '';
      const type: string = (node.attr('type') ?? '').toLowerCase();
      if (name === '__EVENTTARGET' || ['submit', 'button', 'image', 'file'].includes(type) || node.attr('disabled') !== undefined ||
        (['checkbox', 'radio'].includes(type) && node.attr('checked') === undefined)) continue;
      fields.push(encodeURIComponent(name) + '=' + encodeURIComponent(node.attr('value') ?? ''));
    }
    for (const node of querySelectorAll(form, 'select[name]')) {
      if (node.attr('disabled') !== undefined) continue;
      const options: HtmlNode[] = querySelectorAll(node, 'option');
      const selected: HtmlNode | undefined = options.find((opt: HtmlNode): boolean => opt.attr('selected') !== undefined) ?? options[0];
      fields.push(encodeURIComponent(node.attr('name') ?? '') + '=' + encodeURIComponent(selected?.attr('value') ?? ''));
    }
    return this.request(page.address, fields.join('&'));
  }

  private async request(address: string, form: string = ''): Promise<CManhuaDocument> {
    const headers: Record<string, string> = {};
    headers['Referer'] = address;
    if (form) {
      headers['Origin'] = CMANHUA_ORIGIN;
      headers['Content-Type'] = 'application/x-www-form-urlencoded';
    }
    const reply = await fetchText(new LegadoRequestSpec(address, form ? 'POST' : 'GET', headers, form), undefined,
      (origin: string): boolean => origin === CMANHUA_ORIGIN);
    if (reply.url !== address) throw new Error('CManhua 页面重定向无效');
    return { address: reply.url, body: reply.body, document: parseHtml(reply.body) };
  }
}
