import picker from '@ohos.file.picker';
import util from '@ohos.util';
import { Context } from '@kit.AbilityKit';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { safeFileWrite } from '../platform/PlatformIo';
import { verifyArtifactHash, verifyManifestEnvelope } from './ManifestSignature';
import { ExtensionManifest } from './ExtensionContracts';
import { validateSourceManifest } from '../source/SourceManifestValidator';
import { libraryRuntime } from '../data/LibraryRuntime';
import { MihonDatabase } from '../data/MihonDatabase';

const MAX_SOURCE_FILE_BYTES: number = 16 * 1024 * 1024;

export type ManifestInstallState = 'IDLE' | 'HASH_VERIFIED' | 'HASH_MISMATCH' | 'SIGNATURE_UNVERIFIED' | 'SIGNATURE_VERIFIED' | 'SIGNATURE_INVALID' | 'ARTIFACT_VERIFIED' | 'ARTIFACT_INVALID' | 'METADATA_IMPORTED' | 'ERROR';

export interface ManifestInstallStatus {
  readonly state: ManifestInstallState;
  readonly uri?: string;
  readonly sha256?: string;
  readonly message: string;
}

class ManifestFilePickerRuntime {
  private context?: Context;
  private status: ManifestInstallStatus = { state: 'IDLE', message: '等待选择 manifest' };
  private envelopeText?: string;
  private publicKey?: Uint8Array;
  private verifiedText?: string;
  private artifactHash?: string;
  private verifiedPublisher?: string;
  private usedSavedTrust: boolean = false;
  private revision: number = 0;

  configure(context: Context): void { this.context = context; }
  getStatus(): ManifestInstallStatus { return this.status; }
  async commitVerifiedManifest(): Promise<ManifestInstallStatus> {
    const text = this.verifiedText;
    const fingerprint = this.verifiedPublisher;
    if (this.status.state !== 'ARTIFACT_VERIFIED' || !text || !fingerprint) return this.status;
    const revision = this.revision;
    const database = await this.trustDatabase();
    if (revision !== this.revision) return this.status;
    const updated = await database.registerVerifiedExtension(text, fingerprint, this.usedSavedTrust);
    if (revision !== this.revision) return this.status;
    this.clearVerification();
    this.status = { state: 'METADATA_IMPORTED', uri: this.status.uri, sha256: this.status.sha256,
      message: updated ? '已更新来源元数据，保留原有启用状态' : '已登记来源元数据，来源初始为禁用' };
    return this.status;
  }

  async listRegisteredExtensionManifests(): Promise<ExtensionManifest[]> {
    return (await this.trustDatabase()).listRegisteredExtensionManifests();
  }

  async listRegisteredExtensions(): Promise<string[]> {
    return (await this.trustDatabase()).listRegisteredExtensions();
  }

  async removeRegisteredExtension(extensionId: string): Promise<void> {
    await (await this.trustDatabase()).removeRegisteredExtension(extensionId);
  }

  canRememberPublisher(): boolean {
    return this.verifiedPublisher !== undefined && !this.usedSavedTrust;
  }

  async rememberPublisher(): Promise<void> {
    const fingerprint = this.verifiedPublisher;
    if (!this.canRememberPublisher() || !fingerprint) throw new Error('请先使用独立核对的指纹验签');
    const revision = this.revision;
    const database = await this.trustDatabase();
    if (revision !== this.revision) throw new Error('校验状态已更改，请重新验签');
    await database.trustPublisher(fingerprint);
    if (revision === this.revision) this.usedSavedTrust = true;
  }

  async listTrustedPublishers(): Promise<string[]> {
    return (await this.trustDatabase()).listTrustedPublishers();
  }

  async revokePublisher(fingerprint: string): Promise<void> {
    if (fingerprint === this.verifiedPublisher) this.invalidateVerification();
    await (await this.trustDatabase()).revokePublisherTrust(fingerprint);
  }

  private async trustDatabase(): Promise<MihonDatabase> {
    await libraryRuntime.waitUntilReady();
    const database = libraryRuntime.getDatabase();
    if (!database) throw new Error('本机发布者信任存储不可用');
    return database;
  }

