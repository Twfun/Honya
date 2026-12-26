import { rcp } from '@kit.RemoteCommunicationKit';
import http from '@ohos.net.http';
import url from '@ohos.url';
import util from '@ohos.util';
import { interpolate } from './LegadoRuleSyntax';

export const DEFAULT_USER_AGENT: string =
  'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36';
let sourceUserAgent: string = DEFAULT_USER_AGENT;

export interface SourceDohProvider {
  readonly id: number;
  readonly label: string;
  readonly endpoint?: string;
}

export const SOURCE_DOH_PROVIDERS: SourceDohProvider[] = [
  { id: -1, label: '关闭' },
  { id: 1, label: 'Cloudflare', endpoint: 'https://cloudflare-dns.com/dns-query' },
  { id: 2, label: 'Google', endpoint: 'https://dns.google/dns-query' },
  { id: 3, label: 'AdGuard', endpoint: 'https://dns-unfiltered.adguard.com/dns-query' },
  { id: 4, label: 'Quad9', endpoint: 'https://dns.quad9.net/dns-query' },
  { id: 5, label: 'AliDNS', endpoint: 'https://dns.alidns.com/dns-query' },
  { id: 6, label: 'DNSPod', endpoint: 'https://doh.pub/dns-query' },
  { id: 7, label: '360', endpoint: 'https://doh.360.cn/dns-query' },
  { id: 8, label: 'Quad101', endpoint: 'https://dns.twnic.tw/dns-query' },
  { id: 10, label: 'Control D', endpoint: 'https://freedns.controld.com/p0' },
  { id: 11, label: 'Njalla', endpoint: 'https://dns.njal.la/dns-query' },
  { id: 12, label: 'Shecan', endpoint: 'https://free.shecan.ir/dns-query' }
];
let sourceDohProvider: SourceDohProvider = SOURCE_DOH_PROVIDERS[0];

export function getSourceDohProvider(): number { return sourceDohProvider.id; }
export function getSourceDohEndpoint(): string | undefined { return sourceDohProvider.endpoint; }

export function setSourceDohProvider(id: number): void {
  sourceDohProvider = SOURCE_DOH_PROVIDERS.find((provider: SourceDohProvider): boolean => provider.id === id) ??
    SOURCE_DOH_PROVIDERS[0];
}

export interface SourceHttpLoggingOptions {
  readonly verbose: boolean;
  readonly redact: boolean;
}

let httpLogging: SourceHttpLoggingOptions = { verbose: false, redact: true };

const SAFE_HEADER_VALUES: string[] = [
  'accept', 'accept-encoding', 'accept-language', 'cache-control', 'content-encoding',
  'content-length', 'content-type', 'user-agent'
];

export function setSourceHttpLogging(options: SourceHttpLoggingOptions): void {
  httpLogging = options;
}

export function logSourceHttp(message: string, headers?: Object): void {
  if (!httpLogging.verbose) return;
  console.info(`[MihonHttp] ${message}`);
  if (!headers) return;
  const values = headers as Record<string, string>;
  for (const name of Object.keys(values).slice(0, 40)) {
    if (!/^[a-z0-9-]{1,80}$/i.test(name)) continue;
    const key = name.toLowerCase();
    const authVisible = !httpLogging.redact && (key === 'authorization' || key === 'auth');
    const value = values[name];
    const safeValue = (SAFE_HEADER_VALUES.includes(key) || authVisible) && typeof value === 'string'
      ? value.replace(/[\x00-\x1f\x7f]/g, ' ').slice(0, 256) : '██';
    console.info(`[MihonHttp] ${name}: ${safeValue}`);
  }
}

export function normalizeSourceUserAgent(value: string): string {
  const normalized = value.trim();
  if (!normalized || /[^\t\x20-\x7e]/.test(value)) throw new Error('User Agent 字符串无效');
  return normalized;
}

export function getSourceUserAgent(): string { return sourceUserAgent; }

export function setSourceUserAgent(value: string): void {
  sourceUserAgent = normalizeSourceUserAgent(value);
}

