import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { selectJsonValues, parseJsonBody, evaluateJsonValue } from './JsonPathLite';
import { fetchText, LegadoRequestSpec, parseHttpUrl, RequestCancellation } from './LegadoHttp';

export const KOMIIC_ORIGIN: string = 'https://komiic.com';
export const KOMIIC_API: string = KOMIIC_ORIGIN + '/api/query';
const COMIC: RegExp = /^\/comic\/([1-9]\d*)$/;
const CHAPTER: RegExp = /^\/comic\/([1-9]\d*)\/chapter\/([1-9]\d*)$/;
const IMAGE_KEY: RegExp = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const COMIC_FIELDS: string = 'id title description status imageUrl authors {id name} categories {id name} warnings';

interface KomiicVariables {
  readonly keyword?: string;
  readonly comicId?: string;
  readonly chapterId?: string;
  readonly pagination?: KomiicPagination;
}

interface KomiicPagination {
  readonly limit: number;
  readonly offset: number;
  readonly orderBy: string;
  readonly asc: boolean;
  readonly status: string;
}

function komiicPath(address: string): string {
  const parsed = parseHttpUrl(address, KOMIIC_ORIGIN);
  if (parsed.origin !== KOMIIC_ORIGIN || parsed.search || address.includes('#')) {
    throw new Error('Komiic 官方地址无效');
  }
  return parsed.pathname;
}

function komiicComicId(remoteId: string): string {
  const comic: RegExpExecArray | null = COMIC.exec(komiicPath(remoteId));
  if (!comic) throw new Error('Komiic 作品地址无效');
  return comic[1];
}

async function queryKomiic(operationName: string, query: string, variables: KomiicVariables,
  cancellation?: RequestCancellation): Promise<string> {
  const headers: Record<string, string> = {};
  headers['Content-Type'] = 'application/json';
  headers['X-Requested-With'] = 'XMLHttpRequest';
  headers['Origin'] = KOMIIC_ORIGIN;
  headers['Referer'] = KOMIIC_ORIGIN + '/';
  const body: string = JSON.stringify({ operationName, query, variables });
  const response = await fetchText(new LegadoRequestSpec(KOMIIC_API, 'POST', headers, body), undefined,
    (origin: string): boolean => origin === KOMIIC_ORIGIN, undefined, undefined, cancellation);
  const json: Object | undefined = parseJsonBody(response.body);
  if (response.url !== KOMIIC_API || !json || selectJsonValues(json, '$.errors[*]').length > 0 ||
    selectJsonValues(json, '$.data').length !== 1) throw new Error('Komiic 公开接口响应无效');
  return response.body;
}

export function searchKomiic(query: string, cancellation?: RequestCancellation): Promise<string> {
  return queryKomiic('searchComicsAndAuthors', 'query searchComicsAndAuthors($keyword: String!) { ' +
    'searchComicsAndAuthors(keyword: $keyword) { comics { ' + COMIC_FIELDS + ' } } }', { keyword: query }, cancellation);
}

export function exploreKomiic(page: number, recent: boolean, cancellation?: RequestCancellation): Promise<string> {
  const operation = recent ? 'recentUpdate' : 'hotComics';
  return queryKomiic('commonQuery', 'query commonQuery($pagination: Pagination!) { comics: ' + operation +
    '(pagination: $pagination) { ' + COMIC_FIELDS + ' } }',
    { pagination: { limit: 30, offset: (page - 1) * 30, orderBy: recent ? 'DATE_UPDATED' : 'MONTH_VIEWS',
      asc: false, status: '' } }, cancellation);
}

export async function loadKomiicDetails(remoteId: string, cancellation?: RequestCancellation): Promise<string> {
  const id: string = komiicComicId(remoteId);
  const body: string = await queryKomiic('mangaQuery', 'query mangaQuery($comicId: ID!) { ' +
    'comicById(comicId: $comicId) { ' + COMIC_FIELDS + ' } }', { comicId: id }, cancellation);
  const json: Object | undefined = parseJsonBody(body);
  if (!json || selectJsonValues(json, '$.data.comicById.id')[0] !== id) throw new Error('Komiic 作品响应不匹配');
  return body;
}

