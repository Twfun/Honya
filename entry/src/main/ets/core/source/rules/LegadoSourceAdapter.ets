import { JCOMIC_ORIGIN, jcomicSingleChapter, readJComicPages, readJComicSeriesChapters } from './JComicPublic';
import { HANMAN18_ORIGIN, readHanman18Pages } from './Hanman18Public';
import { ROUMANWU_ORIGIN, readRoumanwuPages } from './RoumanwuPublic';
import { BOYLOVE_ORIGIN, boyloveWorkId, normalizeBoyloveListing, readBoyloveChapters, readBoylovePages } from './BoylovePublic';
import { PANDA_ORIGIN, pandaArchiveApi, pandaArchiveChapters, pandaArchiveDetails, pandaArchiveHasNext, pandaArchivePages, pandaArchivePath } from './PandaChaikaPublic';
import { RUMANHUA_CLONE_ORIGIN, readRumanhuaClonePages } from './RumanhuaClonePublic';
import { DOUJIVA_ORIGIN, doujivaApiAddress, doujivaEntryPath, doujivaHasNext, readDoujivaChapters, readDoujivaDetails, readDoujivaPages } from './DoujivaPublic';
import { FAVCOMIC_ORIGIN, readFavComicPages } from './FavComicPublic';
import { NAISHO_ORIGIN, NaishoPublicClient, readNaishoChapters, readNaishoPages } from './NaishoPublic';
import { MANGABZ_ORIGIN, readMangabzPages } from './MangabzPublic';
import { TOONLOOK_ORIGIN, readToonLookChapters, readToonLookPages } from './ToonLookPublic';
import { SIN90_MOBILE, SIN90_ORIGIN, Sin90Reader, readSin90Pages, readSin90VisibleReader, sin90ChapterPath } from './Sin90Public';
import { SIN92_ORIGIN, readSin92Pages, sin92ChapterPath } from './Sin92Public';
import { AHRI_ORIGIN, ahriArticleAddress, readAhriDetails, readAhriChapters, readAhriPages } from './AhriGalleryPublic';
import { MANHUAWU_ORIGIN, readManhuawuPages } from './ManhuawuPublic';
import { KANMAN_ORIGIN, readKanmanPublicPages } from './KanmanPublic';
import { DM5_ORIGIN, readDm5Pages, readDm5WorkLink } from './Dm5Public';
import { DOUDOU_ORIGIN, readDouDouCatalogue, readDouDouChapters, readDouDouDetails, readDouDouPages } from './DouDouDoujinPublic';
import { MANBEN_ORIGIN, readManbenPages } from './ManbenPublic';
import { MH160_ORIGIN, readMh160Pages } from './Mh160Public';
import { GODA_WEB_ORIGIN, readGoDaChapters, readGoDaPages } from './GoDaPublic';
import { readUtifaChapters, readUtifaPages, UTIFA_ORIGIN, utifaHasMore, utifaLookup } from './UtifaPublic';
import { JUNMEITU_ORIGIN, readJunmeituPages } from './JunmeituPublic';
import { CMANHUA_ORIGIN, CManhuaListing, CManhuaPublicClient } from './CManhuaPublic';
import { CUBARI_ORIGIN, cubariSeriesPath, readCubariChapters, readCubariDetails, readCubariPages } from './CubariPublic';
import { KOMIIC_API, KOMIIC_ORIGIN, loadKomiicDetails, readKomiicChapters, readKomiicPages, searchKomiic } from './KomiicPublic';
import { LEMOON_ORIGIN, lemoonHasNext, readLemoonChapters, readLemoonLatest, readLemoonPages } from './LemoonPublic';
import { TERRA_HISTORICUS_ORIGIN, readTerraChapters, readTerraPages } from './TerraHistoricusPublic';
import { kusowankaSearchUrl, kusowankaPostUrl, kusowankaPostTitle, kusowankaChapterTitle, readKusowankaPages } from './KusowankaPublic';
import { HYRULE_ORIGIN, hyrulePublicationUrl, readHyruleCatalog, readHyruleChapters, readHyruleDetails, readHyrulePages } from './HistoryOfHyrulePublic';
import { readMangaBallChapters, readMangaBallPages } from './MangaBallPublic';
import { readRelaChapters, readRelaPages } from './RelaManhuaPublic';
import { COMICABC_ORIGIN, COMICABC_READER, readComicAbcChapters, readComicAbcPages } from './ComicAbcPublic';
import { HANABI_ORIGIN, hanabiSearchHasMore, readHanabiChapters, readHanabiPages, searchHanabi } from './HanabiPublic';
import { TOPTOON_ORIGIN, assertToptoonPublicWork, readToptoonChapters, readToptoonListing, readToptoonPages } from './ToptoonPublic';
import { DBM_CN_ORIGIN, readDbmCnChapters, readDbmCnDetails, readDbmCnPages } from './DbMultiverseCnPublic';
import { readComicFuryChapters, readComicFuryPages, validatedComicFuryPage } from './ComicFuryPublic';
import { readWnacgChapters, readWnacgPages } from './WnacgPublic';
import { readHentaiNamePages, readHentaiFoxPages, readNHentaiToPages, readNHentaiXxxPages } from './GalleryAdultsPublic';
import { normalizeHComicPublic } from './HComicPublic';
import { MANGATOON_ORIGIN, MANGATOON_WEB_ORIGIN, mangaToonWebTitleUrl, normalizeMangaToonPublic, readMangaToonChapters, readMangaToonPages, signMangaToonGuest } from './MangaToonPublic';
import { newIqiyiGuestId, readIqiyiChapters, readIqiyiPages, signIqiyiGuest } from './IqiyiPublic';
import { normalizeMangaDotDetails, readMangaDotChapters, readMangaDotPages } from './MangaDotPublic';
import { readComickDetails, readComickChapters, readComickPages } from './ComickPublic';
import { PageDescriptor } from '../../domain/Models';
import { readTwicomiAuthorChapters, readTwicomiAuthorPages } from './TwicomiAuthors';
import { readTaddyChapters, readTaddyPages } from './TaddyPublic';
import { readGlobalComixChapters, readGlobalComixPages } from './GlobalComixPublic';
import { normalizeTencentDetailHref, readTencentChapters, readTencentPages } from './TencentPublic';
import { readCccChapters, readCccPages } from './CccPublic';
import { readXComicChapters, readXComicPages } from './XComicPublic';
import { LegadoComicSource, legadoRuleOf } from '../../extension/LegadoRuleContracts';
import { SourceAdapter, SourceCapability, SourceChapter, SourceExploreCategory, SourceMangaDetails, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { extractHipmhV2Pages } from './HipmhCodec';
import { KuaikanChapter, readKuaikanChapters, readKuaikanPages } from './KuaikanPublicSsr';
import { CopymangaPublicClient } from './CopymangaPublic';
import { TongliGuestClient } from './TongliGuest';
import { MANWA_PAGE_FORMAT_HEADER, MANWA_PAGE_FORMAT } from '../ManwaPageFormat';
import { HtmlDocument, HtmlNode, parseHtml, querySelectorAll } from './HtmlDocument';
import { evaluateJsonValue, parseJsonBody, selectJsonValues } from './JsonPathLite';
import { buildRequest, fetchText, hasNextRequestPage, LegadoRequestSpec, originOf, parseHeaderJson, rebaseMappedHttpPath, resolveUrl } from './LegadoHttp';
import { assertNoScript, collapseWhitespace, evaluateNodes, evaluateText, evaluateTexts, firstImageAttribute } from './LegadoRuleSyntax';

const MAX_PAGINATION_DOCUMENTS = 20;
const MAX_PAGINATED_CONTENT_IMAGES = 1000;
const IMAGE_FILENAME: RegExp = /^[a-z0-9_-]+\.(?:jpe?g|png|webp|gif|avif)$/i;
const NAMICOMI_IMAGE_REQUEST: RegExp = /^https:\/\/api\.namicomi\.com\/images\/chapter\/([a-zA-Z0-9]{8})\?newQualities=true$/;
const TOOMICS_FREE_CHAPTER: RegExp =
  /^Webtoon\.chkec\(this\);\s*location\.href\s*=\s*(['"])(\/(?:sc|tc)\/webtoon\/detail\/code\/\d+\/ep\/\d+\/toon\/\d+)\1;?$/;
const KUAIKAN_ORIGIN: string = 'https://www.kuaikanmanhua.com';
const ZAIMANHUA_ORIGIN: string = 'https://v4api.zaimanhua.com';
const ZAIMANHUA_DETAIL: RegExp = /^\/app\/v1\/comic\/detail\/([1-9]\d*)\?_v=2\.2\.5$/;
const ZAIMANHUA_CHAPTER: RegExp = /^\/app\/v1\/comic\/chapter\/([1-9]\d*)\/([1-9]\d*)\?_v=2\.2\.5$/;
const BUDING_ORIGIN: string = 'https://hxy4.com';
const BUDING_CHAPTER: RegExp = /^https:\/\/hxy4\.com\/chapter\/([1-9]\d*)$/;
const XSNVSHEN_ORIGIN: string = 'https://m.xsnvshen.com';
const XSNVSHEN_ALBUM: RegExp = /^https:\/\/m\.xsnvshen\.com\/album\/([1-9]\d*)$/;
const XSNVSHEN_PHOTO: RegExp = /^https:\/\/img\.xsnvshen\.com\/album\/(\d+\/([1-9]\d*))\/\d+\.(?:jpe?g|png|webp)$/i;
const DB_NEW_HOPE_CHAPTER: RegExp = /^https:\/\/dbnewhope\.com\/(?:english|francais|espanol)\/\d+\/01\.php$/;

/**
 * Runs an imported Legado book source with declarative rules only.
 * Both HTML and JSON responses are supported: a rule starting with `@json:` or `$` is evaluated as a
 * JSON path, everything else as a selector against the parsed document.
 * remoteId is the book URL as the source reports it; chapterRemoteId is the chapter URL.
 */
export class LegadoSourceAdapter implements SourceAdapter {
  readonly sourceId: string;
  readonly capabilities: SourceCapability[];
  private readonly rules: LegadoComicSource;
  private readonly sourceHeaders: Record<string, string>;
  private naisho?: NaishoPublicClient;
  private exploreCache?: LegadoExploreCategory[];
  private tocRemoteId?: string;
  private tocUrl?: string;
  private tongli?: TongliGuestClient;
  private copymanga?: CopymangaPublicClient;
  private cmanhua?: CManhuaPublicClient;
  private readonly rokuNext: Map<string, string> = new Map<string, string>();

  constructor(sourceId: string, rules: LegadoComicSource) {
    this.sourceId = sourceId;
    this.rules = rules;
    if (rules.contentFormat === 'pandachaika-public' && originOf(rules.bookSourceUrl) !== PANDA_ORIGIN) {
      throw new Error('PandaChaika 官方来源无效');
    }
    if (rules.contentFormat === 'doujiva-public' && originOf(rules.bookSourceUrl) !== DOUJIVA_ORIGIN) {
      throw new Error('Doujiva 官方来源无效');
    }
    if (rules.contentFormat === 'naisho-public') {
      if (originOf(rules.bookSourceUrl) !== NAISHO_ORIGIN) throw new Error('Naisho 官方来源无效');
      this.naisho = new NaishoPublicClient(this.sourceId);
    }
    if (rules.contentFormat === 'toonlook-public' && originOf(rules.bookSourceUrl) !== TOONLOOK_ORIGIN) {
      throw new Error('ToonLook 官方来源无效');
    }
    if (rules.contentFormat === 'ahri-gallery-public' && originOf(rules.bookSourceUrl) !== AHRI_ORIGIN) {
      throw new Error('Ahri Gallery 官方来源无效');
    }
    if (rules.contentFormat === 'doudoudoujin-public' && originOf(rules.bookSourceUrl) !== DOUDOU_ORIGIN) {
      throw new Error('DouDouDoujin 官方来源无效');
    }
    this.sourceHeaders = parseHeaderJson(rules.header);
    const declared: SourceCapability[] = ['details', 'chapters', 'pages'];
    if (this.rules.searchUrl?.trim()) declared.push('search');
    if (this.exploreCategories().length > 0) declared.push('explore');
    if (this.rules.contentFormat === 'roku-public' || this.rules.contentFormat === 'utifa-public' ||
      hasNextRequestPage(this.rules.searchUrl ?? '', 1)) declared.push('searchPagination');
    this.capabilities = declared;
  }

  get sourceName(): string { return this.rules.bookSourceName; }

  async search(query: string, page: number): Promise<SourceMangaPage> {
    if (this.naisho) return this.naisho.search(query, page);
    if (this.rules.contentFormat === 'toptoon-public') {
      if (originOf(this.baseUrl()) !== TOPTOON_ORIGIN) throw new Error('TOPTOON 頂通官方來源無效');
      return page === 1 ? readToptoonListing(this.sourceId, false, query) : { items: [], hasNextPage: false };
    }
    if (this.rules.contentFormat === 'hanabi-public') {
      if (!query.trim()) return { items: [], hasNextPage: false };
      if (originOf(this.baseUrl()) !== HANABI_ORIGIN) throw new Error('花火漫画官方来源无效');
      const body = await searchHanabi(query.trim(), page);
      return this.parseListing(new RulePayload(HANABI_ORIGIN, body, HANABI_ORIGIN), this.rules.ruleSearch,
        '花火漫画官方检索', page, hanabiSearchHasMore(body, page));
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') return readDouDouCatalogue(query, page, this.sourceId);
    if (this.rules.contentFormat === 'roku-public') return this.loadRokuCatalog(query.trim(), page);
    if (this.rules.contentFormat === 'utifa-public') return this.loadUtifaCatalog(query.trim(), page, false);
    if (this.rules.contentFormat === 'cubari-public-link') {
      const remoteId: string = cubariSeriesPath(query);
      if (page !== 1 || !remoteId) return { items: [], hasNextPage: false };
      const detail: SourceMangaDetails = await this.getDetails(remoteId);
      return { items: [detail], hasNextPage: false };
    }
    if (this.rules.contentFormat === 'komiic-public') {
      if (originOf(this.baseUrl()) !== KOMIIC_ORIGIN) throw new Error('Komiic 官方来源无效');
      if (page !== 1) return { items: [], hasNextPage: false };
      const payload: RulePayload = new RulePayload(KOMIIC_API, await searchKomiic(query.trim()), KOMIIC_API);
      return this.parseListing(payload, this.rules.ruleSearch, 'ruleSearch', page, false);
    }
    const terra: boolean = this.rules.contentFormat === 'terra-historicus-public';
    if (this.rules.contentFormat === 'historyofhyrule-public' || terra) {
      if (page !== 1) return { items: [], hasNextPage: false };
      const term: string = query.trim().toLowerCase();
      const categories: LegadoExploreCategory[] = terra ? this.exploreCategories().filter(
        (category: LegadoExploreCategory): boolean => category.template.startsWith('/api/comic?topicKey=')) : this.exploreCategories();
      const catalogs: SourceMangaPage[] = await Promise.all(categories.map(
        (category: LegadoExploreCategory): Promise<SourceMangaPage> => this.getExplore(category.id, 1)));
      const items: Map<string, SourceMangaResult> = new Map<string, SourceMangaResult>();
      for (const catalog of catalogs) {
        for (const work of catalog.items) {
          if (work.title.toLowerCase().includes(term) && !items.has(work.remoteId)) items.set(work.remoteId, work);
        }
      }
      return { items: Array.from(items.values()), hasNextPage: false };
    }
    if (this.rules.contentFormat === 'kusowanka-public') {
      if (originOf(this.baseUrl()) !== 'https://kusowanka.com') throw new Error('Kusowanka 官方来源无效');
      const target: string | undefined = await kusowankaSearchUrl(query, page, async (address: string): Promise<string> => {
        const response: RulePayload = await this.request(address + ',{"headers":{"X-Requested-With":"XMLHttpRequest"}}', '', 1, 'Kusowanka 标签检索');
        if (response.url !== address) throw new Error('Kusowanka 标签地址重定向无效');
        return response.body;
      });
      if (!target) return { items: [], hasNextPage: false };
      const payload: RulePayload = await this.load(target, 'Kusowanka 标签结果');
      return this.parseListing(payload, this.rules.ruleSearch, 'ruleSearch', page, true);
    }
    const template: string = this.rules.searchUrl ?? '';
    if (template.trim().length === 0) throw new Error('规则源没有配置搜索地址 searchUrl');
    assertNoScript(template, 'searchUrl');
    const payload: RulePayload = await this.request(template, query, page, '搜索');
    return this.parseListing(payload, this.rules.ruleSearch, 'ruleSearch', page, hasNextRequestPage(template, page));
  }

  async listExploreCategories(): Promise<SourceExploreCategory[]> {
    return this.exploreCategories().map((item: LegadoExploreCategory): SourceExploreCategory => ({ id: item.id, name: item.name }));
  }

  async getExplore(categoryId: string, page: number): Promise<SourceMangaPage> {
    if (this.naisho) {
      const category: LegadoExploreCategory | undefined = this.exploreCategories().find((item: LegadoExploreCategory): boolean => item.id === categoryId);
      if (!category) throw new Error('Naisho 公开目录类别无效');
      return category.template === '/trending' ? this.naisho.trending(page) : this.naisho.search('', page);
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') return readDouDouCatalogue(undefined, page, this.sourceId);
    if (this.rules.contentFormat === 'roku-public') return this.loadRokuCatalog('', page);
    const categories: LegadoExploreCategory[] = this.exploreCategories();
    if (categories.length === 0) throw new Error('规则源没有配置发现页 exploreUrl');
    const matched: LegadoExploreCategory | undefined = categories.find((item: LegadoExploreCategory): boolean => item.id === categoryId);
    const category: LegadoExploreCategory = matched ?? categories[0];
    assertNoScript(category.template, 'exploreUrl');
    if (this.rules.contentFormat === 'toptoon-public') {
      if (originOf(this.baseUrl()) !== TOPTOON_ORIGIN) throw new Error('TOPTOON 頂通官方來源無效');
      return page === 1 ? readToptoonListing(this.sourceId, category.template === '/ranking') : { items: [], hasNextPage: false };
    }
    if (this.rules.contentFormat === 'utifa-public') return this.loadUtifaCatalog('', page, category.template.endsWith('?orderBy=updateTime'));
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      if (page !== 1) return { items: [], hasNextPage: false };
      if (!/^\/publications\/(?:manga|doujinshi|comics|4koma|book|zines|guide|misc)_index\.php$/.test(category.template)) {
        throw new Error('History of Hyrule 分类无效');
      }
      const document: HtmlDocument = await this.loadHyrule(HYRULE_ORIGIN + category.template, '发现');
      return { items: readHyruleCatalog(document, HYRULE_ORIGIN + category.template, this.sourceId), hasNextPage: false };
    }
    if (this.rules.contentFormat === 'cmanhua-public') {
      const address: string = resolveUrl(this.baseUrl(), category.template);
      const listing: CManhuaListing | undefined = await this.cmanhuaPublic().getListing(address, page);
      if (!listing) return { items: [], hasNextPage: false };
      const payload: RulePayload = new RulePayload(address, listing.body, address);
      return this.parseListing(payload, this.rules.ruleExplore, 'ruleExplore', page, listing.hasNextPage);
    }
    const payload: RulePayload = await this.request(category.template, '', page, '发现');
    if (this.rules.contentFormat === 'lemoon-public' && originOf(this.baseUrl()) === LEMOON_ORIGIN &&
      payload.url === 'https://lemoon.io/collections/1685422489-new-releases') {
      if (page > 1) return { items: [], hasNextPage: false };
      return readLemoonLatest(payload.document, payload.url, this.sourceId);
    }
    const ruleSet: Record<string, string> | undefined = hasAnyRule(this.rules.ruleExplore) ? this.rules.ruleExplore : this.rules.ruleSearch;
    return this.parseListing(payload, ruleSet, 'ruleExplore', page, hasNextRequestPage(category.template, page));
  }

  private async loadUtifaCatalog(query: string, page: number, recent: boolean): Promise<SourceMangaPage> {
    if (originOf(this.baseUrl()) !== UTIFA_ORIGIN || !Number.isSafeInteger(page) || page < 1) {
      throw new Error('Utifa 官方目录地址或页码无效');
    }
    const spec = utifaLookup(query, page, recent);
    const payload = await this.fetch(spec, UTIFA_ORIGIN);
    if (payload.url !== spec.url) throw new Error('Utifa 官方目录重定向无效');
    return this.parseListing(payload, this.rules.ruleSearch, 'Utifa 官方目录', page, utifaHasMore(payload.json, page));
  }

  private async loadRokuCatalog(query: string, page: number): Promise<SourceMangaPage> {
    const origin: string = 'https://rokuhentai.com';
    if (originOf(this.baseUrl()) !== origin || !Number.isSafeInteger(page) || page < 1) {
      throw new Error('Roku Hentai 公开目录地址或页码无效');
    }
    let address: string = this.rokuNext.get(page + '\n' + query) ?? '';
    let current: number = page;
    if (!address) {
      if (page > MAX_PAGINATION_DOCUMENTS) return { items: [], hasNextPage: false };
      address = origin + '/' + (query ? '?q=' + encodeURIComponent(query) : '');
      current = 1;
    }
    let result: SourceMangaPage = { items: [], hasNextPage: false };
    for (; current <= page && address; current++) {
      let payload: RulePayload = await this.load(address, 'Roku Hentai 公开目录');
      if (payload.url !== address) throw new Error('Roku Hentai 公开目录重定向无效');
      let next: string = payload.document.selectAll('#site-search-spinner-next')[0]?.attr('data-src') ?? '';
      if (current > 1) {
        const json: Record<string, Object> | undefined = payload.json as Record<string, Object> | undefined;
        const cards: Object[] | undefined = json?.['manga-cards'] as Object[] | undefined;
        if (!cards || !Array.isArray(cards) || cards.length > 100 ||
          cards.some((card: Object): boolean => typeof card !== 'string')) throw new Error('Roku Hentai 公开目录数据无效');
        next = typeof json?.['next'] === 'string' ? json['next'] as string : '';
        payload = new RulePayload(address, (cards as string[]).join('\n'), address);
      }
      const cursor: RegExpExecArray | null = /^https:\/\/rokuhentai\.com\/_search\?p=[a-z0-9]{1,40}(?:&q=([^#&]*))?$/.exec(next);
      if (next && (!cursor || next === address || decodeURIComponent((cursor[1] ?? '').replace(/\+/g, ' ')) !== query)) {
        throw new Error('Roku Hentai 公开目录下一页地址无效');
      }
      result = this.parseListing(payload, this.rules.ruleSearch, 'Roku Hentai 公开目录', current, Boolean(next));
      if (!result.hasNextPage) {
        if (current < page) return { items: [], hasNextPage: false };
        break;
      }
      if (this.rokuNext.size >= 400) {
        const oldest: string = this.rokuNext.keys().next().value;
        this.rokuNext.delete(oldest);
      }
      this.rokuNext.set((current + 1) + '\n' + query, next);
      address = next;
    }
    return result;
  }

  /** Issues one document request for a rule stage, applying source headers and the same-site guard. */
  private async request(template: string, key: string, page: number, stage: string): Promise<RulePayload> {
    if (this.rules.contentFormat === 'hentaienvy-public') await this.assertHentaiEnvyPublic();
    const variables: Map<string, string> = this.variables(key, page);
    const built: LegadoRequestSpec = buildRequest(template, this.baseUrl(), variables);
    const requestUrl: string = this.rules.contentFormat === 'hentaifox-public' &&
      originOf(this.baseUrl()) === 'https://hentaifox.com' && built.url === 'https://hentaifox.com/pag/2/'
      ? 'https://hentaifox.com/page/2/' : built.url;
    const spec: LegadoRequestSpec = new LegadoRequestSpec(
      requestUrl, built.method, this.mergeSourceHeaders(built.headers, requestUrl), built.body, built.charset);
    this.assertSourceOrigin(spec.url, stage);
    return this.fetch(spec);
  }

  private parseListing(payload: RulePayload, ruleSet: Record<string, string> | undefined, where: string, page: number, supportsPaging: boolean): SourceMangaPage {
    const variables: Map<string, string> = this.variables('', page);
    const listRule: string = legadoRuleOf(ruleSet, ['list', 'bookList']);
    if (listRule.length === 0) throw new Error(`规则源缺少 ${where}.list 列表规则`);
    const unfiltered: RuleItem[] = this.selectItems(payload, listRule, `${where}.list`, variables);
    const toonlookChinese = this.rules.contentFormat === 'toonlook-public' && this.rules.bookSourceGroup === 'zh';
    const items = toonlookChinese ? unfiltered.filter((item: RuleItem): boolean => item.node !== undefined &&
      querySelectorAll(item.node, 'img.mangora-flag--card[alt="中文"]').length > 0) : unfiltered;
    const nameRule: string = legadoRuleOf(ruleSet, ['name', 'bookName', 'title']);
    const urlRule: string = legadoRuleOf(ruleSet, ['bookUrl', 'url', 'linkUrl']);
    const coverRule: string = legadoRuleOf(ruleSet, ['coverUrl', 'cover', 'imgUrl']);
    const authorRule: string = legadoRuleOf(ruleSet, ['author', 'authorName']);
    const results: SourceMangaResult[] = [];
    for (const item of items) {
      const named: string = this.readField(item, nameRule, variables);
      const title: string = named.length > 0 ? named : this.fallbackTitle(item);
      const remoteId: string = this.readField(item, urlRule, variables);
      if (title.length === 0 || remoteId.length === 0) continue;
      if (this.rules.contentFormat === 'manhuawu-public' &&
        results.some((result: SourceMangaResult): boolean => result.remoteId === remoteId)) continue;
      const detailUrl = resolveUrl(payload.url, remoteId);
      if (!detailUrl) continue;
      const cover: string = this.readFirst(item, coverRule, variables, payload.url);
      results.push({
        remoteId: isDocumentRelative(remoteId) ? detailUrl : remoteId,
        sourceId: this.sourceId,
        title,
        author: authorRule.length > 0 ? this.readField(item, authorRule, variables) : undefined,
        coverUri: cover.length > 0 ? this.imageUrl(cover, payload.url) : undefined,
        detailUrl: this.rules.contentFormat === 'mangatoon-public' ? mangaToonWebTitleUrl(detailUrl) : detailUrl
      });
    }
    if (results.length === 0 && items.length > 0 && this.rules.contentFormat === 'kusowanka-public') return { items: [], hasNextPage: false };
    if (this.rules.contentFormat === 'boylove-public') {
      const last = payload.json === undefined ? '' : evaluateJsonValue(payload.json, '$.lastPage', true)[0] ?? '';
      return { items: results, hasNextPage: supportsPaging && results.length > 0 && last === 'false' };
    }
    if (this.rules.contentFormat === 'doujiva-public') {
      return { items: results, hasNextPage: results.length > 0 && doujivaHasNext(payload.json, page) };
    }
    if (this.rules.contentFormat === 'pandachaika-public') {
      return { items: results, hasNextPage: results.length > 0 && pandaArchiveHasNext(payload.json) };
    }
    if (originOf(this.baseUrl()) === 'https://nhentaiyaoi.com' && originOf(payload.url) === 'https://nhentaiyaoi.com') {
      const hasNext: boolean = payload.document.selectAll('.wp-pagenavi a.nextpostslink, a.next.page-numbers').length > 0;
      return { items: results, hasNextPage: supportsPaging && results.length > 0 && hasNext };
    }
    if (results.length === 0 && items.length > 0) {
      throw new Error(`规则源没有解析出结果，请检查 ${where} 规则是否使用了脚本或不受支持的选择器`);
    }
    if (this.rules.contentFormat === 'mangatoon-public') {
      const next = payload.json === undefined ? '' : evaluateJsonValue(payload.json, '$.next_page', true)[0] ?? '';
      return { items: results, hasNextPage: supportsPaging && results.length > 0 && Number(next) === page + 1 };
    }
    if (this.rules.contentFormat === 'comicabc-public') {
      return { items: results, hasNextPage: supportsPaging && payload.document.selectAll('.pager a .mdi-skip-next').length > 0 };
    }
    if (this.rules.contentFormat === 'mangadot-public') {
      const total = payload.json === undefined ? '' : evaluateJsonValue(payload.json, '$.pagination.total_pages', true)[0] ?? '';
      return { items: results, hasNextPage: supportsPaging && results.length > 0 && page < Number(total) };
    }
    if (toonlookChinese) {
      return { items: results, hasNextPage: supportsPaging && payload.document.selectAll('a.next').length > 0 };
    }
    if (supportsPaging && originOf(this.baseUrl()) === XSNVSHEN_ORIGIN) {
      const next: HtmlNode | undefined = payload.document.selectAll('#pageNum a.pg_next')[0];
      return { items: results, hasNextPage: results.length > 0 && next?.attr('data-page') === `${page + 1}` };
    }
    const hasNextPage: boolean = this.rules.contentFormat === 'lemoon-public' && originOf(payload.url) === LEMOON_ORIGIN
      ? lemoonHasNext(payload.json, page) : supportsPaging && results.length > 0;
    return { items: results, hasNextPage };
  }

  private exploreCategories(): LegadoExploreCategory[] {
    if (this.exploreCache) return this.exploreCache;
    this.exploreCache = parseExploreCategories(this.rules.exploreUrl ?? '');
    return this.exploreCache;
  }

  async getDetails(remoteId: string): Promise<SourceMangaDetails> {
    if (this.rules.contentFormat === 'boylove-public') boyloveWorkId(remoteId);
    if (this.rules.contentFormat === 'pandachaika-public') {
      const address: string = resolveUrl(this.baseUrl(), remoteId);
      const archive: RulePayload = await this.load(pandaArchiveApi(address), 'PandaChaika 公开作品');
      return pandaArchiveDetails(archive.json, address, remoteId, this.sourceId);
    }
    if (this.rules.contentFormat === 'doujiva-public') {
      const address: string = resolveUrl(this.baseUrl(), remoteId);
      const publicApi: string = doujivaApiAddress(address);
      const detail: RulePayload = await this.load(publicApi, 'Doujiva 公开作品');
      return readDoujivaDetails(detail.json, address, remoteId, this.sourceId);
    }
    if (this.rules.contentFormat === 'dbm-cn-public') {
      if (originOf(this.baseUrl()) !== DBM_CN_ORIGIN) throw new Error('DB Multiverse 官方来源无效');
      const payload = await this.load('/cn/read.html', 'DB Multiverse 中文作品');
      if (payload.url !== DBM_CN_ORIGIN + '/cn/read.html') throw new Error('DB Multiverse 中文目录重定向无效');
      return readDbmCnDetails(payload.document, remoteId, this.sourceId);
    }
    const topToon = this.rules.contentFormat === 'toptoon-public';
    if (topToon) {
      if (originOf(this.baseUrl()) !== TOPTOON_ORIGIN) throw new Error('TOPTOON 頂通官方來源無效');
      await assertToptoonPublicWork(remoteId);
    }
    if (this.rules.contentFormat === 'ahri-gallery-public') {
      const address: string = ahriArticleAddress(remoteId);
      const payload: RulePayload = await this.load(address, 'Ahri Gallery 详情');
      if (payload.url !== address) throw new Error('Ahri Gallery 公开图集重定向无效');
      return readAhriDetails(payload.document, payload.url, remoteId, this.sourceId);
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') return readDouDouDetails(remoteId, this.sourceId);
    if (this.rules.contentFormat === 'cubari-public-link') return readCubariDetails(remoteId, this.sourceId,
      async (address: string): Promise<Object | undefined> => this.loadCubariPublic(address));
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      const document: HtmlDocument = await this.loadHyrule(hyrulePublicationUrl(remoteId), '详情');
      return readHyruleDetails(document, remoteId, this.sourceId);
    }
    if (this.rules.contentFormat === 'comick-public') return readComickDetails(remoteId, this.sourceId,
      async (url: string): Promise<string> => this.loadComickPublic(url));
    const komiic: boolean = this.rules.contentFormat === 'komiic-public';
    if (komiic && originOf(this.baseUrl()) !== KOMIIC_ORIGIN) throw new Error('Komiic 官方来源无效');
    const payload: RulePayload = komiic
      ? new RulePayload(KOMIIC_API, await loadKomiicDetails(remoteId), KOMIIC_API)
      : await this.load(remoteId, '详情');
    if (topToon && payload.url !== TOPTOON_ORIGIN + remoteId) throw new Error('TOPTOON 頂通作品未開放');
    const root: RuleItem = payload.rootItem();
    const variables: Map<string, string> = this.variables('', 1);
    const nameRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['name', 'bookName', 'title']);
    const authorRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['author', 'authorName']);
    const coverRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['coverUrl', 'cover', 'imgUrl']);
    const introRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['intro', 'desc', 'description', 'content', 'info']);
    const kindRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['kind', 'category', 'tag']);
    const stateRule: string = legadoRuleOf(this.rules.ruleBookInfo, ['state', 'status', 'updateStatus']);
    const title: string = nameRule.length > 0 ? this.readField(root, nameRule, variables) : this.fallbackTitle(root);
    const cover: string = this.readFirst(root, coverRule, variables, payload.url);
    const state: string = stateRule.length > 0 ? this.readField(root, stateRule, variables) : '';
    const rawAuthor = authorRule.length > 0 ? this.readField(root, authorRule, variables) : undefined;
    const author = topToon ? /作家\s*[:：]\s*([^|]+)/.exec(rawAuthor ?? '')?.[1]?.trim() : rawAuthor;
    return {
      remoteId,
      sourceId: this.sourceId,
      title: title.length > 0 ? title : this.rules.bookSourceName,
      author: this.rules.contentFormat === 'comicabc-public' ? author?.replace(/^作者[:：]\s*/, '') : author,
      description: introRule.length > 0 ? this.readField(root, introRule, variables) : undefined,
      coverUri: cover.length > 0 ? this.imageUrl(cover, payload.url) : undefined,
      detailUrl: komiic ? KOMIIC_ORIGIN + remoteId : this.rules.contentFormat === 'mangatoon-public'
        ? mangaToonWebTitleUrl(payload.url) : payload.url,
      status: normalizeStatus(state),
      genres: splitGenres(kindRule.length > 0 ? this.readField(root, kindRule, variables) : '')
    };
  }

  async getChapters(remoteId: string): Promise<SourceChapter[]> {
    if (this.rules.contentFormat === 'boylove-public') return this.loadBoyloveChapters(remoteId);
    if (this.rules.contentFormat === 'jcomic-public') {
      if (originOf(this.baseUrl()) !== JCOMIC_ORIGIN) throw new Error('JComic 官方来源无效');
      const chapters: SourceChapter[] | undefined = jcomicSingleChapter(remoteId);
      if (chapters) return chapters;
      const payload: RulePayload = await this.load(remoteId, 'JComic 目录');
      return readJComicSeriesChapters(remoteId, payload.document, payload.url);
    }
    if (this.rules.contentFormat === 'pandachaika-public') {
      const address: string = resolveUrl(this.baseUrl(), remoteId);
      const archive: RulePayload = await this.load(pandaArchiveApi(address), 'PandaChaika 公开章目');
      return pandaArchiveChapters(archive.json, address);
    }
    if (this.rules.contentFormat === 'doujiva-public') {
      const address: string = resolveUrl(this.baseUrl(), remoteId);
      const detail: RulePayload = await this.load(doujivaApiAddress(address), 'Doujiva 公开章目');
      return readDoujivaChapters(detail.json, address);
    }
    if (this.rules.contentFormat === 'dbm-cn-public') {
      if (originOf(this.baseUrl()) !== DBM_CN_ORIGIN) throw new Error('DB Multiverse 官方来源无效');
      const payload = await this.load(remoteId, 'DB Multiverse 中文目录');
      if (payload.url !== resolveUrl(this.baseUrl(), remoteId)) throw new Error('DB Multiverse 中文目录重定向无效');
      return readDbmCnChapters(payload.document, payload.url);
    }
    if (this.naisho) {
      const payload: RulePayload = await this.load(remoteId, 'Naisho 游客章目');
      return readNaishoChapters(payload.document, payload.url);
    }
    if (this.rules.contentFormat === 'toptoon-public') {
      if (originOf(this.baseUrl()) !== TOPTOON_ORIGIN) throw new Error('TOPTOON 頂通官方來源無效');
      await assertToptoonPublicWork(remoteId);
      const payload = await this.load(remoteId, 'TOPTOON 頂通目錄');
      if (payload.url !== TOPTOON_ORIGIN + remoteId) throw new Error('TOPTOON 頂通作品未開放');
      return readToptoonChapters(payload.document, remoteId);
    }
    if (this.rules.contentFormat === 'toonlook-public') {
      const payload: RulePayload = await this.load(remoteId, 'ToonLook 公开章目');
      return readToonLookChapters(payload.document, payload.url, this.rules.bookSourceGroup === 'zh' ? 'zh' : undefined);
    }
    if (this.rules.contentFormat === 'ahri-gallery-public') {
      const address: string = ahriArticleAddress(remoteId);
      const payload: RulePayload = await this.load(address, 'Ahri Gallery 目录');
      if (payload.url !== address) throw new Error('Ahri Gallery 公开图集重定向无效');
      return readAhriChapters(payload.document, payload.url, remoteId);
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') return readDouDouChapters(remoteId);
    if (this.rules.contentFormat === 'cmanhua-public') return this.cmanhuaPublic().getChapters(remoteId);
    if (this.rules.contentFormat === 'cubari-public-link') return readCubariChapters(remoteId,
      async (address: string): Promise<Object | undefined> => this.loadCubariPublic(address));
    if (this.rules.contentFormat === 'komiic-public') {
      if (originOf(this.baseUrl()) !== KOMIIC_ORIGIN) throw new Error('Komiic 官方来源无效');
      return readKomiicChapters(remoteId);
    }
    if (this.rules.contentFormat === 'lemoon-public') return readLemoonChapters(remoteId,
      async (address: string): Promise<Object | undefined> => this.loadLemoonPublic(address));
    if (this.rules.contentFormat === 'comicfury-public') {
      if (originOf(this.baseUrl()) !== 'https://comicfury.com') throw new Error('Comic Fury 官方来源无效');
      return readComicFuryChapters(remoteId, async (address: string): Promise<HtmlDocument> => {
        const payload: RulePayload = await this.load(address, 'Comic Fury 归档');
        if (payload.url !== address) throw new Error('Comic Fury 归档地址重定向无效');
        return payload.document;
      });
    }
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      const document: HtmlDocument = await this.loadHyrule(hyrulePublicationUrl(remoteId), '目录');
      return readHyruleChapters(document, remoteId);
    }
    if (this.rules.contentFormat === 'wnacg-public') return readWnacgChapters(remoteId,
      async (url: string): Promise<string> => this.loadWnacgPublic(url));
    if (this.rules.contentFormat === 'comick-public') return readComickChapters(remoteId,
      async (url: string): Promise<string> => this.loadComickPublic(url));
    if (this.rules.contentFormat === 'copymanga-public') return this.copymangaPublic().getChapters(remoteId);
    if (this.rules.contentFormat === 'ccc-public') {
      if (originOf(this.baseUrl()) !== 'https://api.creative-comic.tw') throw new Error('CCC 官方来源无效');
      return readCccChapters(remoteId);
    }
    if (this.rules.contentFormat === 'xcomic-public') {
      return readXComicChapters(remoteId, this.rules.bookSourceGroup ?? '',
        async (url: string): Promise<string> => this.loadXComicPublic(url));
    }
    if (this.rules.contentFormat === 'tongli-guest') return this.tongliGuest().getChapters(remoteId);
    let payload: RulePayload = await this.loadDirectory(remoteId);
    if (this.rules.contentFormat === 'hanabi-public') {
      if (originOf(this.baseUrl()) !== HANABI_ORIGIN || payload.url !== HANABI_ORIGIN + remoteId) {
        throw new Error('花火漫画官方作品地址无效');
      }
      return readHanabiChapters(payload.body, remoteId);
    }
    if (this.rules.contentFormat === 'comicabc-public') {
      if (originOf(this.baseUrl()) !== COMICABC_ORIGIN || payload.url !== resolveUrl(this.baseUrl(), remoteId)) {
        throw new Error('無限動漫官方地址重定向無效');
      }
      return readComicAbcChapters(payload.document, payload.url);
    }
    if (this.rules.contentFormat === 'utifa-public') {
      if (originOf(this.baseUrl()) !== UTIFA_ORIGIN || payload.url !== UTIFA_ORIGIN + remoteId) {
        throw new Error('Utifa 官方来源无效');
      }
      return readUtifaChapters(remoteId, payload.json);
    }
    if (this.rules.contentFormat === 'mangatoon-public') return readMangaToonChapters(payload.body, payload.url);
    if (this.rules.contentFormat === 'iqiyi-public') return readIqiyiChapters(payload.body, payload.url);
    if (this.rules.contentFormat === 'mangadot-public') return readMangaDotChapters(payload.body, remoteId, payload.url, this.rules.bookSourceGroup ?? '');
    if (this.rules.contentFormat === 'terra-historicus-public') {
      if (originOf(this.baseUrl()) !== TERRA_HISTORICUS_ORIGIN || payload.url !== TERRA_HISTORICUS_ORIGIN + remoteId) {
        throw new Error('泰拉记事社官方来源无效');
      }
      return readTerraChapters(remoteId, payload.json);
    }
    if (this.rules.contentFormat === 'relamanhua-public') {
      if (originOf(this.baseUrl()) !== 'https://api.manga2026.xyz') throw new Error('熱辣漫畫官方来源无效');
      return readRelaChapters(payload.json, remoteId, async (address: string): Promise<Object | undefined> => {
        const page: RulePayload = await this.load(address, '熱辣漫畫分组目录');
        if (page.url !== address) throw new Error('熱辣漫畫分组目录重定向无效');
        return page.json;
      });
    }
    if (this.rules.contentFormat === 'mangaball-public') {
      if (originOf(this.baseUrl()) !== 'https://mangaball.com') throw new Error('Manga Ball 官方来源无效');
      return readMangaBallChapters(payload.json, remoteId, payload.url);
    }
    if (this.rules.contentFormat === 'twicomi-authors') {
      if (originOf(this.baseUrl()) !== 'https://api.twicomi.com' || payload.url !== resolveUrl(this.baseUrl(), remoteId)) throw new Error('Twicomi 官方来源无效');
      return readTwicomiAuthorChapters(payload.body, payload.url, async (address: string): Promise<string> => {
        const next: RulePayload = await this.load(address, 'Twicomi 作者目录分页');
        if (next.url !== address) throw new Error('Twicomi 作者目录重定向无效');
        return next.body;
      });
    }
    if (this.rules.contentFormat === 'taddy-public') {
      if (originOf(this.baseUrl()) !== 'https://taddy.org') throw new Error('Taddy 官方来源无效');
      return readTaddyChapters(payload.body, payload.url);
    }
    if (this.rules.contentFormat === 'globalcomix-public') {
      if (originOf(this.baseUrl()) !== 'https://api.globalcomix.com') throw new Error('GlobalComix 官方来源无效');
      return readGlobalComixChapters(payload.body, payload.url);
    }
    if (this.rules.contentFormat === 'tencent-public-data') {
      if (originOf(this.baseUrl()) !== 'https://ac.qq.com') throw new Error('腾讯官方来源无效');
      return readTencentChapters(payload.body, payload.url);
    }
    if (this.rules.contentFormat === 'kuaikan-public-ssr') {
      if (originOf(this.baseUrl()) !== KUAIKAN_ORIGIN ||
        !/^https:\/\/www\.kuaikanmanhua\.com\/web\/topic\/\d+\/?$/.test(payload.url)) {
        throw new Error('快看公开章节目录来源无效');
      }
      return readKuaikanChapters(payload.body).map((chapter: KuaikanChapter, index: number): SourceChapter => {
        const remoteId: string = `/web/comic/${chapter.id}`;
        return {
          remoteId,
          name: chapter.accessible ? chapter.title : `${chapter.title}（需授权）`,
          chapterNumber: index + 1,
          url: KUAIKAN_ORIGIN + remoteId
        };
      });
    }
    if (this.rules.contentFormat === 'zaimanhua-public') return readZaimanhuaChapters(payload, remoteId, this.baseUrl());
    if (this.rules.contentFormat === 'goda-public') {
      if (originOf(this.baseUrl()) !== GODA_WEB_ORIGIN) throw new Error('GoDa 官方来源无效');
      return readGoDaChapters(payload.json, remoteId, payload.url);
    }
    const firstPageUrl: string = payload.url;
    const configuredList: string = legadoRuleOf(this.rules.ruleToc, ['chapterList', 'list', 'chapters']);
    const reverse: boolean = /^-@(?:css|xpath|json):/i.test(configuredList);
    const listRule: string = reverse ? configuredList.substring(1) : configuredList;
    if (listRule.length === 0) throw new Error('规则源缺少目录规则 ruleToc.chapterList');
    const nameRule: string = legadoRuleOf(this.rules.ruleToc, ['chapterName', 'name', 'title']);
    const urlRule: string = legadoRuleOf(this.rules.ruleToc, ['chapterUrl', 'url', 'bookUrl', 'linkUrl']);
    const toomicsFree: boolean = urlRule === '@toomics-free-href';
    if (toomicsFree && (originOf(this.baseUrl()) !== 'https://global.toomics.com' ||
      originOf(firstPageUrl) !== 'https://global.toomics.com')) {
      throw new Error('Toomics 游客目录来源无效');
    }
    const timeRule: string = legadoRuleOf(this.rules.ruleToc, ['updateTime', 'time', 'date']);
    const nextRule: string = legadoRuleOf(this.rules.ruleToc, ['nextTocUrl']);
    const chapters: SourceChapter[] = [];
    const chapterUrls: Set<string> = new Set<string>();
    const pageUrls: Set<string> = new Set<string>([payload.requestedUrl, firstPageUrl]);
    let chapterOffset: number = 0;
    for (let page: number = 1; page <= MAX_PAGINATION_DOCUMENTS; page++) {
      const variables: Map<string, string> = this.variables('', page);
      const items: RuleItem[] = this.selectItems(payload, listRule, 'ruleToc.chapterList', variables);
      if (items.length === 0) throw new Error('规则源目录规则没有匹配到章节');
      let hasChapter: boolean = false;
      for (let index: number = 0; index < items.length; index++) {
        const item: RuleItem = items[index];
        variables.set('ordinal', `${chapterOffset + index + 1}`);
        const named: string = nameRule.length > 0 ? this.readField(item, nameRule, variables) : '';
        const name: string = named.length > 0 ? named : this.fallbackTitle(item);
        const chapterUrl: string = toomicsFree
          ? (TOOMICS_FREE_CHAPTER.exec(item.node?.attr('onclick')?.trim() ?? '')?.[2] ?? '')
          : this.readFirst(item, urlRule, variables);
        if (toomicsFree && chapterUrl.length === 0) continue;
        if (name.length === 0 && chapterUrl.length === 0) continue;
        hasChapter = true;
        const resolved: string = chapterUrl.length > 0 ? resolveUrl(payload.url, chapterUrl) : '';
        if (resolved.length > 0) {
          if (chapterUrls.has(resolved)) continue;
          chapterUrls.add(resolved);
        }
        const order: number = chapterOffset + index;
        const chapterId: string = page > 1 && resolved.length > 0 && isDocumentRelative(chapterUrl) ? resolved : chapterUrl;
        const timeText: string = timeRule.length > 0 ? this.readField(item, timeRule, variables) : '';
        chapters.push({
          remoteId: chapterId.length > 0 ? chapterId : `${remoteId}#${order}`,
          name: name.length > 0 ? name : `第 ${order + 1} 话`,
          chapterNumber: chapterNumberOf(name, order + 1),
          url: chapterUrl.length > 0 ? resolved : undefined,
          dateUploaded: parseDateText(timeText)
        });
      }
      if (!hasChapter) throw new Error('规则源目录解析为空，请检查 ruleToc 规则');
      chapterOffset += items.length;
      const next: RulePayload | undefined = await this.loadNextDocument(payload, nextRule, variables, pageUrls, page, '目录');
      if (!next) break;
      payload = next;
    }
    this.tocRemoteId = remoteId;
    this.tocUrl = firstPageUrl;
    if (legadoRuleOf(this.rules.ruleToc, ['chapterName']) === '@itily-chapter-title') {
      if (originOf(this.baseUrl()) !== 'https://ithinkilikeyou.net') throw new Error('I Think I Like You 官方来源无效');
      return chapters.map((chapter: SourceChapter, index: number): SourceChapter => ({
        remoteId: chapter.remoteId, name: chapter.name, chapterNumber: chapters.length - index,
        url: chapter.url, dateUploaded: chapter.dateUploaded
      }));
    }
    return reverse ? chapters.reverse() : chapters;
  }

  async getMappedChapters(remoteId: string, existingIds: string[]): Promise<SourceChapter[]> {
    const oldOrigin = originOf(remoteId);
    const targetOrigin = originOf(this.baseUrl());
    const mappedId = rebaseMappedHttpPath(remoteId, oldOrigin, targetOrigin);
    const chapters = await this.getChapters(mappedId);
    const oldByAddress = new Map<string, string>();
    for (const id of existingIds) {
      try {
        const address = rebaseMappedHttpPath(id, oldOrigin, targetOrigin);
        if (address !== id) oldByAddress.set(address, oldByAddress.has(address) ? '' : id);
      } catch (_) { /* An unrelated or credential-bearing URL cannot be mapped. */ }
    }
    const returnedIds = new Set(chapters.map((chapter: SourceChapter): string => chapter.remoteId));
    return chapters.map((chapter: SourceChapter): SourceChapter => {
      const oldId = chapter.url ? oldByAddress.get(chapter.url)
        : chapter.remoteId.startsWith(mappedId + '#') ? remoteId + chapter.remoteId.substring(mappedId.length) : undefined;
      if (!oldId || returnedIds.has(oldId) || existingIds.includes(chapter.remoteId)) return chapter;
      return { remoteId: oldId, name: chapter.name, chapterNumber: chapter.chapterNumber, url: chapter.url,
        dateUploaded: chapter.dateUploaded, scanlator: chapter.scanlator };
    });
  }

  async getMappedPages(remoteId: string, chapterRemoteId: string): Promise<PageDescriptor[]> {
    const oldOrigin = originOf(remoteId);
    const targetOrigin = originOf(this.baseUrl());
    const mappedId = rebaseMappedHttpPath(remoteId, oldOrigin, targetOrigin);
    const synthesized = chapterRemoteId.startsWith(remoteId + '#') &&
      /^\d+$/.test(chapterRemoteId.substring(remoteId.length + 1));
    const chapter = synthesized ? mappedId : rebaseMappedHttpPath(chapterRemoteId, oldOrigin, targetOrigin);
    return this.getPages(mappedId, chapter);
  }

  async getPages(remoteId: string, chapterRemoteId: string): Promise<PageDescriptor[]> {
    if (this.rules.contentFormat === 'boylove-public') {
      const visible = await this.loadBoyloveChapters(remoteId, chapterRemoteId);
      if (visible.length !== 1) throw new Error('香香腐宅章节需授权或归属无效');
      const chapter = await this.load(chapterRemoteId, '香香腐宅公开章节');
      return readBoylovePages(chapter.document, chapter.body, remoteId, chapterRemoteId).map(
        (url: string, index: number): PageDescriptor => ({ index, url, headers: this.imageHeaders(url, chapter.url) }));
    }
    if (this.rules.contentFormat === 'jcomic-public') {
      const chapters: SourceChapter[] = await this.getChapters(remoteId);
      if (!chapters.some((chapter: SourceChapter): boolean => chapter.remoteId === chapterRemoteId)) {
        throw new Error('JComic 章节与作品不匹配');
      }
      return readJComicPages(chapterRemoteId);
    }
    if (this.rules.contentFormat === 'hanman18-public') {
      if (originOf(this.baseUrl()) !== HANMAN18_ORIGIN) throw new Error('HANMAN18 官方来源无效');
      const chapter: RulePayload = await this.load(chapterRemoteId, 'HANMAN18 公开章节');
      return readHanman18Pages(chapter.body, remoteId, chapterRemoteId, chapter.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, chapter.url) }));
    }
    if (this.rules.contentFormat === 'roumanwu-public') {
      if (originOf(this.baseUrl()) !== ROUMANWU_ORIGIN) throw new Error('肉漫屋官方来源无效');
      const chapter: RulePayload = await this.load(chapterRemoteId, '肉漫屋公开章节');
      return readRoumanwuPages(chapter.body, remoteId, chapterRemoteId, chapter.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, chapter.url) }));
    }
    if (this.rules.contentFormat === 'pandachaika-public') {
      const address: string = resolveUrl(this.baseUrl(), remoteId);
      if (resolveUrl(address, chapterRemoteId) !== address) throw new Error('PandaChaika 公开档案归属无效');
      const archive: RulePayload = await this.load(pandaArchiveApi(address), 'PandaChaika 公开档案');
      pandaArchiveChapters(archive.json, address);
      return pandaArchivePages(address);
    }
    if (this.rules.contentFormat === 'rumanhua-clone-public') {
      if (originOf(this.baseUrl()) !== RUMANHUA_CLONE_ORIGIN) throw new Error('如漫画官方来源无效');
      const chapter: RulePayload = await this.load(chapterRemoteId, '如漫画公开章节');
      const pages: string[] = await readRumanhuaClonePages(chapter.body, remoteId, chapterRemoteId, chapter.url);
      return pages.map((url: string, index: number): PageDescriptor => ({ index, url, headers: this.imageHeaders(url, chapter.url) }));
    }
    if (this.rules.contentFormat === 'doujiva-public') {
      const address: string = resolveUrl(this.baseUrl(), remoteId);
      const chapter: string = resolveUrl(address, chapterRemoteId);
      const prefix: string = address + '/read/';
      if (!chapter.startsWith(prefix) || !/^[a-z0-9]{18,40}$/.test(chapter.substring(prefix.length))) {
        throw new Error('Doujiva 公开章节地址无效');
      }
      const publicApi: string = doujivaApiAddress(address);
      const viewer: RulePayload = await this.load(chapter, 'Doujiva 公开网页阅读器');
      if (viewer.url !== chapter) throw new Error('Doujiva 公开阅读器地址重定向无效');
      const detail: RulePayload = await this.load(publicApi, 'Doujiva 公开页图详情');
      return readDoujivaPages(detail.json, address, chapter, viewer.document, viewer.body);
    }
    if (this.rules.contentFormat === 'dbm-cn-public') {
      if (originOf(this.baseUrl()) !== DBM_CN_ORIGIN) throw new Error('DB Multiverse 官方来源无效');
      const payload = await this.load(chapterRemoteId, 'DB Multiverse 中文章节');
      if (payload.url !== resolveUrl(this.baseUrl(), chapterRemoteId)) throw new Error('DB Multiverse 中文章节重定向无效');
      return readDbmCnPages(payload.document, remoteId, payload.url);
    }
    if (this.rules.contentFormat === 'favcomic-public') {
      if (originOf(this.baseUrl()) !== FAVCOMIC_ORIGIN) throw new Error('喜漫漫画官方来源无效');
      const chapter: RulePayload = await this.load(chapterRemoteId, '喜漫漫画公开章节');
      return readFavComicPages(chapter.body, remoteId, chapterRemoteId, chapter.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, chapter.url) }));
    }
    if (this.naisho) {
      const payload: RulePayload = await this.load(chapterRemoteId, 'Naisho 游客正文');
      return readNaishoPages(payload.document, resolveUrl(this.baseUrl(), remoteId), payload.url);
    }
    if (this.rules.contentFormat === 'kanman-public') {
      if (originOf(this.baseUrl()) !== KANMAN_ORIGIN || !/^\/\d+\/[a-z0-9_-]+\.html$/i.test(chapterRemoteId)) {
        throw new Error('看漫画官方章节无效');
      }
      const reader: RulePayload = await this.load(chapterRemoteId, '看漫画正文');
      if (reader.url !== KANMAN_ORIGIN + chapterRemoteId) throw new Error('看漫画公开章节重定向无效');
      return readKanmanPublicPages(remoteId, chapterRemoteId, reader.body).map((url: string, index: number): PageDescriptor => {
        const headers = this.imageHeaders(url, reader.url);
        headers['Referer'] = reader.url;
        return { index, url, headers };
      });
    }
    if (this.rules.contentFormat === 'toptoon-public') {
      if (originOf(this.baseUrl()) !== TOPTOON_ORIGIN) throw new Error('TOPTOON 頂通官方來源無效');
      const workIndex = await assertToptoonPublicWork(remoteId);
      const detail = await this.load(remoteId, 'TOPTOON 頂通目錄');
      if (detail.url !== TOPTOON_ORIGIN + remoteId || readToptoonChapters(detail.document, remoteId, chapterRemoteId).length !== 1) {
        throw new Error('TOPTOON 頂通章節未開放給該作品的訪客');
      }
      const reader = await this.load(chapterRemoteId, 'TOPTOON 頂通正文');
      if (reader.url !== TOPTOON_ORIGIN + chapterRemoteId) throw new Error('TOPTOON 頂通章節需登入或未公開');
      return readToptoonPages(reader.document, reader.url, workIndex).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: { 'Referer': reader.url }
      }));
    }
    if (this.rules.contentFormat === 'mangabz-public') {
      if (originOf(this.baseUrl()) !== MANGABZ_ORIGIN || !/^\/m[1-9]\d*\/$/.test(chapterRemoteId)) {
        throw new Error('Mangabz 官方来源或章节地址无效');
      }
      const chapter: RulePayload = await this.load(chapterRemoteId, 'Mangabz 公开章节');
      return readMangabzPages(remoteId, chapterRemoteId, chapter.body, chapter.url);
    }
    if (this.rules.contentFormat === 'toonlook-public') {
      const language = this.rules.bookSourceGroup === 'zh' ? 'zh' : undefined;
      if (language && !chapterRemoteId.endsWith('?lang=zh')) throw new Error('ToonLook 此图源仅提供中文章节');
      const payload: RulePayload = await this.load(chapterRemoteId, 'ToonLook 访客正文');
      return readToonLookPages(payload.document, resolveUrl(this.baseUrl(), remoteId), payload.url, language);
    }
    if (this.rules.contentFormat === 'sin90-public') {
      if (originOf(this.baseUrl()) !== SIN90_ORIGIN) throw new Error('90漫画网官方来源无效');
      const path: string = sin90ChapterPath(remoteId, chapterRemoteId);
      const mobile: RulePayload = await this.load(SIN90_MOBILE + path, '90漫画网公开移动正文');
      const visible: Sin90Reader = readSin90VisibleReader(mobile.body, path, mobile.url);
      const payload: RulePayload = await this.load(path, '90漫画网正文');
      return readSin90Pages(payload.body, path, payload.url, visible).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'sin92-public') {
      if (originOf(this.baseUrl()) !== SIN92_ORIGIN) throw new Error('92漫画官方来源无效');
      const path: string = sin92ChapterPath(chapterRemoteId);
      const payload: RulePayload = await this.load(path, '92漫画正文');
      return readSin92Pages(payload.body, remoteId, path, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'ahri-gallery-public') {
      const address: string = ahriArticleAddress(remoteId);
      const payload: RulePayload = await this.load(address, 'Ahri Gallery 正文');
      if (payload.url !== address) throw new Error('Ahri Gallery 公开图集重定向无效');
      return readAhriPages(payload.document, payload.url, chapterRemoteId);
    }
    if (this.rules.contentFormat === 'dm5-public') {
      if (originOf(this.baseUrl()) !== DM5_ORIGIN || !/^\/m[1-9]\d{0,8}\/$/.test(chapterRemoteId)) {
        throw new Error('动漫屋官方章节无效');
      }
      const documents: RulePayload[] = await Promise.all([this.load(remoteId, '动漫屋详情'), this.load(chapterRemoteId, '动漫屋正文')]);
      const work = documents[0];
      const reader = documents[1];
      if (reader.url !== DM5_ORIGIN + chapterRemoteId) throw new Error('动漫屋官方章节重定向无效');
      return readDm5Pages(remoteId, chapterRemoteId, work.body, reader.document, reader.body)
        .map((url: string, index: number): PageDescriptor => {
          const headers = this.imageHeaders(url, reader.url);
          headers['Referer'] = reader.url;
          return { index, url, headers };
        });
    }
    if (this.rules.contentFormat === 'hanabi-public') {
      const chapters = await this.getChapters(remoteId);
      if (!chapters.some((chapter: SourceChapter): boolean => chapter.remoteId === chapterRemoteId)) {
        throw new Error('花火漫画未找到该作品的公开目录章节');
      }
      return readHanabiPages(remoteId, chapterRemoteId);
    }
    if (this.rules.contentFormat === 'manhuawu-public') {
      if (originOf(this.baseUrl()) !== MANHUAWU_ORIGIN) throw new Error('漫画屋官方来源无效');
      const payload: RulePayload = await this.load(chapterRemoteId, '漫画屋正文');
      return readManhuawuPages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'doudoudoujin-public') return readDouDouPages(remoteId, chapterRemoteId);
    if (this.rules.contentFormat === 'manben-public') {
      if (originOf(this.baseUrl()) !== MANBEN_ORIGIN) throw new Error('漫本官方来源无效');
      const url: string = resolveUrl(MANBEN_ORIGIN, chapterRemoteId);
      if (originOf(url) !== MANBEN_ORIGIN) throw new Error('漫本章节地址无效');
      const requestHeaders: Record<string, string> = this.requestHeaders(url);
      requestHeaders['Cookie'] = 'showtype=2';
      const payload: RulePayload = await this.fetch(new LegadoRequestSpec(url, 'GET', requestHeaders, ''), MANBEN_ORIGIN);
      return readManbenPages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor => {
        const headers: Record<string, string> = this.imageHeaders(url, payload.url);
        headers['Referer'] = payload.url;
        return { index, url, headers };
      });
    }
    if (this.rules.contentFormat === 'utifa-public') {
      if (originOf(this.baseUrl()) !== UTIFA_ORIGIN || !/^\/api\/manga\/common\/getChapterList\?chapterId=[1-9]\d{0,14}$/.test(chapterRemoteId)) {
        throw new Error('Utifa 官方章节无效');
      }
      const payload = await this.load(chapterRemoteId, 'Utifa 正文');
      if (payload.url !== UTIFA_ORIGIN + chapterRemoteId) throw new Error('Utifa 官方章节重定向无效');
      return readUtifaPages(remoteId, chapterRemoteId, payload.json);
    }
    if (this.rules.contentFormat === 'mh160-public') {
      if (originOf(this.baseUrl()) !== MH160_ORIGIN) throw new Error('漫画160 官方来源无效');
      const payload: RulePayload = await this.load(chapterRemoteId, '漫画160 正文');
      return readMh160Pages(payload.body, remoteId, chapterRemoteId, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, payload.url) }));
    }
    if (this.rules.contentFormat === 'goda-public') {
      if (originOf(this.baseUrl()) !== GODA_WEB_ORIGIN) throw new Error('GoDa 官方来源无效');
      const payload: RulePayload = await this.load(chapterRemoteId, 'GoDa 正文');
      if (payload.url !== chapterRemoteId) throw new Error('GoDa 页图地址重定向无效');
      return readGoDaPages(payload.json, remoteId, payload.url).map((url: string, index: number): PageDescriptor =>
        ({ index, url, headers: this.imageHeaders(url, GODA_WEB_ORIGIN) }));
    }
    if (this.rules.contentFormat === 'junmeitu-public') {
      const urls: string[] = await readJunmeituPages(this.baseUrl(), remoteId, chapterRemoteId,
        async (address: string): Promise<HtmlDocument> => {
          const payload: RulePayload = await this.load(address, '俊美图公开图片');
          if (payload.url !== address) throw new Error('俊美图公开图片重定向无效');
          return payload.document;
        });
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, JUNMEITU_ORIGIN + '/')
      }));
    }
    if (this.rules.contentFormat === 'cubari-public-link') {
      const urls: string[] = await readCubariPages(remoteId, chapterRemoteId,
        async (address: string): Promise<Object | undefined> => this.loadCubariPublic(address));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://cubari.moe/')
      }));
    }
    if (this.rules.contentFormat === 'komiic-public') {
      if (originOf(this.baseUrl()) !== KOMIIC_ORIGIN) throw new Error('Komiic 官方来源无效');
      return readKomiicPages(remoteId, chapterRemoteId);
    }
    if (this.rules.contentFormat === 'terra-historicus-public') {
      if (originOf(this.baseUrl()) !== TERRA_HISTORICUS_ORIGIN ||
        !/^\/api\/comic\/\d{4}$/.test(remoteId) || !chapterRemoteId.startsWith(remoteId + '/episode/') ||
        !/^\d{4}$/.test(chapterRemoteId.substring(remoteId.length + 9))) {
        throw new Error('泰拉记事社章节地址无效');
      }
      const payload: RulePayload = await this.load(chapterRemoteId, '泰拉记事社正文');
      if (payload.url !== TERRA_HISTORICUS_ORIGIN + chapterRemoteId) throw new Error('泰拉记事社官方章节地址无效');
      return readTerraPages(remoteId, chapterRemoteId, payload.json);
    }
    if (this.rules.contentFormat === 'lemoon-public') {
      const urls: string[] = await readLemoonPages(remoteId, chapterRemoteId,
        async (address: string): Promise<Object | undefined> => this.loadLemoonPublic(address));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://lemoon.io/')
      }));
    }
    if (this.rules.contentFormat === 'comicfury-public') {
      if (originOf(this.baseUrl()) !== 'https://comicfury.com') throw new Error('Comic Fury 官方来源无效');
      const address: string = validatedComicFuryPage(remoteId, chapterRemoteId);
      const payload: RulePayload = await this.load(address, 'Comic Fury 图片');
      if (payload.url !== address) throw new Error('Comic Fury 章节地址重定向无效');
      return readComicFuryPages(payload.document, address).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, address)
      }));
    }
    if (this.rules.contentFormat === 'historyofhyrule-public') {
      const referer: string = hyrulePublicationUrl(chapterRemoteId);
      if (chapterRemoteId !== remoteId) {
        const chapters: SourceChapter[] = await this.getChapters(remoteId);
        if (!chapters.some((chapter: SourceChapter): boolean => chapter.remoteId === chapterRemoteId)) {
          throw new Error('History of Hyrule 此译版不属于所选出版物');
        }
      }
      const address: string = HYRULE_ORIGIN + chapterRemoteId + 'pages/';
      const document: HtmlDocument = await this.loadHyrule(address, '图片');
      return readHyrulePages(document, address).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, referer)
      }));
    }
    if (this.rules.contentFormat === 'comick-public') {
      const urls: string[] = await readComickPages(remoteId, chapterRemoteId,
        async (url: string): Promise<string> => this.loadComickPublic(url));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://comick.live/')
      }));
    }
    if (this.rules.contentFormat === 'copymanga-public') return this.copymangaPublic().getPages(remoteId, chapterRemoteId);
    if (this.rules.contentFormat === 'ccc-public') {
      if (originOf(this.baseUrl()) !== 'https://api.creative-comic.tw') throw new Error('CCC 官方来源无效');
      return readCccPages(remoteId, chapterRemoteId);
    }
    if (this.rules.contentFormat === 'hentairox-public' || this.rules.contentFormat === 'hentaizap-public' ||
      this.rules.contentFormat === 'hentaienvy-public') {
      const galleryOrigin: string = this.rules.contentFormat === 'hentaienvy-public' ? 'https://hentaienvy.com'
        : this.rules.contentFormat === 'hentaizap-public' ? 'https://hentaizap.com' : 'https://hentairox.com';
      const gallery: string = resolveUrl(this.baseUrl(), remoteId);
      const match: RegExpExecArray | null = /^\/gallery\/([1-9]\d*)\/$/.exec(gallery.substring(galleryOrigin.length));
      if (originOf(this.baseUrl()) !== galleryOrigin || !gallery.startsWith(galleryOrigin + '/') || !match ||
        resolveUrl(this.baseUrl(), chapterRemoteId) !== gallery) throw new Error('公开图集地址无效');
      const detail: RulePayload = await this.load(gallery, '详情');
      const reader: RulePayload = await this.load(`${galleryOrigin}/g/${match[1]}/1/`, '图片');
      return extractPublicGalleryPages(detail, reader, galleryOrigin).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, reader.url)
      }));
    }
    if (this.rules.contentFormat === 'xcomic-public') {
      const urls: string[] = await readXComicPages(remoteId, chapterRemoteId, this.rules.bookSourceGroup ?? '',
        async (url: string): Promise<string> => this.loadXComicPublic(url));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://xcomic.me/')
      }));
    }
    if (this.rules.contentFormat === 'wnacg-public') {
      const urls: string[] = await readWnacgPages(remoteId, chapterRemoteId,
        async (url: string): Promise<string> => this.loadWnacgPublic(url));
      return urls.map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://www.wnacg.buzz/')
      }));
    }
    if (this.rules.contentFormat === 'mangatoon-public') {
      const chapters = await this.getChapters(remoteId);
      if (!chapters.some((entry: SourceChapter): boolean => entry.remoteId === chapterRemoteId)) {
        throw new Error('漫画堂未找到该作品的游客免费章节');
      }
      const response = await this.load(chapterRemoteId, '漫画堂游客阅读');
      const seriesPath = resolveUrl(this.baseUrl(), remoteId).substring(MANGATOON_ORIGIN.length);
      return readMangaToonPages(response.body, seriesPath, chapterRemoteId).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, MANGATOON_WEB_ORIGIN + '/')
      }));
    }
    if (this.rules.contentFormat === 'comicabc-public') {
      const chapters = await this.getChapters(remoteId);
      if (!chapters.some((entry: SourceChapter): boolean => entry.remoteId === chapterRemoteId)) {
        throw new Error('無限動漫章節未開放給該作品的訪客');
      }
      const headers: Record<string, string> = { 'Referer': COMICABC_ORIGIN + '/' };
      const reply = await this.fetch(new LegadoRequestSpec(chapterRemoteId, 'GET', headers, ''), COMICABC_READER);
      if (reply.url !== chapterRemoteId) throw new Error('無限動漫公開閱讀地址重定向無效');
      return readComicAbcPages(reply.body, reply.url).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, COMICABC_READER + '/')
      }));
    }
    if (this.rules.contentFormat === 'iqiyi-public') {
      const chapters = await this.getChapters(remoteId);
      const episode = chapters.find((entry: SourceChapter): boolean => entry.remoteId === chapterRemoteId);
      if (!episode) throw new Error('爱奇艺叭嗒未找到该作品的公开章节');
      const response: RulePayload = await this.load(chapterRemoteId, '爱奇艺叭嗒游客阅读');
      return readIqiyiPages(response.body, episode.chapterNumber).map((url: string, index: number): PageDescriptor => ({
        index, url, headers: this.imageHeaders(url, 'https://bud.m.iqiyi.com/')
      }));
    }
    if (this.rules.contentFormat === 'tongli-guest') return this.tongliGuest().getPages(remoteId, chapterRemoteId);
    let baseUrl = this.baseUrl();
    let chapterUrl = chapterRemoteId;
    if (isDocumentRelative(chapterRemoteId)) {
      const synthesizedPrefix: string = `${remoteId}#`;
      if (chapterRemoteId.startsWith(synthesizedPrefix) && /^\d+$/.test(chapterRemoteId.substring(synthesizedPrefix.length))) {
        chapterUrl = remoteId;
      } else {
        baseUrl = this.tocRemoteId === remoteId && this.tocUrl
          ? this.tocUrl : (await this.loadDirectory(remoteId)).url;
      }
    }
    const useNamiComi: boolean = this.rules.contentFormat === 'namicomi-public';
    const namiChapter: string = useNamiComi
      ? (NAMICOMI_IMAGE_REQUEST.exec(resolveUrl(baseUrl, chapterUrl))?.[1] ?? '') : '';
    if (useNamiComi) await this.checkNamiComiGuestAccess(namiChapter);
    let payload: RulePayload = await this.load(chapterUrl, '图片', baseUrl);
    const contentUrlRule: string = legadoRuleOf(this.rules.ruleContent, ['contentUrl']);
    if (contentUrlRule.length > 0) {
      const targetContentUrl: string = this.readField(payload.rootItem(), contentUrlRule, this.variables('', 1));
      if (targetContentUrl.length > 0 && resolveUrl(payload.url, targetContentUrl) !== payload.url) {
        payload = await this.load(targetContentUrl, '正文', payload.url);
      }
    }
    const contentRule: string = legadoRuleOf(this.rules.ruleContent, ['content', 'imageList', 'imgList', 'images']);
    const useHipmhV2: boolean = this.rules.contentFormat === 'hipmh-v2';
    if (!useHipmhV2 && contentRule.length === 0) throw new Error('规则源缺少正文规则 ruleContent.content');
    if (contentRule.length > 0) assertNoScript(contentRule, 'ruleContent.content');
    const nextRule: string = legadoRuleOf(this.rules.ruleContent, ['nextContentUrl']);
    const baseOrigin: string = originOf(this.baseUrl());
    if (baseOrigin === BUDING_ORIGIN && (!BUDING_CHAPTER.test(payload.url) ||
      payload.document.selectAll('.crumbs a.comic-name')[0]?.attr('href') !== remoteId)) {
      throw new Error('布丁漫画章节与作品不匹配');
    }
    const xsnvshenAlbum: string = baseOrigin === XSNVSHEN_ORIGIN ? XSNVSHEN_ALBUM.exec(payload.url)?.[1] ?? '' : '';
    if (baseOrigin === XSNVSHEN_ORIGIN && (!xsnvshenAlbum || payload.url !== resolveUrl(this.baseUrl(), remoteId))) {
      throw new Error('秀色女神图集来源无效');
    }
    const longChapterUrl: string = (baseOrigin === 'https://dbnewhope.com' && DB_NEW_HOPE_CHAPTER.test(payload.url)) ||
      (baseOrigin === BUDING_ORIGIN && BUDING_CHAPTER.test(payload.url)) || xsnvshenAlbum ? payload.url : '';
    const pages: PageDescriptor[] = [];
    const pageUrls: Set<string> = new Set<string>([payload.requestedUrl, payload.url]);
    const documentLimit: number = longChapterUrl ? 80 : MAX_PAGINATION_DOCUMENTS;
    for (let page: number = 1; page <= documentLimit; page++) {
      const variables: Map<string, string> = this.variables('', page);
      const remaining: number | undefined = nextRule.length > 0 ? MAX_PAGINATED_CONTENT_IMAGES - pages.length : undefined;
      let urls: string[];
      if (useHipmhV2) {
        if (payload.json === undefined) throw new Error('规则源正文返回内容不是合法 JSON');
        urls = extractHipmhV2Pages(payload.json);
      } else if (this.rules.contentFormat === 'nhentai-website-full') {
        if (originOf(this.baseUrl()) !== 'https://nhentai.website') throw new Error('NHentai.website 原图来源无效');
        urls = extractNHentaiWebsitePages(payload);
      } else if (this.rules.contentFormat === 'hentainame-public') {
        if (originOf(this.baseUrl()) !== 'https://www.hentai.name') throw new Error('Hentai.name 公开来源无效');
        urls = readHentaiNamePages(payload.document, payload.url);
      } else if (this.rules.contentFormat === 'hentaifox-public') {
        if (originOf(this.baseUrl()) !== 'https://hentaifox.com') throw new Error('HentaiFox 公开来源无效');
        urls = readHentaiFoxPages(payload.document, payload.url);
      } else if (this.rules.contentFormat === 'nhentai-xxx-public') {
        if (originOf(this.baseUrl()) !== 'https://nhentai.xxx') throw new Error('NHentai.xxx 公开来源无效');
        urls = readNHentaiXxxPages(payload.document, payload.url);
      } else if (this.rules.contentFormat === 'nhentai-to-full') {
        if (originOf(this.baseUrl()) !== 'https://nhentai.to') throw new Error('NHentai.to 公开来源无效');
        urls = readNHentaiToPages(payload.document, payload.url);
      } else if (this.rules.contentFormat === '3hentai-full') {
        if (originOf(this.baseUrl()) !== 'https://3hentai.net') throw new Error('3Hentai 原图来源无效');
        urls = extract3HentaiFullPages(payload);
      } else if (this.rules.contentFormat === 'tencent-public-data') {
        if (originOf(this.baseUrl()) !== 'https://ac.qq.com') throw new Error('腾讯官方来源无效');
        urls = readTencentPages(payload.body, remoteId, chapterRemoteId, payload.url);
      } else if (this.rules.contentFormat === 'globalcomix-public') {
        if (originOf(this.baseUrl()) !== 'https://api.globalcomix.com') throw new Error('GlobalComix 官方来源无效');
        urls = readGlobalComixPages(payload.body, remoteId, chapterRemoteId, payload.url);
      } else if (this.rules.contentFormat === 'taddy-public') {
        if (originOf(this.baseUrl()) !== 'https://taddy.org') throw new Error('Taddy 官方来源无效');
        urls = readTaddyPages(payload.body, remoteId, chapterRemoteId, payload.url);
      } else if (this.rules.contentFormat === 'twicomi-authors') {
        if (originOf(this.baseUrl()) !== 'https://api.twicomi.com') throw new Error('Twicomi 官方来源无效');
        urls = readTwicomiAuthorPages(payload.body, remoteId, chapterRemoteId, payload.url);
      } else if (this.rules.contentFormat === 'kusowanka-public') {
        if (originOf(this.baseUrl()) !== 'https://kusowanka.com') throw new Error('Kusowanka 官方来源无效');
        urls = readKusowankaPages(payload.body, payload.url);
      } else if (this.rules.contentFormat === 'mangadot-public') {
        urls = readMangaDotPages(payload.body, remoteId, payload.url, this.rules.bookSourceGroup ?? '');
      } else if (this.rules.contentFormat === 'mangaball-public') {
        if (originOf(this.baseUrl()) !== 'https://mangaball.com') throw new Error('Manga Ball 官方来源无效');
        urls = readMangaBallPages(payload.json, remoteId, payload.url);
      } else if (this.rules.contentFormat === 'relamanhua-public') {
        if (originOf(this.baseUrl()) !== 'https://api.manga2026.xyz') throw new Error('熱辣漫畫官方来源无效');
        urls = readRelaPages(payload.json, remoteId, payload.url);
      } else if (this.rules.contentFormat === 'zaimanhua-public') {
        urls = readZaimanhuaPages(payload, remoteId, chapterRemoteId, this.baseUrl());
      } else if (this.rules.contentFormat === 'mangadex-at-home') {
        urls = extractMangaDexPages(payload);
      } else if (useNamiComi) {
        urls = extractNamiComiPages(payload, namiChapter);
      } else if (this.rules.contentFormat === 'kuaikan-public-ssr') {
        const match: RegExpExecArray | null =
          /^https:\/\/www\.kuaikanmanhua\.com\/(?:web\/comic|webs\/comic-next)\/(\d+)\/?$/.exec(payload.url);
        if (!match || originOf(this.baseUrl()) !== KUAIKAN_ORIGIN) throw new Error('快看公开页图来源无效');
        urls = readKuaikanPages(payload.body, match[1]);
      } else {
        urls = extractImageUrls(payload, contentRule, variables, remaining);
      }
      if (urls.length === 0) {
        if (legadoRuleOf(this.rules.ruleToc, ['chapterName']) === '@itily-chapter-title') throw new Error('此章节需作者授权或尚未提供游客公开图片');
        throw new Error('规则源正文没有解析出图片地址');
      }
      for (const url of urls) {
        let mediaUrl: string = originOf(this.baseUrl()) === 'https://baobua.net'
          ? url.replace(/^https:\/\/i\d+\.wp\.com\/(go\.thismore\.fun\/[^?#]+)(?:\?w=640)?$/, 'https://$1') : url;
        if (originOf(this.baseUrl()) === 'https://nhentaiyaoi.com' &&
          mediaUrl.startsWith('http://nhentaiyaoi.com/wp-content/uploads/WP-manga/data/')) {
          mediaUrl = 'https://' + mediaUrl.substring(7);
        }
        const headers: Record<string, string> = this.imageHeaders(mediaUrl, payload.url);
        if (xsnvshenAlbum) {
          if (XSNVSHEN_PHOTO.exec(mediaUrl)?.[2] !== xsnvshenAlbum) throw new Error('秀色女神图片来源无效');
          headers['Referer'] = payload.url;
        }
        pages.push({ index: pages.length, url: mediaUrl, headers });
      }
      const next: RulePayload | undefined =
        await this.loadNextDocument(payload, nextRule, variables, pageUrls, page, '正文', longChapterUrl);
      if (!next) break;
      payload = next;
    }
    return pages;
  }

  private async loadNextDocument(payload: RulePayload, rule: string, variables: Map<string, string>,
    pageUrls: Set<string>, page: number, stage: string, longChapterUrl: string = ''): Promise<RulePayload | undefined> {
    if (rule.length === 0) return undefined;
    variables.set('nextPage', `${page + 1}`);
    const links: string[] = this.readField(payload.rootItem(), rule, variables).split('\n');
    const link: string = links[0].trim();
    if (link.length === 0) return undefined;
    if (links.some((candidate: string): boolean => candidate.trim() !== link)) {
      throw new Error(`规则源${stage}分页规则匹配到多个不同地址`);
    }
    const documentLimit = longChapterUrl ? 80 : MAX_PAGINATION_DOCUMENTS;
    if (page === documentLimit) throw new Error(`规则源${stage}分页超过 ${documentLimit} 页`);
    const requestedUrl: string = resolveUrl(payload.url, link).split('#')[0];
    const budingId: string = BUDING_CHAPTER.exec(longChapterUrl)?.[1] ?? '';
    if (budingId && requestedUrl !== `${longChapterUrl}?page=${page + 1}&id=${budingId}`) {
      throw new Error('布丁漫画章内分页地址无效');
    }
    const xsnvshen: boolean = XSNVSHEN_ALBUM.test(longChapterUrl);
    if (xsnvshen && requestedUrl !== `${longChapterUrl}?p=${page + 1}`) throw new Error('秀色女神图集分页地址无效');
    if (longChapterUrl && !budingId && !xsnvshen && requestedUrl !== `${longChapterUrl}?page=${page + 1}`) {
      throw new Error('DB New Hope 页图分页地址无效');
    }
    if (pageUrls.has(requestedUrl)) throw new Error(`规则源${stage}分页出现循环`);
    const next: RulePayload = await this.load(link, stage, payload.url);
    if (budingId && next.url !== requestedUrl) throw new Error('布丁漫画章内分页重定向无效');
    if (xsnvshen && next.url !== requestedUrl) throw new Error('秀色女神图集分页重定向无效');
    if (pageUrls.has(next.url)) throw new Error(`规则源${stage}分页出现循环`);
    pageUrls.add(next.requestedUrl);
    pageUrls.add(next.url);
    return next;
  }

  private async loadDirectory(remoteId: string): Promise<RulePayload> {
    const detail: RulePayload = await this.load(remoteId, '目录');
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
      return this.fetch(new LegadoRequestSpec(built.url, 'POST', headers, built.body, built.charset), origin);
    }
    if (resolveUrl(detail.url, tocUrl) === detail.url) return detail;
    return this.load(tocUrl, '目录', detail.url);
  }

  private baseUrl(): string {
    const url: string = this.rules.bookSourceUrl.trim();
    if (url.length === 0) throw new Error('规则源缺少 bookSourceUrl');
    return url;
  }

  private copymangaPublic(): CopymangaPublicClient {
    if (originOf(this.baseUrl()) !== 'https://api.2026copy.com') throw new Error('拷贝漫画公开来源无效');
    if (!this.copymanga) this.copymanga = new CopymangaPublicClient(this.sourceHeaders);
    return this.copymanga;
  }

  private cmanhuaPublic(): CManhuaPublicClient {
    if (originOf(this.baseUrl()) !== CMANHUA_ORIGIN) throw new Error('CManhua 官方来源无效');
    if (!this.cmanhua) this.cmanhua = new CManhuaPublicClient();
    return this.cmanhua;
  }

  private tongliGuest(): TongliGuestClient {
    if (originOf(this.baseUrl()) !== 'https://ebook.tongli.com.tw') throw new Error('東立匿名阅读来源无效');
    if (!this.tongli) this.tongli = new TongliGuestClient();
    return this.tongli;
  }

  private async loadHyrule(address: string, stage: string): Promise<HtmlDocument> {
    if (originOf(this.baseUrl()) !== HYRULE_ORIGIN) throw new Error('History of Hyrule 官方来源无效');
    const payload: RulePayload = await this.load(address, stage);
    if (payload.url !== address) throw new Error('History of Hyrule 官方地址重定向无效');
    return payload.document;
  }

  private async assertHentaiEnvyPublic(): Promise<void> {
    const origin: string = 'https://hentaienvy.com';
    if (originOf(this.baseUrl()) !== origin) throw new Error('HentaiEnvy 公开来源无效');
    const address: string = origin + '/api/adult-verification/context/';
    const headers: Record<string, string> = { 'Accept': 'application/json', 'Referer': origin + '/' };
    const reply: RulePayload = await this.fetch(new LegadoRequestSpec(address, 'GET', headers, ''), origin);
    const context: Object | undefined = reply.json;
    if (reply.url !== address || !context || (context as Record<string, Object>)['show'] !== false) {
      throw new Error('HentaiEnvy 此访客需要在官网完成访问确认');
    }
  }

  private async load(remoteId: string, stage: string, baseUrl: string = this.baseUrl()): Promise<RulePayload> {
    if (this.rules.contentFormat === 'hentaienvy-public') await this.assertHentaiEnvyPublic();
    const url: string = resolveUrl(baseUrl, remoteId);
    this.assertSourceOrigin(url, stage);
    return this.fetch(new LegadoRequestSpec(url, 'GET', this.requestHeaders(url), ''));
  }

  private iqiyiGuestId: string = '';

  private async loadBoyloveChapters(remoteId: string, guestChapter?: string): Promise<SourceChapter[]> {
    const payload = await this.load('/home/api/chapter_list/tp/' + boyloveWorkId(remoteId), '香香腐宅公开目录');
    return readBoyloveChapters(payload.body, guestChapter);
  }

  private async fetch(spec: LegadoRequestSpec, pinnedOrigin?: string): Promise<RulePayload> {
    if (this.rules.contentFormat === 'boylove-public') {
      if (originOf(this.baseUrl()) !== BOYLOVE_ORIGIN || originOf(spec.url) !== BOYLOVE_ORIGIN) {
        throw new Error('香香腐宅官方来源无效');
      }
      const reply = await fetchText(spec, undefined, (origin: string): boolean => origin === BOYLOVE_ORIGIN);
      if (reply.url !== spec.url) throw new Error('香香腐宅官方地址重定向无效');
      return new RulePayload(spec.url, normalizeBoyloveListing(spec.url, reply.body), spec.url);
    }
    if (this.rules.contentFormat === 'mangatoon-public') {
      if (originOf(this.baseUrl()) !== MANGATOON_ORIGIN) throw new Error('漫画堂官方来源无效');
      const signed = signMangaToonGuest(spec);
      const reply = await fetchText(signed, undefined, (address: string): boolean => address === MANGATOON_ORIGIN);
      if (reply.url !== resolveUrl(MANGATOON_ORIGIN, signed.url)) throw new Error('漫画堂官方接口重定向无效');
      return new RulePayload(spec.url, normalizeMangaToonPublic(spec.url, reply.body), spec.url);
    }
    if (this.rules.contentFormat === 'iqiyi-public') {
      const origin = 'https://comic.iqiyi.com';
      if (originOf(this.baseUrl()) !== origin) throw new Error('爱奇艺叭嗒官方来源无效');
      if (!this.iqiyiGuestId) this.iqiyiGuestId = newIqiyiGuestId();
      const signed = signIqiyiGuest(spec, this.iqiyiGuestId);
      const result = await fetchText(signed, undefined, (address: string): boolean => address === origin);
      if (result.url !== resolveUrl(origin, signed.url)) throw new Error('爱奇艺叭嗒官方接口重定向无效');
      return new RulePayload(spec.url, result.body, spec.url);
    }
    const hcomic: boolean = this.rules.contentFormat === 'hcomic-public';
    const dot: boolean = this.rules.contentFormat === 'mangadot-public';
    if (dot && originOf(this.baseUrl()) !== 'https://mangadot.net') throw new Error('MangaDot 官方来源无效');
    if (hcomic && originOf(this.baseUrl()) !== 'https://h-comic.com') throw new Error('H-Comic 公开图源无效');
    const response = await fetchText(spec, undefined, (origin: string): boolean =>
      pinnedOrigin !== undefined ? origin === pinnedOrigin : this.isOriginAllowed(origin));
    const body: string = hcomic ? normalizeHComicPublic(response.url, response.body)
      : dot && response.url.startsWith('https://mangadot.net/manga/') ? normalizeMangaDotDetails(response.url, response.body) : response.body;
    return new RulePayload(response.url, body, spec.url.split('#')[0]);
  }

  private async loadCubariPublic(address: string): Promise<Object | undefined> {
    if (originOf(this.baseUrl()) !== CUBARI_ORIGIN) throw new Error('Cubari 公开来源无效');
    const payload: RulePayload = await this.load(address, 'Cubari 公开数据');
    if (payload.url !== address) throw new Error('Cubari 官方地址重定向无效');
    return payload.json;
  }

  private async loadLemoonPublic(address: string): Promise<Object | undefined> {
    if (originOf(this.baseUrl()) !== LEMOON_ORIGIN) throw new Error('Lemoon 公开来源无效');
    const payload: RulePayload = await this.load(address, 'Lemoon 公开数据');
    if (payload.url !== address) throw new Error('Lemoon 官方地址重定向无效');
    return payload.json;
  }

  private async loadWnacgPublic(url: string): Promise<string> {
    if (originOf(this.baseUrl()) !== 'https://www.wnacg.buzz' ||
      !/^https:\/\/www\.wnacg\.buzz\/photos-(?:index|gallery)-aid-[1-9]\d*(?:-page-[1-9]\d*)?\.html$/.test(url)) {
      throw new Error('WNACG 公开请求地址无效');
    }
    const payload: RulePayload = await this.load(url, 'WNACG 公开数据');
    if (payload.url !== url) throw new Error('WNACG 公开请求重定向无效');
    return payload.body;
  }

  private async loadComickPublic(url: string): Promise<string> {
    if (originOf(this.baseUrl()) !== 'https://comick.live' || originOf(url) !== 'https://comick.live') {
      throw new Error('Comick 公开数据来源无效');
    }
    const payload: RulePayload = await this.load(url, 'Comick 公开数据');
    if (payload.url !== url && (!/^https:\/\/comick\.live\/comic\/[a-z0-9][a-z0-9-]{0,299}\/?$/.test(url) ||
      !/^https:\/\/comick\.live\/comic\/[a-z0-9][a-z0-9-]{0,299}\/?$/.test(payload.url))) {
      throw new Error('Comick 公开数据重定向无效');
    }
    return payload.body;
  }

  private async loadXComicPublic(url: string): Promise<string> {
    if (originOf(this.baseUrl()) !== 'https://xcomic.me' || !url.startsWith('https://xcomic.me/query/?')) {
      throw new Error('XCOMIC 公开查询来源无效');
    }
    const payload: RulePayload = await this.load(url, 'XCOMIC 公开查询');
    if (payload.url !== url) throw new Error('XCOMIC 公开查询重定向无效');
    return payload.body;
  }

  private async checkNamiComiGuestAccess(chapter: string): Promise<void> {
    if (!chapter || originOf(this.baseUrl()) !== 'https://namicomi.com') {
      throw new Error('NamiComi 游客章节地址无效');
    }
    const endpoint: string = 'https://api.namicomi.com/gating/check';
    this.assertSourceOrigin(endpoint, '游客权限');
    const body: string = `{"entities":[{"entityId":"${chapter}","entityType":"chapter"}]}`;
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Origin': 'https://namicomi.com'
    };
    const result: RulePayload = await this.fetch(new LegadoRequestSpec(endpoint, 'POST', headers, body));
    if (result.url !== endpoint || result.json === undefined ||
      selectJsonValues(result.json, `$.data.attributes.map.${chapter}`)[0] !== true) {
      throw new Error('NamiComi 游客无权阅读此章');
    }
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
    if (rule === '@pandachaika-public-detail') {
      if (this.rules.contentFormat !== 'pandachaika-public') throw new Error('PandaChaika 公开来源无效');
      return pandaArchivePath(item.json);
    }
    if (rule === '@doujiva-public-detail') {
      if (this.rules.contentFormat !== 'doujiva-public') throw new Error('Doujiva 公开来源无效');
      return doujivaEntryPath(item.json);
    }
    if (rule === '@dm5-public-work-url') {
      if (this.rules.contentFormat !== 'dm5-public' || originOf(this.baseUrl()) !== DM5_ORIGIN || !item.node) {
        throw new Error('动漫屋官方目录来源无效');
      }
      return readDm5WorkLink(item.node);
    }
    if (rule === '@xsnvshen-public-cover') {
      if (originOf(this.baseUrl()) !== XSNVSHEN_ORIGIN || !item.node || !imageBaseUrl) return '';
      const album: string = XSNVSHEN_ALBUM.exec(imageBaseUrl)?.[1] ?? '';
      const raw: string = querySelectorAll(item.node, '#arcbox img[datafull]')[0]?.attr('datafull') ?? '';
      const photo: RegExpExecArray | null = XSNVSHEN_PHOTO.exec(resolveUrl(imageBaseUrl, raw));
      return photo && photo[2] === album ? `https://img.xsnvshen.com/thumb_205x308/album/${photo[1]}/cover.jpg` : '';
    }
    if (rule === '@buding-public-cover') {
      if (originOf(this.baseUrl()) !== BUDING_ORIGIN || !item.node) throw new Error('布丁漫画官方封面来源无效');
      const style: string = evaluateText([item.node], 'p.mh-cover@style', variables);
      return (/^background-image:\s*url\((https:\/\/[^\s"'<>()[\]]+)\)\s*;?$/.exec(style)?.[1] ?? '')
        .replace(/&amp;/g, '&');
    }
    if (rule === '@roku-public-cover') {
      if (this.rules.contentFormat !== 'roku-public' || originOf(this.baseUrl()) !== 'https://rokuhentai.com' || !item.node) {
        throw new Error('Roku Hentai 封面来源无效');
      }
      const style: string = evaluateText([item.node], '.mdc-card__media@style', variables);
      return /^background-image: url\("(https:\/\/rokuhentai\.com\/_images\/cover-thumbnails\/[a-z0-9]+\.jpg)"\);$/.exec(style)?.[1] ?? '';
    }
    if (rule.startsWith('@kusowanka-')) {
      if (this.rules.contentFormat !== 'kusowanka-public' || originOf(this.baseUrl()) !== 'https://kusowanka.com' || !item.node) throw new Error('Kusowanka 条目来源无效');
      if (rule === '@kusowanka-public-post-url') return kusowankaPostUrl(item.node);
      if (rule === '@kusowanka-post-title') return kusowankaPostTitle(item.node);
      if (rule === '@kusowanka-current-post-url') {
        const title: string = kusowankaPostTitle(item.node);
        return title ? `/post/${title.substring(5)}/` : '';
      }
      if (rule === '@kusowanka-chapter-title') return kusowankaChapterTitle(item.node);
      throw new Error('Kusowanka 规则字段无效');
    }
    if (rule === '@itily-chapter-title') {
      if (originOf(this.baseUrl()) !== 'https://ithinkilikeyou.net' || !item.node) throw new Error('I Think I Like You 章节来源无效');
      const name: string = evaluateText([item.node], '.comic-title@text', variables);
      const locked: boolean = evaluateNodes([item.node], 'img[src*=lockedTn]', variables).length > 0;
      return name + (locked ? '（需授权）' : '');
    }
    if (rule === '@tencent-detail-href') {
      if (this.rules.contentFormat !== 'tencent-public-data' || originOf(this.baseUrl()) !== 'https://ac.qq.com' || !item.node) {
        throw new Error('腾讯检索入口来源无效');
      }
      return normalizeTencentDetailHref(item.node.attr('href'));
    }
    if (rule.trim().length === 0) return '';
    assertNoScript(rule, '规则');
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
    const imageFormat: string | undefined = this.rules.imageFormat === MANWA_PAGE_FORMAT
      ? MANWA_PAGE_FORMAT
      : this.sourceHeaders[MANWA_PAGE_FORMAT_HEADER] === MANWA_PAGE_FORMAT ? MANWA_PAGE_FORMAT : undefined;
    if (originOf(url).toLowerCase() === originOf(this.baseUrl()).toLowerCase()) {
      const sameOrigin = this.requestHeaders(referer);
      if (imageFormat) sameOrigin[MANWA_PAGE_FORMAT_HEADER] = imageFormat;
      return sameOrigin;
    }
    const headers: Record<string, string> = {};
    if (!(originOf(this.baseUrl()) === 'https://kiutaku.com' &&
      url.startsWith('https://mitaku.net/wp-content/uploads/'))) {
      headers['Referer'] = `${originOf(referer)}/`;
    }
    if (originOf(this.baseUrl()) === 'https://cin.blue' &&
      /^https:\/\/[a-g]\.kontol\.online\/api\/imageV2\/i\//.test(url)) {
      headers['Origin'] = 'https://cin.blue';
    }
    if (imageFormat) headers[MANWA_PAGE_FORMAT_HEADER] = imageFormat;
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
    for (let index: number = 0; index < items.length; index++) {
      const item: Object = items[index];
      const id: Object = selectJsonValues(item, '$.chapter_id')[0];
      if (typeof id !== 'number' || !Number.isSafeInteger(id) || id < 1 || seen.has(id)) continue;
      seen.add(id);
      const title: string = evaluateJsonValue(item, '$.chapter_title')[0] ?? String(id);
      const accessible: boolean = selectJsonValues(item, '$.canRead')[0] === true;
      const updated: number = Number(evaluateJsonValue(item, '$.updatetime')[0]);
      chapters.push({
        remoteId: '/app/v1/comic/chapter/' + detail[1] + '/' + id + '?_v=2.2.5',
        name: accessible ? title : title + '（需授权）',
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
  if (pages.length === 0 || pages.length !== selectJsonValues(json, '$.data.data.picnum')[0] ||
    pages.some((url: string): boolean => !url.startsWith('https://images.zaimanhua.com/'))) {
    throw new Error('再漫画页图数量或来源无效');
  }
  return pages;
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

function extractMangaDexPages(payload: RulePayload): string[] {
  if (payload.json === undefined || originOf(payload.url) !== 'https://api.mangadex.org') {
    throw new Error('MangaDex 页图目录来源无效');
  }
  const base: string = evaluateJsonValue(payload.json, '$.baseUrl')[0] ?? '';
  const hash: string = evaluateJsonValue(payload.json, '$.chapter.hash')[0] ?? '';
  if (!/^https:\/\/(?:uploads\.mangadex\.org|[a-z0-9-]+\.mangadex\.network)\/?$/i.test(base) ||
    !/^[a-f0-9]{32}$/i.test(hash)) {
    throw new Error('MangaDex 页图目录地址无效');
  }
  const files: string[] = evaluateJsonValue(payload.json, '$.chapter.data[*]');
  if (files.length > MAX_PAGINATED_CONTENT_IMAGES ||
    files.some((name: string): boolean => !IMAGE_FILENAME.test(name))) {
    throw new Error('MangaDex 页图目录包含无效文件');
  }
  return files.map((name: string): string => `${base.replace(/\/$/, '')}/data/${hash}/${name}`);
}

function extractNamiComiPages(payload: RulePayload, chapter: string): string[] {
  if (payload.json === undefined || NAMICOMI_IMAGE_REQUEST.exec(payload.url)?.[1] !== chapter) {
    throw new Error('NamiComi 页图目录来源无效');
  }
  const base: string = evaluateJsonValue(payload.json, '$.data.baseUrl')[0] ?? '';
  const hash: string = evaluateJsonValue(payload.json, '$.data.hash')[0] ?? '';
  const files: string[] = evaluateJsonValue(payload.json, '$.data.source[*].filename');
  if (base !== 'https://uploads.namicomi.com' || !/^[a-f0-9]{32}$/i.test(hash) ||
    files.length > MAX_PAGINATED_CONTENT_IMAGES || files.some((name: string): boolean => !IMAGE_FILENAME.test(name))) {
    throw new Error('NamiComi 页图目录无效');
  }
  return files.map((name: string): string => `${base}/chapter/${chapter}/${hash}/source/${name}`);
}

function extractNHentaiWebsitePages(payload: RulePayload): string[] {
  if (!/^https:\/\/nhentai\.website\/read\/[1-9]\d*\/?$/.test(payload.url)) throw new Error('NHentai.website 图集地址无效');
  const counts: number[] = [];
  for (const field of payload.document.selectAll('#info > div')) {
    const match: RegExpExecArray | null = /^(\d+) pages?$/.exec(collapseWhitespace(field.textContent()));
    if (match) counts.push(Number(match[1]));
  }
  if (counts.length !== 1 || counts[0] < 1 || counts[0] > MAX_PAGINATED_CONTENT_IMAGES) {
    throw new Error('NHentai.website 图集总数无效');
  }
  const covers: HtmlNode[] = payload.document.selectAll('#cover img');
  const cover: string = covers.length === 1 ? (covers[0].attr('data-src') ?? covers[0].attr('src') ?? '') : '';
  const media: RegExpExecArray | null = /^https:\/\/t1\.nhentai\.jp\.net\/g\/([1-9]\d*)\/cover\.webp$/.exec(cover);
  if (!media) throw new Error('NHentai.website 封面来源无效');
  const thumbs: HtmlNode[] = payload.document.selectAll('#thumbnail-container a.gallerythumb');
  if (thumbs.length !== Math.min(20, counts[0])) throw new Error('NHentai.website 缩略图目录不完整');
  const base: string = payload.url.replace(/\/$/, '');
  const folder: string = cover.substring(0, cover.length - 'cover.webp'.length);
  for (let index: number = 0; index < thumbs.length; index++) {
    const link: HtmlNode = thumbs[index];
    const image: string = evaluateText([link], '@css:img@data-src', new Map<string, string>());
    if (resolveUrl(base, link.attr('href') ?? '') !== base + '/' + (index + 1) || image !== folder + (index + 1) + 'x.webp') {
      throw new Error('NHentai.website 缩略图页序或目录无效');
    }
  }
  const images: string[] = [];
  for (let index: number = 1; index <= counts[0]; index++) images.push(folder + index + '.webp');
  return images;
}

function extract3HentaiFullPages(payload: RulePayload): string[] {
  if (!/^https:\/\/3hentai\.net\/d\/[1-9]\d*\/?$/.test(payload.url)) throw new Error('3Hentai 图集地址无效');
  const base: string = payload.url.replace(/\/$/, '');
  const counts: number[] = [];
  for (const field of payload.document.selectAll('.tag-container')) {
    const match: RegExpExecArray | null = /^Pages:\s*(\d+)$/.exec(collapseWhitespace(field.textContent()));
    if (match) counts.push(Number(match[1]));
  }
  const links: HtmlNode[] = payload.document.selectAll('#thumbnail-gallery .single-thumb > a');
  if (counts.length !== 1 || counts[0] < 1 || counts[0] > MAX_PAGINATED_CONTENT_IMAGES || links.length !== counts[0]) {
    throw new Error('3Hentai 图集数量不完整');
  }
  let directory: string = '';
  return links.map((link: HtmlNode, index: number): string => {
    if (resolveUrl(base, link.attr('href') ?? '') !== base + '/' + (index + 1)) throw new Error('3Hentai 图集页序无效');
    const image: string = evaluateText([link], '@css:img@data-src||@css:noscript img@src', new Map<string, string>());
    const match: RegExpExecArray | null = /^https:\/\/s[12]\.3hentai\.xyz\/(d[1-9]\d*)\/([1-9]\d*)t\.(jpg|jpeg|png|webp)$/.exec(image);
    if (!match || Number(match[2]) !== index + 1) throw new Error('3Hentai 缩略图来源或页序无效');
    if (index === 0) directory = match[1];
    if (match[1] !== directory) throw new Error('3Hentai 图集图片目录不一致');
    return image.replace(/t\.(jpg|jpeg|png|webp)$/, '.$1');
  });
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
  return kind.split(/[,，·|\n\r]+/).map((item: string): string => item.trim())
    .filter((item: string): boolean => item.length > 0);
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

interface HentaiRoxPage { page: number; ext: string; }

function extractPublicGalleryPages(detail: RulePayload, reader: RulePayload, galleryOrigin: string): string[] {
  const gallery: RegExpExecArray | null = detail.url.startsWith(galleryOrigin + '/')
    ? /^\/gallery\/([1-9]\d*)\/$/.exec(detail.url.substring(galleryOrigin.length)) : null;
  if (!gallery || reader.url !== `${galleryOrigin}/g/${gallery[1]}/1/`) {
    throw new Error('阅读入口与图集不匹配');
  }
  const counts: HtmlNode[] = detail.document.selectAll('#js-thumbs-grid[data-gallery-id][data-total-pages]');
  if (counts.length !== 1 || counts[0].attr('data-gallery-id') !== gallery[1]) throw new Error('图集总数无效');
  const total: number = Number(counts[0].attr('data-total-pages'));
  if (!Number.isSafeInteger(total) || total < 1 || total > 10000) throw new Error('页数为空或超过 10000');
  const scripts: HtmlNode[] = reader.document.selectAll('script#readerPagesJson[type="application/json"]');
  const images: HtmlNode[] = reader.document.selectAll('img#readerImg');
  if (scripts.length !== 1 || images.length !== 1) throw new Error('缺少唯一公开页图数据');
  const data: string = scripts[0].textContent();
  if (data.length < 2 || data.length > 1000000) throw new Error('页图数据大小无效');
  const pages: HentaiRoxPage[] = JSON.parse(data) as HentaiRoxPage[];
  if (!Array.isArray(pages) || pages.length !== total) throw new Error('页图总数不匹配');
  const first: string = images[0].attr('src') ?? '';
  const isEnvy: boolean = galleryOrigin === 'https://hentaienvy.com';
  if (isEnvy) {
    const root: HtmlNode | undefined = reader.document.selectAll('#readerApp')[0];
    if (!root || root.attr('data-reader-id') !== gallery[1] || root.attr('data-reader-page') !== '1' ||
      Number(root.attr('data-reader-total')) !== total || root.attr('data-reader-locked') !== '0' ||
      root.attr('data-reader-image-base') !== first.substring(0, first.lastIndexOf('/'))) {
      throw new Error('HentaiEnvy 访客正文未开放或图集数据不匹配');
    }
  }
  const mediaPattern: RegExp = isEnvy
    ? /^(https:\/\/m[0-9]{1,2}\.hentaienvy\.com\/[0-9]{3}\/[a-z0-9]{10}\/)1\.(jpg|jpeg|png|webp|gif|avif)$/
    : galleryOrigin === 'https://hentaizap.com'
    ? /^(https:\/\/m11\.hentaizap\.com\/033\/[a-z0-9]{10}\/)1\.(jpg|jpeg|png|webp|gif|avif)$/
    : /^(https:\/\/(?:m9\.hentairox\.com\/028|m11\.hentairox\.com\/033)\/[a-z0-9]{10}\/)1\.(jpg|jpeg|png|webp|gif|avif)$/;
  const media: RegExpExecArray | null = mediaPattern.exec(first);
  if (!media) throw new Error('公开媒体地址无效');
  const urls: string[] = [];
  for (let index: number = 0; index < pages.length; index++) {
    const page: HentaiRoxPage = pages[index];
    if (!page || page.page !== index + 1 || typeof page.ext !== 'string' ||
      !/^(jpg|jpeg|png|webp|gif|avif)$/.test(page.ext)) throw new Error('页序或图片格式无效');
    if (index === 0 && page.ext !== media[2]) throw new Error('首图格式不匹配');
    urls.push(`${media[1]}${page.page}.${page.ext}`);
  }
  return urls;
}