function sourceUserAgentHeader(headers: Record<string, string>): string {
  return Object.keys(headers).find((key: string): boolean => key.toLowerCase() === 'user-agent') ?? 'User-Agent';
}

export class LegadoRequestSpec {
  readonly url: string;
  readonly method: string;
  readonly headers: Record<string, string>;
  readonly body: string;
  readonly charset?: string;

  constructor(url: string, method: string, headers: Record<string, string>, body: string, charset?: string) {
    this.url = url;
    this.method = method;
    this.headers = headers;
    this.body = body;
    this.charset = charset;
  }
}

interface RequestOptions {
  method?: string;
  body?: string;
  headers?: Record<string, string>;
  charset?: string;
}

const MAX_DOCUMENT_BYTES: number = 5 * 1024 * 1024;
const MAX_DOCUMENT_REDIRECTS: number = 5;

interface LegadoTextResponse {
  readonly url: string;
  readonly body: string;
}

export class HttpTransportError extends Error {
  constructor(message: string) { super(message); }
}

export class IncompleteHttpTransferError extends HttpTransportError {}

interface NativeHttpError {
  readonly code?: number;
  readonly message?: string;
}

export interface HopResponse {
  readonly responseCode: number;
  readonly header: Object;
  readonly result?: string | Object | ArrayBuffer;
}

export class HttpResponseError extends Error implements HopResponse {
  readonly responseCode: number;
  readonly header: Record<string, string>;

  constructor(origin: string, response: HopResponse) {
    super(`规则源请求失败：HTTP ${response.responseCode}（${origin}）`);
    this.responseCode = response.responseCode;
    this.header = {
      'date': httpResponseHeader(response, 'date'),
      'retry-after': httpResponseHeader(response, 'retry-after'),
      'x-ratelimit-retry-after': httpResponseHeader(response, 'x-ratelimit-retry-after')
    };
  }
}

export function isHttpRedirect(status: number): boolean {
  return status === 301 || status === 302 || status === 303 || status === 307 || status === 308;
}

export function httpResponseHeader(response: HopResponse, name: string): string {
  return httpHeader(response.header, name);
}

function parseHttpDate(header: string): number {
  if (!/^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*[, ]/i.test(header)) return Number.NaN;
  return Date.parse(header.includes(',') ? header : `${header} GMT`);
}

export function httpResponseTime(response: HopResponse): number {
  const time = parseHttpDate(httpResponseHeader(response, 'date'));
  return Number.isFinite(time) ? time : Date.now();
}

export function retryAfterMilliseconds(response: HopResponse): number | undefined {
  const header = httpResponseHeader(response, 'retry-after');
  if (/^\d+$/.test(header)) {
    const delay = Number(header) * 1000;
    return Number.isSafeInteger(Date.now() + delay) ? delay : undefined;
  }
  const time = parseHttpDate(header);
  return Number.isFinite(time) ? Math.max(0, time - httpResponseTime(response)) : undefined;
}

function httpHeader(raw: Object, name: string): string {
  const headers = raw as Record<string, string>;
  if (!headers) return '';
  const key = Object.keys(headers).find((candidate: string): boolean => candidate.toLowerCase() === name.toLowerCase());
  const value = key === undefined ? undefined : headers[key];
  return typeof value === 'string' ? value.trim() : '';
}

