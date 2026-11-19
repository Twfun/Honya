import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml, querySelectorAll } from './HtmlDocument';
import { HttpCookieSession, LegadoRequestSpec, resolveUrl } from './LegadoHttp';

export const NAISHO_ORIGIN: string = 'https://naisho.moe';
const GALLERY: RegExp = /^https:\/\/naisho\.moe\/g\/[a-z0-9]{6,16}$/;
const MEDIA: RegExp = /^https:\/\/s\d{1,2}\.naisho\.moe\/(\d{4,11})\/(\d{4})-[a-f0-9]{8}-[a-z0-9]{8}\.(?:jpe?g|png|gif|webp|avif)$/i;

interface NaishoGrid {
  url: string;
  page: number;
  update: string;
  token: string;
  snapshot: string;
  hasMore: boolean;
}

interface NaishoIsland {
  name: string;
  mode: string;
}

interface NaishoMetadata {
  island: NaishoIsland | null;
}

interface NaishoCall {
  method: string;
  params: string[];
  metadata: NaishoMetadata;
}

interface NaishoComponentRequest {
  snapshot: string;
  updates: Record<string, string>;
  calls: NaishoCall[];
}

interface NaishoUpdate {
  _token: string;
  components: NaishoComponentRequest[];
}

interface NaishoPost {
  slug: string;
  name: string;
  cover?: string;
}

interface NaishoEffect {
  name: string;
  params: Record<string, Object>;
}

interface NaishoResponse {
  snapshot: string;
  effects: NaishoEffects;
}

interface NaishoEffects {
  islandFragments?: string[];
  dispatches?: NaishoEffect[];
}

interface NaishoWire {
  components: NaishoResponse[];
}

interface NaishoSnapshot {
  data?: NaishoGridData;
  memo?: NaishoMemo;
}

interface NaishoGridData {
  hasMore?: boolean;
}

interface NaishoMemo {
  islands?: NaishoIsland[];
}

interface NaishoPage {
  src: string;
}

export class NaishoPublicClient {
  private readonly session: HttpCookieSession = new HttpCookieSession(NAISHO_ORIGIN);
  private grid?: NaishoGrid;
  private availableAt: number = 0;
  private readonly sourceId: string;

  constructor(sourceId: string) {
    this.sourceId = sourceId;
  }

