import { ExtensionManifest } from './ExtensionContracts';

export interface ManifestValidationResult {
  readonly valid: boolean;
  readonly errors: string[];
}

export function validateExtensionManifest(manifest: ExtensionManifest): ManifestValidationResult {
  const errors: string[] = [];
  if (!manifest.extensionId || !/^[a-zA-Z0-9._-]+$/.test(manifest.extensionId)) {
    errors.push('extensionId must contain only letters, numbers, dot, underscore or hyphen');
  }
  if (!manifest.harmonyVersion) errors.push('harmonyVersion is required');
  if (!manifest.hostApiRange) errors.push('hostApiRange is required');
  if (!manifest.license) errors.push('license is required');
  if (!manifest.artifactHash) errors.push('artifactHash is required');
  if (!manifest.signature) errors.push('signature is required');
  if (manifest.configSchemaVersion < 1) errors.push('configSchemaVersion must be positive');
  if (manifest.sources.length === 0) errors.push('at least one source is required');
  const sourceIds = new Set<string>();
  for (const source of manifest.sources) {
    if (!/^[0-9]+$/.test(source.sourceId)) errors.push(`sourceId is not a decimal string: ${source.name}`);
    if (sourceIds.has(source.sourceId)) errors.push(`duplicate sourceId: ${source.sourceId}`);
    sourceIds.add(source.sourceId);
    if (!source.lang) errors.push(`source language is missing: ${source.name}`);
    if (source.versionId < 1) errors.push(`source versionId must be positive: ${source.name}`);
  }
  return { valid: errors.length === 0, errors };
}
