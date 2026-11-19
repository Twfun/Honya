import { HtmlDocument, HtmlNode } from './HtmlDocument';
import { collapseWhitespace, evaluateText } from './LegadoRuleSyntax';
import { resolveUrl } from './LegadoHttp';

const MAX_PAGES: number = 2000;

export function readHentaiFoxPages(document: HtmlDocument, address: string): string[] {
  const gallery: RegExpExecArray | null = /^https:\/\/hentaifox\.com\/gallery\/([1-9]\d*)\/?$/.exec(address);
  if (!gallery) throw new Error('HentaiFox 图集地址无效');
  const totalText: string = inputValue(document, 'load_pages');
  const directory: string = inputValue(document, 'load_dir');
  const media: string = inputValue(document, 'load_id');
  if (!/^[1-9]\d*$/.test(totalText) || !/^\d{3}$/.test(directory) || !/^[1-9]\d*$/.test(media) ||
    inputValue(document, 'gallery_id') !== gallery[1]) throw new Error('HentaiFox 图集标识无效');
  const total: number = Number(totalText);
  if (total > MAX_PAGES) throw new Error('HentaiFox 图集超过支持的2000页');
  const cover: string = evaluateText([document.root], '@css:div.cover img@src', new Map<string, string>());
  const folder: string = 'https://i3.hentaifox.com/' + directory + '/' + media + '/';
  if (cover !== folder + 'cover.jpg') throw new Error('HentaiFox 封面与媒体目录不一致');
  const maps: string[] = [];
  for (const script of document.selectAll('script')) {
    const pattern: RegExp = /\bvar\s+g_th\s*=\s*\$\.parseJSON\('(\{[^']+\})'\)/g;
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(script.textContent())) !== null) maps.push(match[1]);
  }
  if (maps.length !== 1) throw new Error('HentaiFox 原图映射数量无效');
  const map = JSON.parse(maps[0]) as Record<string, Object>;
  return readMimeMap(map, total, folder);
}

function readMimeMap(map: Record<string, Object>, total: number, folder: string): string[] {
  if (!map || typeof map !== 'object' || Array.isArray(map) || Object.keys(map).length !== total) throw new Error('公开图集 原图映射不完整');
  const images: string[] = [];
  const extensions: Record<string, string> = {};
  extensions['j'] = 'jpg';
  extensions['w'] = 'webp';
  extensions['p'] = 'png';
  extensions['g'] = 'gif';
  extensions['b'] = 'bmp';
  for (let page: number = 1; page <= total; page++) {
    const value = map[String(page)];
    const format: RegExpExecArray | null = typeof value === 'string' ? /^(j|w|p|g|b),[1-9]\d{0,5},[1-9]\d{0,5}$/.exec(value) : null;
    if (!format) throw new Error('公开图集 页图格式或连续页序无效');
    images.push(folder + page + '.' + extensions[format[1]]);
  }
  return images;
}

export function readNHentaiToPages(document: HtmlDocument, address: string): string[] {
  const gallery: RegExpExecArray | null = /^https:\/\/nhentai\.to\/g\/([1-9]\d*)\/?$/.exec(address);
  if (!gallery) throw new Error('NHentai.to 图集地址无效');
  const counts: number[] = [];
  for (const field of document.selectAll('#info .tag-container.field-name')) {
    const match: RegExpExecArray | null = /^Pages:\s*(\d+)$/.exec(collapseWhitespace(field.textContent()));
    if (match) counts.push(Number(match[1]));
  }
  if (counts.length !== 1 || counts[0] < 1 || counts[0] > MAX_PAGES) throw new Error('NHentai.to 图集总数无效（支持1至2000页）');
  const cover: string = evaluateText([document.root], '@css:#cover img@data-src||@css:#cover img@src', new Map<string, string>()).split('\n')[0];
  const media: RegExpExecArray | null = /^https:\/\/supercdn\.site\/galleries\/([1-9]\d*)\/cover\.webp$/.exec(cover);
  if (!media) throw new Error('NHentai.to 媒体来源无效');
  const folder: string = 'https://supercdn.site/galleries/' + media[1] + '/';
  const thumbs: HtmlNode[] = document.selectAll('#thumbnail-container a.gallerythumb');
  if (thumbs.length !== counts[0]) throw new Error('NHentai.to 图集页图目录不完整');
  return thumbs.map((thumb: HtmlNode, index: number): string => {
    const target: string = resolveUrl(address, thumb.attr('href') ?? '').replace(/\/$/, '');
    const image: string = evaluateText([thumb], '@css:img@data-src||@css:noscript img@src', new Map<string, string>());
    if (target !== 'https://nhentai.to/g/' + gallery[1] + '/' + (index + 1) || image !== folder + (index + 1) + 't.webp') {
      throw new Error('NHentai.to 页图归属或连续页序无效');
    }
    return folder + (index + 1) + '.webp';
  });
}

