/**
 * Mihon-compatible source identity.
 *
 * Mihon takes the first eight bytes of MD5("lowercaseName/lang/versionId"),
 * interprets them as a big-endian Long, and clears the sign bit. We keep the
 * result as a decimal string because JavaScript numbers cannot safely represent
 * every 63-bit source ID.
 */
import { ExtensionSourceDescriptor } from '../extension/ExtensionContracts';

export function generateMihonSourceId(name: string, lang: string, versionId: number): string {
  const key = `${name.toLowerCase()}/${lang}/${versionId}`;
  const digest = md5(utf8Bytes(key));
  const firstEight = digest.slice(0, 8);
  firstEight[0] = firstEight[0] & 0x7f;
  return unsignedBytesToDecimal(firstEight);
}

export function utf8Bytes(value: string): number[] {
  const result: number[] = [];
  for (let i = 0; i < value.length; i++) {
    let code = value.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < value.length) {
      const low = value.charCodeAt(++i);
      if (low >= 0xdc00 && low <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (low - 0xdc00);
      }
    }
    if (code < 0x80) {
      result.push(code);
    } else if (code < 0x800) {
      result.push(0xc0 | (code >>> 6), 0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      result.push(0xe0 | (code >>> 12), 0x80 | ((code >>> 6) & 0x3f), 0x80 | (code & 0x3f));
    } else {
      result.push(0xf0 | (code >>> 18), 0x80 | ((code >>> 12) & 0x3f), 0x80 | ((code >>> 6) & 0x3f), 0x80 | (code & 0x3f));
    }
  }
  return result;
}

export function mihonMd5Hex(value: string): string {
  return md5(utf8Bytes(value)).map((byte: number): string => byte.toString(16).padStart(2, '0')).join('');
}

function unsignedBytesToDecimal(bytes: number[]): string {
  const digits: number[] = [0];
  for (const byte of bytes) {
    let carry = byte;
    for (let i = 0; i < digits.length; i++) {
      const value = digits[i] * 256 + carry;
      digits[i] = value % 10;
      carry = Math.floor(value / 10);
    }
    while (carry > 0) {
      digits.push(carry % 10);
      carry = Math.floor(carry / 10);
    }
  }
  return digits.reverse().join('');
}

function leftRotate(value: number, amount: number): number {
  return (value << amount) | (value >>> (32 - amount));
}

function md5(input: number[]): number[] {
  const message = input.slice();
  const bitLength = input.length * 8;
  message.push(0x80);
  while ((message.length % 64) !== 56) message.push(0);
  for (let i = 0; i < 8; i++) {
    message.push((bitLength / Math.pow(2, 8 * i)) & 0xff);
  }

  const shifts = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
  ];
  const constants: number[] = [];
  for (let i = 0; i < 64; i++) constants.push(Math.floor(Math.abs(Math.sin(i + 1)) * 0x100000000));

  let a0 = 0x67452301;
  let b0 = 0xefcdab89;
  let c0 = 0x98badcfe;
  let d0 = 0x10325476;

  for (let offset = 0; offset < message.length; offset += 64) {
    const words: number[] = [];
    for (let i = 0; i < 16; i++) {
      const p = offset + i * 4;
      words[i] = (message[p] | (message[p + 1] << 8) | (message[p + 2] << 16) | (message[p + 3] << 24));
    }
    let a = a0;
    let b = b0;
    let c = c0;
    let d = d0;
    for (let i = 0; i < 64; i++) {
      let f: number;
      let g: number;
      if (i < 16) {
        f = (b & c) | (~b & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | (~d & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | ~d);
        g = (7 * i) % 16;
      }
      const next = d;
      const sum = (a + f + constants[i] + words[g]) | 0;
      d = c;
      c = b;
      b = (b + leftRotate(sum, shifts[i])) | 0;
      a = next;
    }
    a0 = (a0 + a) | 0;
    b0 = (b0 + b) | 0;
    c0 = (c0 + c) | 0;
    d0 = (d0 + d) | 0;
  }

  const output: number[] = [];
  for (const word of [a0, b0, c0, d0]) {
    output.push(word & 0xff, (word >>> 8) & 0xff, (word >>> 16) & 0xff, (word >>> 24) & 0xff);
  }
  return output;
}

export function sourceDescriptor(name: string, lang: string, versionId: number, capabilities: string[]): ExtensionSourceDescriptor {
  return {
    sourceId: generateMihonSourceId(name, lang, versionId),
    name,
    lang,
    versionId,
    capabilities
  };
}
