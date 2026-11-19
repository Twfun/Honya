export interface ExtensionSourceDescriptor {
  readonly sourceId: string;
  readonly name: string;
  readonly lang: string;
  readonly versionId: number;
  readonly capabilities: string[];
}

export interface ExtensionManifest {
  readonly extensionId: string;
  readonly upstreamRepo?: string;
  readonly upstreamCommit?: string;
  readonly upstreamVersion?: string;
  readonly harmonyVersion: string;
  readonly hostApiRange: string;
  readonly sources: ExtensionSourceDescriptor[];
  readonly domains: string[];
  readonly configSchemaVersion: number;
  readonly license: string;
  readonly artifactHash: string;
  readonly signature: string;
}

export interface ExtensionHttpRequest {
  readonly url: string;
  readonly method?: 'GET' | 'POST';
  readonly headers?: Record<string, string>;
  readonly body?: string;
}

export interface ExtensionHttpResponse {
  readonly status: number;
  readonly headers: Record<string, string>;
  readonly body: ArrayBuffer;
}

export interface HarmonyExtensionHost {
  readonly apiVersion: string;
  request(request: ExtensionHttpRequest): Promise<ExtensionHttpResponse>;
  savePreference(extensionId: string, key: string, value: string): Promise<void>;
  readPreference(extensionId: string, key: string): Promise<string | undefined>;
}

export interface HarmonyExtension {
  readonly manifest: ExtensionManifest;
  initialize(host: HarmonyExtensionHost): Promise<void>;
  dispose(): Promise<void>;
}
