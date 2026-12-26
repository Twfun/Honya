import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails, SourceMangaPage } from '../SourceAdapterContracts';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';
import { parseJsonBody, selectJsonValues } from './JsonPathLite';

const SITE = 'https://namicomi.com';
const API = 'https://api.namicomi.com';
const UPLOADS = 'https://uploads.namicomi.com';
const ID = /^[A-Za-z0-9]{8}$/;
const IMAGE = /^[A-Za-z0-9_-]{1,150}\.(?:jpe?g|png|webp|gif|avif)$/i;
const INCLUDE_COVER = '?includes%5B%5D=cover_art';
const CATALOG_LIMIT = 20;
const CHAPTER_LIMIT = 50;
const MAX_CHAPTERS = 1000;

interface NamiFields {
  title?: Record<string, string>;
  description?: Record<string, string>;
  publicationStatus?: string;
  fileName?: string;
  locale?: string;
  state?: string;
  translatedLanguage?: string;
  workInProgress?: boolean;
  name?: string;
  chapter?: string;
  publishAt?: string;
  pages?: number;
}

interface NamiEntity {
  id: string;
  type: string;
  attributes?: NamiFields;
  relationships?: NamiEntity[];
}

interface NamiCollection {
  result: string;
  type: string;
  data: NamiEntity[];
  meta: NamiPagination;
}

interface NamiPagination {
  limit: number;
  offset: number;
  total: number;
}

interface NamiResponse {
  result: string;
  type: string;
  data?: NamiEntity;
}

interface NamiImage {
  filename: string;
}

interface NamiImageData {
  baseUrl: string;
  hash: string;
  source: NamiImage[];
}

interface NamiManifest {
  result: string;
  type: string;
  data?: NamiImageData;
}

export function namiComiWorkId(remoteId: string): string {
  return /^https:\/\/api\.namicomi\.com\/title\/([A-Za-z0-9]{8})(?:\?includes%5[Bb]%5[Dd]=cover_art)?$/
    .exec(remoteId)?.[1] ?? '';
}

export function namiComiWebAddress(remoteId: string): string {
  const id = namiComiWorkId(remoteId);
  return id ? SITE + '/t/' + id : '';
}

export class NamiComiPublic {
  private readonly language: string;
  private readonly sourceId: string;

  constructor(sourceId: string, language: string) {
    this.sourceId = sourceId;
    this.language = language.toLowerCase();
    if (this.language !== 'zh-hans' && this.language !== 'zh-hant') throw new Error('NamiComi 图源语言无效');
  }

  async list(page: number, query: string, recent: boolean, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    const offset = (page - 1) * CATALOG_LIMIT;
    const filter = query ? '&title=' + encodeURIComponent(query)
      : recent ? '&order%5BpublishedAt%5D=desc' : '&order%5Bviews%5D=desc';
    const address = '/title/search' + INCLUDE_COVER + '&availableTranslatedLanguages%5B%5D=' + this.language +
      '&limit=' + CATALOG_LIMIT + '&offset=' + offset + filter;
    const collection = await this.collection(address, CATALOG_LIMIT, offset, cancellation);
    const items = collection.data.filter((item: NamiEntity): boolean => item?.type === 'title' &&
      typeof item.id === 'string' && ID.test(item.id) && item.attributes?.state === 'published')
      .map((item: NamiEntity): SourceMangaDetails => this.describe(item));
    return { items, hasNextPage: offset + collection.data.length < collection.meta.total };
  }

  async details(remoteId: string, cancellation?: RequestCancellation): Promise<SourceMangaDetails> {
    const id = this.requireWorkId(remoteId);
    const series = await this.entity('/title/' + id + INCLUDE_COVER, id, 'title', cancellation);
    return this.describe(series);
  }

  async chapters(remoteId: string, cancellation?: RequestCancellation): Promise<SourceChapter[]> {
    const id = this.requireWorkId(remoteId);
    const chapters: SourceChapter[] = [];
    const seen = new Set<string>();
    let expectedTotal = -1;
    for (let offset = 0; offset < MAX_CHAPTERS; offset += CHAPTER_LIMIT) {
      const address = '/chapter?titleId=' + id + '&limit=' + CHAPTER_LIMIT + '&offset=' + offset +
        '&translatedLanguages%5B%5D=' + this.language + '&order%5Bchapter%5D=asc';
      const collection = await this.collection(address, CHAPTER_LIMIT, offset, cancellation);
      if (offset === 0) expectedTotal = collection.meta.total;
      if (collection.meta.total !== expectedTotal || expectedTotal > MAX_CHAPTERS) {
        throw new Error('NamiComi 章节目录不完整或超过支持上限，请重新打开作品');
      }
      for (const item of collection.data) {
        if (!this.isChapter(item, id) || seen.has(item.id)) throw new Error('NamiComi 章节归属、语言或标识无效');
        seen.add(item.id);
        if (item.attributes?.state !== 'published' || item.attributes?.workInProgress !== false) continue;
        const number = Number(item.attributes?.chapter ?? '');
        const published = Date.parse(item.attributes?.publishAt ?? '');
        chapters.push({
          remoteId: API + '/images/chapter/' + item.id + '?newQualities=true',
          name: item.attributes?.name || (number > 0 ? '第 ' + number + ' 话' : '第 ' + (chapters.length + 1) + ' 话'),
          chapterNumber: Number.isFinite(number) && number > 0 ? number : chapters.length + 1,
          dateUploaded: Number.isFinite(published) ? published : undefined,
          url: SITE + '/c/' + item.id
        });
      }
      if (offset + collection.data.length >= expectedTotal) break;
    }
    return chapters;
  }