export async function readKomiicChapters(remoteId: string, cancellation?: RequestCancellation): Promise<SourceChapter[]> {
  const id: string = komiicComicId(remoteId);
  const body: string = await queryKomiic('mangaQuery', 'query mangaQuery($comicId: ID!) { ' +
    'comicById(comicId: $comicId) { id } chaptersByComicId(comicId: $comicId) { id serial type size dateCreated } }',
    { comicId: id }, cancellation);
  const json: Object | undefined = parseJsonBody(body);
  if (!json || selectJsonValues(json, '$.data.comicById.id')[0] !== id) throw new Error('Komiic 目录与作品不匹配');
  const seen: Set<string> = new Set<string>();
  const chapters: SourceChapter[] = [];
  for (const row of selectJsonValues(json, '$.data.chaptersByComicId[*]')) {
    const chapterId: string = evaluateJsonValue(row, '$.id')[0] ?? '';
    const serial: string = evaluateJsonValue(row, '$.serial')[0] ?? '';
    const kind: string = evaluateJsonValue(row, '$.type')[0] ?? '';
    const size: string = evaluateJsonValue(row, '$.size')[0] ?? '';
    const date: number = Date.parse(evaluateJsonValue(row, '$.dateCreated')[0] ?? '');
    if (!/^[1-9]\d*$/.test(chapterId) || !serial || seen.has(chapterId)) throw new Error('Komiic 目录章节标识无效');
    seen.add(chapterId);
    const address: string = '/comic/' + id + '/chapter/' + chapterId;
    const name: string = kind === 'chapter' ? '第 ' + serial + ' 話' : kind === 'book' ? '第 ' + serial + ' 卷' : serial;
    const number: number = Number(serial);
    chapters.push({ remoteId: address, url: KOMIIC_ORIGIN + address + '/images/all', name,
      scanlator: size ? size + 'P' : undefined, chapterNumber: Number.isFinite(number) ? number : -1,
      dateUploaded: Number.isFinite(date) ? date : undefined });
  }
  return chapters.sort((left: SourceChapter, right: SourceChapter): number => {
    const kindOrder: number = Number(right.name.endsWith(' 卷')) - Number(left.name.endsWith(' 卷'));
    return kindOrder || right.chapterNumber - left.chapterNumber;
  });
}

export async function readKomiicPages(remoteId: string, chapterRemoteId: string,
  cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
  const comicId: string = komiicComicId(remoteId);
  const chapter: RegExpExecArray | null = CHAPTER.exec(komiicPath(chapterRemoteId));
  if (!chapter || chapter[1] !== comicId) throw new Error('Komiic 章节不属于当前作品');
  const chapterId: string = chapter[2];
  const body: string = await queryKomiic('publicReader', 'query publicReader($comicId: ID!, $chapterId: ID!) { ' +
    'chaptersByComicId(comicId: $comicId) { id size } imagesByChapterId(chapterId: $chapterId) { kid } }',
    { comicId, chapterId }, cancellation);
  const json: Object | undefined = parseJsonBody(body);
  if (!json) throw new Error('Komiic 游客页图响应无效');
  const row: Object | undefined = selectJsonValues(json, '$.data.chaptersByComicId[*]').find((item: Object): boolean =>
    selectJsonValues(item, '$.id')[0] === chapterId);
  const size: Object | undefined = row ? selectJsonValues(row, '$.size')[0] : undefined;
  const keys: Object[] = selectJsonValues(json, '$.data.imagesByChapterId[*].kid');
  if (keys.length === 0 || size !== keys.length || new Set<Object>(keys).size !== keys.length) {
    throw new Error('Komiic 游客页图数量或归属无效');
  }
  return keys.map((key: Object, index: number): PageDescriptor => {
    if (typeof key !== 'string' || !IMAGE_KEY.test(key)) throw new Error('Komiic 游客页图标识无效');
    const headers: Record<string, string> = {};
    headers['Accept'] = '*/*';
    headers['Referer'] = KOMIIC_ORIGIN + chapter[0] + '/page/' + (index + 1);
    return { index, url: KOMIIC_ORIGIN + '/api/image/' + key, headers };
  });
}
