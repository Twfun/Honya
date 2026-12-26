export const KUAIKAN_ORIGIN: string = 'https://www.kuaikanmanhua.com';

export function kuaikanTopicId(address: string): string {
  return /^https:\/\/www\.kuaikanmanhua\.com\/web\/topic\/([1-9]\d*)\/?$/.exec(address)?.[1] ?? '';
}

export function kuaikanChapterId(address: string): string {
  return /^https:\/\/www\.kuaikanmanhua\.com\/(?:web\/comic|webs\/comic-next)\/([1-9]\d*)\/?$/.exec(address)?.[1] ?? '';
}

export interface KuaikanChapter {
  readonly id: number;
  readonly title: string;
  readonly accessible: boolean;
}

type SsrRecord = Record<string, Object | undefined>;

const MAX_PAYLOAD = 2 * 1024 * 1024;
const STRING_TOKEN: RegExp = /"(?:\\.|[^"\\])*"/g;
const DATA_TOKEN: RegExp = /"(?:\\.|[^"\\])*"|Array\(\d+\)|[A-Za-z_$][\w$]*/g;
const MEDIA_URL: RegExp = /^https:\/\/[a-z0-9-]+\.kkmh\.com\/[^\s\\#]+$/i;

class KuaikanSsr {
  private readonly body: string;
  private readonly aliases: Map<string, string> = new Map<string, string>();

  constructor(html: string) {
    const marker: string = 'window.__NUXT__=';
    const start: number = html.indexOf(marker);
    const end: number = start < 0 ? -1 : html.indexOf('</script>', start);
    if (end < 0 || end - start > MAX_PAYLOAD) throw new Error('快看公开目录缺少可读取的数据');
    const envelope: string = html.substring(start + marker.length, end).trim();
    const prefix: RegExpExecArray | null = /^\(function\(([A-Za-z0-9_$,]*)\)\{/.exec(envelope);
    const separator: number = envelope.lastIndexOf('}(');
    if (!prefix || separator <= prefix[0].length || !/\)\);?$/.test(envelope)) {
      throw new Error('快看公开目录格式不受支持');
    }

    const parameters: string[] = prefix[1].split(',');
    const raw: string = envelope.substring(separator + 2).replace(/\)\);?$/, '');
    const args: Object[] = JSON.parse('[' + raw.replace(DATA_TOKEN, (token: string): string =>
      token.startsWith('Array(') ? 'null' : token) + ']') as Object[];
    if (parameters.length !== args.length) throw new Error('快看公开目录参数格式不受支持');
    for (let index: number = 0; index < parameters.length; index++) {
      this.aliases.set(parameters[index], JSON.stringify(args[index]));
    }
    this.body = envelope.substring(prefix[0].length, separator);
  }

  readProperty(key: string, kind: string): Object {
    const masked: string = this.body.replace(STRING_TOKEN, (token: string): string => ' '.repeat(token.length));
    const delimiter: string = kind === '[' ? '\\[' : '\\{';
    const field: RegExpExecArray | null = new RegExp(`[{,]\\s*${key}\\s*:\\s*${delimiter}`).exec(masked);
    if (!field) throw new Error('快看公开数据缺少目录或页图');
    const from: number = field.index + field[0].length - 1;
    const close: string = kind === '[' ? ']' : '}';
    let depth: number = 0;
    for (let index: number = from; index < masked.length; index++) {
      if (masked[index] === kind) depth++;
      else if (masked[index] === close && --depth === 0) return this.readLiteral(this.body.substring(from, index + 1));
    }
    throw new Error('快看公开数据不完整');
  }

  private readLiteral(text: string): Object {
    const json: string = text.replace(DATA_TOKEN, (token: string, offset: number): string => {
      if (token.startsWith('"')) return token;
      if (token.startsWith('Array(')) return 'null';
      if (/^\s*:/.test(text.substring(offset + token.length, offset + token.length + 16))) return JSON.stringify(token);
      if (token === 'true' || token === 'false' || token === 'null') return token;
      const value: string | undefined = this.aliases.get(token);
      if (value === undefined) throw new Error('快看公开数据包含不支持的值');
      return value;
    });
    return JSON.parse(json) as Object;
  }
}

function guestCanRead(entry: SsrRecord): boolean {
  return entry['is_free'] === true && entry['is_pay_comic'] === false &&
    entry['need_vip'] === false && entry['locked'] === false && entry['is_vip_exclusive'] === false;
}

export function readKuaikanChapters(html: string): KuaikanChapter[] {
  const data: Object = new KuaikanSsr(html).readProperty('comics', '[');
  if (!Array.isArray(data) || data.length > 5000) throw new Error('快看公开章节目录无效');
  const chapters: KuaikanChapter[] = [];
  for (const raw of data as Object[]) {
    const chapter: SsrRecord = raw as SsrRecord;
    const id = chapter?.['id'];
    const title = chapter?.['title'];
    if (typeof id === 'number' && Number.isSafeInteger(id) && id > 0 && typeof title === 'string' && title.trim()) {
      chapters.push({ id, title, accessible: guestCanRead(chapter) });
    }
  }
  return chapters;
}

export function readKuaikanPages(html: string, chapterId: string): string[] {
  const data: SsrRecord = new KuaikanSsr(html).readProperty('comic_info', '{') as SsrRecord;
  if (String(data['id']) !== chapterId || !guestCanRead(data)) throw new Error('快看游客无权阅读此章');
  const fields: Object | undefined = data['comic_images'];
  if (!Array.isArray(fields) || fields.length === 0 || fields.length > 1000) throw new Error('快看公开页图目录无效');
  const urls: string[] = [];
  for (const raw of fields as Object[]) {
    const media: SsrRecord = raw as SsrRecord;
    const url = media?.['url'];
    if (typeof url !== 'string' || !MEDIA_URL.test(url)) throw new Error('快看公开页图地址无效');
    urls.push(url);
  }
  return urls;
}