  private clearVerification(): void {
    this.revision++;
    this.verifiedText = undefined;
    this.artifactHash = undefined;
    this.verifiedPublisher = undefined;
    this.usedSavedTrust = false;
  }

  invalidateVerification(): ManifestInstallStatus {
    this.clearVerification();
    if (this.envelopeText !== undefined) {
      this.status = { state: 'SIGNATURE_UNVERIFIED', uri: this.status.uri, sha256: this.status.sha256,
        message: '请核对发布者公钥指纹后验签' };
    }
    return this.status;
  }

  async selectPublisherKey(): Promise<boolean> {
    if (!this.context) throw new Error('文件选择器尚未配置 UIAbilityContext');
    this.invalidateVerification();
    const revision = this.revision;
    const viewPicker = new picker.DocumentViewPicker(this.context);
    const uris = await viewPicker.select({ fileSuffixFilters: ['DER 公钥|.der'], maxSelectNumber: 1 });
    if (uris.length === 0 || revision !== this.revision) return false;
    this.publicKey = undefined;
    const key = new Uint8Array(await readDocumentBytes(uris[0], 1024));
    if (revision !== this.revision) return false;
    this.publicKey = key;
    return true;
  }

  async verify(expectedFingerprint: string, expectedSha256: string): Promise<ManifestInstallStatus> {
    this.clearVerification();
    const revision = this.revision;
    try {
      if (!this.envelopeText) throw new Error('请先选择签名 manifest 文件');
      if (!this.publicKey) throw new Error('请先选择发布者公钥文件');
      const expected = expectedSha256.trim().toUpperCase();
      if (expected.length > 0 && expected !== this.status.sha256) throw new Error('文件 SHA-256 不匹配');
      let fingerprint = expectedFingerprint.trim().toLowerCase();
      const useSavedTrust = fingerprint.length === 0;
      if (useSavedTrust) {
        fingerprint = await sha256Hex(this.publicKey);
        if (!(await (await this.trustDatabase()).isPublisherTrusted(fingerprint))) {
          throw new Error('此发布者未在本机受信任，请输入从独立渠道核对的公钥指纹');
        }
      }
      const verified = await verifyManifestEnvelope(this.envelopeText, this.publicKey, fingerprint);
      const manifest = JSON.parse(verified) as ExtensionManifest;
      const validation = validateSourceManifest(manifest);
      if (!validation.valid) throw new Error(validation.errors.join('，'));
      if (revision !== this.revision) return this.status;
      this.verifiedText = verified;
      this.artifactHash = manifest.artifactHash;
      this.verifiedPublisher = fingerprint;
      this.usedSavedTrust = useSavedTrust;
      this.status = { state: 'SIGNATURE_VERIFIED', uri: this.status.uri, sha256: this.status.sha256,
        message: `验签通过。扩展 ${manifest.extensionId}，版本 ${manifest.harmonyVersion}，请选择扩展产物校验 SHA-256` };
    } catch (error) {
      if (revision !== this.revision) return this.status;
      this.status = { state: 'SIGNATURE_INVALID', uri: this.status.uri, sha256: this.status.sha256,
        message: error instanceof Error ? error.message : String(error) };
    }
    return this.status;
  }

  async selectArtifact(): Promise<ManifestInstallStatus> {
    const revision = ++this.revision;
    const verified = this.verifiedText;
    const expected = this.artifactHash;
    this.status = { state: 'SIGNATURE_VERIFIED', uri: this.status.uri, sha256: this.status.sha256,
      message: '请选择扩展产物校验 SHA-256' };
    try {
      if (!this.context || !verified || !expected) throw new Error('请先验证发布者签名');
      const viewPicker = new picker.DocumentViewPicker(this.context);
      const uris = await viewPicker.select({ maxSelectNumber: 1 });
      if (uris.length === 0) return this.status;
      const bytes = new Uint8Array(await readDocumentBytes(uris[0], MAX_SOURCE_FILE_BYTES));
      await verifyArtifactHash(bytes, expected);
      if (revision !== this.revision) return this.status;
      this.status = { state: 'ARTIFACT_VERIFIED', uri: this.status.uri, sha256: this.status.sha256,
        message: '扩展产物的 SHA-256 与 manifest 一致，可以登记来源元数据' };
    } catch (error) {
      if (revision !== this.revision) return this.status;
      this.status = { state: 'ARTIFACT_INVALID', uri: this.status.uri, sha256: this.status.sha256,
        message: error instanceof Error ? error.message : String(error) };
    }
    return this.status;
  }