export function parseHttpUrl(address: string, base?: string): url.URL {
  // url.URL.parseURL is declared @throws BusinessError 10200002 (Invalid url
  // string). Keep the SDK call inside try so ArkTS does not demand special
  // handling, and map both parse failures and unsafe schemes to one message.
  let target: url.URL;
  try {
    const request: string = base && address.trim().startsWith('?')
      ? base.split(/[?#]/)[0] + address.trim() : address;
    target = url.URL.parseURL(request, base);
  } catch (_) {
    throw new Error('不支持的 HTTP 地址或地址包含凭据');
  }
  if ((target.protocol !== 'https:' && target.protocol !== 'http:') || target.username || target.password) {
    throw new Error('不支持的 HTTP 地址或地址包含凭据');
  }
  target.hash = '';
  return target;
}

export function publicWebAddress(address: string, preserveFragment: boolean = false): string {
  try {
    const link = parseHttpUrl(address);
    const sensitiveKey = /^(?:(?:(?:access|refresh|id)[_-]?)?token|auth(?:orization)?|api[_-]?key|key|pass(?:word)?|session(?:id)?|sign(?:ature)?)$/i;
    let sensitive = false;
    const checkKey = (_value: string, key: string): void => { if (sensitiveKey.test(key)) sensitive = true; };
    link.params.forEach(checkKey);
    if (sensitive) return '';
    const fragmentIndex = preserveFragment ? address.indexOf('#') : -1;
    if (fragmentIndex >= 0) {
      const fragment = address.substring(fragmentIndex + 1);
      if (fragment.includes('=')) new url.URLParams(fragment.replace(/\?/g, '&')).forEach(checkKey);
      if (!sensitive) link.hash = fragment;
    }
    return link.href;
  } catch (_) {
    return '';
  }
}

export function publicWebUsesDomStorage(address: string): boolean {
  return address.startsWith('https://h5.mangatoon.mobi/') || address.startsWith('https://www.creative-comic.tw/');
}

/** Reuse the path only across an explicitly mapped origin. */
export function rebaseMappedHttpPath(address: string, oldOrigin: string, targetOrigin: string): string {
  if (!/^https?:\/\//i.test(address)) return address;
  const parsed = parseHttpUrl(address);
  if (parsed.origin === targetOrigin) return parsed.href;
  if (parsed.origin !== oldOrigin || parsed.search.length > 0) {
    throw new Error('映射来源仅支持同路径且不含查询参数的旧地址');
  }
  return targetOrigin + parsed.pathname;
}

export function resolveHttpRedirect(currentUrl: string, location: string,
  isAllowedOrigin?: (origin: string) => boolean): string {
  if (!location.trim()) throw new Error('HTTP 重定向缺少 Location');
  const current = parseHttpUrl(currentUrl);
  const target = parseHttpUrl(location, current.href);
  if (target.origin !== current.origin) {
    if (!(target.protocol === 'https:' && isAllowedOrigin && isAllowedOrigin(target.origin))) {
      throw new Error('HTTP 重定向离开原站点，已阻止');
    }
  }
  return target.href;
}

export function headersForOtherOrigin(headers: Record<string, string>, referer: string): Record<string, string> {
  const result: Record<string, string> = {};
  for (const key of Object.keys(headers)) {
    if (['accept', 'accept-language', 'user-agent'].includes(key.toLowerCase())) result[key] = headers[key];
  }
  const origin = originOf(referer);
  if (origin) result['Referer'] = `${origin}/`;
  return result;
}

class HttpHopConnection {
  private readonly request: http.HttpRequest = http.createHttp();
  private redirect?: http.HttpResponse;
  private location: string = '';

  constructor(useCookies: boolean = false) {
    try {
      if (useCookies) this.request.enableAutoCookie(true);
      const chain = new http.HttpInterceptorChain();
      // Stop at the platform interceptor before validating Location and sending the next hop.
      const interceptor: http.HttpInterceptor = {
        interceptorType: http.InterceptorType.REDIRECTION,
        interceptorHandle: (_request: http.HttpRequestContext, response: http.HttpResponse): Promise<boolean> => {
          if (isHttpRedirect(response.responseCode)) this.redirect = response;
          return Promise.resolve(false);
        }
      };
      if (chain.addChain([interceptor]) && chain.apply(this.request)) {
        this.request.on('headersReceive', (headers: Object): void => {
          this.location = httpHeader(headers, 'location');
        });
        return;
      }
    } catch (_) {
      // Do not issue requests if interception could not be set up.
    }
    this.destroy();
    throw new Error('无法初始化 HTTP 会话');
  }

  async send(address: string, options: http.HttpRequestOptions, beforeSend?: () => void): Promise<HopResponse> {
    beforeSend?.();
    const target = parseHttpUrl(address);
    const headers = (options.header ?? {}) as Record<string, string>;
    const userAgent = sourceUserAgentHeader(headers);
    if (!headers[userAgent]?.trim()) {
      const updated: Record<string, string> = {};
      for (const key of Object.keys(headers)) updated[key] = headers[key];
      updated[userAgent] = sourceUserAgent;
      options.header = updated;
    }
    options.dnsOverHttps = sourceDohProvider.endpoint;
    options.maxRedirects = 0;
    this.redirect = undefined;
    this.location = '';
    const get = options.customMethod ? options.customMethod.toUpperCase() === 'GET' :
      options.method === undefined || options.method === http.RequestMethod.GET;
    const started = Date.now();
    const method = options.customMethod ?? options.method ?? http.RequestMethod.GET;
    const safeMethod = /^[a-z]{1,16}$/i.test(method) ? method.toUpperCase() : 'HTTP';
    const targetLabel = `${safeMethod} ${target.origin}`;
    logSourceHttp(`→ ${targetLabel}`, options.header);
    let responseCode: number | undefined;
    let responseHeaders: Object | undefined;
    let errorCode: number | undefined;
    try {
      const response = await this.request.request(target.href, options).catch((error: Error) => {
        const code = Number((error as NativeHttpError).code ?? 0);
        if (!options.dnsOverHttps || this.redirect ||
          !([2300006, 2300007].includes(code) || (get && code === 2300028))) throw error;
        beforeSend?.();
        options.dnsOverHttps = undefined;
        logSourceHttp(`使用系统 DNS 重试 ${targetLabel}`);
        return this.request.request(target.href, options);
      });
      const result = this.redirect ?? response;
      responseCode = result.responseCode;
      responseHeaders = result.header;
      return result;
    } catch (error) {
      beforeSend?.();
      const redirect = this.redirect as http.HttpResponse | undefined;
      if (redirect) {
        responseCode = redirect.responseCode;
        responseHeaders = redirect.header;
        return redirect;
      }
      const nativeError = error as NativeHttpError;
      const code = Number(nativeError.code ?? 0);
      errorCode = code || undefined;
      if (get && code === 2300047 && this.location) {
        const header: Record<string, string> = { 'location': this.location };
        responseCode = 302;
        responseHeaders = header;
        return { responseCode, header };
      }
      const message = `错误码 ${nativeError.code ?? 'unknown'}`;
      if (code === 2300018) {
        throw new IncompleteHttpTransferError(`响应传输中断（${target.origin}，${message}）`);
      }
      if ([2300006, 2300007, 2300028, 2300052, 2300055, 2300056].includes(code)) {
        throw new HttpTransportError(`无法连接 ${target.origin}（${message}）`);
      }
      throw new Error(`HTTP 请求失败（${target.origin}，${message}）`);
    } finally {
      const elapsed = Date.now() - started;
      if (responseCode !== undefined) logSourceHttp(`← ${responseCode} ${targetLabel} (${elapsed} ms)`, responseHeaders);
      else logSourceHttp(`← 失败 ${errorCode ?? 'unknown'} ${targetLabel} (${elapsed} ms)`);
    }
  }

  destroy(): void {
    this.request.destroy();
  }
}

export class RequestCancellation {
  private readonly listeners: Set<() => void> = new Set();
  private stopped: boolean = false;

  get cancelled(): boolean { return this.stopped; }

  throwIfCancelled(): void {
    if (this.stopped) throw new Error('请求已取消');
  }

  subscribe(listener: () => void): () => void {
    if (this.stopped) listener();
    else this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  }

  wait(delay: number): Promise<void> {
    return new Promise<void>((resolve: () => void, reject: (error: Error) => void) => {
      const timer = setTimeout((): void => {
        unsubscribe();
        resolve();
      }, delay);
      const unsubscribe = this.subscribe((): void => {
        clearTimeout(timer);
        reject(new Error('请求已取消'));
      });
    });
  }

  cancel(): void {
    if (this.stopped) return;
    this.stopped = true;
    this.listeners.forEach((listener: () => void) => { listener(); });
    this.listeners.clear();
  }
}

export async function requestHttpHop(address: string, options: http.HttpRequestOptions,
  beforeSend?: () => void, cancellation?: RequestCancellation): Promise<HopResponse> {
  cancellation?.throwIfCancelled();
  const connection = new HttpHopConnection();
  let destroyed = false;
  const destroy = (): void => {
    if (destroyed) return;
    destroyed = true;
    connection.destroy();
  };
  let unsubscribe: (() => void) | undefined;
  try {
    if (!cancellation) return await connection.send(address, options, beforeSend);
    return await new Promise<HopResponse>((resolve: (response: HopResponse) => void, reject: (error: Error) => void) => {
      unsubscribe = cancellation.subscribe(() => {
        reject(new Error('请求已取消'));
        destroy();
      });
      connection.send(address, options, () => {
        cancellation.throwIfCancelled();
        beforeSend?.();
      }).then(resolve, reject);
    });
  } finally {
    unsubscribe?.();
    destroy();
  }
}

export async function requestCancellableHop(address: string, options: http.HttpRequestOptions,
  cancellation: RequestCancellation, beforeSend?: () => void, subject: string = '规则源',
  useDoh: boolean = true): Promise<HopResponse> {
  cancellation.throwIfCancelled();
  beforeSend?.();
  const target = parseHttpUrl(address);
  const method = options.method === http.RequestMethod.POST ? 'POST' : 'GET';
  const content = method === 'POST' ? options.extraData as string : undefined;
  const request = new rcp.Request(target.href, method, options.header as Record<string, string>, content);
  const maxBytes = options.maxLimit ?? MAX_DOCUMENT_BYTES;
  const chunks: ArrayBuffer[] = [];
  let size = 0;
  let oversized = false;
  const started = Date.now();
  const label = `${method} ${target.origin}`;
  const endpoint = useDoh ? getSourceDohEndpoint() : undefined;
  const configuration: rcp.Configuration = {
    transfer: { autoRedirect: false, timeout: { connectMs: options.connectTimeout, transferMs: options.readTimeout } }
  };
  if (endpoint) configuration.dns = { dnsOverHttps: { url: endpoint } };
  let session: rcp.Session;
  try { session = rcp.createSession({ requestConfiguration: configuration }); }
  catch (error) { throw error instanceof Error ? error : new Error(`${subject}网络会话创建失败`); }
  const cancel = (): void => { try { session.cancel(request); } catch (_) {} };
  configuration.tracing = {
    httpEventsHandler: {
      onDataReceive: (data: ArrayBuffer): void => {
        if (oversized || cancellation.cancelled) return;
        if (size + data.byteLength > maxBytes) {
          oversized = true;
          cancel();
          return;
        }
        size += data.byteLength;
        chunks.push(data);
      }
    }
  };
  request.configuration = configuration;
  const unsubscribe = cancellation.subscribe(cancel);
  try {
    logSourceHttp(`→ ${label}`, options.header);
    const response = await session.fetch(request);
    cancellation.throwIfCancelled();
    if (oversized || (response.body?.byteLength ?? 0) > maxBytes) throw new Error(`${subject}响应超出大小限制`);
    const normalized: Record<string, string> = {};
    for (const key of Object.keys(response.headers)) {
      const value = response.headers[key];
      if (typeof value === 'string') normalized[key] = value;
      else if (value && value.length > 0) normalized[key] = value[0];
    }
    logSourceHttp(`← ${response.statusCode} ${label} (${Date.now() - started} ms)`, normalized);
    if (size === 0) return { responseCode: response.statusCode, header: normalized, result: response.body ?? new ArrayBuffer(0) };
    const body = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
      body.set(new Uint8Array(chunk), offset);
      offset += chunk.byteLength;
    }
    return { responseCode: response.statusCode, header: normalized, result: body.buffer };
  } catch (error) {
    cancellation.throwIfCancelled();
    if (oversized) throw new Error(`${subject}响应超出大小限制`);
    const native = error as NativeHttpError;
    const code = Number(native.code ?? 0);
    logSourceHttp(`← 失败 ${native.code ?? 'unknown'} ${label} (${Date.now() - started} ms)`);
    const message = native.message || `${subject}请求失败`;
    const retryDns = endpoint && ([1007900006, 1007900007].includes(code) || (method === 'GET' && code === 1007900028));
    if (!retryDns) {
      if (code === 1007900018) throw new IncompleteHttpTransferError(`${subject}传输中断 ${target.origin}（${message}）`);
      if ([1007900006, 1007900007, 1007900028, 1007900052, 1007900055, 1007900056].includes(code)) {
        throw new HttpTransportError(`无法连接${subject}站点 ${target.origin}（${message}）`);
      }
      throw new Error(message);
    }
  } finally {
    unsubscribe();
    session.close();
  }
  logSourceHttp(`使用系统 DNS 重试 ${label}`);
  return requestCancellableHop(address, options, cancellation, beforeSend, subject, false);
}

export class HttpCookieSession {
  private readonly origin: string;
  private connection?: HttpHopConnection;
  private pending: Promise<void> = Promise.resolve();

  constructor(address: string) {
    this.origin = parseHttpUrl(address).origin;
  }

  fetch(spec: LegadoRequestSpec): Promise<LegadoTextResponse> {
    const operation = this.pending.then(async (): Promise<LegadoTextResponse> => {
      if (parseHttpUrl(spec.url).origin !== this.origin) throw new Error('Cookie 会话请求超出原站点');
      if (!this.connection) this.connection = new HttpHopConnection(true);
      return fetchDocument(spec, this.connection);
    });
    this.pending = operation.then((): void => {}, (): void => {});
    return operation;
  }

  clear(): Promise<void> {
    const operation = this.pending.then((): void => {
      this.connection?.destroy();
      this.connection = undefined;
    });
    this.pending = operation.catch((): void => {});
    return operation;
  }
}

interface CatalogRequest {
  readonly cancellation?: RequestCancellation;
  readonly result: Promise<LegadoTextResponse>;
}

const catalogRequests = new Map<string, CatalogRequest>();

/** Fetches one document and returns its final URL for resolving links. */
export function fetchText(spec: LegadoRequestSpec, session?: HttpCookieSession,
  isAllowedOrigin?: (origin: string) => boolean, catalogScope?: string,
  beforeSend?: () => void, cancellation?: RequestCancellation,
  maxBytes: number = MAX_DOCUMENT_BYTES): Promise<LegadoTextResponse> {
  if (session) return session.fetch(spec);
  if (!catalogScope || spec.method !== 'GET' || spec.body.length > 0) {
    return fetchDocument(spec, undefined, isAllowedOrigin, beforeSend, cancellation, maxBytes);
  }
  const key = JSON.stringify([catalogScope, spec.url, spec.charset ?? '', maxBytes, sourceDohProvider.id,
    withDefaultHeaders(spec.headers, spec.url)]);
  const existing = catalogRequests.get(key);
  if (existing) {
    if (existing.cancellation === cancellation) return existing.result;
    return fetchDocument(spec, undefined, isAllowedOrigin, beforeSend, cancellation, maxBytes);
  }
  const pending = fetchDocument(spec, undefined, isAllowedOrigin, beforeSend, cancellation, maxBytes)
    .finally(() => { catalogRequests.delete(key); });
  catalogRequests.set(key, { cancellation, result: pending });
  return pending;
}

async function fetchDocument(spec: LegadoRequestSpec, connection?: HttpHopConnection,
  isAllowedOrigin?: (origin: string) => boolean, beforeSend?: () => void,
  cancellation?: RequestCancellation, maxBytes: number = MAX_DOCUMENT_BYTES): Promise<LegadoTextResponse> {
  let current = parseHttpUrl(spec.url).href;
  let method: http.RequestMethod = spec.method.toUpperCase() === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET;
  let body = spec.body;
  let retryIncomplete = spec.method.toUpperCase() === 'GET' && body.length === 0;
  let headers = withDefaultHeaders(spec.headers, spec.url);
  const useRcp = cancellation !== undefined && canIUse('SystemCapability.Collaboration.RemoteCommunication');
  if (method === http.RequestMethod.POST && !hasHeader(headers, 'content-type')) {
    headers['Content-Type'] = 'application/x-www-form-urlencoded';
  }
  for (let hops = 0; hops <= MAX_DOCUMENT_REDIRECTS; hops++) {
    const options: http.HttpRequestOptions = {
      method,
      header: headers,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      usingCache: false,
      maxLimit: maxBytes,
      connectTimeout: 10000,
      readTimeout: 30000
    };
    if (body.length > 0) options.extraData = body;
    let response: HopResponse;
    try {
      if (connection) response = await connection.send(current, options);
      else if (useRcp && cancellation && (method === http.RequestMethod.POST || body.length === 0)) {
        response = await requestCancellableHop(current, options, cancellation, beforeSend);
      } else response = await requestHttpHop(current, options, beforeSend, cancellation);
    } catch (error) {
      if (!retryIncomplete || !(error instanceof IncompleteHttpTransferError)) {
        throw error instanceof Error ? error : new Error(String(error));
      }
      retryIncomplete = false;
      hops--;
      if (cancellation) await cancellation.wait(250);
      else await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 250); });
      continue;
    }
    if (isHttpRedirect(response.responseCode)) {
      if (hops === MAX_DOCUMENT_REDIRECTS) throw new Error('规则源重定向次数过多');
      const next = resolveHttpRedirect(current, httpResponseHeader(response, 'location'), isAllowedOrigin);
      const changesOrigin = originOf(next) !== originOf(current);
      if (method === http.RequestMethod.POST && response.responseCode !== 307 && response.responseCode !== 308) {
        method = http.RequestMethod.GET;
        const redirectedHeaders: Record<string, string> = {};
        for (const key of Object.keys(headers)) {
          if (!/^(content-(type|length|encoding)|transfer-encoding)$/i.test(key)) redirectedHeaders[key] = headers[key];
        }
        headers = redirectedHeaders;
      }
      if (changesOrigin) {
        if (method !== http.RequestMethod.GET) throw new Error('规则源重定向无法跨站转发请求内容');
        headers = headersForOtherOrigin(headers, current);
      }
      current = next;
      if (method === http.RequestMethod.GET) body = '';
      continue;
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new HttpResponseError(originOf(current), response);
    }
    const declared = /(?:^|;)\s*charset\s*=\s*(?:"([^"]+)"|'([^']+)'|([^;\s]+))/i.exec(
      httpResponseHeader(response, 'content-type'));
    const charset = (spec.charset || declared?.[1] || declared?.[2] || declared?.[3] || 'utf-8').trim().toLowerCase();
    if (response.result instanceof ArrayBuffer) {
      try {
        const text = response.result.byteLength === 0 ? '' :
          util.TextDecoder.create(charset).decodeToString(new Uint8Array(response.result));
        return { url: current, body: text };
      } catch (_) {
        throw new Error(`规则源响应编码无法解码：${charset}`);
      }
    }
    if (typeof response.result === 'string' && charset === 'utf-8') return { url: current, body: response.result };
    throw new Error(`规则源返回内容不是文本（${current}）`);
  }
  throw new Error('规则源重定向次数过多');
}

