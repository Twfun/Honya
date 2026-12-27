const PACKED: RegExp = /}\('((?:[^'\\]|\\.)*)',(\d{1,2}),(\d{1,5}),'([^']*)'\.split\('\|'\)/;
const DIGITS: string = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

export function unpackPublicChapterScript(script: string): string {
  if (script.length > 512 * 1024) throw new Error('章节列表数据过大');
  const match: RegExpExecArray | null = PACKED.exec(script);
  if (!match) return '';
  const radix: number = Number(match[2]);
  const count: number = Number(match[3]);
  const entries: string[] = match[4].split('|');
  if (radix < 2 || radix > DIGITS.length || entries.length !== count) return '';
  let expanded = match[1].length;
  return match[1].replace(/\b\w+\b/g, (token: string): string => {
    let index: number = 0;
    for (const ch of token) {
      const value: number = DIGITS.indexOf(ch);
      if (value < 0 || value >= radix) return token;
      index = index * radix + value;
      if (index >= count) return token;
    }
    const replacement = entries[index] || token;
    expanded += replacement.length - token.length;
    if (expanded > 2 * 1024 * 1024) throw new Error('章节图片列表超过上限');
    return replacement;
  }).replace(/\\'/g, '"');
}