  private async pickDocuments(filter: string, maximum: number): Promise<string[]> {
    if (!this.context) throw new Error('文件选择器尚未配置 UIAbilityContext');
    const viewPicker = new picker.DocumentViewPicker(this.context);
    const uris = await viewPicker.select({
      fileSuffixFilters: [filter],
      maxSelectNumber: maximum
    });
    return uris.slice(0, maximum);
  }

  private async pickJson(): Promise<string | undefined> {
    const uris = await this.pickDocuments('书源与扩展 JSON|.json,.json5', 1);
    return uris[0];
  }

  selectLocalComicArchive(): Promise<string[]> {
    return this.pickDocuments('本地漫画|.cbz,.zip,.tar,.cbt,.epub', 10);
  }

  selectLocalComicImages(): Promise<string[]> {
    return this.pickDocuments('漫画图片|.jpg,.jpeg,.png,.gif,.webp,.avif', 500);
  }

  async selectLegadoText(): Promise<string | undefined> {
    const uri = await this.pickJson();
    if (uri === undefined) return undefined;
    const bytes = new Uint8Array(await readDocumentBytes(uri, MAX_SOURCE_FILE_BYTES));
    return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes);
  }

  async saveLegadoText(text: string): Promise<boolean> {
    if (!this.context) throw new Error('文件选择器尚未配置 UIAbilityContext');
    const bytes: Uint8Array = new util.TextEncoder().encodeInto(text);
    if (bytes.byteLength > MAX_SOURCE_FILE_BYTES) throw new Error('导出的书源 JSON 超出 16 MiB');
    const viewPicker = new picker.DocumentViewPicker(this.context);
    const uris = await viewPicker.save({
      newFileNames: ['mihon-legado-sources.json'],
      fileSuffixChoices: ['图源规则|.json']
    });
    const uri = uris[0];
    if (!uri) return false;
    const buffer = new ArrayBuffer(bytes.length);
    new Uint8Array(buffer).set(bytes);
    await safeFileWrite(uri, buffer);
    return true;
  }

  async selectManifest(expectedSha256?: string): Promise<ManifestInstallStatus> {
    this.envelopeText = undefined;
    this.clearVerification();
    const revision = this.revision;
    try {
      const uri = await this.pickJson();
      if (revision !== this.revision) return this.status;
      if (uri === undefined) {
        this.status = { state: 'IDLE', message: '用户取消了文件选择' };
        return this.status;
      }
      const bytes = new Uint8Array(await readDocumentBytes(uri, MAX_SOURCE_FILE_BYTES));
      const sha256 = (await sha256Hex(bytes)).toUpperCase();
      if (revision !== this.revision) return this.status;
      const normalizedExpected: string = expectedSha256?.trim().toUpperCase() ?? '';
      if (normalizedExpected.length > 0 && sha256 !== normalizedExpected) {
        this.status = { state: 'HASH_MISMATCH', uri, sha256, message: 'SHA-256 不匹配，已拒绝安装' };
        return this.status;
      }
      this.envelopeText = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes);
      this.status = {
        state: normalizedExpected.length > 0 ? 'HASH_VERIFIED' : 'SIGNATURE_UNVERIFIED',
        uri,
        sha256,
        message: normalizedExpected.length > 0 ? 'SHA-256 已匹配，签名仍需公钥验证' : 'SHA-256 已计算，未提供期望值；签名尚未验证'
      };
      return this.status;
    } catch (error) {
      if (revision !== this.revision) return this.status;
      this.status = { state: 'ERROR', message: `manifest 导入失败：${error instanceof Error ? error.message : String(error)}` };
      return this.status;
    }
  }
}

export const manifestFilePickerRuntime: ManifestFilePickerRuntime = new ManifestFilePickerRuntime();
