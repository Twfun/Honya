import cryptoFramework from '@ohos.security.cryptoFramework';

export async function decryptPublicReaderAes128Cbc(body: ArrayBuffer, keyBytes: Uint8Array): Promise<Uint8Array> {
  if (body.byteLength <= 16 || body.byteLength % 16 !== 0) throw new Error('图源公开阅读格式数据无效');
  const key = await cryptoFramework.createSymKeyGenerator('AES128').convertKey({ data: keyBytes });
  const cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
  const iv: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: new Uint8Array(body.slice(0, 16)) } };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, iv);
  return (await cipher.doFinal({ data: new Uint8Array(body.slice(16)) })).data;
}
