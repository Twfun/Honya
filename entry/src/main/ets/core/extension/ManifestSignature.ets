import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { sha256Hex } from '../platform/DocumentFile';

export async function verifyArtifactHash(bytes: Uint8Array, signedHash: string): Promise<void> {
  if (bytes.length === 0) throw new Error('扩展产物为空');
  if (await sha256Hex(bytes) !== signedHash.toLowerCase()) {
    throw new Error('扩展产物的 SHA-256 与已验签的 manifest 不一致');
  }
}

interface SignedManifestEnvelope {
  format?: string;
  payload?: string;
  signature?: string;
}

function base64(value: string): Uint8Array {
  if (value.length === 0 || value.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) {
    throw new Error('签名包包含无效的 Base64 数据');
  }
  return new util.Base64Helper().decodeSync(value);
}

/**
 * ECDSA P-256 verification needs SystemCapability.Security.CryptoFramework
 * (.Key.AsymKey / .Signature). Both declared target devices (phone default.json
 * and tablet.json) list these capabilities; the SDK's dual @syscap JSDoc carries
 * a "[since 9 - 11]" suffix the checker cannot match, producing 6 multi-device
 * warnings here that do NOT apply on the declared devices; see
 * docs/HarmonyOS-API26-Migration-Design.md §98. We deliberately do not mask
 * them with a capability check that would be false on real devices. Every SDK
 * call is inside try/catch: on a device truly lacking the capability it throws
 * and we report a clear error rather than trusting an unverified manifest.
 */
export async function verifyManifestEnvelope(text: string, publicKey: Uint8Array, expectedFingerprint: string): Promise<string> {
  const expected = expectedFingerprint.trim().toLowerCase();
  if (!/^[a-f0-9]{64}$/.test(expected)) throw new Error('请输入发布者公钥的 64 位 SHA-256 指纹');
  if (await sha256Hex(publicKey) !== expected) throw new Error('发布者公钥指纹不匹配');
  const p256SpkiPrefix = '3059301306072a8648ce3d020106082a8648ce3d03010703420004';
  if (publicKey.length !== 91 || Array.from(publicKey.subarray(0, 27),
    (byte: number): string => byte.toString(16).padStart(2, '0')).join('') !== p256SpkiPrefix) {
    throw new Error('需要未压缩点格式的 ECDSA P-256 SPKI DER 公钥');
  }

  const envelope = JSON.parse(text) as SignedManifestEnvelope | null;
  if (envelope?.format !== 'mihon-manifest-v1' || typeof envelope.payload !== 'string' ||
    typeof envelope.signature !== 'string') throw new Error('签名包格式无效，需使用 mihon-manifest-v1');
  if (envelope.signature.length > 100) throw new Error('ECDSA 签名长度无效');
  const payload = base64(envelope.payload);
  const signature = base64(envelope.signature);
  let valid: boolean;
  try {
    const keys = await cryptoFramework.createAsyKeyGenerator('ECC256').convertKey({ data: publicKey }, null);
    const verifier = cryptoFramework.createVerify('ECC256|SHA256');
    await verifier.init(keys.pubKey);
    valid = await verifier.verify({ data: payload }, { data: signature });
  } catch (error) {
    throw new Error(`无法验证 ECDSA P-256 签名：${error instanceof Error ? error.message : String(error)}`);
  }
  if (!valid) throw new Error('签名无效，文件内容或签名与发布者公钥不匹配');
  return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(payload);
}
