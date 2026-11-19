import { ExtensionManifest, ExtensionSourceDescriptor } from '../extension/ExtensionContracts';
import { SourceCatalogEntry, SourceKind } from './SourceCatalog';

export interface ManifestValidationResult {
  readonly valid: boolean;
  readonly errors: string[];
}

export function validateSourceManifest(manifest: ExtensionManifest | null): ManifestValidationResult {
  const errors: string[] = [];
  if (!manifest || !Array.isArray(manifest.sources) || !Array.isArray(manifest.domains)) {
    return { valid: false, errors: ['manifest 必须包含 sources 和 domains 数组'] };
  }
  if (typeof manifest.extensionId !== 'string' || !/^[A-Za-z0-9._-]+$/.test(manifest.extensionId) ||
    /^(demo|legado)-/i.test(manifest.extensionId)) errors.push('extensionId 无效或使用了保留前缀');
  if (typeof manifest.harmonyVersion !== 'string' || !manifest.harmonyVersion.trim()) errors.push('缺少 harmonyVersion');
  if (typeof manifest.hostApiRange !== 'string' || !manifest.hostApiRange.trim()) errors.push('缺少 hostApiRange');
  if (typeof manifest.license !== 'string' || !manifest.license.trim()) errors.push('缺少 license');
  if (typeof manifest.artifactHash !== 'string' || !/^[a-f0-9]{64}$/i.test(manifest.artifactHash)) errors.push('artifactHash 必须为 SHA-256');
  if (!Number.isSafeInteger(manifest.configSchemaVersion) || manifest.configSchemaVersion < 1) errors.push('configSchemaVersion 必须为正整数');
  if (manifest.sources.length === 0) errors.push('至少需要一个 source');
  const ids: Set<string> = new Set();
  for (const source of manifest.sources) {
    if (!source || typeof source.sourceId !== 'string' || !/^[1-9][0-9]{0,18}$/.test(source.sourceId) ||
      (source.sourceId.length === 19 && source.sourceId > '9223372036854775807')) {
      errors.push('sourceId 必须为正的 64 位十进制字符串');
      continue;
    }
    if (ids.has(source.sourceId)) errors.push(`sourceId 重复：${source.sourceId}`);
    ids.add(source.sourceId);
    if (typeof source.name !== 'string' || !source.name.trim()) errors.push('source 缺少 name');
    if (typeof source.lang !== 'string' || !source.lang.trim()) errors.push(`source 缺少 lang：${source.name}`);
    if (!Number.isSafeInteger(source.versionId) || source.versionId < 1) errors.push(`versionId 无效：${source.name}`);
    if (!Array.isArray(source.capabilities) || source.capabilities.some((item: string): boolean => typeof item !== 'string')) {
      errors.push(`capabilities 必须为字符串数组：${source.name}`);
    }
  }
  for (const domain of manifest.domains) {
    if (typeof domain !== 'string' || !/^https:\/\/[^\s/?#@]+$/.test(domain)) errors.push('仅允许 HTTPS 域名');
  }
  return { valid: errors.length === 0, errors };
}

export function manifestSources(manifest: ExtensionManifest, kind: SourceKind): SourceCatalogEntry[] {
  return manifest.sources.map((source: ExtensionSourceDescriptor): SourceCatalogEntry => ({
    sourceId: source.sourceId,
    extensionId: manifest.extensionId,
    name: source.name,
    lang: source.lang,
    kind,
    version: manifest.harmonyVersion,
    enabled: false,
    capabilities: source.capabilities
  }));
}