export function readNHentaiXxxPages(document: HtmlDocument, address: string): string[] {
  const gallery: RegExpExecArray | null = /^https:\/\/nhentai\.xxx\/g\/([1-9]\d*)\/?$/.exec(address);
  if (!gallery) throw new Error('NHentai.xxx 图集地址无效');
  const totalText: string = inputValue(document, 'load_pages');
  const server: string = inputValue(document, 'load_server');
  const directory: string = inputValue(document, 'load_dir');
  const media: string = inputValue(document, 'load_id');
  if (!/^[1-9]\d*$/.test(totalText) || !/^[1-5]$/.test(server) || !/^\d{3}$/.test(directory) ||
    !/^[a-z0-9]{10}$/.test(media) || inputValue(document, 'gallery_id') !== gallery[1]) throw new Error('NHentai.xxx 图集标识无效');
  const total: number = Number(totalText);
  if (total > MAX_PAGES) throw new Error('NHentai.xxx 图集超过支持的2000页');
  const folder: string = 'https://i' + server + '.nhentaimg.com/' + directory + '/' + media + '/';
  const cover: string = evaluateText([document.root], '@css:div.cover img@src', new Map<string, string>());
  if (cover !== folder + 'cover.jpg') throw new Error('NHentai.xxx 封面与媒体目录不一致');
  const maps: string[] = [];
  for (const script of document.selectAll('script')) {
    const pattern: RegExp = /\bvar\s+g_th\s*=\s*\$\.parseJSON\('(\{[^']+\})'\)/g;
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(script.textContent())) !== null) maps.push(match[1]);
  }
  if (maps.length !== 1) throw new Error('NHentai.xxx 原图映射数量无效');
  const map = JSON.parse(maps[0]) as Record<string, Object>;
  if (!map || typeof map !== 'object' || Array.isArray(map)) throw new Error('NHentai.xxx 原图映射无效');
  return readMimeMap(map['fl'] as Record<string, Object>, total, folder);
}

export function readHentaiNamePages(document: HtmlDocument, address: string): string[] {
  const gallery: RegExpExecArray | null = /^https:\/\/www\.hentai\.name\/g\/([1-9]\d{0,8})\/?$/.exec(address);
  if (!gallery) throw new Error('Hentai.name 图集地址无效');
  const totals: number[] = [];
  for (const node of document.selectAll('#bigcontainer div')) {
    const match: RegExpExecArray | null = /^([1-9]\d*) pages?$/.exec(collapseWhitespace(node.textContent()));
    if (match) totals.push(Number(match[1]));
  }
  if (totals.length !== 1 || totals[0] > MAX_PAGES) throw new Error('Hentai.name 图集页数无效或超过2000页');
  const loaders: RegExpExecArray[] = [];
  for (const script of document.selectAll('script')) {
    const pattern: RegExp = /\blet\s+imagesCount\s*=\s*([1-9]\d*)\s*;\s*let\s+galleryId\s*=\s*([1-9]\d*)\s*;\s*let\s+limit\s*=\s*100\s*;/g;
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(script.textContent())) !== null) loaders.push(match);
  }
  if (loaders.length !== 1 || Number(loaders[0][1]) !== totals[0] || loaders[0][2] !== gallery[1]) {
    throw new Error('Hentai.name 公开缩略目录总数或作品标识不匹配');
  }
  const padded: string = gallery[1].padStart(9, '0');
  const folder: string = `https://pics.hentai.name/${padded.substring(0, 3)}/${padded.substring(3, 6)}/${gallery[1]}/`;
  const cover: string = evaluateText([document.root], '@css:#cover img@src', new Map<string, string>());
  if (cover !== folder + 'poster.webp') throw new Error('Hentai.name 封面与图集目录不匹配');
  const thumbs: HtmlNode[] = document.selectAll('a.gallerythumb');
  if (thumbs.length !== Math.min(totals[0], 100)) throw new Error('Hentai.name 初始页图目录不完整');
  for (let index: number = 0; index < thumbs.length; index++) {
    const target: string = resolveUrl(address, thumbs[index].attr('href') ?? '');
    const image: string = evaluateText([thumbs[index]], '@css:img@src', new Map<string, string>());
    if (target !== `https://www.hentai.name/g/${gallery[1]}/${index + 1}/` || image !== folder + (index + 1) + '_thumb.webp') {
      throw new Error('Hentai.name 页图归属或连续页序无效');
    }
  }
  const pages: string[] = [];
  for (let page: number = 1; page <= totals[0]; page++) pages.push(folder + page + '.webp');
  return pages;
}

function inputValue(document: HtmlDocument, name: string): string {
  const inputs: HtmlNode[] = document.selectAll('input[id="' + name + '"]');
  const value: string = inputs[0]?.attr('value') ?? '';
  if (inputs.length === 0 || inputs.some((node: HtmlNode): boolean => node.attr('value') !== value)) throw new Error('HentaiFox 图集字段缺失或冲突');
  return value;
}
