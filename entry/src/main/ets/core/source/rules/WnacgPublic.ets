import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';
import { collapseWhitespace } from './LegadoRuleSyntax';

const ORIGIN: string = 'https://www.wnacg.buzz';
const MAX_CHAPTERS: number = 1200;
const MAX_IMAGES: number = 2000;

function albumId(address: string): string {
  const path: string = address.startsWith('/') ? address : address.substring(ORIGIN.length);
  if (!address.startsWith('/') && !address.startsWith(ORIGIN + '/')) throw new Error('WNACG 公开来源无效');
  const match: RegExpExecArray | null = /^\/photos-index-aid-([1-9]\d*)\.html$/.exec(path);
  if (!match) throw new Error('WNACG 相册地址无效');
  return match[1];
}

function count(document: HtmlDocument, label: string, unit: string): number | undefined {
  const values: number[] = [];
  for (const node of document.selectAll('div.uwconn label')) {
    const match: RegExpExecArray | null = new RegExp('^' + label + '：([1-9]\\d*)\\s*' + unit + '$').exec(collapseWhitespace(node.textContent()));
    if (match) values.push(Number(match[1]));
  }
  if (values.length > 1) throw new Error('WNACG 数量字段冲突');
  return values[0];
}

export async function readWnacgChapters(remoteId: string, load: (url: string) => Promise<string>): Promise<SourceChapter[]> {
  const id: string = albumId(remoteId);
  const path: string = '/photos-index-aid-' + id + '.html';
  let document: HtmlDocument = parseHtml(await load(ORIGIN + path));
  const total: number | undefined = count(document, '章節', '話');
  if (total === undefined) {
    const pages: number | undefined = count(document, '頁數', 'P');
    if (pages === undefined || pages > MAX_IMAGES) throw new Error('WNACG 公开相册页数无效或超过2000页');
    return [{ remoteId: path, name: 'Ch. 1', chapterNumber: 1, url: ORIGIN + path }];
  }
  if (total > MAX_CHAPTERS) throw new Error('WNACG 合集超过支持的1200章');
  const chapters: SourceChapter[] = [];
  const seen: Set<string> = new Set<string>();
  for (let page: number = 1; page <= Math.ceil(total / 12); page++) {
    if (page > 1) document = parseHtml(await load(ORIGIN + '/photos-index-aid-' + id + '-page-' + page + '.html'));
    if (count(document, '章節', '話') !== total) throw new Error('WNACG 合集分页数量不一致');
    const nodes: HtmlNode[] = document.selectAll('div.sr_compact a.tagshow[data-chid]');
    if (nodes.length !== Math.min(12, total - chapters.length)) throw new Error('WNACG 合集分页目录不完整');
    for (const node of nodes) {
      const child: string = node.attr('data-chid') ?? '';
      const name: string = collapseWhitespace(node.textContent());
      if (!/^[1-9]\d*$/.test(child) || child === id || seen.has(child) || !name ||
        node.attr('href') !== '/photos-slide-aid-' + child + '-sid-' + id + '.html') throw new Error('WNACG 合集章节归属无效');
      seen.add(child);
      const childPath: string = '/photos-index-aid-' + child + '.html';
      chapters.push({ remoteId: childPath, name, chapterNumber: chapters.length + 1, url: ORIGIN + childPath });
    }
  }
  if (chapters.length !== total) throw new Error('WNACG 合集章节总数不完整');
  return chapters;
}

export async function readWnacgPages(remoteId: string, chapterRemoteId: string, load: (url: string) => Promise<string>): Promise<string[]> {
  const parent: string = albumId(remoteId);
  const id: string = albumId(chapterRemoteId);
  if (parent !== id) {
    const chapters: SourceChapter[] = await readWnacgChapters(remoteId, load);
    if (!chapters.some((chapter: SourceChapter): boolean => albumId(chapter.remoteId) === id)) throw new Error('WNACG 章节不属于此合集');
  }
  const detail: HtmlDocument = parseHtml(await load(ORIGIN + '/photos-index-aid-' + id + '.html'));
  const total: number | undefined = count(detail, '頁數', 'P');
  if (total === undefined || total > MAX_IMAGES || count(detail, '章節', '話') !== undefined) throw new Error('WNACG 公开页图数量无效或超过2000页');
  const raw: string = await load(ORIGIN + '/photos-gallery-aid-' + id + '.html');
  if (raw.length > 2000000) throw new Error('WNACG 图片列表响应过大');
  const lines: string[] = [];
  for (const line of raw.trim().split('\n')) {
    const match: RegExpExecArray | null = /^document\.writeln\((".*")\);$/.exec(line.trim());
    if (!match) throw new Error('WNACG 不支持的图片列表包装');
    const decoded = JSON.parse(match[1].replace(/\t/g, '\\t').replace(/\r/g, '\\r')) as Object;
    if (typeof decoded !== 'string') throw new Error('WNACG 图片列表不是字面字符串');
    lines.push(decoded as string);
  }
  const body: string = lines.join('\n');
  if (!/\bvar fast_img_host="";/.test(body)) throw new Error('WNACG 图片前缀无效');
  const maps: RegExpMatchArray | null = body.match(/\bvar imglist = \[[^\n]*\];/g);
  if (!maps || maps.length !== 1) throw new Error('WNACG 图片映射数量无效');
  const text: string = maps[0].substring('var imglist = ['.length, maps[0].length - 2);
  const entries: string[] = text.split('},{');
  const bookmark: string = ' url: fast_img_host+"/themes/weitu/images/bg/shoucang.jpg", caption: "喜歡紳士漫畫的同學請加入收藏哦！"}';
  if (entries[entries.length - 1] === bookmark) entries.pop();
  if (entries.length !== total) throw new Error('WNACG 完整图片数量不一致');
  const folder: string = '/data/' + id.substring(0, id.length - 2) + '/' + id.substring(id.length - 2) + '/';
  return entries.map((entry: string, index: number): string => {
    const item: string = entry.replace(/^\{/, '').replace(/\}$/, '');
    const match: RegExpExecArray | null = /^\s*url: fast_img_host\+"(\/\/img5\.wnimg2\.cfd\/data\/\d+\/\d{2}\/(\d{3,5})\.(?:jpeg|jpg|png|webp|gif)\?verify=\d{10}-[A-Za-z0-9_-]{43})", caption: "\[(\d{3,5})\]"\s*$/.exec(item);
    if (!match || !match[1].startsWith('//img5.wnimg2.cfd' + folder) || Number(match[2]) !== index + 1 || Number(match[3]) !== index + 1) throw new Error('WNACG 页图来源、相册归属或连续页序无效');
    return 'https:' + match[1];
  });
}
