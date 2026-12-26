import cryptoFramework from '@ohos.security.cryptoFramework';

export async function sha256Hex(bytes) {
  try {
    if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
      const digest = cryptoFramework.createMd('SHA256');
      await digest.update({ data: bytes });
      const value = await digest.digest();
      return Array.from(value.data, (byte) => byte.toString(16).padStart(2, '0')).join('');
    }
    throw new Error('设备不支持消息摘要');
  } catch (error) {
    throw new Error(`无法计算文件 SHA-256：${error instanceof Error ? error.message : String(error)}`);
  }
}

export function createAuthChallenge() {
  try {
    if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
      return cryptoFramework.createRandom().generateRandomSync(32).data;
    }
    throw new Error('设备不支持生成安全认证挑战');
  } catch (_) {
    throw new Error('无法生成安全认证挑战，请重试');
  }
}

export async function verifyManifestSignature(publicKey, payload, signature) {
  try {
    if (canIUse('SystemCapability.Security.CryptoFramework.Key.AsymKey') &&
      canIUse('SystemCapability.Security.CryptoFramework.Signature')) {
      const keys = await cryptoFramework.createAsyKeyGenerator('ECC256').convertKey({ data: publicKey }, null);
      const verifier = cryptoFramework.createVerify('ECC256|SHA256');
      await verifier.init(keys.pubKey);
      return await verifier.verify({ data: payload }, { data: signature });
    }
    throw new Error('设备不支持公钥验签');
  } catch (error) {
    throw new Error(`无法验证 ECDSA P-256 签名：${error instanceof Error ? error.message : String(error)}`);
  }
}