  async search(query: string, page: number): Promise<SourceMangaPage> {
    const text: string = query.trim();
    if (!Number.isSafeInteger(page) || page < 1) throw new Error('Naisho 游客页码无效');
    const address: string = NAISHO_ORIGIN + '/g' + (text ? '?search=' + encodeURIComponent(text) : '');
    let state: NaishoGrid;
    let lazy: string = '';
    if (this.grid?.url === address && this.grid.page === page - 1) {
      state = this.grid;
    } else {
      if (page > 20) return { items: [], hasNextPage: false };
      const open: HtmlDocument = await this.open(address);
      const bootstrap: HtmlNode | undefined = open.selectAll('[wire:name="post-grid"]')[0];
      state = this.readBootstrap(open, bootstrap, address);
      lazy = /__lazyLoad\('([^']+)'\)/.exec(bootstrap?.attr('x-init') ?? '')?.[1] ?? '';
      if (!lazy || lazy.length > 10000) throw new Error('Naisho 游客目录初始状态无效');
    }
    let items: SourceMangaResult[] = [];
    while (state.page < page && state.hasMore) {
      const call: NaishoCall = state.page === 0 ? { method: '__lazyLoad', params: [lazy], metadata: { island: null } } :
        { method: 'loadMore', params: [], metadata: { island: null } };
      const reply: NaishoResponse = await this.update(state, call);
      const posts: NaishoEffect | undefined = reply.effects.dispatches?.find((entry: NaishoEffect): boolean => entry.name === 'posts-loaded');
      const rows: NaishoPost[] | undefined = posts?.params['items'] as NaishoPost[] | undefined;
      const info: NaishoSnapshot = JSON.parse(reply.snapshot) as NaishoSnapshot;
      if (!Array.isArray(rows) || rows.length > 100 || typeof info?.data?.hasMore !== 'boolean') {
        throw new Error('Naisho 未返回公开游客目录');
      }
      items = rows.map((post: NaishoPost): SourceMangaResult => this.result('/g/' + post.slug, post.name, post.cover ?? ''));
      state = { url: address, page: state.page + 1, update: state.update, token: state.token,
        snapshot: reply.snapshot, hasMore: info.data.hasMore };
    }
    this.grid = state;
    return { items: state.page === page ? items : [], hasNextPage: state.hasMore };
  }

  async trending(page: number): Promise<SourceMangaPage> {
    if (page !== 1) return { items: [], hasNextPage: false };
    const address: string = NAISHO_ORIGIN + '/trending';
    const doc: HtmlDocument = await this.open(address);
    const state: NaishoGrid = this.readBootstrap(doc, doc.selectAll('[wire:name="pages::trending"]')[0], address);
    const snapshot: NaishoSnapshot = JSON.parse(state.snapshot) as NaishoSnapshot;
    const island: string = snapshot.memo?.islands?.[0]?.name ?? '';
    if (!/^[a-z0-9_.:-]{1,128}$/i.test(island)) throw new Error('Naisho 热门组件状态无效');
    const call: NaishoCall = { method: '__lazyLoadIsland', params: [], metadata: { island: { name: island, mode: 'morph' } } };
    const reply: NaishoResponse = await this.update(state, call);
    const fragments: string[] | undefined = reply.effects.islandFragments;
    if (!Array.isArray(fragments) || fragments.length === 0 || fragments.length > 10) throw new Error('Naisho 热门结果无效');
    const items: SourceMangaResult[] = [];
    for (const fragment of fragments) {
      for (const card of parseHtml(fragment).selectAll('div[wire:key^="post-"]')) {
        const a: HtmlNode | undefined = querySelectorAll(card, 'a[title]')[0];
        const img: HtmlNode | undefined = querySelectorAll(card, 'img')[0];
        if (a) items.push(this.result(a.attr('href') ?? '', a.attr('title') ?? '', img?.attr('src') ?? ''));
      }
    }
    return { items, hasNextPage: false };
  }

  private result(href: string, title: string, cover: string): SourceMangaResult {
    const address: string = resolveUrl(NAISHO_ORIGIN + '/', href);
    if (!GALLERY.test(address) || typeof title !== 'string' || !title.trim()) throw new Error('Naisho 游客图集标识无效');
    const image: string = resolveUrl(NAISHO_ORIGIN, cover);
    return { remoteId: address, sourceId: this.sourceId, title, detailUrl: address, coverUri: MEDIA.test(image) ? image : undefined };
  }

  private async open(address: string): Promise<HtmlDocument> {
    const reply = await this.session.fetch(new LegadoRequestSpec(address, 'GET', { 'Accept': 'text/html' }, ''));
    if (reply.url !== address) throw new Error('Naisho 官网游客地址重定向无效');
    return parseHtml(reply.body);
  }

  private readBootstrap(doc: HtmlDocument, node: HtmlNode | undefined, url: string): NaishoGrid {
    const settings: HtmlNode | undefined = doc.selectAll('script[data-update-uri]')[0];
    const update: string = resolveUrl(url, settings?.attr('data-update-uri') ?? '');
    const token: string = settings?.attr('data-csrf') ?? '';
    const snapshot: string = node?.attr('wire:snapshot') ?? '';
    if (!/^https:\/\/naisho\.moe\/livewire-[0-9a-f]{6,32}\/update$/.test(update) ||
      !/^[a-zA-Z0-9]{20,100}$/.test(token) || !snapshot.startsWith('{') || snapshot.length > 500000) {
      throw new Error('Naisho 官方游客会话无法初始化');
    }
    return { url, page: 0, update, token, snapshot, hasMore: true };
  }

  private async update(state: NaishoGrid, call: NaishoCall): Promise<NaishoResponse> {
    const scheduled: number = Math.max(Date.now(), this.availableAt);
    this.availableAt = scheduled + 4000;
    const wait: number = scheduled - Date.now();
    if (wait > 0) await new Promise<void>((resolve: () => void) => setTimeout(resolve, wait));
    const headers: Record<string, string> = { 'Accept': 'application/json', 'Content-Type': 'application/json',
      'X-Livewire': '1', 'Origin': NAISHO_ORIGIN, 'Referer': state.url };
    const body: NaishoUpdate = { _token: state.token, components: [{ snapshot: state.snapshot, updates: {}, calls: [call] }] };
    const reply = await this.session.fetch(new LegadoRequestSpec(state.update, 'POST', headers, JSON.stringify(body)));
    const data: NaishoWire = JSON.parse(reply.body) as NaishoWire;
    const result: NaishoResponse | undefined = data?.components?.[0];
    if (reply.url !== state.update || data?.components?.length !== 1 || !result?.effects || !result.snapshot || result.snapshot.length > 500000) {
      throw new Error('Naisho 官方游客会话返回无效');
    }
    return result;
  }
}

export function readNaishoChapters(doc: HtmlDocument, address: string): SourceChapter[] {
  if (!GALLERY.test(address)) throw new Error('Naisho 公开图集地址无效');
  const chapter: string = address + '/1';
  const title: string = doc.selectAll('article header h1')[0]?.textContent().trim() ?? '';
  const guestReader: boolean = doc.selectAll('article [x-data]').some((node: HtmlNode): boolean => {
    const declaration: string = node.attr('x-data') ?? '';
    return /\bisAuthenticated:\s*false\b/.test(declaration) && declaration.includes("'" + address + "/PLACEHOLDER'");
  });
  if (!title || !guestReader) {
    throw new Error('Naisho 作品没有开放游客阅读的章目');
  }
  return [{ remoteId: chapter, name: title, chapterNumber: 1, url: chapter }];
}

export function readNaishoPages(doc: HtmlDocument, address: string, chapter: string): PageDescriptor[] {
  if (!GALLERY.test(address) || chapter !== address + '/1') throw new Error('Naisho 公开章节归属无效');
  const reader: HtmlNode | undefined = doc.selectAll('[wire:name="pages::post-reader"]')[0];
  const source: string = /pages:\s*JSON\.parse\('([^']*)'\)/.exec(reader?.attr('x-data') ?? '')?.[1] ?? '';
  if (!source || source.length > 500000) throw new Error('Naisho 未返回公开图片清单');
  const pages: NaishoPage[] = JSON.parse(JSON.parse('"' + source + '"') as string) as NaishoPage[];
  if (!Array.isArray(pages) || pages.length === 0 || pages.length > 2000) throw new Error('Naisho 公开图集页数无效');
  const folder: string = MEDIA.exec(pages[0]?.src ?? '')?.[1] ?? '';
  return pages.map((page: NaishoPage, index: number): PageDescriptor => {
    const match: RegExpExecArray | null = MEDIA.exec(page?.src ?? '');
    if (!match || match[1] !== folder || Number(match[2]) !== index + 1) throw new Error('Naisho 公开图片来源或页序无效');
    return { index, url: page.src, headers: { 'Referer': NAISHO_ORIGIN + '/' } };
  });
}
