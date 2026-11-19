import type { ExtensionManifest } from './ExtensionContracts';
import type { KeiyoushiIndex } from './KeiyoushiIndex';

export type ExtensionUpdateKind = 'builtin' | 'unchecked' | 'unmatched' | 'uncomparable' |
  'upstream-newer' | 'upstream-same' | 'upstream-older';

export interface ExtensionUpdateStatus {
  readonly kind: ExtensionUpdateKind;
  readonly upstreamVersion?: string;
}

function isKeiyoushiRepository(address?: string): boolean {
  return typeof address === 'string' &&
    /^(?:https:\/\/github\.com\/keiyoushi\/(?:extensions|extensions-source)(?:\.git)?\/?|https:\/\/raw\.githubusercontent\.com\/keiyoushi\/extensions\/(?:refs\/heads\/)?repo\/index\.(?:json|pb))$/i
      .test(address.trim());
}

function versionParts(version?: string): string[] {
  const value = typeof version === 'string' ? version.trim().replace(/^v/i, '') : '';
  return /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.test(value) ? value.split('.') : [];
}

export function compareExtensionUpstream(manifest: ExtensionManifest | undefined,
  index: KeiyoushiIndex | undefined): ExtensionUpdateStatus {
  if (!manifest) return { kind: 'builtin' };
  if (!isKeiyoushiRepository(manifest.upstreamRepo)) return { kind: 'unmatched' };
  if (!index) return { kind: 'unchecked' };
  const candidates = index.extensions.filter((entry): boolean => entry.packageName === manifest.extensionId);
  if (candidates.length !== 1) return { kind: 'unmatched' };
  const candidate = candidates[0];
  const ids = new Set<string>(manifest.sources.map((source): string => source.sourceId));
  const upstreamIds = new Set<string>(candidate.sources.map((source): string => source.id));
  if (ids.size === 0 || ids.size !== upstreamIds.size ||
    candidate.sources.some((source): boolean => !ids.has(source.id))) return { kind: 'unmatched' };
  const before = versionParts(manifest.upstreamVersion);
  const after = versionParts(candidate.version);
  if (before.length === 0 || after.length === 0) return { kind: 'uncomparable' };
  for (let index = 0; index < before.length; index++) {
    if (before[index] === after[index]) continue;
    const newer = after[index].length === before[index].length ? after[index] > before[index]
      : after[index].length > before[index].length;
    return { kind: newer ? 'upstream-newer' : 'upstream-older', upstreamVersion: candidate.version };
  }
  return { kind: 'upstream-same', upstreamVersion: candidate.version };
}

export function extensionUpdateLabel(status: ExtensionUpdateStatus): string {
  switch (status.kind) {
    case 'builtin': return '随应用更新';
    case 'unchecked': return '尚未读取上游索引';
    case 'unmatched': return '未找到可核对的上游记录';
    case 'uncomparable': return '上游版本无法比较';
    case 'upstream-newer': return `Android 上游有新版 ${status.upstreamVersion ?? ''}`;
    case 'upstream-same': return `Android 上游版本一致 ${status.upstreamVersion ?? ''}`;
    case 'upstream-older': return `Android 上游索引版本较旧 ${status.upstreamVersion ?? ''}`;
  }
}
