import util from '@ohos.util';

const HIPMH_PREFIX: string = 'qM9';
const HIPMH_SUFFIX: string = 'Z7';
const HIPMH_MARKER_A: string = 'Vx';
const HIPMH_MARKER_B: string = 'pL0';
const HIPMH_CHUNK: number = 7;
const HIPMH_SRC_ALPHA: string = '_-9876543210abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
const HIPMH_DST_ALPHA: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
const DECOY_PRIME_A: number = (40503 << 16 | 31153) >>> 0;
const DECOY_PRIME_B: number = (34283 << 16 | 51819) >>> 0;

function decodeBase64UrlUtf8(encoded: string): string {
  const clean: string = encoded.replace(/\s+/g, '');
  if (clean.length === 0) return '';
  const bytes: number[] = [];
  for (let i = 0; i < clean.length; i += 4) {
    const c0: number = HIPMH_DST_ALPHA.indexOf(clean[i]);
    const c1: number = i + 1 < clean.length ? HIPMH_DST_ALPHA.indexOf(clean[i + 1]) : -1;
    const c2: number = i + 2 < clean.length && clean[i + 2] !== '=' ? HIPMH_DST_ALPHA.indexOf(clean[i + 2]) : -1;
    const c3: number = i + 3 < clean.length && clean[i + 3] !== '=' ? HIPMH_DST_ALPHA.indexOf(clean[i + 3]) : -1;
    if (c0 < 0 || c1 < 0) throw new Error('无效的嬉皮漫画图片编码');
    bytes.push((c0 << 2) | (c1 >> 4));
    if (c2 >= 0) bytes.push(((c1 & 0x0f) << 4) | (c2 >> 2));
    if (c3 >= 0) bytes.push(((c2 & 0x03) << 6) | c3);
  }
  return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(bytes));
}

export function decodeHipmhImageToken(token: string): string[] {
  if (!token.startsWith(HIPMH_PREFIX) || !token.endsWith(HIPMH_SUFFIX)) {
    throw new Error('嬉皮漫画章节图片格式无效（前缀校验失败）');
  }
  const inner: string = token.slice(HIPMH_PREFIX.length, token.length - HIPMH_SUFFIX.length);
  const payloadLen: number = inner.length - HIPMH_MARKER_A.length - HIPMH_MARKER_B.length;
  if (payloadLen <= 0) {
    throw new Error('嬉皮漫画章节图片格式无效（长度不足）');
  }
  const partC: number = Math.floor(payloadLen / 3);
  const partA: number = Math.floor((payloadLen - partC) / 2);
  const partB: number = payloadLen - partC - partA;
  const segA: string = inner.slice(0, partA);
  const markA: string = inner.slice(partA, partA + HIPMH_MARKER_A.length);
  const segB: string = inner.slice(partA + HIPMH_MARKER_A.length, partA + HIPMH_MARKER_A.length + partB);
  const markB: string = inner.slice(partA + HIPMH_MARKER_A.length + partB, partA + HIPMH_MARKER_A.length + partB + HIPMH_MARKER_B.length);
  const segC: string = inner.slice(partA + HIPMH_MARKER_A.length + partB + HIPMH_MARKER_B.length);
  if (markA !== HIPMH_MARKER_A || markB !== HIPMH_MARKER_B || segC.length !== partC) {
    throw new Error('嬉皮漫画章节图片格式无效（标记校验失败）');
  }
  const reordered: string = segC + segA + segB;
  let unchunked: string = '';
  for (let pos = 0, index = 0; pos < reordered.length; pos += HIPMH_CHUNK, index++) {
    const chunk: string = reordered.slice(pos, pos + HIPMH_CHUNK);
    unchunked += index % 2 !== 0 ? chunk.split('').reverse().join('') : chunk;
  }
  let mapped: string = '';
  for (let i = 0; i < unchunked.length; i++) {
    const idx: number = HIPMH_SRC_ALPHA.indexOf(unchunked[i]);
    if (idx < 0) throw new Error('嬉皮漫画章节图片字符集无效');
    mapped += HIPMH_DST_ALPHA[idx];
  }
  const decodedJson: string = decodeBase64UrlUtf8(mapped);
  const parsed: Object = JSON.parse(decodedJson) as Object;
  if (!Array.isArray(parsed)) throw new Error('嬉皮漫画章节图片列表格式无效');
  const urls: string[] = [];
  for (const item of parsed as Object[]) {
    if (typeof item === 'string' && item.trim().length > 0) urls.push(item.trim());
  }
  return urls;
}

function removeDecoyImage(items: string[], orderId: Object | undefined, sid: Object | undefined): string[] {
  if (items.length === 0) return items;
  const orderNum: number = typeof orderId === 'number' ? orderId : Number(orderId);
  const sidNum: number = typeof sid === 'number' ? sid : Number(sid);
  if (!Number.isFinite(orderNum) || orderNum < 0 || orderNum > 4294967295 ||
    !Number.isFinite(sidNum) || sidNum < 0 || sidNum > 4294967295) {
    return items;
  }
  const len: bigint = BigInt(items.length);
  const a: bigint = BigInt(Math.floor(sidNum) >>> 0) * BigInt(DECOY_PRIME_A);
  const b: bigint = len * BigInt(DECOY_PRIME_B);
  let mod: number = Number((a ^ b) % len);
  if (mod < 0) mod += items.length;
  const decoyIndex: number = Number(BigInt(Math.floor(orderNum) >>> 0) ^ BigInt(mod));
  if (decoyIndex < 0 || decoyIndex >= items.length) return items;
  const result: string[] = items.slice();
  result.splice(decoyIndex, 1);
  return result;
}

export function extractHipmhV2Pages(bodyJson: Object): string[] {
  const root: Record<string, Object | undefined> = bodyJson as Record<string, Object | undefined>;
  const dataObj: Object | undefined = root['data'];
  if (!dataObj || typeof dataObj !== 'object' || Array.isArray(dataObj)) {
    throw new Error('嬉皮漫画接口响应缺少 data 字段');
  }
  const data: Record<string, Object | undefined> = dataObj as Record<string, Object | undefined>;
  const rawImages: Object | undefined = data['images'];
  let decoded: string[] = [];
  if (typeof rawImages === 'string') {
    decoded = decodeHipmhImageToken(rawImages);
  } else if (Array.isArray(rawImages)) {
    for (const item of rawImages as Object[]) {
      if (typeof item === 'string' && item.trim().length > 0) decoded.push(item.trim());
    }
  }
  const cleaned: string[] = removeDecoyImage(decoded, data['order_id'], data['sid']);
  const lineNum: number = Number(data['line']);
  const imageOrigin: string = lineNum === 9 ? 'https://hip-tx-s1.s3imgs.top' : 'https://hip-tx-1.s3imgs.top';
  return cleaned.map((entry: string): string => {
    if (/^https?:\/\//i.test(entry)) return entry;
    return entry.startsWith('/') ? `${imageOrigin}${entry}` : `${imageOrigin}/${entry}`;
  });
}