/**
 * Builds a request from a Legado URL template such as
 * `/search?q={{key}}` or `/search,{\"method\":\"POST\",\"body\":\"kw={{key}}\"}`.
 */
export function buildRequest(template: string, baseUrl: string, variables: Map<string, string>): LegadoRequestSpec {
  const trimmed: string = template.trim();
  if (trimmed.length === 0) throw new Error('规则源没有配置该阶段的请求地址');
  if (trimmed.includes('<js>') || trimmed.includes('@js:')) {
    throw new Error('规则源请求地址使用了脚本，鸿蒙端不执行远端脚本');
  }
  const page: number = Number(variables.get('page') ?? '');
  const expanded: string = Number.isSafeInteger(page) && page > 0 ? expandPageChoices(trimmed, page) : trimmed;
  const optionAt: number = expanded.indexOf(',{');
  let urlPart: string = optionAt >= 0 ? expanded.substring(0, optionAt) : expanded;
  let options: RequestOptions = {};
  if (optionAt >= 0) {
    const rawOptions: string = interpolate(expanded.substring(optionAt + 1), variables);
    try {
      options = JSON.parse(rawOptions) as RequestOptions;
    } catch (error) {
      throw new Error(`规则源请求参数无法解析：${error instanceof Error ? error.message : String(error)}`);
    }
  }
  urlPart = interpolate(urlPart, variables);
  const headers: Record<string, string> = {};
  if (options.headers) {
    for (const key of Object.keys(options.headers)) headers[key] = options.headers[key];
  }
  return new LegadoRequestSpec(
    resolveUrl(baseUrl, urlPart),
    options.method ?? 'GET',
    headers,
    interpolate(options.body ?? '', variables),
    typeof options.charset === 'string' ? options.charset.trim() : undefined
  );
}

