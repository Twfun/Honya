import { HarmonyExtension, HarmonyExtensionHost } from './ExtensionContracts';
import { validateExtensionManifest } from './ManifestValidator';

export class ExtensionRegistry {
  private readonly extensions: Map<string, HarmonyExtension> = new Map();

  register(extension: HarmonyExtension): void {
    const result = validateExtensionManifest(extension.manifest);
    if (!result.valid) throw new Error(`Invalid extension manifest: ${result.errors.join('; ')}`);
    if (this.extensions.has(extension.manifest.extensionId)) {
      throw new Error(`Duplicate extension: ${extension.manifest.extensionId}`);
    }
    this.extensions.set(extension.manifest.extensionId, extension);
  }

  list(): HarmonyExtension[] {
    return Array.from(this.extensions.values());
  }

  get(extensionId: string): HarmonyExtension | undefined {
    return this.extensions.get(extensionId);
  }

  async initializeAll(hosts: Map<string, HarmonyExtensionHost>): Promise<void> {
    for (const extension of this.extensions.values()) {
      const host = hosts.get(extension.manifest.extensionId);
      if (!host) throw new Error(`Missing host for extension: ${extension.manifest.extensionId}`);
      await extension.initialize(host);
    }
  }

  async disposeAll(): Promise<void> {
    for (const extension of this.extensions.values()) await extension.dispose();
  }
}

