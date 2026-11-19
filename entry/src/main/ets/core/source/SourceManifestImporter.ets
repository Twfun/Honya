import { ExtensionManifest, ExtensionSourceDescriptor } from '../extension/ExtensionContracts';
import { manifestSources, validateSourceManifest } from './SourceManifestValidator';
import { SourceCatalogEntry } from './SourceCatalog';

export interface VerifiedManifestBinding {
  readonly fingerprint: string;
  readonly manifestText: string;
  readonly inactive?: boolean;
}

export interface VerifiedManifestPlan {
  readonly manifest: ExtensionManifest;
  readonly sources: SourceCatalogEntry[];
  readonly updated: boolean;
}

const STABLE_VERSION: RegExp = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/;

function parseManifest(text: string): ExtensionManifest {
  const manifest = JSON.parse(text) as ExtensionManifest;
  const validation = validateSourceManifest(manifest);
  if (!validation.valid) throw new Error(validation.errors.join('，'));
  if (!STABLE_VERSION.test(manifest.harmonyVersion)) throw new Error('harmonyVersion 必须为规范的数字版本，如 1.2.3');
  return manifest;
}

function versionIncreases(previous: string, candidate: string): boolean {
  const before = previous.split('.');
  const after = candidate.split('.');
  for (let index = 0; index < before.length; index++) {
    if (before[index].length !== after[index].length) return after[index].length > before[index].length;
    if (before[index] !== after[index]) return after[index] > before[index];
  }
  return false;
}

function sameStrings(before: string[], after: string[]): boolean {
  const sortedBefore = before.slice().sort();
  const sortedAfter = after.slice().sort();
  return sortedBefore.length === sortedAfter.length &&
    sortedBefore.every((value: string, index: number): boolean => value === sortedAfter[index]);
}

export function planVerifiedManifest(text: string, fingerprint: string, existing: SourceCatalogEntry[],
  binding?: VerifiedManifestBinding): VerifiedManifestPlan {
  const manifest = parseManifest(text);
  const sources = manifestSources(manifest, 'native');
  const extensionKey = manifest.extensionId.toLowerCase();
  const existingById = new Map<string, SourceCatalogEntry>();
  for (const entry of existing) existingById.set(entry.sourceId, entry);
  const extensionSources = existing.filter((entry: SourceCatalogEntry): boolean =>
    entry.extensionId.toLowerCase() === extensionKey);

  if (binding === undefined) {
    if (extensionSources.length > 0) throw new Error('该扩展已有登记，但未绑定发布者，无法覆盖');
    if (sources.some((entry: SourceCatalogEntry): boolean => existingById.has(entry.sourceId))) {
      throw new Error('签名包中的来源 ID 已被占用');
    }
    return { manifest, sources, updated: false };
  }

  if (fingerprint !== binding.fingerprint) throw new Error('发布者与首次登记的公钥不一致');
  const previous = parseManifest(binding.manifestText);
  if (manifest.extensionId !== previous.extensionId) throw new Error('扩展 ID 必须与首次登记一致');
  if (!(binding.inactive && text === binding.manifestText) &&
    !versionIncreases(previous.harmonyVersion, manifest.harmonyVersion)) {
    throw new Error('更新版本必须高于已登记版本');
  }
  if (manifest.hostApiRange !== previous.hostApiRange || manifest.configSchemaVersion !== previous.configSchemaVersion ||
    !sameStrings(previous.domains, manifest.domains)) {
    throw new Error('更新不能更改主机 API、配置版本或域名');
  }
  if (sources.length !== previous.sources.length || sources.length !== extensionSources.length) {
    throw new Error('更新必须保留原有来源 ID');
  }
  const previousById = new Map<string, ExtensionSourceDescriptor>();
  for (const source of previous.sources) previousById.set(source.sourceId, source);
  const updatedSources = sources.map((source: SourceCatalogEntry, index: number): SourceCatalogEntry => {
    const old = previousById.get(source.sourceId);
    const stored = existingById.get(source.sourceId);
    if (!old || !stored || stored.extensionId !== previous.extensionId || stored.kind !== 'native' ||
      stored.version !== previous.harmonyVersion || stored.lang !== old.lang || stored.name !== old.name ||
      !sameStrings(stored.capabilities, old.capabilities)) {
      throw new Error('来源 ID 或目录归属与原登记不一致');
    }
    if (source.lang !== old.lang || manifest.sources[index].versionId < old.versionId ||
      !sameStrings(old.capabilities, source.capabilities)) {
      throw new Error('更新不能更改来源语言或能力，也不能降低来源版本');
    }
    return {
      sourceId: source.sourceId, extensionId: source.extensionId, name: source.name, lang: source.lang,
      kind: source.kind, version: source.version, enabled: !binding.inactive && stored.enabled, capabilities: source.capabilities
    };
  });
  return { manifest, sources: updatedSources, updated: true };
}
