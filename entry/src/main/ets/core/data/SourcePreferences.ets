import { bundleManager, Context } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';
import { DEFAULT_USER_AGENT, getSourceUserAgent, normalizeSourceUserAgent, setSourceUserAgent,
  setSourceHttpLogging, SourceHttpLoggingOptions, getSourceDohProvider, setSourceDohProvider,
  SOURCE_DOH_PROVIDERS, SourceDohProvider } from '../source/rules/LegadoHttp';

const USER_AGENT_KEY: string = 'default_user_agent';
const DOH_PROVIDER_KEY: string = 'doh_provider';
const VERBOSE_LOGGING_KEY: string = 'verbose_logging';
const REDACT_HEADERS_KEY: string = 'redact_sensitive_headers';
const MIGRATION_SORT_KEY: string = 'migration_sort';

class SourcePreferences {
  private context?: Context;
  private networkLogging: SourceHttpLoggingOptions = { verbose: false, redact: true };

  configure(context: Context): void {
    this.context = context;
    this.configureNetworkLogging(context);
    setSourceUserAgent(DEFAULT_USER_AGENT);
    setSourceDohProvider(-1);
    try {
      const store = preferences.getPreferencesSync(context, { name: 'sources' });
      const doh = store.getSync(DOH_PROVIDER_KEY, -1);
      if (typeof doh === 'number') setSourceDohProvider(doh);
      const userAgent = store.getSync(USER_AGENT_KEY, DEFAULT_USER_AGENT);
      if (typeof userAgent === 'string') setSourceUserAgent(userAgent);
    } catch (_) {}
  }

  private configureNetworkLogging(context: Context): void {
    let defaultVerbose = false;
    try {
      defaultVerbose = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION).appInfo.debug;
    } catch (_) {}
    try {
      const store = preferences.getPreferencesSync(context, { name: 'sources' });
      this.networkLogging = {
        verbose: store.getSync(VERBOSE_LOGGING_KEY, defaultVerbose) === true,
        redact: store.getSync(REDACT_HEADERS_KEY, true) !== false
      };
    } catch (_) {
      this.networkLogging = { verbose: defaultVerbose, redact: true };
    }
    setSourceHttpLogging(this.networkLogging);
  }

  getNetworkLogging(): SourceHttpLoggingOptions { return this.networkLogging; }

  async saveNetworkLogging(isVerbose: boolean, enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(isVerbose ? VERBOSE_LOGGING_KEY : REDACT_HEADERS_KEY, enabled);
    await store.flush();
    this.networkLogging = isVerbose
      ? { verbose: enabled, redact: this.networkLogging.redact }
      : { verbose: this.networkLogging.verbose, redact: enabled };
  }

  private async store(): Promise<preferences.Preferences> {
    if (!this.context) throw new Error('书源设置尚未初始化');
    return preferences.getPreferences(this.context, { name: 'sources' });
  }

  getDefaultUserAgent(): string {
    return getSourceUserAgent();
  }

  async saveDefaultUserAgent(value?: string): Promise<void> {
    const next = value === undefined ? DEFAULT_USER_AGENT : normalizeSourceUserAgent(value);
    const store = await this.store();
    if (next === DEFAULT_USER_AGENT) await store.delete(USER_AGENT_KEY);
    else await store.put(USER_AGENT_KEY, next);
    await store.flush();
    setSourceUserAgent(next);
  }

  getDohProvider(): number {
    return getSourceDohProvider();
  }

  async saveDohProvider(id: number): Promise<void> {
    if (!SOURCE_DOH_PROVIDERS.some((provider: SourceDohProvider): boolean => provider.id === id)) {
      throw new Error('无效的 DoH 服务商');
    }
    const store = await this.store();
    if (id === -1) await store.delete(DOH_PROVIDER_KEY);
    else await store.put(DOH_PROVIDER_KEY, id);
    await store.flush();
    setSourceDohProvider(id);
  }

  async hideInLibraryItems(): Promise<boolean> {
    return await (await this.store()).get('browse_hide_in_library_items', false) === true;
  }

  async getMigrationSort(): Promise<string> {
    const value = await (await this.store()).get(MIGRATION_SORT_KEY, 'name:asc');
    return typeof value === 'string' ? value : 'name:asc';
  }

  async saveMigrationSort(byCount: boolean, descending: boolean): Promise<void> {
    const store = await this.store();
    await store.put(MIGRATION_SORT_KEY, `${byCount ? 'count' : 'name'}:${descending ? 'desc' : 'asc'}`);
    await store.flush();
  }

  async saveHideInLibraryItems(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put('browse_hide_in_library_items', enabled);
    await store.flush();
  }

  async getPinnedSources(): Promise<string[]> {
    const store = await this.store();
    const value = await store.get('pinnedSources', '');
    return typeof value === 'string' && value.length > 0 ? value.split('\n') : [];
  }

  async savePinnedSources(sourceIds: string[]): Promise<void> {
    const store = await this.store();
    await store.put('pinnedSources', sourceIds.join('\n'));
    await store.flush();
  }

  async getLastUsedSource(): Promise<string> {
    const value = await (await this.store()).get('lastUsedSource', '');
    return typeof value === 'string' ? value : '';
  }

  async saveLastUsedSource(sourceId: string): Promise<void> {
    const store = await this.store();
    await store.put('lastUsedSource', sourceId);
    await store.flush();
  }

  async prefersManwaBackupImageRoute(): Promise<boolean> {
    return await (await this.store()).get('manwaPreferBackupImageRoute', false) === true;
  }

  async saveManwaBackupImageRoute(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put('manwaPreferBackupImageRoute', enabled);
    await store.flush();
  }

  async isExtensionIncognito(extensionId: string): Promise<boolean> {
    return await (await this.store()).get(`extensionIncognito:${extensionId}`, false) === true;
  }

  async saveExtensionIncognito(extensionId: string, enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(`extensionIncognito:${extensionId}`, enabled);
    await store.flush();
  }

  async getAllowedContentWarnings(): Promise<string[]> {
    const raw = await (await this.store()).get('browse_allowed_content_warnings', 'safe,mixed');
    if (typeof raw !== 'string') return ['safe', 'mixed'];
    if (raw.trim().length === 0) return [];
    return raw.split(',').map((item: string): string => item.trim()).filter((item: string): boolean =>
      item === 'safe' || item === 'mixed' || item === 'nsfw'
    );
  }

  async saveAllowedContentWarnings(values: string[]): Promise<void> {
    const clean = values.filter((item: string): boolean =>
      item === 'safe' || item === 'mixed' || item === 'nsfw'
    );
    const store = await this.store();
    await store.put('browse_allowed_content_warnings', clean.join(','));
    await store.flush();
  }

  async applyContentWarningsToInstalled(): Promise<boolean> {
    return await (await this.store()).get('browse_apply_content_warnings_installed', false) === true;
  }

  async saveApplyContentWarningsToInstalled(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put('browse_apply_content_warnings_installed', enabled);
    await store.flush();
  }
}

export const sourcePreferences: SourcePreferences = new SourcePreferences();