function expandPageChoices(template: string, page: number): string {
  return template.replace(/<([^<>\r\n]*,[^<>\r\n]*)>/g, (_match: string, group: string): string => {
    const choices: string[] = group.split(',');
    return choices[Math.min(page, choices.length) - 1].trim();
  });
}

export function hasNextRequestPage(template: string, page: number): boolean {
  for (const group of template.match(/<[^<>\r\n]*,[^<>\r\n]*>/g) ?? []) {
    if (page < group.split(',').length) return true;
  }
  const expanded = expandPageChoices(template, page);
  return expanded.includes('{{page}}') || /\{\{\s*offset:\d+\s*\}\}/.test(expanded);
}

export function withDefaultHeaders(headers: Record<string, string>, referer: string): Record<string, string> {
  const result: Record<string, string> = {};
  for (const key of Object.keys(headers)) result[key] = headers[key];
  const userAgent = sourceUserAgentHeader(result);
  if (!result[userAgent]?.trim()) result[userAgent] = sourceUserAgent;
  if (!hasHeader(result, 'referer')) result['Referer'] = referer;
  if (!hasHeader(result, 'accept')) result['Accept'] = 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8';
  if (!hasHeader(result, 'accept-language')) result['Accept-Language'] = 'zh-CN,zh;q=0.9';
  return result;
}

function hasHeader(headers: Record<string, string>, name: string): boolean {
  const target: string = name.toLowerCase();
  for (const key of Object.keys(headers)) {
    if (key.toLowerCase() === target) return true;
  }
  return false;
}

export function parseHeaderJson(raw: string | undefined): Record<string, string> {
  const headers: Record<string, string> = {};
  if (!raw || raw.trim().length === 0) return headers;
  try {
    const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    for (const key of Object.keys(parsed)) {
      const value: Object = parsed[key];
      if (typeof value === 'string') headers[key] = value as string;
      else if (value !== null && value !== undefined) headers[key] = String(value);
    }
  } catch (error) {
    throw new Error(`规则源 header 不是合法 JSON：${error instanceof Error ? error.message : String(error)}`);
  }
  return headers;
}

export function resolveUrl(baseUrl: string, address: string): string {
  const target = address.trim();
  if (!target) return baseUrl;
  try {
    const request: string = target.startsWith('?') ? baseUrl.split(/[?#]/)[0] + target : target;
    return url.URL.parseURL(request, baseUrl).href;
  } catch (_) {
    return '';
  }
}

export function originOf(address: string): string {
  try {
    return url.URL.parseURL(address).origin;
  } catch (_) {
    return '';
  }
}