  async pages(remoteId: string, chapterRemoteId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
    const workId = this.requireWorkId(remoteId);
    const id = /^https:\/\/api\.namicomi\.com\/images\/chapter\/([A-Za-z0-9]{8})\?newQualities=true$/
      .exec(chapterRemoteId)?.[1];
    if (!id) throw new Error('NamiComi 游客章节地址无效');
    const chapter = await this.entity('/chapter/' + id, id, 'chapter', cancellation);
    if (!this.isChapter(chapter, workId) || chapter.attributes?.state !== 'published' ||
      chapter.attributes?.workInProgress !== false) throw new Error('NamiComi 章节归属无效或尚未发布');
    const count = chapter.attributes?.pages ?? 0;
    if (!Number.isSafeInteger(count) || count < 1 || count > 1000) throw new Error('NamiComi 章节页数无效');

    const gate = await this.load('/gating/check', '{"entities":[{"entityId":"' + id + '","entityType":"chapter"}]}', cancellation);
    if (selectJsonValues(gate, '$.result')[0] !== 'ok' ||
      selectJsonValues(gate, '$.data.type')[0] !== 'entity_access_map' ||
      selectJsonValues(gate, '$.data.attributes.map.' + id)[0] !== true) throw new Error('NamiComi 此章节未开放游客阅读');

    const manifest = await this.load('/images/chapter/' + id + '?newQualities=true', '', cancellation) as NamiManifest;
    const images = manifest.data;
    if (manifest.result !== 'ok' || manifest.type !== 'image_data' || images?.baseUrl !== UPLOADS ||
      typeof images.hash !== 'string' || !/^[a-f0-9]{32}$/i.test(images.hash) ||
      !Array.isArray(images.source) || images.source.length !== count) throw new Error('NamiComi 页图目录不完整');
    const names = new Set<string>();
    const folder = UPLOADS + '/chapter/' + id + '/' + images.hash + '/source/';
    return images.source.map((image: NamiImage, index: number): PageDescriptor => {
      const name = image?.filename;
      if (typeof name !== 'string' || !IMAGE.test(name) || names.has(name)) throw new Error('NamiComi 页图名称无效');
      names.add(name);
      return { index, url: folder + name, headers: { 'Referer': SITE + '/' } };
    });
  }

  private isChapter(chapter: NamiEntity, workId: string): boolean {
    if (chapter?.type !== 'chapter' || typeof chapter.id !== 'string' || !ID.test(chapter.id) ||
      chapter.attributes?.translatedLanguage !== this.language || !Array.isArray(chapter.relationships)) return false;
    const owners = chapter.relationships.filter((item: NamiEntity): boolean => item?.type === 'title');
    return owners.length === 1 && owners[0].id === workId;
  }

  private requireWorkId(remoteId: string): string {
    const id = namiComiWorkId(remoteId);
    if (!id) throw new Error('NamiComi 官方作品地址无效');
    return id;
  }

  private describe(item: NamiEntity): SourceMangaDetails {
    const titles = item.attributes?.title;
    const title = titles?.[this.language] || titles?.['en'] || (titles ? Object.values(titles)[0] : '');
    const desc = item.attributes?.description;
    const covers = Array.isArray(item.relationships) ? item.relationships.filter((relation: NamiEntity): boolean =>
      relation?.type === 'cover_art' && IMAGE.test(relation.attributes?.fileName ?? '')) : [];
    const file = (covers.find((cover: NamiEntity): boolean => cover.attributes?.locale === this.language) ??
      covers[0])?.attributes?.fileName;
    return {
      sourceId: this.sourceId, remoteId: API + '/title/' + item.id + INCLUDE_COVER, title: title || 'NamiComi',
      description: desc?.[this.language] || desc?.['en'], detailUrl: SITE + '/t/' + item.id,
      coverUri: file ? UPLOADS + '/covers/' + item.id + '/' + file : undefined,
      status: item.attributes?.publicationStatus
    };
  }

  private async collection(path: string, limit: number, offset: number, cancellation?: RequestCancellation): Promise<NamiCollection> {
    const result = await this.load(path, '', cancellation) as NamiCollection;
    if (result.result !== 'ok' || result.type !== 'collection' || !Array.isArray(result.data) ||
      result.meta?.offset !== offset || result.meta.limit !== limit ||
      !Number.isSafeInteger(result.meta.total) || result.meta.total < 0 ||
      result.data.length !== Math.max(0, Math.min(limit, result.meta.total - offset))) {
      throw new Error('NamiComi 官方分页不完整');
    }
    return result;
  }

  private async entity(path: string, id: string, type: string, cancellation?: RequestCancellation): Promise<NamiEntity> {
    const result = await this.load(path, '', cancellation) as NamiResponse;
    if (result.result !== 'ok' || result.type !== 'entity' || result.data?.id !== id || result.data.type !== type) {
      throw new Error('NamiComi 官方数据无效');
    }
    return result.data;
  }

  private async load(path: string, body: string = '', cancellation?: RequestCancellation): Promise<Object> {
    const address = API + path;
    const headers: Record<string, string> = { 'Accept': 'application/json', 'Origin': SITE, 'Referer': SITE + '/' };
    if (body) headers['Content-Type'] = 'application/json';
    const response = await fetchText(new LegadoRequestSpec(address, body ? 'POST' : 'GET', headers, body),
      undefined, (origin: string): boolean => origin === API, undefined, undefined, cancellation);
    const json = parseJsonBody(response.body);
    if (response.url !== address || !json || typeof json !== 'object' || Array.isArray(json)) {
      throw new Error('NamiComi 官方游客响应无效');
    }
    return json;
  }
}
