import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument } from './HtmlDocument';
import { collapseWhitespace } from './LegadoRuleSyntax';

export const COMICABC_ORIGIN = 'https://www.8comic.com';
export const COMICABC_READER = 'https://articles.onemoreplace.tw';
const WORK = /^\/html\/([1-9]\d{0,8})\.html$/;
const READER = /^\/online\/new-([1-9]\d{0,8})\.html\?ch=(\d{1,5})([a-z]?)$/;
const CHAPTER = /^cview\('([1-9]\d{0,8})-(\d{1,5}[a-z]?)\.html',\d{1,3},0\);return false;$/;
const ALPHABET = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXY\uE033';
const RECORD_WIDTH = 47;

interface ReaderField {
  readonly offset: number;
  readonly length: number;
}

export function readComicAbcChapters(document: HtmlDocument, address: string): SourceChapter[] {
  const work = address.startsWith(COMICABC_ORIGIN + '/') ? WORK.exec(address.substring(COMICABC_ORIGIN.length)) : null;
  if (!work) throw new Error('無限動漫官方作品地址無效');
  const chapters: SourceChapter[] = [];
  const seen = new Set<string>();
  for (const link of document.selectAll('#chapters a, .comic_chapters a')) {
    const match = CHAPTER.exec(link.attr('onclick') ?? '');
    if (!match || match[1] !== work[1] || seen.has(match[2])) continue;
    const name = collapseWhitespace(link.textContent());
    if (!name || /🔒|需登入|需登錄|會員限定|付費解鎖|VIP限定/i.test(name)) continue;
    if (chapters.length >= 10000) throw new Error('無限動漫章節過多');
    seen.add(match[2]);
    const url = `${COMICABC_READER}/online/new-${work[1]}.html?ch=${match[2]}`;
    chapters.push({ remoteId: url, name, chapterNumber: Number.parseInt(match[2], 10), url });
  }
  if (chapters.length === 0) throw new Error('無限動漫暫無開放的章節');
  return chapters.reverse();
}

function letterPair(value: string): number {
  if (value.length !== 2) return -1;
  const second = ALPHABET.indexOf(value[1]);
  if (second < 0) return -1;
  if (value[0] === 'Z') return 8000 + second;
  const first = ALPHABET.indexOf(value[0]);
  return first >= 0 ? first * 52 + second : -1;
}

function readerFields(script: string, table: string): Map<string, ReaderField> {
  const constants = new Map<string, number>();
  const number = /var (\w+)=(4[689]);/g;
  let match = number.exec(script);
  while (match) {
    constants.set(match[1], Number(match[2]));
    match = number.exec(script);
  }
  const fields = new Map<string, ReaderField>();
  const extract = /var (\w+)=comicPair\(\w+\((\w+),i\*\((\w+)([+-][12])\)\+(\d+)(?:,(\d+))?\)\);/g;
  match = extract.exec(script);
  while (match) {
    const step = (constants.get(match[3]) ?? 0) + Number(match[4]);
    const offset = Number(match[5]);
    const length = Number(match[6] ?? '40');
    if (match[2] === table && step === RECORD_WIDTH && offset + length <= RECORD_WIDTH && length > 0) {
      fields.set(match[1], { offset, length });
    }
    match = extract.exec(script);
  }
  return fields;
}

export function readComicAbcPages(html: string, address: string): string[] {
  const target = address.startsWith(COMICABC_READER + '/') ? READER.exec(address.substring(COMICABC_READER.length)) : null;
  if (!target || html.length > 1000000) throw new Error('無限動漫公開閱讀地址無效');
  const scripts = /<script\s+language="javascript"\s*>([\s\S]*?)<\/script\s*>/gi;
  let script = '';
  let block = scripts.exec(html);
  while (block) {
    if (block[1].includes('$("#comics-pics").html(xx)')) {
      script = block[1].substring(0, block[1].indexOf('$("#comics-pics").html(xx)'));
      break;
    }
    block = scripts.exec(html);
  }
  if (!script || /var ti=(\d+);/.exec(script)?.[1] !== target[1]) throw new Error('無限動漫章節歸屬無效');
  const count = Number(/for \(var i=0;i<(\d{1,5});i\+\+\)\{/.exec(script)?.[1] ?? 0);
  if (count < 1 || count > 10000) throw new Error('無限動漫公開圖片表無效');
  const table = /var (\w+)='([A-Za-z0-9\uE033]+)';/g;
  let found = table.exec(script);
  while (found && found[2].length !== count * RECORD_WIDTH + 83) found = table.exec(script);
  if (!found) throw new Error('無限動漫公開圖片表缺少有效資料');
  const rows = found[2];
  if (rows.substring(rows.length - 71, rows.length - 47).toLowerCase() !== '696d67636f6d69632e6a7067') {
    throw new Error('無限動漫公開圖床格式未知');
  }
  const fields = readerFields(script, found[1]);
  const work = /if\((\w+)==ch &&\(part==''\|\|part==(\w+)\)\)/.exec(script);
  const images = /s="'\+([^\r\n]*)\+'" draggable/.exec(script)?.[1] ?? '';
  const issue = fields.get(work?.[1] ?? '');
  const part = fields.get(work?.[2] ?? '');
  const total = fields.get(/;ps=(\w+);if/.exec(script)?.[1] ?? '');
  const route = fields.get(/\((\w+),\s*0,\s*1\)/.exec(images)?.[1] ?? '');
  const nonce = fields.get(/\((\w+),mm\(j\),3\)/.exec(images)?.[1] ?? '');
  if (!issue || issue.length !== 2 || !part || part.length !== 1 || !total || total.length !== 2 ||
    !route || route.length !== 2 || !nonce || nonce.length !== 40) throw new Error('無限動漫公開頁碼欄位未知');
  for (let index = 0; index < count; index++) {
    const start = index * RECORD_WIDTH;
    const chapter = letterPair(rows.substring(start + issue.offset, start + issue.offset + 2));
    const suffix = rows.charAt(start + part.offset);
    if (chapter !== Number(target[2]) || (target[3] ? suffix !== target[3] : suffix !== '0')) continue;
    const length = letterPair(rows.substring(start + total.offset, start + total.offset + 2));
    const server = letterPair(rows.substring(start + route.offset, start + route.offset + 2)).toString();
    if (length < 1 || length > 1500 || !/^[1-9]\d$/.test(server)) throw new Error('無限動漫公開圖片目錄無效');
    const urls: string[] = [];
    const prefix = `https://img${server[0]}.8comic.com/${server[1]}/${target[1]}/${chapter}${target[3]}/`;
    for (let page = 0; page < length; page++) {
      const offset = start + nonce.offset + Math.floor(page / 10) % 10 + (page % 10) * 3;
      const key = rows.substring(offset, offset + 3);
      if (!/^[a-zA-Z0-9]{3}$/.test(key)) throw new Error('無限動漫頁圖檔名無效');
      urls.push(prefix + (page + 1).toString().padStart(3, '0') + '_' + key + '.jpg');
    }
    return urls;
  }
  throw new Error('無限動漫未找到該公開章節的頁圖');
}
