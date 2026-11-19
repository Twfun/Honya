import { parseHttpUrl } from './LegadoHttp';

const SITE: string = 'https://h-comic.com';
const MEDIA: string = 'https://h-comic.link/api/nh/';
interface SvelteNode { readonly type: string; readonly data: Object[]; }
interface SvelteResponse { readonly type: string; readonly nodes: Array<SvelteNode | null>; }
interface HComicItem {
  readonly id: string;
  readonly title: string;
  readonly author: string;
  readonly tags: string;
  readonly pageCount: number;
  readonly uploaded: number;
  readonly url: string;
  readonly cover: string;
  readonly images: string[];
}
interface HComicView { readonly items: HComicItem[]; }

export function normalizeHComicPublic(address: string, body: string): string {
  const target = parseHttpUrl(address);
  const detailId: RegExpExecArray | null = /^\/comics\/([1-9]\d*)\/1\/__data\.json$/.exec(target.pathname);
  const detail: boolean = detailId !== null;
  if (target.origin !== SITE || (target.pathname !== '/__data.json' && !detail)) throw new Error('H-Comic 公开数据来源无效');
  const response = JSON.parse(body) as SvelteResponse;
  if (response.type !== 'data' || !Array.isArray(response.nodes) || response.nodes.length !== 2 || response.nodes[0] !== null ||
    !response.nodes[1] || response.nodes[1].type !== 'data') throw new Error('H-Comic 数据节点类型无效');
  const data: Object[] = response.nodes[1].data;
  if (!Array.isArray(data) || data.length < 2 || data.length > 100000) throw new Error('H-Comic 引用数组数量无效');
  const root: Record<string, Object> = record(data[0]);
  if (detail !== (root['comic'] !== undefined) || (!detail && root['comics'] === undefined)) throw new Error('H-Comic 目录或详情数据无效');
  const indices: Object[] = detail ? [root['comic']] : list(reference(data, root['comics']));
  if (indices.length > 100) throw new Error('H-Comic 单页目录数量无效');
  const items: HComicItem[] = indices.map((index: Object): HComicItem => readItem(data, index, detail));
  if (detailId && (items.length !== 1 || items[0].id !== detailId[1])) throw new Error('H-Comic 作品标识与请求不匹配');
  const result: HComicView = { items };
  return JSON.stringify(result);
}

function readItem(data: Object[], index: Object, withImages: boolean): HComicItem {
  const fields: Record<string, Object> = record(reference(data, index));
  const id: string = text(reference(data, fields['id']));
  const mediaId: string = text(reference(data, fields['media_id']));
  const source: string = text(reference(data, fields['comic_source']));
  const titleFields: Record<string, Object> = record(reference(data, fields['title']));
  const title: string = text(reference(data, titleFields['display']));
  const count = reference(data, fields['num_pages']);
  const uploaded = reference(data, fields['upload_date']);
  if (!/^[1-9]\d*$/.test(id) || !/^[1-9]\d*$/.test(mediaId) || source !== 'nh' || title.length === 0 || title.length > 2000 ||
    typeof count !== 'number' || !Number.isSafeInteger(count) || count < 1 || count > 1000 ||
    typeof uploaded !== 'number' || !Number.isSafeInteger(uploaded) || uploaded < 0) throw new Error('H-Comic 作品或页数格式无效');
  const tagIndices: Object[] = list(reference(data, fields['tags']));
  if (tagIndices.length > 256) throw new Error('H-Comic 标签数量无效');
  const authors: string[] = [];
  const tags: string[] = [];
  for (const tagIndex of tagIndices) {
    const tag: Record<string, Object> = record(reference(data, tagIndex));
    const type: string = text(reference(data, tag['type']));
    const name: string = text(reference(data, tag[tag['name_zh'] !== undefined ? 'name_zh' : 'name']));
    if (type === 'artist') authors.push(name);
    else tags.push(name);
  }
  const images: string[] = [];
  if (withImages) for (let page: number = 1; page <= count; page++) images.push(MEDIA + mediaId + '/pages/' + page);
  return { id, title, author: authors.join(', '), tags: tags.join(', '), pageCount: count, uploaded: uploaded * 1000,
    url: '/comics/' + id + '/1/__data.json', cover: MEDIA + mediaId, images };
}

function reference(data: Object[], value: Object | undefined): Object {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0 || value >= data.length) throw new Error('H-Comic 数据引用越界或类型无效');
  return data[value];
}
function record(value: Object | undefined): Record<string, Object> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('H-Comic 对象节点类型无效');
  return value as Record<string, Object>;
}
function list(value: Object): Object[] {
  if (!Array.isArray(value)) throw new Error('H-Comic 列表节点类型无效');
  return value as Object[];
}
function text(value: Object): string {
  if (typeof value !== 'string') throw new Error('H-Comic 字符串节点类型无效');
  return value;
}
