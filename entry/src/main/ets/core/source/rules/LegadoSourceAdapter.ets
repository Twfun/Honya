import { PageDescriptor } from '../../domain/Models';
import { LegadoComicSource, legadoRuleOf } from '../../extension/LegadoRuleContracts';
import { SourceAdapter, SourceCapability, SourceChapter, SourceExploreCategory, SourceMangaDetails, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';
import { DB_NEW_HOPE_CHAPTER, DB_NEW_HOPE_ORIGIN, dbNewHopePages } from './DbNewHopePublic';
import { MANHUAWU_ORIGIN, readManhuawuPages } from './ManhuawuPublic';
import { DM5_ORIGIN, readDm5Pages, readDm5WorkLink } from './Dm5Public';
import { MANBEN_ORIGIN, readManbenPages } from './ManbenPublic';
import { MH160_ORIGIN, readMh160Pages } from './Mh160Public';
import { readTwicomiAuthorChapters, readTwicomiAuthorPages } from './TwicomiAuthors';
import { CUBARI_ORIGIN, cubariSeriesPath, readCubariChapters, readCubariDetails, readCubariPages } from './CubariPublic';
import { DING_ORIGIN, dingDirectoryPath, readDingChapters, readDingPages } from './DingManhuaPublic';
import { INDIAN_ORIGIN, indianWebPath, readIndianChapters, readIndianPages } from './IndianMangaPublic';
import { SUKI_ORIGIN, readSukiPages, sukiRequest } from './ProjectSukiPublic';
import { DRAFT_ORIGIN, draftFirstPage, readDraftPages } from './MangaDraftPublic';
import { COMICABC_ORIGIN, COMICABC_READER, readComicAbcChapters, readComicAbcPages } from './ComicAbcPublic';
import { CopymangaPublicClient } from './CopymangaPublic';
import { GUOMAN_ORIGIN, guomanAddress, readGuomanChapters, readGuomanPages } from './Guoman8Public';
import { RELA_ORIGIN, relaAddress, readRelaChapters, readRelaPages } from './RelaManhuaPublic';
import { DOUDOU_ORIGIN, readDouDouCatalogue, readDouDouDetails, readDouDouChapters, readDouDouPages } from './DouDouDoujinPublic';
import { UTIFA_ORIGIN, utifaLookup, utifaHasMore, readUtifaChapters, readUtifaPages } from './UtifaPublic';
import { RENTA_ORIGIN, isRentaSampleTemplate, readRentaSamples, rentaSampleAddress } from './RentaPublic';
import { MANGABZ_ORIGIN, readMangabzPages } from './MangabzPublic';
import { readComicFuryChapters, readComicFuryPages, readComicFuryProfile, validatedComicFuryPage } from './ComicFuryPublic';
import { evaluateJsonValue, parseJsonBody, selectJsonValues } from './JsonPathLite';
import { KUAIKAN_ORIGIN, KuaikanChapter, kuaikanChapterId, kuaikanTopicId, readKuaikanChapters, readKuaikanPages }
  from './KuaikanPublicSsr';
import { MangaDexPublic } from './MangaDexPublic';
import { NamiComiPublic, namiComiWebAddress } from './NamiComiPublic';
import { LEMOON_LATEST, LEMOON_ORIGIN, lemoonComicId, lemoonHasNext, readLemoonChapters, readLemoonLatest,
  readLemoonPages } from './LemoonPublic';
import { DBM_CN_ORIGIN, dbmChapterUrl, dbmWorkUrl, readDbmCnChapters, readDbmCnDetails, readDbmCnPages }
  from './DbMultiverseCnPublic';
import { readTerraChapters, readTerraPages, TERRA_HISTORICUS_ORIGIN, terraComicPath, terraEpisodePath }
  from './TerraHistoricusPublic';
import { GLOBALCOMIX_ORIGIN, globalComixChapterPath, globalComixDirectoryPath, globalComixHasNext,
  globalComixSlug, globalComixWebAddress, readGlobalComixChapters, readGlobalComixDetails, readGlobalComixPages }
  from './GlobalComixPublic';
import { TADDY_ORIGIN, readTaddyChapters, readTaddyPages, taddyFeedId } from './TaddyPublic';
import { KOMIIC_API, KOMIIC_ORIGIN, exploreKomiic, loadKomiicDetails, readKomiicChapters, readKomiicPages, searchKomiic }
  from './KomiicPublic';
import { HYRULE_ORIGIN, hasHyruleReader, hyrulePublicationUrl, isHyruleIndex, readHyruleCatalog, readHyruleChapters,
  readHyruleDetails, readHyrulePages } from './HistoryOfHyrulePublic';
import { MANGABALL_DIRECTORY, MANGABALL_LISTING, MANGABALL_ORIGIN, mangaBallChapterAddress, mangaBallTitleId,
  readMangaBallChapters, readMangaBallPages } from './MangaBallPublic';
import { MANGADOT_ORIGIN, mangaDotChapterAddress, mangaDotChapterDirectory, mangaDotDetailAddress, mangaDotLanguage,
  mangaDotWebAddress, normalizeMangaDotDetails, readMangaDotChapters, readMangaDotPages } from './MangaDotPublic';
import { XCOMIC_ORIGIN, readXComicChapters, readXComicPages, xComicWorkId } from './XComicPublic';
import { buildRequest, fetchText, hasNextRequestPage, headersForOtherOrigin, LegadoRequestSpec, originOf, parseHeaderJson,
  parseHttpUrl, rebaseMappedHttpPath, RequestCancellation, resolveUrl } from './LegadoHttp';
import { assertNoScript, collapseWhitespace, evaluateNodes, evaluateText, evaluateTexts, firstImageAttribute } from './LegadoRuleSyntax';

const MAX_PAGINATION_DOCUMENTS = 20;
const MAX_WEBTOON_TOC_DOCUMENTS = 100;
const MAX_PAGINATED_CONTENT_IMAGES = 1000;
const MAX_MANGABALL_DIRECTORY_BYTES = 10 * 1024 * 1024;
const ITILY_ORIGIN = 'https://ithinkilikeyou.net';
const ITILY_CHAPTER_TITLE = '@itily-chapter-title';
const INLINE_REQUEST_OPTIONS = /(?:,|%2c)(?:\s|%20)*(?:\{|%7b)/i;
const TOOMICS_ORIGIN = 'https://global.toomics.com';
export const TOOMICS_GUEST_WORK = /^(?:https:\/\/global\.toomics\.com)?\/(sc|tc)\/webtoon\/episode\/toon\/([1-9]\d*)\/?$/;
const TOOMICS_FREE_CHAPTER =
  /^Webtoon\.chkec\(this\);\s*location\.href\s*=\s*(['"])(\/(sc|tc)\/webtoon\/detail\/code\/[1-9]\d*\/ep\/(\d+)\/toon\/([1-9]\d*))\1;?$/;

/**
 * Runs an imported Legado book source with declarative rules only.
 * Both HTML and JSON responses are supported: a rule starting with `@json:` or `$` is evaluated as a
 * JSON path, everything else as a selector against the parsed document.
 * remoteId is the book URL as the source reports it; chapterRemoteId is the chapter URL.
 */
export class LegadoSourceAdapter implements SourceAdapter {
  readonly sourceId: string;
  readonly capabilities: SourceCapability[];
  readonly ruleRevision?: string;
  private readonly rules: LegadoComicSource;
  private readonly sourceHeaders: Record<string, string>;
  private readonly formerOrigins: string[];
  private readonly findStoredMangaIds?: (remoteIds: string[], urlPaths: string[]) => Promise<Set<string>>;
  private readonly ruleLifetime?: RequestCancellation;
  private readonly bindingLifetime?: RequestCancellation;
  private readonly mangaDex?: MangaDexPublic;
  private readonly namiComi?: NamiComiPublic;
  private exploreCache?: LegadoExploreCategory[];
  private tocRemoteId?: string;
  private tocUrl?: string;

  constructor(sourceId: string, rules: LegadoComicSource, formerOrigins: string[] = [],
    findStoredMangaIds?: (remoteIds: string[], urlPaths: string[]) => Promise<Set<string>>,
    ruleLifetime?: RequestCancellation, ruleRevision?: string, bindingLifetime?: RequestCancellation) {
    this.sourceId = sourceId;
    this.rules = rules;
    this.sourceHeaders = parseHeaderJson(rules.header);
    this.formerOrigins = formerOrigins.length > 0 && this.canMatchStoredUrls()
      ? formerOrigins.filter((origin: string): boolean => origin !== originOf(rules.bookSourceUrl)) : [];
    this.findStoredMangaIds = findStoredMangaIds;
    this.ruleLifetime = ruleLifetime;
    this.ruleRevision = ruleRevision;
    this.bindingLifetime = bindingLifetime;
    if (rules.contentFormat === 'mangadex-at-home' && originOf(rules.bookSourceUrl) === 'https://mangadex.org') {
      this.mangaDex = new MangaDexPublic(sourceId, rules.bookSourceGroup ?? 'all');
      this.capabilities = ['search', 'searchPagination', 'explore', 'details', 'chapters', 'pages'];
      return;
    }
    if (rules.contentFormat === 'namicomi-public' && originOf(rules.bookSourceUrl) === 'https://namicomi.com') {
      this.namiComi = new NamiComiPublic(sourceId, rules.bookSourceGroup ?? '');
      this.capabilities = ['search', 'searchPagination', 'explore', 'details', 'chapters', 'pages'];
      return;
    }
    const declared: SourceCapability[] = ['details', 'chapters', 'pages'];
    if (this.rules.searchUrl?.trim()) declared.push('search');
    if (this.exploreCategories().length > 0) declared.push('explore');
    if (hasNextRequestPage(this.rules.searchUrl ?? '', 1)) declared.push('searchPagination');
    this.capabilities = declared;
  }

  get sourceName(): string { return this.rules.bookSourceName; }

  private requireCurrentRule(): void {
    if (this.bindingLifetime?.cancelled) throw new Error('图源映射已变更，请重新打开作品');
    if (this.ruleLifetime?.cancelled) throw new Error('图源规则或启用状态已变更，请重新打开图源');
  }

  async withCurrentRule<T>(work: (request?: RequestCancellation) => Promise<T>,
    cancellation?: RequestCancellation): Promise<T> {
    const lifetime = this.ruleLifetime;
    const binding = this.bindingLifetime;
    if (!lifetime && !binding) return work(cancellation);
    this.requireCurrentRule();
    cancellation?.throwIfCancelled();
    const request = !cancellation && !binding && lifetime ? lifetime : new RequestCancellation();
    const unlinkLifetime = request !== lifetime ? lifetime?.subscribe((): void => request.cancel()) : undefined;
    const unlinkBinding = binding?.subscribe((): void => request.cancel());
    const unlinkRequest = cancellation?.subscribe((): void => request.cancel());
    try {
      const result = await work(request);
      this.requireCurrentRule();
      request.throwIfCancelled();
      return result;
    } catch (error) {
      this.requireCurrentRule();
      throw error instanceof Error ? error : new Error(String(error));
    } finally {
      unlinkLifetime?.();
      unlinkBinding?.();
      unlinkRequest?.();
    }
  }

  canMatchStoredUrls(): boolean {
    return this.rules.contentFormat === undefined && !this.usesGuestAccess('toomics-free-href');
  }

  rebaseFormerDocument(address: string): string {
    if (address.startsWith('https://re-reader.myrenta.com/') && originOf(this.baseUrl()) === RENTA_ORIGIN) {
      return rentaSampleAddress(address);
    }
    if (this.formerOrigins.length === 0) return address;
    const currentOrigin = originOf(this.baseUrl());
    let oldAddress = address;
    if (address.startsWith('//')) {
      if (originOf(resolveUrl(this.baseUrl(), address)) === currentOrigin) return address;
      const secure = 'https:' + address;
      oldAddress = this.formerOrigins.includes(originOf(secure)) ? secure : 'http:' + address;
    }
    const oldOrigin = originOf(oldAddress);
    if (!this.formerOrigins.includes(oldOrigin)) return address;
    if (oldOrigin.startsWith('https:') && !currentOrigin.startsWith('https:')) {
      throw new Error('旧图源地址不能迁移到非 HTTPS 站点');
    }
    if (INLINE_REQUEST_OPTIONS.test(address)) {
      throw new Error('旧图源地址包含请求选项，无法自动迁移');
    }
    return rebaseMappedHttpPath(oldAddress, oldOrigin, currentOrigin);
  }

  supportsKuaikanGuestAccess(): boolean {
    return this.rules.contentFormat === 'kuaikan-public-ssr';
  }

  usesGuestAccess(format: string): boolean {
    if (format === 'toomics-free-href') {
      return originOf(this.baseUrl()) === TOOMICS_ORIGIN &&
        legadoRuleOf(this.rules.ruleToc, ['chapterUrl', 'url', 'bookUrl', 'linkUrl']) === '@toomics-free-href';
    }
    return this.rules.contentFormat === format;
  }

  async search(query: string, page: number, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    return this.withCurrentRule((request?: RequestCancellation) => this.searchRule(query, page, request), cancellation);
  }

  private async loadUtifaCatalog(query: string, page: number, recent: boolean, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    if (originOf(this.baseUrl()) !== UTIFA_ORIGIN || !Number.isSafeInteger(page) || page < 1) {
      throw new Error('Utifa 官方目录地址或页码无效');
    }
    const spec = utifaLookup(query, page, recent);
    const payload = await this.fetch(spec, UTIFA_ORIGIN, true, cancellation);
    if (payload.url !== spec.url) throw new Error('Utifa 官方目录重定向无效');
    return this.parseListing(payload, this.rules.ruleSearch, 'Utifa 官方目录', page, utifaHasMore(payload.json, page));
  }

  private async searchRule(query: string, page: number, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    if (this.rules.contentFormat === 'utifa-public') return this.loadUtifaCatalog(query, page, false, cancellation);
    if (this.rules.contentFormat === 'doudoudoujin-public') {
      if (originOf(this.baseUrl()) !== DOUDOU_ORIGIN) throw new Error('DouDouDoujin 官方来源无效');
      return readDouDouCatalogue(query, page, this.sourceId, cancellation);
    }
    if (this.mangaDex) return this.mangaDex.list(page, query.trim(), false, cancellation);
    if (this.namiComi) return this.namiComi.list(page, query.trim(), false, cancellation);
    if (this.rules.contentFormat === 'cubari-public-link') {
      const remoteId: string = cubariSeriesPath(query);
      if (page !== 1 || !remoteId) return { items: [], hasNextPage: false };
      const detail: SourceMangaDetails = await this.readDetails(remoteId, cancellation);
      return { items: [detail], hasNextPage: false };
    }
    if (this.isKomiic()) {
      if (page !== 1) return { items: [], hasNextPage: false };
      const payload = new RulePayload(KOMIIC_API, await searchKomiic(query.trim(), cancellation), KOMIIC_API);
      return this.parseListing(payload, this.rules.ruleSearch, 'ruleSearch', page, false);
    }
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      if (page !== 1) return { items: [], hasNextPage: false };
      const term = query.trim().toLowerCase();
      const matches = new Map<string, SourceMangaResult>();
      let incomplete = false;
      for (const category of this.exploreCategories()) {
        if (!isHyruleIndex(category.template)) continue;
        try {
          const result = await this.exploreRule(category.id, 1, cancellation);
          for (const item of result.items) {
            if (item.title.toLowerCase().includes(term)) matches.set(item.remoteId, item);
          }
        } catch (_) {
          cancellation?.throwIfCancelled();
          incomplete = true;
        }
      }
      if (incomplete && matches.size === 0) throw new Error('History of Hyrule 部分目录未响应，请重试搜索');
      return { items: Array.from(matches.values()), hasNextPage: false };
    }
    if (this.rules.contentFormat === 'terra-historicus-public') {
      if (page !== 1) return { items: [], hasNextPage: false };
      const term = query.trim().toLowerCase();
      const topics = this.exploreCategories().filter((category: LegadoExploreCategory): boolean =>
        category.template.startsWith('/api/comic?topicKey='));
      const results = await Promise.all(topics.map((topic: LegadoExploreCategory): Promise<SourceMangaPage> =>
        this.exploreRule(topic.id, 1, cancellation)));
      const matches = new Map<string, SourceMangaResult>();
      for (const result of results) {
        for (const item of result.items) {
          if (item.title.toLowerCase().includes(term)) matches.set(item.remoteId, item);
        }
      }
      return { items: Array.from(matches.values()), hasNextPage: false };
    }
    const template: string = this.rules.searchUrl ?? '';
    if (template.trim().length === 0) throw new Error('规则源没有配置搜索地址 searchUrl');
    assertNoScript(template, 'searchUrl');
    const payload: RulePayload = await this.request(template, query, page, '搜索', cancellation);
    return this.parseListing(payload, this.rules.ruleSearch, 'ruleSearch', page, this.hasNextListing(payload, template, page));
  }

  async listExploreCategories(): Promise<SourceExploreCategory[]> {
    this.requireCurrentRule();
    if (this.mangaDex) return [{ id: 'popular', name: '热门' }, { id: 'recent', name: '最近更新' }];
    if (this.namiComi) return [{ id: 'popular', name: '热门' }, { id: 'recent', name: '最新' }];
    if (this.isKomiic()) return [{ id: 'popular', name: '熱門' }, { id: 'recent', name: '最近更新' }];
    return this.exploreCategories().map((item: LegadoExploreCategory): SourceExploreCategory => ({ id: item.id, name: item.name }));
  }

  async getExplore(categoryId: string, page: number, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    return this.withCurrentRule((request?: RequestCancellation) => this.exploreRule(categoryId, page, request), cancellation);
  }

  private async exploreRule(categoryId: string, page: number, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    if (this.rules.contentFormat === 'doudoudoujin-public') {
      if (originOf(this.baseUrl()) !== DOUDOU_ORIGIN) throw new Error('DouDouDoujin 官方来源无效');
      return readDouDouCatalogue(undefined, page, this.sourceId, cancellation);
    }
    if (this.mangaDex) return this.mangaDex.list(page, '', categoryId === 'recent', cancellation);
    if (this.namiComi) return this.namiComi.list(page, '', categoryId === 'recent', cancellation);
    if (this.isKomiic()) {
      if (!Number.isSafeInteger(page * 30) || page < 1) return { items: [], hasNextPage: false };
      const payload = new RulePayload(KOMIIC_API, await exploreKomiic(page, categoryId === 'recent', cancellation), KOMIIC_API);
      return this.parseListing(payload, this.rules.ruleExplore, 'ruleExplore', page,
        payload.json !== undefined && selectJsonValues(payload.json, '$.data.comics[*]').length === 30);
    }
    const categories: LegadoExploreCategory[] = this.exploreCategories();
    if (categories.length === 0) throw new Error('规则源没有配置发现页 exploreUrl');
    const matched: LegadoExploreCategory | undefined = categories.find((item: LegadoExploreCategory): boolean => item.id === categoryId);
    const category: LegadoExploreCategory = matched ?? categories[0];
    assertNoScript(category.template, 'exploreUrl');
    if (this.rules.contentFormat === 'utifa-public') return this.loadUtifaCatalog('', page, category.template.endsWith('=updateTime'), cancellation);
    if (this.rules.contentFormat === 'lemoon-public' && category.template === LEMOON_LATEST) {
      if (page !== 1) return { items: [], hasNextPage: false };
      const latest = await this.fetch(new LegadoRequestSpec(LEMOON_LATEST, 'GET', {}, ''), 'https://lemoon.io', true, cancellation);
      return readLemoonLatest(latest.document, latest.url, this.sourceId);
    }
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      if (page !== 1) return { items: [], hasNextPage: false };
      if (!isHyruleIndex(category.template)) throw new Error('History of Hyrule 分类无效');
      const payload = await this.loadOfficialPublication(HYRULE_ORIGIN + category.template, HYRULE_ORIGIN, cancellation);
      return { items: readHyruleCatalog(payload.document, payload.url, this.sourceId), hasNextPage: false };
    }
    let payload: RulePayload;
    if (this.rules.contentFormat === 'dbm-cn-public') {
      if (page !== 1) return { items: [], hasNextPage: false };
      payload = await this.loadOfficialPublication(DBM_CN_ORIGIN + '/cn/read.html', DBM_CN_ORIGIN, cancellation);
    } else if (this.rules.contentFormat === 'terra-historicus-public') {
      if (page !== 1) return { items: [], hasNextPage: false };
      if (!/^\/api\/(?:comic|recentUpdate)\?topicKey=(?:terra-historicus|talos-ii-historicus)$/.test(category.template)) {
        throw new Error('泰拉记事社官方专题地址无效');
      }
      payload = await this.loadOfficialPublication(TERRA_HISTORICUS_ORIGIN + category.template,
        TERRA_HISTORICUS_ORIGIN, cancellation);
    } else {
      payload = await this.request(category.template, '', page, '发现', cancellation);
    }
    const ruleSet: Record<string, string> | undefined = hasAnyRule(this.rules.ruleExplore) ? this.rules.ruleExplore : this.rules.ruleSearch;
    return this.parseListing(payload, ruleSet, 'ruleExplore', page, this.hasNextListing(payload, category.template, page));
  }

  private hasNextListing(payload: RulePayload, template: string, page: number): boolean {
    if (this.rules.contentFormat === 'lemoon-public') return lemoonHasNext(payload.json, page);
    if (this.rules.contentFormat === 'globalcomix-public') return globalComixHasNext(payload.json, page);
    if (this.rules.contentFormat === 'taddy-public' && payload.json) {
      return selectJsonValues(payload.json, '$.comicseries[*]').length === 25;
    }
    if (this.rules.contentFormat === 'mangadot-public' && payload.json) {
      const current = selectJsonValues(payload.json, '$.pagination.current_page')[0];
      const total = selectJsonValues(payload.json, '$.pagination.total_pages')[0];
      return current === page && typeof total === 'number' && Number.isSafeInteger(total) && page < total;
    }
    if (this.rules.contentFormat === 'mangaball-public' && payload.json) {
      const current = selectJsonValues(payload.json, '$.pagination.page')[0];
      const total = selectJsonValues(payload.json, '$.pagination.total_pages')[0];
      return current === page && typeof total === 'number' && Number.isSafeInteger(total) && page < total;
    }
    return hasNextRequestPage(template, page);
  }

  /** Issues one document request for a rule stage, applying source headers and the same-site guard. */
  private async request(template: string, key: string, page: number, stage: string,
    cancellation?: RequestCancellation): Promise<RulePayload> {
    const variables: Map<string, string> = this.variables(key, page);
    const xcomic = this.rules.contentFormat === 'xcomic-public';
    if (xcomic) variables.set('key', encodeURIComponent(JSON.stringify(key).slice(1, -1)));
    const built: LegadoRequestSpec = buildRequest(template, this.baseUrl(), variables);
    if (xcomic) {
      if (built.method !== 'GET' || built.body.length > 0 || !built.url.startsWith(XCOMIC_ORIGIN + '/query/?')) {
        throw new Error('XCOMIC 公开目录地址无效');
      }
      const payload = await this.loadOfficialPublication(built.url, XCOMIC_ORIGIN, cancellation);
      if (!payload.json || selectJsonValues(payload.json, '$.errors[*]').length > 0 ||
        !Array.isArray(selectJsonValues(payload.json, '$.data.get_title_browse_items')[0])) {
        throw new Error('XCOMIC 未返回有效的公开目录');
      }
      return payload;
    }
    if (this.rules.contentFormat === 'globalcomix-public') {
      if (!built.url.startsWith(GLOBALCOMIX_ORIGIN + '/v1/comics?') || built.method !== 'GET') {
        throw new Error('GlobalComix 搜索或目录地址无效');
      }
      return this.loadGlobalComix(built.url, cancellation);
    }
    if (this.rules.contentFormat === 'mangadot-public') {
      const address = parseHttpUrl(built.url);
      const lang = mangaDotLanguage(this.rules.bookSourceGroup ?? '');
      if (address.pathname !== '/api/search' || address.params.getAll('lang').length !== 1 ||
        address.params.get('lang') !== lang || built.method !== 'GET' || built.body.length > 0) {
        throw new Error('MangaDot 公开目录的地址或语言无效');
      }
      return this.loadMangaDot(address.href, true, cancellation);
    }
    if (this.rules.contentFormat === 'mangaball-public') {
      const address = parseHttpUrl(built.url);
      if (address.pathname !== MANGABALL_LISTING || built.method !== 'GET' || built.body.length > 0 ||
        address.params.getAll('chapterLanguage').length !== 1 ||
        address.params.get('chapterLanguage') !== 'zh,zh-cn,zh-hk,zh-mo,zh-sg,zh-tw,cn') {
        throw new Error('Manga Ball 官方中文目錄地址無效');
      }
      const payload = await this.loadMangaBall(address.href, '', cancellation);
      if (!payload.json || evaluateJsonValue(payload.json, '$.status')[0] !== 'success') {
        throw new Error('Manga Ball 官方中文目錄無效');
      }
      return payload;
    }
    const spec: LegadoRequestSpec = new LegadoRequestSpec(
      built.url, built.method, this.mergeSourceHeaders(built.headers, built.url), built.body, built.charset);
    this.assertSourceOrigin(spec.url, stage);
    return this.fetch(spec, undefined, false, cancellation);
  }

  private async parseListing(payload: RulePayload, ruleSet: Record<string, string> | undefined, where: string,
    page: number, supportsPaging: boolean): Promise<SourceMangaPage> {
    const variables: Map<string, string> = this.variables('', page);
    const listRule: string = legadoRuleOf(ruleSet, ['list', 'bookList']);
    if (listRule.length === 0) throw new Error(`规则源缺少 ${where}.list 列表规则`);
    const items: RuleItem[] = this.selectItems(payload, listRule, `${where}.list`, variables);
    const nameRule: string = legadoRuleOf(ruleSet, ['name', 'bookName', 'title']);
    const urlRule: string = legadoRuleOf(ruleSet, ['bookUrl', 'url', 'linkUrl']);
    const coverRule: string = legadoRuleOf(ruleSet, ['coverUrl', 'cover', 'imgUrl']);
    const authorRule: string = legadoRuleOf(ruleSet, ['author', 'authorName']);
    const baseUrl = this.baseUrl();
    const otherOrigin = originOf(payload.url) !== originOf(baseUrl) && this.canMatchStoredUrls();
    const results: SourceMangaResult[] = [];
    for (const item of items) {
      const named: string = this.readField(item, nameRule, variables);
      const title: string = named.length > 0 ? named : this.fallbackTitle(item);
      const remoteId: string = this.readField(item, urlRule, variables);
      if (title.length === 0 || remoteId.length === 0) continue;
      if ((this.rules.contentFormat === 'manhuawu-public' || this.rules.contentFormat === 'dingmanhua-public') &&
        results.some((result: SourceMangaResult): boolean => result.remoteId === remoteId)) continue;
      const detailUrl = resolveUrl(payload.url, remoteId);
      if (!detailUrl) continue;
      const cover: string = this.readFirst(item, coverRule, variables, payload.url);
      const useDetailUrl = isDocumentRelative(remoteId) ||
        (otherOrigin && remoteId.startsWith('/') && resolveUrl(baseUrl, remoteId) !== detailUrl);
      results.push({
        remoteId: useDetailUrl ? detailUrl : remoteId,
        sourceId: this.sourceId,
        title,
        author: authorRule.length > 0 ? this.readField(item, authorRule, variables) : undefined,
        coverUri: cover.length > 0 ? this.imageUrl(cover, payload.url) : undefined,
        detailUrl
      });
    }
    if (results.length === 0 && items.length > 0) {
      throw new Error(`规则源没有解析出结果，请检查 ${where} 规则是否使用了脚本或不受支持的选择器`);
    }
    if (this.rules.contentFormat === 'comicabc-public') {
      const next = supportsPaging && results.length > 0 && payload.document.selectAll('.pager a .cc-i-next').length > 0;
      return { items: await this.reuseStoredListingIds(results), hasNextPage: next };
    }
    return { items: await this.reuseStoredListingIds(results), hasNextPage: supportsPaging && results.length > 0 };
  }

  private async reuseStoredListingIds(results: SourceMangaResult[]): Promise<SourceMangaResult[]> {
    const lookup = this.findStoredMangaIds;
    if (!lookup || results.length === 0 || !this.canMatchStoredUrls()) return results;
    const baseUrl = this.baseUrl();
    const origin = originOf(baseUrl);
    const addresses = new Set<string>();
    const paths = new Set<string>();
    const candidates = new Set<string>();
    for (const item of results) {
      const address = item.detailUrl ?? '';
      const addressOrigin = this.urlIdentityOrigin(address, origin);
      if (!addressOrigin) continue;
      addresses.add(address);
      paths.add(address.substring(addressOrigin.length));
      candidates.add(address);
      candidates.add(item.remoteId);
    }
    if (candidates.size === 0) return results;
    const stored = await lookup(Array.from(candidates), Array.from(paths));
    const byAddress = new Map<string, string>();
    for (const id of stored) {
      const address = this.storedListingAddress(id, baseUrl);
      if (addresses.has(address)) byAddress.set(address, byAddress.has(address) ? '' : id);
    }

    const unique = new Map<string, SourceMangaResult>();
    for (const item of results) {
      let remoteId = item.remoteId;
      const address = item.detailUrl ?? '';
      if (addresses.has(address) && !stored.has(remoteId)) {
        if (stored.has(address)) remoteId = address;
        else remoteId = (byAddress.get(address) ?? address) || remoteId;
      }
      if (!unique.has(remoteId)) unique.set(remoteId, remoteId === item.remoteId ? item : {
        remoteId, sourceId: item.sourceId, title: item.title, author: item.author, coverUri: item.coverUri, detailUrl: item.detailUrl
      });
    }
    return Array.from(unique.values());
  }

  private storedListingAddress(id: string, baseUrl: string): string {
    if (!(id.startsWith('/') || /^https?:\/\//i.test(id)) || id.includes('#') || INLINE_REQUEST_OPTIONS.test(id)) return '';
    try {
      const current = this.rebaseFormerDocument(id);
      if (current === id) return resolveUrl(baseUrl, id);
      return id.includes('?') ? '' : current;
    } catch (_) { return ''; }
  }

  private urlIdentityOrigin(address: string, sourceOrigin: string): string {
    if (!address || address.includes('#') || INLINE_REQUEST_OPTIONS.test(address)) return '';
    if (address.startsWith(sourceOrigin + '/')) return sourceOrigin;
    const origin = originOf(address);
    return address.startsWith(origin + '/') && this.isOriginAllowed(origin) ? origin : '';
  }

  private exploreCategories(): LegadoExploreCategory[] {
    if (this.exploreCache) return this.exploreCache;
    this.exploreCache = parseExploreCategories(this.rules.exploreUrl ?? '');
    return this.exploreCache;
  }

  resolveDetailsUrl(remoteId: string): string {
    if (this.mangaDex) return this.mangaDex.webAddress(remoteId);
    if (this.namiComi) return namiComiWebAddress(remoteId);
    if (this.rules.contentFormat === 'indianmanga-public') return INDIAN_ORIGIN + indianWebPath(remoteId);
    if (this.rules.contentFormat === 'globalcomix-public') return globalComixWebAddress(remoteId);
    if (this.rules.contentFormat === 'mangadot-public') return mangaDotWebAddress(remoteId);
    if (this.rules.contentFormat === 'historyofhyrule-public') return hyrulePublicationUrl(remoteId);
    if (this.rules.contentFormat === 'lemoon-public') {
      const id = lemoonComicId(remoteId);
      if (id) return 'https://lemoon.io/series/' + id;
    }
    return this.documentUrl(this.rebaseFormerDocument(remoteId), '详情', this.baseUrl());
  }

  private isKomiic(): boolean {
    return this.rules.contentFormat === 'komiic-public' && originOf(this.rules.bookSourceUrl) === KOMIIC_ORIGIN;
  }

  async getDetails(remoteId: string): Promise<SourceMangaDetails> {
    return this.withCurrentRule((request?: RequestCancellation) => this.readDetails(remoteId, request));
  }

  private async readDetails(remoteId: string, cancellation?: RequestCancellation): Promise<SourceMangaDetails> {
    if (this.rules.contentFormat === 'doudoudoujin-public') {
      if (originOf(this.baseUrl()) !== DOUDOU_ORIGIN) throw new Error('DouDouDoujin 官方来源无效');
      return readDouDouDetails(remoteId, this.sourceId, cancellation);
    }
    if (this.mangaDex) return this.mangaDex.details(remoteId, cancellation);
    if (this.namiComi) return this.namiComi.details(remoteId, cancellation);
    if (this.rules.contentFormat === 'cubari-public-link') return readCubariDetails(remoteId, this.sourceId,
      async (address: string): Promise<Object | undefined> => this.loadCubariPublic(address, cancellation));
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      const payload = await this.loadOfficialPublication(hyrulePublicationUrl(remoteId), HYRULE_ORIGIN, cancellation);
      return readHyruleDetails(payload.document, remoteId, this.sourceId);
    }
    if (this.rules.contentFormat === 'globalcomix-public') {
      const payload = await this.loadGlobalComixWork(remoteId, cancellation);
      return readGlobalComixDetails(payload.body, remoteId, this.sourceId);
    }
    if (this.rules.contentFormat === 'dbm-cn-public') {
      dbmWorkUrl(remoteId);
      const listing = await this.loadOfficialPublication(DBM_CN_ORIGIN + '/cn/read.html', DBM_CN_ORIGIN, cancellation);
      return readDbmCnDetails(listing.document, remoteId, this.sourceId);
    }
    let payload: RulePayload;
    if (this.rules.contentFormat === 'terra-historicus-public') {
      payload = await this.loadOfficialPublication(TERRA_HISTORICUS_ORIGIN + terraComicPath(remoteId), TERRA_HISTORICUS_ORIGIN,
        cancellation);
    } else if (this.rules.contentFormat === 'taddy-public') {
      payload = await this.loadTaddy(remoteId, cancellation);
    } else if (this.rules.contentFormat === 'mangadot-public') {
      const result = await this.loadMangaDot(mangaDotDetailAddress(remoteId), true, cancellation);
      payload = new RulePayload(result.url, normalizeMangaDotDetails(result.url, result.body), result.requestedUrl);
    } else if (this.isKomiic()) {
      payload = new RulePayload(this.resolveDetailsUrl(remoteId), await loadKomiicDetails(remoteId, cancellation), KOMIIC_API);
    } else if (this.rules.contentFormat === 'mangaball-public') {
      const id = mangaBallTitleId(remoteId);
      payload = await this.loadMangaBall(MANGABALL_ORIGIN + '/api/v1/title/detail/' + id, '', cancellation);
      if (!payload.json || evaluateJsonValue(payload.json, '$.status')[0] !== 'success' ||
        evaluateJsonValue(payload.json, '$.data.id')[0] !== id) throw new Error('Manga Ball 作品資料不符');
    } else if (this.rules.contentFormat === 'xcomic-public') {
      const id = xComicWorkId(remoteId);
      if (!id) throw new Error('XCOMIC 公开作品地址无效');
      payload = await this.loadOfficialPublication(XCOMIC_ORIGIN + '/title/' + id, XCOMIC_ORIGIN, cancellation);
    } else {
      payload = await this.load(this.rebaseFormerDocument(remoteId), '详情', this.baseUrl(), cancellation);
    }
    const root: RuleItem = payload.rootItem();
    const variables: Map<string, string> = this.variables('', 1);
    const nameRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['name', 'bookName', 'title']);
    const authorRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['author', 'authorName']);
    const coverRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['coverUrl', 'cover', 'imgUrl']);
    const introRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['intro', 'desc', 'description', 'content', 'info']);
    const kindRule = legadoRuleOf(this.rules.ruleBookInfo, ['kind', 'category', 'tags', 'tag']);
    const aliasRule = legadoRuleOf(this.rules.ruleBookInfo, ['aliases', 'altTitles', 'alias', 'otherNames']);
    const stateRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['state', 'status', 'updateStatus']);
    const title: string = nameRule.length > 0 ? this.readField(root, nameRule, variables) : this.fallbackTitle(root);
    const cover: string = this.readFirst(root, coverRule, variables, payload.url);
    const state: string = stateRule.length > 0 ? this.readField(root, stateRule, variables) : '';
    const author = authorRule.length > 0 ? this.readField(root, authorRule, variables) : undefined;
    const profile = this.rules.contentFormat === 'comicfury-public'
      ? readComicFuryProfile(payload.document, payload.url) : undefined;
    const intro = profile ? profile.description : ((introRule ? this.readField(root, introRule, variables) : '') ||
      (root.node ? this.readField(root, '@xpath://meta[@property="og:description"]/@content||@xpath://meta[@name="description"]/@content',
        variables) : ''));
    const aliases = aliasRule ? Array.from(new Set<string>(this.readField(root, aliasRule, variables)
      .split(/[\r\n、；;]+/).map((value: string) => value.trim())
      .filter((value: string) => value.length > 0 && value !== title))) : [];
    const lemoonSlug = this.rules.contentFormat === 'lemoon-public' && payload.json
      ? evaluateJsonValue(payload.json, '$.slug')[0] ?? '' : '';
    let detailUrl = /^\d{1,24}-[a-z0-9-]+$/i.test(lemoonSlug) &&
      lemoonSlug.startsWith(lemoonComicId(remoteId) + '-') ? 'https://lemoon.io/series/' + lemoonSlug : payload.url;
    if (this.rules.contentFormat === 'indianmanga-public') detailUrl = INDIAN_ORIGIN + indianWebPath(remoteId);
    if (this.rules.contentFormat === 'mangaball-public' && payload.json) {
      const slug = evaluateJsonValue(payload.json, '$.data.slug')[0] ?? '';
      if (/^[a-z0-9-]+$/.test(slug)) detailUrl = MANGABALL_ORIGIN + '/title-detail/' + slug + '-' + mangaBallTitleId(remoteId);
    }
    return {
      remoteId,
      sourceId: this.sourceId,
      title: title.length > 0 ? title : this.rules.bookSourceName,
      author: this.rules.contentFormat === 'comicabc-public' ? author?.replace(/^作者[:：]\s*/, '') : author,
      description: intro || undefined,
      aliases,
      coverUri: cover.length > 0 ? this.imageUrl(cover, payload.url) : undefined,
      detailUrl: this.rules.contentFormat === 'mangadot-public' ? mangaDotWebAddress(remoteId) : detailUrl,
      status: normalizeStatus(state),
      genres: profile?.genres ?? splitGenres(kindRule.length > 0 ? this.readField(root, kindRule, variables) : '')
    };
  }

  async getChapters(remoteId: string, cancellation?: RequestCancellation): Promise<SourceChapter[]> {
    return this.withCurrentRule((request?: RequestCancellation) => this.readChapters(remoteId, request), cancellation);
  }

  private async readChapters(remoteId: string, cancellation?: RequestCancellation): Promise<SourceChapter[]> {
    if (this.rules.contentFormat === 'utifa-public') {
      const payload = await this.loadOfficialPublication(UTIFA_ORIGIN + remoteId, UTIFA_ORIGIN, cancellation);
      return readUtifaChapters(remoteId, payload.json);
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') {
      if (originOf(this.baseUrl()) !== DOUDOU_ORIGIN) throw new Error('DouDouDoujin 官方来源无效');
      return readDouDouChapters(remoteId, cancellation);
    }
    if (this.rules.contentFormat === 'relamanhua-public') {
      const payload = await this.loadOfficialPublication(relaAddress(remoteId), RELA_ORIGIN, cancellation);
      return readRelaChapters(payload.json, remoteId, async (address: string): Promise<Object | undefined> => {
        const page = await this.loadOfficialPublication(address, RELA_ORIGIN, cancellation);
        return page.json;
      });
    }
    if (this.rules.contentFormat === 'comicabc-public') {
      const payload = await this.load(remoteId, '目录', this.baseUrl(), cancellation);
      if (originOf(this.baseUrl()) !== COMICABC_ORIGIN || payload.url !== resolveUrl(this.baseUrl(), remoteId)) {
        throw new Error('無限動漫官方地址重定向無效');
      }
      return readComicAbcChapters(payload.document, payload.url);
    }
    if (this.rules.contentFormat === 'guoman8-public') {
      const payload = await this.loadOfficialPublication(guomanAddress(remoteId), GUOMAN_ORIGIN, cancellation);
      return readGuomanChapters(payload.document, remoteId);
    }
    if (this.rules.contentFormat === 'copymanga-public') {
      if (originOf(this.baseUrl()) !== 'https://api.2026copy.com') throw new Error('拷贝漫画公开来源无效');
      const client = new CopymangaPublicClient(this.sourceHeaders, cancellation);
      return client.getChapters(remoteId);
    }
    if (this.mangaDex) return this.mangaDex.chapters(remoteId, cancellation);
    if (this.namiComi) return this.namiComi.chapters(remoteId, cancellation);
    if (this.isKomiic()) return readKomiicChapters(remoteId, cancellation);
    if (this.rules.contentFormat === 'twicomi-authors') {
      const payload = await this.load(remoteId, '目录', this.baseUrl(), cancellation);
      if (originOf(this.baseUrl()) !== 'https://api.twicomi.com' || payload.url !== resolveUrl(this.baseUrl(), remoteId)) throw new Error('Twicomi 官方来源无效');
      return readTwicomiAuthorChapters(payload.body, payload.url, async (address: string): Promise<string> => {
        const next: RulePayload = await this.load(address, 'Twicomi 作者目录分页', this.baseUrl(), cancellation);
        if (next.url !== address) throw new Error('Twicomi 作者目录重定向无效');
        return next.body;
      });
    }
    if (this.rules.contentFormat === 'zaimanhua-public') {
      const payload = await this.load(remoteId, '目录', this.baseUrl(), cancellation);
      return readZaimanhuaChapters(payload, remoteId, this.baseUrl());
    }
    if (this.rules.contentFormat === 'cubari-public-link') return readCubariChapters(remoteId,
      async (address: string): Promise<Object | undefined> => this.loadCubariPublic(address, cancellation));
    if (this.rules.contentFormat === 'dingmanhua-public') {
      if (originOf(this.baseUrl()) !== DING_ORIGIN) throw new Error('顶漫画来源无效');
      const address = DING_ORIGIN + dingDirectoryPath(remoteId);
      const spec = new LegadoRequestSpec(address, 'POST', {
        'Content-Type': 'application/x-www-form-urlencoded', 'Referer': DING_ORIGIN + remoteId,
        'X-Requested-With': 'XMLHttpRequest'
      }, '');
      const payload = await this.fetch(spec, DING_ORIGIN, true, cancellation);
      return readDingChapters(payload.json, remoteId, payload.url);
    }
    if (this.rules.contentFormat === 'indianmanga-public') {
      const address = INDIAN_ORIGIN + '/api' + indianWebPath(remoteId) + '/chapters?limit=500';
      const payload = await this.loadOfficialPublication(address, INDIAN_ORIGIN, cancellation);
      return readIndianChapters(payload.json, remoteId);
    }
    if (this.rules.contentFormat === 'xcomic-public') {
      return readXComicChapters(remoteId, this.rules.bookSourceGroup ?? '',
        (address: string): Promise<string> => this.loadXComic(address, cancellation));
    }
    if (this.rules.contentFormat === 'mangaball-public') {
      const body = JSON.stringify({ title_id: mangaBallTitleId(remoteId) });
      const payload = await this.loadMangaBall(MANGABALL_ORIGIN + MANGABALL_DIRECTORY, body, cancellation);
      return readMangaBallChapters(payload.json, remoteId, payload.url);
    }
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      const payload = await this.loadOfficialPublication(hyrulePublicationUrl(remoteId), HYRULE_ORIGIN, cancellation);
      return readHyruleChapters(payload.document, remoteId);
    }
    if (this.rules.contentFormat === 'taddy-public') {
      const payload = await this.loadTaddy(remoteId, cancellation);
      return readTaddyChapters(payload.body, payload.url);
    }
    if (this.rules.contentFormat === 'mangadot-public') {
      const lang = this.rules.bookSourceGroup ?? '';
      const result = await this.loadMangaDot(mangaDotChapterDirectory(remoteId, lang), true, cancellation);
      return readMangaDotChapters(result.body, remoteId, result.url, lang);
    }
    if (this.rules.contentFormat === 'globalcomix-public') {
      const detail = await this.loadGlobalComixWork(remoteId, cancellation);
      const path = globalComixDirectoryPath(detail.body, remoteId);
      const payload = await this.loadGlobalComix(GLOBALCOMIX_ORIGIN + path, cancellation);
      return readGlobalComixChapters(payload.body, payload.url);
    }
    if (this.rules.contentFormat === 'lemoon-public') {
      return readLemoonChapters(remoteId, (address: string): Promise<Object | undefined> => this.loadLemoon(address, cancellation));
    }
    if (this.rules.contentFormat === 'dbm-cn-public') {
      const payload = await this.loadOfficialPublication(dbmWorkUrl(remoteId), DBM_CN_ORIGIN, cancellation);
      return readDbmCnChapters(payload.document, remoteId);
    }
    if (this.rules.contentFormat === 'terra-historicus-public') {
      const path = terraComicPath(remoteId);
      const payload = await this.loadOfficialPublication(TERRA_HISTORICUS_ORIGIN + path, TERRA_HISTORICUS_ORIGIN, cancellation);
      return readTerraChapters(path, payload.json);
    }
    if (this.rules.contentFormat === 'comicfury-public') {
      return readComicFuryChapters(remoteId,
        (address: string): Promise<HtmlDocument> => this.loadComicFuryPage(address, cancellation));
    }
    if (this.rules.contentFormat === 'kuaikan-public-ssr') {
      const address = resolveUrl(this.baseUrl(), remoteId);
      const topic = kuaikanTopicId(address);
      if (!topic) throw new Error('快看公开章节目录来源无效');
      const payload = await this.loadKuaikanPublicPage(address, cancellation);
      if (kuaikanTopicId(payload.url) !== topic) throw new Error('快看公开章节目录来源无效');
      return readKuaikanChapters(payload.body).map((chapter: KuaikanChapter, index: number): SourceChapter => {
        const remoteId = '/web/comic/' + chapter.id;
        return {
          remoteId,
          name: chapter.accessible ? chapter.title : chapter.title + '（需授权）',
          chapterNumber: index + 1,
          url: KUAIKAN_ORIGIN + remoteId
        };
      });
    }
    const urlRule: string = legadoRuleOf(this.rules.ruleToc, ['chapterUrl', 'url', 'bookUrl', 'linkUrl']);
    const toomicsFree = urlRule === '@toomics-free-href';
    const toomicsWork = toomicsFree ? TOOMICS_GUEST_WORK.exec(remoteId) : null;
    if (toomicsFree && (!toomicsWork || !this.usesGuestAccess('toomics-free-href'))) {
      throw new Error('Toomics 游客目录地址无效');
    }
    let payload: RulePayload = toomicsWork
      ? await this.loadOfficialPublication(resolveUrl(this.baseUrl(), remoteId), TOOMICS_ORIGIN, cancellation)
      : await this.loadDirectory(this.rebaseFormerDocument(remoteId), cancellation);
    if (originOf(this.baseUrl()) === RENTA_ORIGIN && isRentaSampleTemplate(urlRule)) {
      const path = remoteId.startsWith(RENTA_ORIGIN + '/') ? remoteId.substring(RENTA_ORIGIN.length) : remoteId;
      if (payload.url !== RENTA_ORIGIN + path) throw new Error('亂搭试阅目录与作品地址不符');
      return readRentaSamples(payload.document, path);
    }
    const firstPageUrl: string = payload.url;
    const maxTocPages: number = originOf(firstPageUrl) === 'https://www.webtoons.com'
      ? MAX_WEBTOON_TOC_DOCUMENTS : MAX_PAGINATION_DOCUMENTS;
    const configuredList: string = legadoRuleOf(this.rules.ruleToc, ['chapterList', 'list', 'chapters']);
    const reverse: boolean = /^-@(?:css|xpath|json):/i.test(configuredList);
    const listRule: string = reverse ? configuredList.substring(1) : configuredList;
    if (listRule.length === 0) throw new Error('规则源缺少目录规则 ruleToc.chapterList');
    const nameRule: string = legadoRuleOf(this.rules.ruleToc, ['chapterName', 'name', 'title']);
    const timeRule: string = legadoRuleOf(this.rules.ruleToc, ['updateTime', 'time', 'date']);
    const nextRule: string = legadoRuleOf(this.rules.ruleToc, ['nextTocUrl']);
    const chapters: SourceChapter[] = [];
    const chapterUrls: Set<string> = new Set<string>();
    const pageUrls: Set<string> = new Set<string>([payload.requestedUrl, firstPageUrl]);
    const baseUrl = this.baseUrl();
    const origin = originOf(baseUrl);
    const itily = origin === ITILY_ORIGIN && nameRule === ITILY_CHAPTER_TITLE;
    let skippedLocked = false;
    let chapterOffset: number = 0;
    for (let page: number = 1; page <= maxTocPages; page++) {
      const otherOrigin = originOf(payload.url) !== origin && this.canMatchStoredUrls();
      const variables: Map<string, string> = this.variables('', page);
      const items: RuleItem[] = this.selectItems(payload, listRule, 'ruleToc.chapterList', variables);
      if (items.length === 0) throw new Error('规则源目录规则没有匹配到章节');
      let hasChapter: boolean = false;
      for (let index: number = 0; index < items.length; index++) {
        const item: RuleItem = items[index];
        variables.set('ordinal', `${chapterOffset + index + 1}`);
        if (itily && item.node && evaluateNodes([item.node], '@css:.thmb img[src*="/lockedTn.png"]', variables).length > 0) {
          hasChapter = true;
          skippedLocked = true;
          continue;
        }
        const named: string = this.readField(item, itily ? '@css:.comic-title@text' : nameRule, variables);
        const name: string = named.length > 0 ? named : this.fallbackTitle(item);
        let chapterUrl: string;
        let toomicsEpisode: number | undefined;
        if (toomicsWork) {
          const entry = TOOMICS_FREE_CHAPTER.exec(item.node?.attr('onclick')?.trim() ?? '');
          if (!entry || entry[3] !== toomicsWork[1] || entry[5] !== toomicsWork[2]) continue;
          toomicsEpisode = Number(entry[4]);
          if (!Number.isSafeInteger(toomicsEpisode)) continue;
          chapterUrl = entry[2];
        } else {
          chapterUrl = this.readFirst(item, urlRule, variables);
        }
        if (name.length === 0 && chapterUrl.length === 0) continue;
        hasChapter = true;
        const resolved: string = chapterUrl.length > 0 ? resolveUrl(payload.url, chapterUrl) : '';
        if (resolved.length > 0) {
          if (chapterUrls.has(resolved)) continue;
          chapterUrls.add(resolved);
        }
        const order: number = chapterOffset + index;
        const useResolved = (page > 1 && isDocumentRelative(chapterUrl)) ||
          (otherOrigin && chapterUrl.startsWith('/') && resolveUrl(baseUrl, chapterUrl) !== resolved);
        const chapterId: string = useResolved && resolved.length > 0 ? resolved : chapterUrl;
        const timeText: string = timeRule.length > 0 ? this.readField(item, timeRule, variables) : '';
        const chapterTitle = toomicsEpisode === undefined ? name :
          `第 ${toomicsEpisode} ${toomicsWork?.[1] === 'tc' ? '話' : '话'}${name ? ` · ${name}` : ''}`;
        chapters.push({
          remoteId: chapterId.length > 0 ? chapterId : `${remoteId}#${order}`,
          name: chapterTitle.length > 0 ? chapterTitle : `第 ${order + 1} 话`,
          chapterNumber: toomicsEpisode ?? chapterNumberOf(name, order + 1),
          url: chapterUrl.length > 0 ? resolved : undefined,
          dateUploaded: parseDateText(timeText)
        });
      }
      if (toomicsWork) break;
      if (!hasChapter) throw new Error('规则源目录解析为空，请检查 ruleToc 规则');
      chapterOffset += items.length;
      const next: RulePayload | undefined = await this.loadNextDocument(payload, nextRule, variables, pageUrls, page, '目录', maxTocPages, cancellation);
      if (!next) break;
      payload = next;
    }
    this.tocRemoteId = remoteId;
    this.tocUrl = firstPageUrl;
    if (itily) {
      if (chapters.length === 0 && skippedLocked) throw new Error('本作品的章节均需作者授权');
      return chapters.map((chapter: SourceChapter, index: number): SourceChapter => ({
        remoteId: chapter.remoteId, name: chapter.name, chapterNumber: chapters.length - index,
        url: chapter.url, dateUploaded: chapter.dateUploaded
      }));
    }
    return reverse ? chapters.reverse() : chapters;
  }

  async getMappedChapters(remoteId: string, existingIds: string[], sameSource: boolean = false): Promise<SourceChapter[]> {
    return this.withCurrentRule((request?: RequestCancellation) =>
      this.readMappedChapters(remoteId, existingIds, sameSource, request));
  }

  private async readMappedChapters(remoteId: string, existingIds: string[], sameSource: boolean,
    cancellation?: RequestCancellation): Promise<SourceChapter[]> {
    if (this.mangaDex || this.namiComi || this.rules.contentFormat === 'lemoon-public' ||
      this.rules.contentFormat === 'taddy-public' || this.rules.contentFormat === 'globalcomix-public' ||
      this.rules.contentFormat === 'mangadot-public') return this.readChapters(remoteId, cancellation);
    const oldOrigin = originOf(remoteId);
    const baseUrl = this.baseUrl();
    const targetOrigin = originOf(baseUrl);
    const mapAddress = (address: string): string => sameSource ? this.rebaseFormerDocument(address)
      : rebaseMappedHttpPath(address, oldOrigin, targetOrigin);
    const mappedId = mapAddress(remoteId);
    const chapters = await this.readChapters(mappedId, cancellation);
    const matchSourceUrls = sameSource && this.canMatchStoredUrls();
    if (existingIds.length === 0 && !matchSourceUrls) return chapters;
    const tocUrl = this.tocRemoteId === mappedId ? this.tocUrl : undefined;
    const oldByAddress = new Map<string, string>();
    for (const id of existingIds) {
      try {
        let address = mapAddress(id);
        if (address === id) {
          if (!sameSource || id.includes('#') || INLINE_REQUEST_OPTIONS.test(id)) continue;
          const base = isDocumentRelative(id) ? tocUrl : baseUrl;
          if (!base) continue;
          const resolved = parseHttpUrl(id, base);
          if (resolved.origin !== targetOrigin && !this.isOriginAllowed(resolved.origin)) continue;
          address = resolved.href;
        }
        oldByAddress.set(address, oldByAddress.has(address) ? '' : id);
      } catch (_) { /* An unrelated or credential-bearing URL cannot be mapped. */ }
    }
    const stored = new Set(existingIds);
    const returnedIds = new Set(chapters.map((chapter: SourceChapter): string => chapter.remoteId));
    return chapters.map((chapter: SourceChapter): SourceChapter => {
      if (stored.has(chapter.remoteId)) return chapter;
      const oldId = chapter.url ? oldByAddress.get(chapter.url)
        : chapter.remoteId.startsWith(mappedId + '#') ? remoteId + chapter.remoteId.substring(mappedId.length) : undefined;
      const address = chapter.url ?? '';
      let chapterId = chapter.remoteId;
      if (matchSourceUrls && (oldId === undefined || stored.has(address)) && this.urlIdentityOrigin(address, targetOrigin)) {
        chapterId = address;
      } else if (oldId && !returnedIds.has(oldId)) {
        chapterId = oldId;
      }
      if (chapterId === chapter.remoteId) return chapter;
      return { remoteId: chapterId, name: chapter.name, chapterNumber: chapter.chapterNumber, url: chapter.url,
        dateUploaded: chapter.dateUploaded, scanlator: chapter.scanlator };
    });
  }

  async getMappedPages(remoteId: string, chapterRemoteId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
    this.requireCurrentRule();
    if (this.mangaDex || this.namiComi || this.rules.contentFormat === 'lemoon-public' ||
      this.rules.contentFormat === 'taddy-public' || this.rules.contentFormat === 'globalcomix-public' ||
      this.rules.contentFormat === 'mangadot-public') {
      return this.getPages(remoteId, chapterRemoteId, cancellation);
    }
    const oldOrigin = originOf(remoteId);
    const targetOrigin = originOf(this.baseUrl());
    const mappedId = rebaseMappedHttpPath(remoteId, oldOrigin, targetOrigin);
    const synthesized = chapterRemoteId.startsWith(remoteId + '#') &&
      /^\d+$/.test(chapterRemoteId.substring(remoteId.length + 1));
    const chapter = synthesized ? mappedId : rebaseMappedHttpPath(chapterRemoteId, oldOrigin, targetOrigin);
    return this.getPages(mappedId, chapter, cancellation);
  }

  async getPages(remoteId: string, chapterRemoteId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
    return this.withCurrentRule(async (request?: RequestCancellation): Promise<PageDescriptor[]> => {
      const pages = await this.readPages(remoteId, chapterRemoteId, request);
      if (!this.ruleRevision) return pages;
      return pages.map((page: PageDescriptor): PageDescriptor => ({
        index: page.index, url: page.url, headers: page.headers, localUri: page.localUri, ruleRevision: this.ruleRevision
      }));
    }, cancellation);
  }

  private async readPages(remoteId: string, chapterRemoteId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
    if (this.rules.contentFormat === 'mangabz-public') {
      if (originOf(this.baseUrl()) !== MANGABZ_ORIGIN) throw new Error('Mangabz 官方来源无效');
      const payload = await this.load(chapterRemoteId, 'Mangabz 正文', MANGABZ_ORIGIN, cancellation);
      return readMangabzPages(remoteId, chapterRemoteId, payload.body, payload.url);
    }
    if (this.rules.contentFormat === 'utifa-public') {
      if (originOf(this.baseUrl()) !== UTIFA_ORIGIN || !/^\/api\/manga\/common\/getChapterList\?chapterId=[1-9]\d{0,14}$/.test(chapterRemoteId)) {
        throw new Error('Utifa 官方章节无效');
      }
      const payload = await this.load(chapterRemoteId, 'Utifa 正文', UTIFA_ORIGIN, cancellation);
      if (payload.url !== UTIFA_ORIGIN + chapterRemoteId) throw new Error('Utifa 官方章节重定向无效');
      return readUtifaPages(remoteId, chapterRemoteId, payload.json);
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') {
      if (originOf(this.baseUrl()) !== DOUDOU_ORIGIN) throw new Error('DouDouDoujin 官方来源无效');
      return readDouDouPages(remoteId, chapterRemoteId, cancellation);
    }
    if (this.rules.contentFormat === 'relamanhua-public') {
      const payload = await this.loadOfficialPublication(relaAddress(remoteId, chapterRemoteId), RELA_ORIGIN, cancellation);
      return readRelaPages(payload.json, remoteId, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'comicabc-public') {
      const chapters = await this.getChapters(remoteId, cancellation);
      if (!chapters.some((entry: SourceChapter): boolean => entry.remoteId === chapterRemoteId)) {
        throw new Error('無限動漫章節未開放給該作品的訪客');
      }
      const headers: Record<string, string> = { 'Referer': COMICABC_ORIGIN + '/' };
      const spec = new LegadoRequestSpec(chapterRemoteId, 'GET', headers, '');
      const reply = await this.fetch(spec, COMICABC_READER, false, cancellation);
      if (reply.url !== chapterRemoteId) throw new Error('無限動漫公開閱讀地址重定向無效');
      return readComicAbcPages(reply.body, reply.url).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, COMICABC_READER + '/')
      }));
    }
    if (this.rules.contentFormat === 'guoman8-public') {
      const payload = await this.loadOfficialPublication(guomanAddress(remoteId, chapterRemoteId), GUOMAN_ORIGIN, cancellation);
      return readGuomanPages(payload.body, remoteId, chapterRemoteId).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'copymanga-public') {
      if (originOf(this.baseUrl()) !== 'https://api.2026copy.com') throw new Error('拷贝漫画公开来源无效');
      const client = new CopymangaPublicClient(this.sourceHeaders, cancellation);
      return client.getPages(remoteId, chapterRemoteId);
    }
    if (this.mangaDex) return this.mangaDex.pages(remoteId, chapterRemoteId, cancellation);
    if (this.namiComi) return this.namiComi.pages(remoteId, chapterRemoteId, cancellation);
    if (this.isKomiic()) return readKomiicPages(remoteId, chapterRemoteId, cancellation);
    if (this.rules.contentFormat === 'dm5-public') {
      if (originOf(this.baseUrl()) !== DM5_ORIGIN || !/^\/m[1-9]\d{0,8}\/$/.test(chapterRemoteId)) {
        throw new Error('动漫屋官方章节无效');
      }
      const documents: RulePayload[] = await Promise.all([this.load(remoteId, '动漫屋详情', this.baseUrl(), cancellation), this.load(chapterRemoteId, '动漫屋正文', this.baseUrl(), cancellation)]);
      const work = documents[0];
      if (work.url !== DM5_ORIGIN + remoteId) throw new Error('动漫屋作品地址已变更');
      const reader = documents[1];
      if (reader.url !== DM5_ORIGIN + chapterRemoteId) throw new Error('动漫屋官方章节重定向无效');
      return readDm5Pages(remoteId, chapterRemoteId, work.body, reader.document, reader.body)
        .map((url: string, index: number): PageDescriptor => {
          const headers = this.imageHeaders(url, reader.url);
          headers['Referer'] = reader.url;
          return { index, url, headers };
        });
    }
    if (this.rules.contentFormat === 'manhuawu-public') {
      if (originOf(this.baseUrl()) !== MANHUAWU_ORIGIN) throw new Error('漫画屋官方来源无效');
      const payload: RulePayload = await this.load(chapterRemoteId, '漫画屋正文', this.baseUrl(), cancellation);
      return readManhuawuPages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'manben-public') {
      if (originOf(this.baseUrl()) !== MANBEN_ORIGIN) throw new Error('漫本官方来源无效');
      const url: string = resolveUrl(MANBEN_ORIGIN, chapterRemoteId);
      if (originOf(url) !== MANBEN_ORIGIN) throw new Error('漫本章节地址无效');
      const requestHeaders: Record<string, string> = this.requestHeaders(url);
      requestHeaders['Cookie'] = 'showtype=2';
      const payload: RulePayload = await this.fetch(new LegadoRequestSpec(url, 'GET', requestHeaders, ''), MANBEN_ORIGIN, false, cancellation);
      return readManbenPages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor => {
        const headers: Record<string, string> = this.imageHeaders(url, payload.url);
        headers['Referer'] = payload.url;
        return { index, url, headers };
      });
    }
    if (this.rules.contentFormat === 'mh160-public') {
      if (originOf(this.baseUrl()) !== MH160_ORIGIN) throw new Error('漫画160 官方来源无效');
      const payload: RulePayload = await this.load(chapterRemoteId, '漫画160 正文', this.baseUrl(), cancellation);
      return readMh160Pages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'twicomi-authors') {
      if (originOf(this.baseUrl()) !== 'https://api.twicomi.com') throw new Error('Twicomi 官方来源无效');
      const payload = await this.load(chapterRemoteId, 'Twicomi 公开作品', this.baseUrl(), cancellation);
      return readTwicomiAuthorPages(payload.body, remoteId, chapterRemoteId, payload.url)
        .map((url: string, index: number): PageDescriptor => ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'zaimanhua-public') {
      if (!ZAIMANHUA_DETAIL.test(remoteId) || ZAIMANHUA_DETAIL.exec(remoteId)?.[1] !== ZAIMANHUA_CHAPTER.exec(chapterRemoteId)?.[1]) throw new Error('再漫画章节地址无效');
      const payload = await this.load(chapterRemoteId, '再漫画正文', this.baseUrl(), cancellation);
      return readZaimanhuaPages(payload, remoteId, chapterRemoteId, this.baseUrl())
        .map((url: string, index: number): PageDescriptor => ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'cubari-public-link') {
      const urls: string[] = await readCubariPages(remoteId, chapterRemoteId,
        async (address: string): Promise<Object | undefined> => this.loadCubariPublic(address, cancellation));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://cubari.moe/')
      }));
    }
    if (this.rules.contentFormat === 'projectsuki-public') {
      const page = await this.loadOfficialPublication(SUKI_ORIGIN + chapterRemoteId, SUKI_ORIGIN, cancellation);
      const body = sukiRequest(remoteId, chapterRemoteId, page.document);
      const spec = new LegadoRequestSpec(SUKI_ORIGIN + '/callpage', 'POST', {
        'Content-Type': 'application/json', 'Referer': page.url, 'X-Requested-With': 'XMLHttpRequest'
      }, body);
      const payload = await this.fetch(spec, SUKI_ORIGIN, true, cancellation);
      if (payload.url !== spec.url) throw new Error('Project Suki 章节数据地址已更改');
      return readSukiPages(payload.json, chapterRemoteId).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, page.url) }));
    }
    if (this.rules.contentFormat === 'mangadraft-public') {
      if (originOf(this.baseUrl()) !== DRAFT_ORIGIN) throw new Error('MangaDraft 来源无效');
      const page = await this.load(chapterRemoteId, 'MangaDraft 章节', DRAFT_ORIGIN, cancellation);
      const first = draftFirstPage(remoteId, chapterRemoteId, page.url);
      const address = DRAFT_ORIGIN + '/api/reader/listPages?first_page=' + first + '&grouped_by_category=true';
      const payload = await this.loadOfficialPublication(address, DRAFT_ORIGIN, cancellation);
      return readDraftPages(payload.json, chapterRemoteId, first).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, page.url) }));
    }
    if (this.rules.contentFormat === 'dingmanhua-public' || this.rules.contentFormat === 'indianmanga-public') {
      const ding = this.rules.contentFormat === 'dingmanhua-public';
      const origin = ding ? DING_ORIGIN : INDIAN_ORIGIN;
      const payload = await this.loadOfficialPublication(origin + chapterRemoteId, origin, cancellation);
      const urls = ding ? readDingPages(payload.document, remoteId, chapterRemoteId, payload.url) :
        readIndianPages(payload.document, remoteId, chapterRemoteId, payload.url);
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, payload.url)
      }));
    }
    if (this.rules.contentFormat === 'xcomic-public') {
      const urls = await readXComicPages(remoteId, chapterRemoteId, this.rules.bookSourceGroup ?? '',
        (address: string): Promise<string> => this.loadXComic(address, cancellation));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: { 'Referer': XCOMIC_ORIGIN + '/' }
      }));
    }
    if (this.rules.contentFormat === 'mangaball-public') {
      const address = mangaBallChapterAddress(chapterRemoteId);
      const chapters = await this.readChapters(remoteId, cancellation);
      const chapter = chapters.find((item: SourceChapter): boolean => MANGABALL_ORIGIN + item.remoteId === address);
      if (!chapter?.url) throw new Error('Manga Ball 本章未在作品的公開中文目錄中發布');
      const payload = await this.loadMangaBall(address, '', cancellation);
      return readMangaBallPages(payload.json, remoteId, payload.url).map((url: string, index: number): PageDescriptor => ({
        url, index, headers: { 'Referer': chapter.url ?? MANGABALL_ORIGIN + '/' }
      }));
    }
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      const referer = hyrulePublicationUrl(chapterRemoteId);
      if (chapterRemoteId !== remoteId) {
        const chapters = await this.readChapters(remoteId, cancellation);
        if (!chapters.some((chapter: SourceChapter): boolean => chapter.remoteId === chapterRemoteId)) {
          throw new Error('History of Hyrule 此译版不属于所选出版物');
        }
      }
      const publication = await this.loadOfficialPublication(referer, HYRULE_ORIGIN, cancellation);
      if (!hasHyruleReader(publication.document, chapterRemoteId)) {
        throw new Error('History of Hyrule 当前版本仅提供出版信息');
      }
      const directory = await this.loadOfficialPublication(HYRULE_ORIGIN + chapterRemoteId + 'pages/', HYRULE_ORIGIN, cancellation);
      return readHyrulePages(directory.document, directory.url).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: { 'Referer': referer }
      }));
    }
    if (this.rules.contentFormat === 'mangadot-public') {
      const referer = mangaDotWebAddress(remoteId);
      const payload = await this.loadMangaDot(mangaDotChapterAddress(chapterRemoteId), false, cancellation);
      return readMangaDotPages(payload.body, remoteId, payload.url, this.rules.bookSourceGroup ?? '')
        .map((url: string, index: number): PageDescriptor => ({ index, url, headers: { 'Referer': referer } }));
    }
    if (this.rules.contentFormat === 'taddy-public') {
      const payload = await this.loadTaddy(remoteId, cancellation);
      return readTaddyPages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor => ({
        url, index
      }));
    }
    if (this.rules.contentFormat === 'globalcomix-public') {
      if (!globalComixSlug(remoteId)) throw new Error('GlobalComix 作品地址无效');
      const payload = await this.loadGlobalComix(GLOBALCOMIX_ORIGIN + globalComixChapterPath(chapterRemoteId), cancellation);
      return readGlobalComixPages(payload.body, remoteId, chapterRemoteId, payload.url)
        .map((url: string, index: number): PageDescriptor => ({ url, index, headers: { 'Referer': 'https://globalcomix.com/' } }));
    }
    if (this.rules.contentFormat === 'lemoon-public') {
      const urls = await readLemoonPages(remoteId, chapterRemoteId,
        (address: string): Promise<Object | undefined> => this.loadLemoon(address, cancellation));
      return urls.map((url: string, index: number): PageDescriptor => ({
        url, index, headers: { 'Referer': 'https://lemoon.io/' }
      }));
    }
    if (this.rules.contentFormat === 'dbm-cn-public') {
      const payload = await this.loadOfficialPublication(dbmChapterUrl(remoteId, chapterRemoteId), DBM_CN_ORIGIN, cancellation);
      return readDbmCnPages(payload.document, remoteId, chapterRemoteId);
    }
    if (this.rules.contentFormat === 'terra-historicus-public') {
      const episode = terraEpisodePath(remoteId, chapterRemoteId);
      const payload = await this.loadOfficialPublication(TERRA_HISTORICUS_ORIGIN + episode, TERRA_HISTORICUS_ORIGIN, cancellation);
      return readTerraPages(remoteId, episode, payload.json);
    }
    if (this.rules.contentFormat === 'comicfury-public') {
      const address = validatedComicFuryPage(remoteId, chapterRemoteId);
      const document = await this.loadComicFuryPage(address, cancellation);
      return readComicFuryPages(document, address).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, address)
      }));
    }
    if (this.supportsKuaikanGuestAccess()) {
      const address = resolveUrl(this.baseUrl(), chapterRemoteId);
      const chapter = kuaikanChapterId(address);
      if (!chapter) throw new Error('快看公开页图来源无效');
      const payload = await this.loadKuaikanPublicPage(address, cancellation);
      if (kuaikanChapterId(payload.url) !== chapter) throw new Error('快看公开页图来源无效');
      return readKuaikanPages(payload.body, chapter).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, payload.url)
      }));
    }
    let baseUrl = this.baseUrl();
    const synthesizedPrefix = `${remoteId}#`;
    const synthesized = chapterRemoteId.startsWith(synthesizedPrefix) &&
      /^\d+$/.test(chapterRemoteId.substring(synthesizedPrefix.length));
    const chapterUrl = this.rebaseFormerDocument(synthesized ? remoteId : chapterRemoteId);
    if (!synthesized && isDocumentRelative(chapterUrl)) {
      const current = this.rebaseFormerDocument(remoteId);
      baseUrl = (this.tocRemoteId === remoteId || this.tocRemoteId === current) && this.tocUrl
        ? this.tocUrl : (await this.loadDirectory(current, cancellation)).url;
    }
    const toomicsFree = this.usesGuestAccess('toomics-free-href');
    const toomicsAddress = toomicsFree ? resolveUrl(this.baseUrl(), chapterRemoteId) : '';
    if (toomicsFree && (!toomicsAddress || !(await this.readChapters(remoteId, cancellation)).some(
      (chapter: SourceChapter): boolean => chapter.url === toomicsAddress))) {
      throw new Error('该章节未在 Toomics 游客免费目录中');
    }
    let payload: RulePayload = toomicsAddress ? await this.loadOfficialPublication(toomicsAddress, TOOMICS_ORIGIN, cancellation)
      : await this.load(chapterUrl, '图片', baseUrl, cancellation);
    const contentUrlRule: string = legadoRuleOf(this.rules.ruleContent, ['contentUrl']);
    if (contentUrlRule.length > 0) {
      const targetContentUrl: string = this.readField(payload.rootItem(), contentUrlRule, this.variables('', 1));
      if (targetContentUrl.length > 0 && resolveUrl(payload.url, targetContentUrl) !== payload.url) {
        payload = await this.load(targetContentUrl, '正文', payload.url, cancellation);
      }
    }
    const contentRule: string = legadoRuleOf(this.rules.ruleContent, ['content', 'imageList', 'imgList', 'images']);
    if (contentRule.length === 0) throw new Error('规则源缺少正文规则 ruleContent.content');
    assertNoScript(contentRule, 'ruleContent.content');
    const nextRule: string = legadoRuleOf(this.rules.ruleContent, ['nextContentUrl']);
    if (originOf(this.baseUrl()) === DB_NEW_HOPE_ORIGIN && payload.url === payload.requestedUrl &&
      DB_NEW_HOPE_CHAPTER.test(payload.url) && contentRule === '@css:img.manga-page@src' &&
      nextRule === '@css:div.image-wrapper > a[href^="?page="]@href') {
      const options = payload.document.selectAll('.nav select option');
      if (options.length > 0) {
        return dbNewHopePages(payload.url, payload.document, options).map((url: string, index: number): PageDescriptor =>
          ({ index, url, headers: index === 0 ? this.imageHeaders(url, payload.url) : undefined }));
      }
    }
    const pages: PageDescriptor[] = [];
    const pageUrls: Set<string> = new Set<string>([payload.requestedUrl, payload.url]);
    for (let page: number = 1; page <= MAX_PAGINATION_DOCUMENTS; page++) {
      const variables: Map<string, string> = this.variables('', page);
      const remaining: number | undefined = nextRule.length > 0 ? MAX_PAGINATED_CONTENT_IMAGES - pages.length : undefined;
      const urls: string[] = extractImageUrls(payload, contentRule, variables, remaining);
      if (urls.length === 0) {
        if (originOf(this.baseUrl()) === ITILY_ORIGIN &&
          legadoRuleOf(this.rules.ruleToc, ['chapterName', 'name', 'title']) === ITILY_CHAPTER_TITLE) {
          throw new Error('本章未提供游客页图，请在官网查看授权状态');
        }
        throw new Error('规则源正文没有解析出图片地址');
      }
      for (const url of urls) {
        pages.push({ index: pages.length, url, headers: this.imageHeaders(url, payload.url) });
      }
      const next: RulePayload | undefined = await this.loadNextDocument(payload, nextRule, variables, pageUrls, page, '正文', MAX_PAGINATION_DOCUMENTS, cancellation);
      if (!next) break;
      payload = next;
    }
    return pages;
  }

  private async loadNextDocument(payload: RulePayload, rule: string, variables: Map<string, string>,
    pageUrls: Set<string>, page: number, stage: string, limit: number,
    cancellation?: RequestCancellation): Promise<RulePayload | undefined> {
    if (rule.length === 0) return undefined;
    variables.set('nextPage', `${page + 1}`);
    const links: string[] = this.readField(payload.rootItem(), rule, variables).split('\n');
    const link: string = links[0].trim();
    if (link.length === 0) return undefined;
    if (links.some((candidate: string): boolean => candidate.trim() !== link)) {
      throw new Error(`规则源${stage}分页规则匹配到多个不同地址`);
    }
    if (page === limit) throw new Error(`规则源${stage}分页超过 ${limit} 页`);
    const requestedUrl: string = resolveUrl(payload.url, link).split('#')[0];
    if (pageUrls.has(requestedUrl)) throw new Error(`规则源${stage}分页出现循环`);
    const next: RulePayload = await this.load(link, stage, payload.url, cancellation);
    if (pageUrls.has(next.url)) throw new Error(`规则源${stage}分页出现循环`);
    pageUrls.add(next.requestedUrl);
    pageUrls.add(next.url);
    return next;
  }

  private async loadDirectory(remoteId: string, cancellation?: RequestCancellation): Promise<RulePayload> {
    const detail: RulePayload = await this.load(remoteId, '目录', this.baseUrl(), cancellation);
    const rule: string = legadoRuleOf(this.rules.ruleBookInfo, ['tocUrl']);
    const tocUrl: string = this.readField(detail.rootItem(), rule, this.variables('', 1));
    if (tocUrl.length === 0) return detail;
    if (tocUrl.includes(',{')) {
      const built: LegadoRequestSpec = buildRequest(tocUrl, detail.url, this.variables('', 1));
      const origin: string = originOf(detail.url);
      if (built.method.toUpperCase() !== 'POST' || originOf(built.url) !== origin || originOf(this.baseUrl()) !== origin) {
        throw new Error('目录请求参数仅支持原站点的 POST 请求');
      }
      const headers: Record<string, string> = this.mergeSourceHeaders(built.headers, detail.url);
      return this.fetch(new LegadoRequestSpec(built.url, 'POST', headers, built.body, built.charset), origin, false, cancellation);
    }
    if (resolveUrl(detail.url, tocUrl) === detail.url) return detail;
    return this.load(tocUrl, '目录', detail.url, cancellation);
  }

  private baseUrl(): string {
    const url: string = this.rules.bookSourceUrl.trim();
    if (this.rules.contentFormat === 'mangaball-public' && url === 'https://mangaball.com') return MANGABALL_ORIGIN;
    if (url.length === 0) throw new Error('规则源缺少 bookSourceUrl');
    return url;
  }

  private documentUrl(remoteId: string, stage: string, baseUrl: string): string {
    const url: string = resolveUrl(baseUrl, remoteId);
    this.assertSourceOrigin(url, stage);
    return url;
  }

  private async load(remoteId: string, stage: string, baseUrl: string = this.baseUrl(),
    cancellation?: RequestCancellation): Promise<RulePayload> {
    const url: string = this.documentUrl(remoteId, stage, baseUrl);
    return this.fetch(new LegadoRequestSpec(url, 'GET', this.requestHeaders(url), ''), undefined, stage === '目录', cancellation);
  }

  private async loadCubariPublic(address: string, cancellation?: RequestCancellation): Promise<Object | undefined> {
    if (originOf(this.baseUrl()) !== CUBARI_ORIGIN) throw new Error('Cubari 公开来源无效');
    const payload: RulePayload = await this.load(address, 'Cubari 公开数据', this.baseUrl(), cancellation);
    if (payload.url !== address) throw new Error('Cubari 官方地址重定向无效');
    return payload.json;
  }

  private async loadKuaikanPublicPage(address: string, cancellation?: RequestCancellation): Promise<RulePayload> {
    if (originOf(this.baseUrl()) !== KUAIKAN_ORIGIN) throw new Error('快看官方来源无效');
    const headers: Record<string, string> = {};
    const agent = Object.keys(this.sourceHeaders).find((key: string): boolean => key.toLowerCase() === 'user-agent');
    if (agent) headers[agent] = this.sourceHeaders[agent];
    return this.fetch(new LegadoRequestSpec(address, 'GET', headers, ''), KUAIKAN_ORIGIN, false, cancellation);
  }

  private async loadLemoon(address: string, cancellation?: RequestCancellation): Promise<Object | undefined> {
    if (originOf(this.baseUrl()) !== LEMOON_ORIGIN || originOf(address) !== LEMOON_ORIGIN) {
      throw new Error('Lemoon 官方图源地址无效');
    }
    const headers: Record<string, string> = {
      'Accept': 'application/json', 'Referer': 'https://lemoon.io/',
      'app-name-code': 'lemoon-web', 'app-version': '2.0.0'
    };
    const payload = await this.fetch(new LegadoRequestSpec(address, 'GET', headers, ''), LEMOON_ORIGIN, false, cancellation);
    if (payload.url !== address) throw new Error('Lemoon 官方接口重定向无效');
    return payload.json;
  }

  private async loadTaddy(address: string, cancellation?: RequestCancellation): Promise<RulePayload> {
    if (!taddyFeedId(address)) throw new Error('Taddy 官方公开图书地址无效');
    return this.loadOfficialPublication(address, TADDY_ORIGIN, cancellation);
  }

  private async loadXComic(address: string, cancellation?: RequestCancellation): Promise<string> {
    const payload = await this.loadOfficialPublication(address, XCOMIC_ORIGIN, cancellation);
    return payload.body;
  }

  private async loadMangaDot(address: string, shareCatalog: boolean, cancellation?: RequestCancellation): Promise<RulePayload> {
    if (originOf(this.baseUrl()) !== MANGADOT_ORIGIN || originOf(address) !== MANGADOT_ORIGIN) {
      throw new Error('MangaDot 官方来源无效');
    }
    const headers: Record<string, string> = { 'Referer': MANGADOT_ORIGIN + '/', 'X-Requested-With': 'XMLHttpRequest' };
    const payload = await this.fetch(new LegadoRequestSpec(address, 'GET', headers, ''), MANGADOT_ORIGIN, shareCatalog, cancellation);
    if (payload.url !== address) throw new Error('MangaDot 官方接口重定向无效');
    return payload;
  }

  private async loadGlobalComixWork(remoteId: string, cancellation?: RequestCancellation): Promise<RulePayload> {
    const slug = globalComixSlug(remoteId);
    if (!slug) throw new Error('GlobalComix 作品地址无效');
    return this.loadGlobalComix(GLOBALCOMIX_ORIGIN + '/v1/read/' + slug, cancellation);
  }

  private async loadGlobalComix(address: string, cancellation?: RequestCancellation): Promise<RulePayload> {
    if (originOf(this.baseUrl()) !== GLOBALCOMIX_ORIGIN || originOf(address) !== GLOBALCOMIX_ORIGIN) {
      throw new Error('GlobalComix 官方来源无效');
    }
    const key = Object.keys(this.sourceHeaders).find((name: string): boolean => name.toLowerCase() === 'x-gc-client');
    const client = key ? this.sourceHeaders[key] : '';
    if (!/^gck_[a-f0-9]{32}$/.test(client)) throw new Error('GlobalComix 缺少有效的公开客户端标识');
    const headers: Record<string, string> = {
      'Accept': 'application/json', 'Origin': 'https://globalcomix.com', 'Referer': 'https://globalcomix.com/',
      'x-gc-client': client, 'x-gc-identmode': 'cookie'
    };
    const payload = await this.fetch(new LegadoRequestSpec(address, 'GET', headers, ''), GLOBALCOMIX_ORIGIN, false, cancellation);
    if (payload.url !== address) throw new Error('GlobalComix 官方接口重定向无效');
    return payload;
  }

  private async loadMangaBall(address: string, body: string = '', cancellation?: RequestCancellation): Promise<RulePayload> {
    if (originOf(this.baseUrl()) !== MANGABALL_ORIGIN || originOf(address) !== MANGABALL_ORIGIN) {
      throw new Error('Manga Ball 官方地址無效');
    }
    const headers: Record<string, string> = {
      'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'Referer': MANGABALL_ORIGIN + '/'
    };
    if (body) {
      headers['Content-Type'] = 'application/json';
      headers['Origin'] = MANGABALL_ORIGIN;
    }
    const maxBytes = body && address === MANGABALL_ORIGIN + MANGABALL_DIRECTORY ? MAX_MANGABALL_DIRECTORY_BYTES : undefined;
    const payload = await this.fetch(new LegadoRequestSpec(address, body ? 'POST' : 'GET', headers, body),
      MANGABALL_ORIGIN, true, cancellation, maxBytes);
    if (payload.url !== address) throw new Error('Manga Ball 官方地址重定向無效');
    return payload;
  }

  private async loadOfficialPublication(address: string, origin: string, cancellation?: RequestCancellation): Promise<RulePayload> {
    if (originOf(this.baseUrl()) !== origin || originOf(address) !== origin) throw new Error('官方图源地址无效');
    const headers: Record<string, string> = origin === TOOMICS_ORIGIN ? {} : { 'Referer': origin + '/' };
    if (origin === TOOMICS_ORIGIN) {
      const agent = Object.keys(this.sourceHeaders).find((key: string): boolean => key.toLowerCase() === 'user-agent');
      if (agent) headers[agent] = this.sourceHeaders[agent];
    }
    if (origin === TERRA_HISTORICUS_ORIGIN || (origin === XCOMIC_ORIGIN && address.startsWith(origin + '/query/?'))) {
      headers['Accept'] = 'application/json';
    }
    const payload = await this.fetch(new LegadoRequestSpec(address, 'GET', headers, ''), origin, true, cancellation);
    if (payload.url !== address) throw new Error('官方图源页面重定向无效');
    if (origin === TERRA_HISTORICUS_ORIGIN && (!payload.json || evaluateJsonValue(payload.json, '$.code')[0] !== '0')) {
      throw new Error('泰拉记事社未返回公开内容');
    }
    return payload;
  }

  private async loadComicFuryPage(address: string, cancellation?: RequestCancellation): Promise<HtmlDocument> {
    if (originOf(this.baseUrl()) !== 'https://comicfury.com') throw new Error('Comic Fury 官方来源无效');
    this.assertSourceOrigin(address, 'Comic Fury');
    const payload = await this.fetch(new LegadoRequestSpec(address, 'GET', {}, ''), originOf(address), false, cancellation);
    if (payload.url !== address) throw new Error('Comic Fury 公开页面重定向无效');
    return payload.document;
  }

  private async fetch(spec: LegadoRequestSpec, pinnedOrigin?: string, shareCatalog: boolean = false,
    cancellation?: RequestCancellation, maxBytes?: number): Promise<RulePayload> {
    const sourceUrl = this.baseUrl();
    const sourceOrigin = originOf(sourceUrl);
    const scope = shareCatalog ? JSON.stringify([this.sourceId, sourceOrigin, pinnedOrigin ?? '', this.rules.allowedHosts ?? []]) : undefined;
    const request = originOf(spec.url) === sourceOrigin ? spec : new LegadoRequestSpec(
      spec.url, spec.method, headersForOtherOrigin(spec.headers, sourceUrl), spec.body, spec.charset);
    const response = await fetchText(request, undefined, (origin: string): boolean =>
      pinnedOrigin !== undefined ? origin === pinnedOrigin : this.isOriginAllowed(origin), scope, undefined, cancellation,
      maxBytes);
    return new RulePayload(response.url, response.body, spec.url.split('#')[0]);
  }

  private selectItems(payload: RulePayload, rule: string, where: string, variables: Map<string, string>): RuleItem[] {
    assertNoScript(rule, where);
    if (isJsonRule(rule)) {
      const json: Object | undefined = payload.json;
      if (json === undefined) throw new Error(`${where} 使用了 JSON 规则，但来源返回的不是 JSON`);
      const paths: string[] = jsonPathsOf(rule);
      for (const path of paths) {
        const matches: Object[] = selectJsonValues(json, path, paths.length > 1);
        const rows: Object[] = [];
        for (const value of matches) {
          if (Array.isArray(value)) rows.push(...(value as Object[]));
          else rows.push(value);
        }
        if (rows.length > 0) return rows.map((value: Object): RuleItem => RuleItem.ofJson(value));
      }
      return [];
    }
    return evaluateNodes([payload.document.root], rule, variables).map((node: HtmlNode): RuleItem => RuleItem.ofNode(node));
  }

  private readField(item: RuleItem, rule: string, variables: Map<string, string>, imageBaseUrl?: string): string {
    if (rule.trim().length === 0) return '';
    assertNoScript(rule, '规则');
    if (rule === '@dm5-public-work-url') {
      if (this.rules.contentFormat !== 'dm5-public' || originOf(this.baseUrl()) !== DM5_ORIGIN || !item.node) {
        throw new Error('动漫屋官方目录来源无效');
      }
      return readDm5WorkLink(item.node);
    }
    if (rule === '@buding-public-cover') {
      if (originOf(this.baseUrl()) !== 'https://hxy4.com' || !item.node) throw new Error('布丁漫画官方封面来源无效');
      const style: string = evaluateText([item.node], 'p.mh-cover@style', variables);
      return (/^background-image:\s*url\((https:\/\/[^\s"'<>()[\]]+)\)\s*;?$/.exec(style)?.[1] ?? '')
        .replace(/&amp;/g, '&');
    }
    if (rule.trim().startsWith('@tmpl:')) {
      const template: string = rule.trim().substring(6);
      let matchedAny: boolean = false;
      const rendered: string = template.replace(/\{\{\s*([^}]+?)\s*\}\}/g, (_m: string, expr: string): string => {
        const trimmedExpr: string = expr.trim();
        const encode: boolean = trimmedExpr.startsWith('urlencode:');
        const fieldRule: string = encode ? trimmedExpr.substring(10).trim() : trimmedExpr;
        const resolved: string = (variables.get(fieldRule) ?? this.readFieldValue(item, fieldRule, variables, imageBaseUrl)).trim();
        if (resolved.length > 0) matchedAny = true;
        return encode ? encodeURIComponent(resolved) : resolved;
      });
      return matchedAny ? rendered : '';
    }
    const parts: string[] = rule.split('##');
    if (parts.length === 1) return this.readFieldValue(item, rule, variables, imageBaseUrl);
    if (parts.length !== 3 || parts[0].trim().length === 0 ||
      (parts[1] !== '^' && parts[1] !== '$') || /[$\\]/.test(parts[2])) {
      throw new Error('规则源字段替换仅支持 ^ 或 $ 锚点与固定文本');
    }
    const value: string = this.readFieldValue(item, parts[0], variables, imageBaseUrl);
    if (value.length === 0) return '';
    return parts[1] === '^' ? parts[2] + value : value + parts[2];
  }

  private readFieldValue(item: RuleItem, rule: string, variables: Map<string, string>, imageBaseUrl?: string): string {
    if (item.json !== undefined) {
      if (rule.trim().startsWith('@css:')) return '';
      const paths: string[] = jsonPathsOf(rule);
      for (const path of paths) {
        const value: string = evaluateJsonValue(item.json, path, paths.length > 1).join('\n').trim();
        if (value.length > 0) return value;
      }
      return '';
    }
    if (!item.node || isJsonRule(rule)) return '';
    if (imageBaseUrl !== undefined) {
      return evaluateText([item.node], rule, variables, (value: string): string => firstSrcsetUrl(value, imageBaseUrl));
    }
    return evaluateText([item.node], rule, variables);
  }

  /** HTML image rules frequently store the address in a lazy-load attribute instead of the accessor. */
  private readFirst(item: RuleItem, rule: string, variables: Map<string, string>, imageBaseUrl?: string): string {
    const value: string = this.readField(item, rule, variables, imageBaseUrl);
    if (value.length > 0) return value;
    if (rule.trim().length === 0 || item.json !== undefined || !item.node) return '';
    const nodes: HtmlNode[] = evaluateNodes([item.node], rule, variables);
    for (const node of nodes) {
      const attribute: string = firstImageAttribute(node);
      if (attribute.length > 0) return attribute;
    }
    return '';
  }

  private fallbackTitle(item: RuleItem): string {
    if (item.json !== undefined) return '';
    if (!item.node) return '';
    if (item.node.tag === 'html' || item.node.tag === '#document') {
      const title: string = evaluateText([item.node], '@css:title@text', new Map<string, string>());
      if (title.length > 0) return title;
      return evaluateText([item.node], '@css:h1@text', new Map<string, string>());
    }
    const anchor: string = evaluateText([item.node], '@css:a@text', new Map<string, string>());
    if (anchor.length > 0) return anchor.split('\n')[0];
    return collapseWhitespace(item.node.textContent());
  }

  private requestHeaders(referer: string): Record<string, string> {
    const headers: Record<string, string> = {};
    for (const key of Object.keys(this.sourceHeaders)) headers[key] = this.sourceHeaders[key];
    if (!hasKey(headers, 'Referer')) headers['Referer'] = referer;
    return headers;
  }

  private imageHeaders(url: string, referer: string): Record<string, string> {
    if (originOf(url).toLowerCase() === originOf(this.baseUrl()).toLowerCase()) {
      return this.requestHeaders(referer);
    }
    const headers: Record<string, string> = { 'Referer': `${originOf(referer)}/` };
    for (const key of Object.keys(this.sourceHeaders)) {
      if (key.toLowerCase() === 'user-agent') headers[key] = this.sourceHeaders[key];
    }
    return headers;
  }

  private mergeSourceHeaders(headers: Record<string, string>, referer: string): Record<string, string> {
    const merged: Record<string, string> = {};
    for (const key of Object.keys(this.sourceHeaders)) merged[key] = this.sourceHeaders[key];
    for (const key of Object.keys(headers)) merged[key] = headers[key];
    if (!hasKey(merged, 'Referer')) merged['Referer'] = referer;
    return merged;
  }

  private imageUrl(raw: string, referer: string): string {
    const resolved: string = resolveUrl(referer, raw);
    return resolved.startsWith('http://') || resolved.startsWith('https://') ? resolved : '';
  }

  private isOriginAllowed(targetOrigin: string): boolean {
    const sourceOrigin: string = originOf(this.baseUrl());
    if (sourceOrigin.length > 0 && targetOrigin === sourceOrigin) return true;
    const allowed: string[] | undefined = this.rules.allowedHosts;
    if (!allowed || allowed.length === 0) return false;
    if (!targetOrigin.startsWith('https://')) return false;
    const host: string = targetOrigin.substring(8).split(':')[0].toLowerCase();
    for (const pattern of allowed) {
      const normalized: string = pattern.trim().toLowerCase();
      if (!normalized) continue;
      if (normalized.startsWith('*.')) {
        const suffix: string = normalized.substring(1);
        if (host.endsWith(suffix) && host.length > suffix.length) return true;
      } else if (host === normalized) {
        return true;
      }
    }
    return false;
  }

  private assertSourceOrigin(url: string, stage: string): void {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw new Error(`${stage}请求地址不是 http(s)：${url}`);
    }
    const targetOrigin = originOf(url);
    if (this.isOriginAllowed(targetOrigin)) return;
    throw new Error(`${stage}请求离开了书源站点，已阻止`);
  }

  private variables(key: string, page: number): Map<string, string> {
    const variables: Map<string, string> = new Map<string, string>();
    variables.set('key', encodeURIComponent(key));
    variables.set('rawKey', key);
    variables.set('page', `${page}`);
    variables.set('baseUrl', this.baseUrl());
    variables.set('bookSourceUrl', this.baseUrl());
    variables.set('sourceName', this.rules.bookSourceName);
    return variables;
  }
}

function isDocumentRelative(address: string): boolean {
  return !address.startsWith('/') && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(address);
}

/** One Legado explore entry: `名称::URL` or `名称::URL::{选项}`, one per line or separated by `&&`. */
export interface LegadoExploreCategory {
  readonly id: string;
  readonly name: string;
  readonly template: string;
}

export function parseExploreCategories(exploreUrl: string): LegadoExploreCategory[] {
  const categories: LegadoExploreCategory[] = [];
  for (const rawLine of exploreUrl.split(/\n|&&/)) {
    const line: string = rawLine.trim();
    if (line.length === 0) continue;
    if (line.includes('@js:') || line.includes('<js>')) continue;
    const separator: number = line.indexOf('::');
    const name: string = separator >= 0 ? line.substring(0, separator).trim() : '';
    const template: string = separator >= 0 ? line.substring(separator + 2).trim() : line;
    if (template.length === 0) continue;
    // A bare label carries no address: only a `名称::URL` pair or a URL-looking template is a category.
    if (separator < 0 && !looksLikeAddress(template)) continue;
    categories.push({
      id: `${categories.length}`,
      name: name.length > 0 ? name : `发现 ${categories.length + 1}`,
      template
    });
  }
  return categories;
}

function looksLikeAddress(template: string): boolean {
  return template.startsWith('/') || template.startsWith('http://') || template.startsWith('https://');
}

function hasAnyRule(rules: Record<string, string> | undefined): boolean {
  if (!rules) return false;
  for (const key of Object.keys(rules)) {
    const value: string | undefined = rules[key];
    if (typeof value === 'string' && value.trim().length > 0) return true;
  }
  return false;
}

const ZAIMANHUA_ORIGIN: string = 'https://v4api.zaimanhua.com';
const ZAIMANHUA_DETAIL: RegExp = /^\/app\/v1\/comic\/detail\/([1-9]\d*)\?_v=2\.2\.5$/;
const ZAIMANHUA_CHAPTER: RegExp = /^\/app\/v1\/comic\/chapter\/([1-9]\d*)\/([1-9]\d*)\?_v=2\.2\.5$/;

function readZaimanhuaChapters(payload: RulePayload, remoteId: string, baseUrl: string): SourceChapter[] {
  const detail: RegExpExecArray | null = ZAIMANHUA_DETAIL.exec(remoteId);
  const json: Object | undefined = payload.json;
  if (!detail || !json || originOf(baseUrl) !== ZAIMANHUA_ORIGIN ||
    payload.url !== ZAIMANHUA_ORIGIN + remoteId || selectJsonValues(json, '$.errno')[0] !== 0 ||
    selectJsonValues(json, '$.data.data.id')[0] !== Number(detail[1])) {
    throw new Error('再漫画官方目录响应无效');
  }
  const chapters: SourceChapter[] = [];
  const seen: Set<number> = new Set<number>();
  for (const group of selectJsonValues(json, '$.data.data.chapters[*]')) {
    const groupName: string = evaluateJsonValue(group, '$.title')[0] ?? '';
    const items: Object[] = selectJsonValues(group, '$.data[*]');
    if (seen.size + items.length > 10000) throw new Error('再漫画章节数超出上限');
    for (let index: number = 0; index < items.length; index++) {
      const item: Object = items[index];
      const id: Object = selectJsonValues(item, '$.chapter_id')[0];
      if (typeof id !== 'number' || !Number.isSafeInteger(id) || id < 1 || seen.has(id)) continue;
      seen.add(id);
      const title: string = evaluateJsonValue(item, '$.chapter_title')[0] ?? String(id);
      if (selectJsonValues(item, '$.canRead')[0] !== true || selectJsonValues(item, '$.is_fee')[0] !== false) continue;
      const updated: number = Number(evaluateJsonValue(item, '$.updatetime')[0]);
      chapters.push({
        remoteId: '/app/v1/comic/chapter/' + detail[1] + '/' + id + '?_v=2.2.5',
        name: title,
        chapterNumber: chapterNumberOf(title, items.length - index),
        scanlator: groupName,
        url: 'https://m.zaimanhua.com/pages/comic/page?comic_id=' + detail[1] + '&chapter_id=' + id,
        dateUploaded: Number.isFinite(updated) && updated > 0 ? updated * 1000 : undefined
      });
    }
  }
  if (chapters.length === 0) throw new Error('再漫画没有返回游客可见章节目录');
  return chapters;
}

function readZaimanhuaPages(payload: RulePayload, remoteId: string, chapterRemoteId: string, baseUrl: string): string[] {
  const detail: RegExpExecArray | null = ZAIMANHUA_DETAIL.exec(remoteId);
  const chapter: RegExpExecArray | null = ZAIMANHUA_CHAPTER.exec(chapterRemoteId);
  const json: Object | undefined = payload.json;
  if (!detail || !chapter || detail[1] !== chapter[1] || !json || originOf(baseUrl) !== ZAIMANHUA_ORIGIN ||
    payload.url !== ZAIMANHUA_ORIGIN + chapterRemoteId || selectJsonValues(json, '$.errno')[0] !== 0 ||
    selectJsonValues(json, '$.data.data.comic_id')[0] !== Number(chapter[1]) ||
    selectJsonValues(json, '$.data.data.chapter_id')[0] !== Number(chapter[2])) {
    throw new Error('再漫画官方页图响应无效');
  }
  if (selectJsonValues(json, '$.data.data.canRead')[0] !== true) throw new Error('再漫画本章需授权');
  const pages: string[] = evaluateJsonValue(json, '$.data.data.page_url_hd[*]');
  if (pages.length === 0 || pages.length > 2000 || pages.length !== selectJsonValues(json, '$.data.data.picnum')[0] ||
    pages.some((url: string): boolean => !url.startsWith('https://images.zaimanhua.com/'))) {
    throw new Error('再漫画页图数量或来源无效');
  }
  return pages;
}

class RulePayload {
  readonly url: string;
  readonly requestedUrl: string;
  readonly body: string;
  readonly document: HtmlDocument;
  readonly json: Object | undefined;

  constructor(url: string, body: string, requestedUrl: string) {
    this.url = url;
    this.requestedUrl = requestedUrl;
    this.body = body;
    this.json = parseJsonBody(body);
    this.document = parseHtml(body);
  }

  rootItem(): RuleItem {
    return this.json !== undefined ? RuleItem.ofJson(this.json) : RuleItem.ofNode(this.document.root);
  }
}

class RuleItem {
  readonly node: HtmlNode | undefined;
  readonly json: Object | undefined;

  constructor(node: HtmlNode | undefined, json: Object | undefined) {
    this.node = node;
    this.json = json;
  }

  static ofNode(node: HtmlNode): RuleItem { return new RuleItem(node, undefined); }
  static ofJson(json: Object): RuleItem { return new RuleItem(undefined, json); }
}

export function isJsonRule(rule: string): boolean {
  const trimmed: string = rule.trim();
  return trimmed.startsWith('@json:') || trimmed.startsWith('$');
}

export function jsonPathOf(rule: string): string {
  let value: string = rule.trim();
  if (value.startsWith('@json:')) value = value.substring(6).trim();
  const accessor: number = value.lastIndexOf('@');
  if (accessor > 0) {
    const tail: string = value.substring(accessor + 1).trim();
    if (tail === 'text' || tail === 'html' || tail === 'content') value = value.substring(0, accessor).trim();
  }
  if (value.startsWith('$')) return value;
  return `$.${value}`;
}

function jsonPathsOf(rule: string): string[] {
  const paths: string[] = [];
  let start: number = 0;
  let brackets: number = 0;
  let quote: string = '';
  for (let index: number = 0; index < rule.length; index++) {
    const char: string = rule[index];
    if (quote.length > 0) {
      if (char === '\\') index++;
      else if (char === quote) quote = '';
    } else if (char === '[') {
      brackets++;
    } else if (char === ']' && brackets > 0) {
      brackets--;
    } else if (brackets > 0 && (char === "'" || char === '"')) {
      quote = char;
    } else if (brackets === 0 && rule.startsWith('||', index)) {
      paths.push(jsonPathOf(rule.substring(start, index)));
      start = index + 2;
      index++;
    }
  }
  paths.push(jsonPathOf(rule.substring(start)));
  return paths;
}

function extractImageUrls(payload: RulePayload, rule: string, variables: Map<string, string>, maxImages?: number): string[] {
  const urls: Set<string> = new Set<string>();
  const push = (candidate: string): void => {
    const value: string = candidate.trim().replace(/^"|"$/g, '');
    if (value.length === 0) return;
    const resolved: string = resolveUrl(payload.url, value);
    if (!resolved.startsWith('http://') && !resolved.startsWith('https://')) return;
    if (urls.has(resolved)) return;
    if (maxImages !== undefined && urls.size >= maxImages) {
      throw new Error(`规则源正文分页超过 ${MAX_PAGINATED_CONTENT_IMAGES} 张图片`);
    }
    urls.add(resolved);
  };
  const jsonRule: boolean = isJsonRule(rule);
  const paths: string[] = jsonRule ? jsonPathsOf(rule) : [rule];
  if (payload.json && /^https:\/\/api\.zealplane\.com\/api\/projects\/id\/[a-f0-9]{24}$/.test(payload.url) &&
    paths.join('|') === '$.project.allImages[*]|$.project.comicPages[*]|$.project.thumbnailImages[*]') {
    const all = evaluateJsonValue(payload.json, paths[0]);
    const images = all.length ? all : evaluateJsonValue(payload.json, paths[2]).concat(evaluateJsonValue(payload.json, paths[1]));
    for (const image of images) push(image);
    return Array.from(urls);
  }
  for (const path of paths) {
    const rawTexts: string[] = jsonRule
      ? (payload.json !== undefined ? evaluateJsonValue(payload.json, path, paths.length > 1) : [])
      : evaluateTexts([payload.document.root], path, variables, (value: string): string => firstSrcsetUrl(value, payload.url));
    for (const text of rawTexts) {
      const value: string = text.trim();
      if (value.startsWith('[')) {
        const parsed: string[] | undefined = tryParseStringArray(value);
        if (parsed) {
          for (const item of parsed) push(item);
          continue;
        }
      }
      for (const line of value.split(/\s+/)) push(line);
    }
    if (urls.size > 0) break;
  }
  if (urls.size === 0 && !jsonRule) {
    for (const node of evaluateNodes([payload.document.root], rule, variables)) {
      const attribute: string = firstImageAttribute(node);
      push(attribute.length > 0 ? attribute : collapseWhitespace(node.textContent()));
    }
  }
  return Array.from(urls);
}

function firstSrcsetUrl(value: string, baseUrl: string): string {
  const space: RegExp = /[\t\n\f\r ]/;
  let position: number = 0;
  while (position < value.length) {
    while (position < value.length && (space.test(value[position]) || value[position] === ',')) position++;
    const urlStart: number = position;
    while (position < value.length && !space.test(value[position])) position++;
    let candidate: string = value.substring(urlStart, position);
    if (candidate.endsWith(',')) {
      candidate = candidate.replace(/,+$/, '');
    } else {
      while (position < value.length && space.test(value[position])) position++;
      const descriptorStart: number = position;
      let inParens: boolean = false;
      while (position < value.length) {
        const char: string = value[position];
        if (!inParens && char === ',') break;
        if (char === '(') inParens = true;
        else if (char === ')') inParens = false;
        position++;
      }
      const descriptor: string = value.substring(descriptorStart, position).replace(/[\t\n\f\r ]+$/, '');
      if (descriptor.length > 0 && !validSrcsetDescriptor(descriptor)) continue;
    }
    if (candidate.length === 0 || /[\\\x00-\x1f\x7f]/.test(candidate)) continue;
    if (/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:e[+-]?\d+)?[wxh]$/i.test(candidate)) continue;
    const absolute: string = candidate.startsWith('//') ? `https:${candidate}` : candidate;
    if (/^[a-z][a-z0-9+.-]*:/i.test(absolute) &&
      (!/^https?:\/\/[^/?#]/i.test(absolute) || !/^https?:\/\//.test(originOf(absolute)))) continue;
    const resolved: string = resolveUrl(baseUrl, candidate);
    if (/^https?:\/\//.test(resolved) && !/^https?:\/\/[^/?#]*@/.test(resolved)) return resolved;
  }
  return '';
}

function validSrcsetDescriptor(descriptor: string): boolean {
  if (!/^\d+w$/.test(descriptor) && !/^(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?x$/.test(descriptor)) return false;
  const number: number = Number(descriptor.substring(0, descriptor.length - 1));
  return Number.isFinite(number) && number > 0;
}

function tryParseStringArray(value: string): string[] | undefined {
  try {
    const parsed: Object = JSON.parse(value) as Object;
    if (!Array.isArray(parsed)) return undefined;
    const items: Object[] = parsed as Object[];
    return items.filter((item: Object): boolean => typeof item === 'string').map((item: Object): string => item as string);
  } catch (_) {
    return undefined;
  }
}

function splitGenres(kind: string): string[] {
  if (kind.trim().length === 0) return [];
  return Array.from(new Set<string>(kind.split(/[,，、；;·|\n\r]+/).map((item: string): string => item.trim())
    .filter((item: string): boolean => item.length > 0)));
}

function normalizeStatus(state: string): string | undefined {
  const value: string = state.trim();
  if (value.length === 0) return undefined;
  if (value.includes('完')) return '已完结';
  if (value.includes('连载')) return '连载中';
  return value;
}

function chapterNumberOf(name: string, fallback: number): number {
  const match: RegExpMatchArray | null = name.match(/(\d+(?:\.\d+)?)/);
  if (!match) return fallback;
  const parsed: number = Number.parseFloat(match[1]);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function parseDateText(text: string): number | undefined {
  const value: string = text.trim();
  if (value.length === 0) return undefined;
  if (/^\d{13}$/.test(value)) return Number.parseInt(value, 10);
  if (/^\d{10}$/.test(value)) return Number.parseInt(value, 10) * 1000;
  const normalized: string = value.replace(/[年月]/g, '-').replace(/日/g, '').replace(/\//g, '-');
  const parsed: number = Date.parse(normalized);
  return Number.isFinite(parsed) ? parsed : undefined;
}

function hasKey(headers: Record<string, string>, name: string): boolean {
  for (const key of Object.keys(headers)) {
    if (key.toLowerCase() === name.toLowerCase()) return true;
  }
  return false;
}
