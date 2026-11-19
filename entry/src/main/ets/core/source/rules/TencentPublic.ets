import util from '@ohos.util';
import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml, querySelectorAll } from './HtmlDocument';

const ORIGIN: string = 'https://ac.qq.com';
interface Comic { id?: number; }
interface Chapter { cid?: number; cTitle?: string; canRead?: boolean; }
interface Picture { pid?: number; url?: string; }
interface Payload { comic?: Comic; chapter?: Chapter; picture?: Picture[]; }

class PublicArithmetic {
  private index: number = 0;
  private depth: number = 0;
  private readonly input: string;
  constructor(input: string) { this.input = input; }
  read(): number {
    if (this.input.length > 160) throw new Error('腾讯公开算术长度无效');
    const value: number = this.sum();
    this.space();
    if (this.index !== this.input.length || !Number.isFinite(value) || Math.abs(value) > 100000) throw new Error('腾讯公开算术语法无效');
    return value;
  }
  private space(): void { while (/\s/.test(this.input.charAt(this.index)) && this.index < this.input.length) this.index++; }
  private sum(): number {
    let value: number = this.product();
    for (;;) {
      this.space();
      const op: string = this.input.charAt(this.index);
      if (op !== '+' && op !== '-') return value;
      this.index++;
      const right: number = this.product();
      value = op === '+' ? value + right : value - right;
    }
  }
  private product(): number {
    let value: number = this.atom();
    for (;;) {
      this.space();
      const op: string = this.input.charAt(this.index);
      if (op !== '*' && op !== '/') return value;
      this.index++;
      const right: number = this.atom();
      if (op === '/' && right === 0) throw new Error('腾讯公开算术除零');
      value = op === '*' ? value * right : value / right;
    }
  }
  private atom(): number {
    this.space();
    if (++this.depth > 12) throw new Error('腾讯公开算术嵌套超限');
    let value: number;
    const op: string = this.input.charAt(this.index);
    if (op === '+' || op === '-') {
      this.index++;
      value = this.atom() * (op === '-' ? -1 : 1);
    } else if (op === '(' || this.input.substring(this.index).startsWith('parseInt(')) {
      const truncate: boolean = op !== '(';
      this.index += truncate ? 9 : 1;
      value = this.sum();
      this.space();
      if (this.input.charAt(this.index++) !== ')') throw new Error('腾讯公开算术括号无效');
      if (truncate) value = parseInt(`${value}`, 10);
    } else {
      const match: RegExpExecArray | null = /^\d{1,6}/.exec(this.input.substring(this.index));
      if (!match) throw new Error('腾讯公开算术只支持已验证语法');
      this.index += match[0].length;
      value = Number(match[0]);
    }
    this.depth--;
    if (!Number.isFinite(value) || Math.abs(value) > 100000) throw new Error('腾讯公开算术数值超限');
    return value;
  }
}
function arithmetic(expression: string): string {
  const known: string = expression.replace(/!!document\.children/g, '1')
    .replace(/!!(\d+)/g, (_all: string, value: string): string => Number(value) ? '1' : '0')
    .replace(/'([A-Za-z0-9])'\.charCodeAt\(\)/g, (_all: string, value: string): string => `${value.charCodeAt(0)}`);
  return `${new PublicArithmetic(known).read()}`;
}
function nonce(expression: string): string {
  let rest: string = expression.trim();
  if (rest.endsWith(';')) rest = rest.substring(0, rest.length - 1).trim();
  if (rest.length === 0 || rest.length > 4096) throw new Error('腾讯公开 nonce 长度无效');
  let result: string = '';
  let count: number = 0;
  while (rest.length > 0) {
    if (++count > 100) throw new Error('腾讯公开 nonce 分段超限');
    const literal: RegExpExecArray | null = /^("(?:[^"\\]|\\.)*")/.exec(rest);
    const calculation: RegExpExecArray | null = /^\(\+eval\(("(?:[^"\\]|\\.)*")\)\)\.toString\(\)/.exec(rest);
    if (literal) {
      result += JSON.parse(literal[1]) as string;
      rest = rest.substring(literal[0].length).trim();
    } else if (calculation) {
      result += arithmetic(JSON.parse(calculation[1]) as string);
      rest = rest.substring(calculation[0].length).trim();
    } else throw new Error('腾讯公开 nonce 含未支持的静态表达式');
    if (rest.length > 0) {
      if (!rest.startsWith('+')) throw new Error('腾讯公开 nonce 拼接语法无效');
      rest = rest.substring(1).trim();
      if (!rest) throw new Error('腾讯公开 nonce 拼接不完整');
    }
  }
  if (!/^[A-Za-z0-9.]+$/.test(result) || result.length > 2048) throw new Error('腾讯公开 nonce 格式无效');
  return result;
}
function pathOf(address: string): string {
  return address.startsWith(ORIGIN + '/') ? address.substring(ORIGIN.length) : address;
}
export function tencentBookId(address: string): number {
  const match: RegExpExecArray | null = /^\/Comic\/comicInfo\/id\/([1-9]\d{0,9})\/?$/.exec(pathOf(address));
  if (!match) throw new Error('腾讯作品地址无效');
  return Number(match[1]);
}
export function readTencentChapters(body: string, address: string): SourceChapter[] {
  const id: number = tencentBookId(address);
  const document: HtmlDocument = parseHtml(body);
  const entries: HtmlNode[] = querySelectorAll(document.root, '.chapter-page-all .works-chapter-item');
  if (entries.length === 0 || entries.length > 5000) throw new Error('腾讯公开目录无效或过大');
  const seen: Set<string> = new Set<string>();
  return entries.map((entry: HtmlNode, index: number): SourceChapter => {
    const link: HtmlNode | undefined = querySelectorAll(entry, 'a[href]')[0];
    const href: string = link?.attr('href') ?? '';
    const match: RegExpExecArray | null = /^\/ComicView\/index\/id\/([1-9]\d{0,9})\/cid\/([1-9]\d{0,9})$/.exec(href);
    if (!link || !match || Number(match[1]) !== id || seen.has(href)) throw new Error('腾讯目录章节归属无效');
    seen.add(href);
    const title: string = link.textContent().replace(/\s+/g, ' ').trim();
    if (!title) throw new Error('腾讯目录章节标题无效');
    return { remoteId: href, name: `${title}${querySelectorAll(entry, '.ui-icon-pay').length ? '（需授权）' : ''}`,
      chapterNumber: Number(/^\s*(\d+(?:\.\d+)?)/.exec(title)?.[1] ?? `${entries.length - index}`), url: ORIGIN + href };
  }).reverse();
}
export function readTencentPages(body: string, bookAddress: string, chapterAddress: string, responseAddress: string): string[] {
  const id: number = tencentBookId(bookAddress);
  const expected: string = pathOf(chapterAddress);
  const match: RegExpExecArray | null = /^\/ComicView\/index\/id\/([1-9]\d{0,9})\/cid\/([1-9]\d{0,9})$/.exec(expected);
  if (!match || Number(match[1]) !== id || responseAddress !== ORIGIN + expected) throw new Error('腾讯图片章节归属无效');
  const dataStart: number = body.lastIndexOf('var DATA =');
  const dataMatch: RegExpExecArray | null = /^var DATA =\s*'([A-Za-z0-9+/=]+)'/.exec(body.substring(dataStart));
  const nonceStart: number = body.lastIndexOf('window[');
  const nonceEnd: number = body.indexOf('</script>', nonceStart);
  const assignment: number = body.indexOf('] = ', nonceStart);
  if (dataStart < 0 || !dataMatch || dataMatch[1].length > 8 * 1024 * 1024 || nonceStart < 0 || nonceEnd < 0 || assignment < nonceStart || assignment > nonceEnd) throw new Error('腾讯公开页数据缺失');
  const noise: string[] = nonce(body.substring(assignment + 4, nonceEnd)).match(/\d+[a-zA-Z]+/g) ?? [];
  if (noise.length === 0 || noise.length > 100) throw new Error('腾讯公开数据噪声格式无效');
  let raw: string = dataMatch[1];
  for (let index: number = noise.length - 1; index >= 0; index--) {
    const offset: number = Number(/^\d+/.exec(noise[index])?.[0] ?? '') & 255;
    const length: number = noise[index].replace(/\d+/g, '').length;
    if (offset + length > raw.length) throw new Error('腾讯公开数据噪声越界');
    raw = raw.substring(0, offset) + raw.substring(offset + length);
  }
  const payload: Payload = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(new util.Base64Helper().decodeSync(raw))) as Payload;
  if (payload.comic?.id !== id || payload.chapter?.cid !== Number(match[2]) || payload.chapter.canRead !== true ||
    !Array.isArray(payload.picture) || payload.picture.length === 0 || payload.picture.length > 1000) throw new Error('腾讯游客无权阅读或页数据无效');
  const seen: Set<string> = new Set<string>();
  return payload.picture.map((item: Picture): string => {
    const url: string = item.url ?? '';
    if (!/^https:\/\/manhua\.acimg\.cn\/manhua_detail\/[A-Za-z0-9_./-]+\.(?:jpg|jpeg|png|webp)\/0$/.test(url) ||
      url.split('/').some((part: string): boolean => part === '.' || part === '..') || seen.has(url)) throw new Error('腾讯公开图片地址无效或重复');
    seen.add(url);
    return url;
  });
}

export function normalizeTencentDetailHref(href: string | undefined): string {
  if (typeof href !== 'string') return '';
  const match: RegExpExecArray | null = /^\/(?:comic\/index|Comic\/comicInfo)\/id\/([1-9]\d{0,9})$/.exec(href);
  return match ? `/Comic/comicInfo/id/${match[1]}` : '';
}
