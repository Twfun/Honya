import { mihonMd5Hex, utf8Bytes } from '../source/MihonSourceIdentity';

export interface DownloadNamingOptions {
  readonly asciiOnly: boolean;
  readonly chapterHash: boolean;
}

export const DEFAULT_DOWNLOAD_NAMING: DownloadNamingOptions = { asciiOnly: false, chapterHash: false };

export function chapterDownloadFolder(name: string, scanlator: string | undefined, chapterUrl: string,
  options: DownloadNamingOptions): string {
  const chapter = name.trim().length > 0 ? name : 'Chapter';
  const original = scanlator && scanlator.trim().length > 0 ? `${scanlator}_${chapter}` : chapter;
  let folder = '';
  let bytesUsed = 0;
  for (const character of original.replace(/^[. ]+|[. ]+$/g, '')) {
    const bytes = utf8Bytes(character);
    const ascii = options.asciiOnly && bytes.length > 1;
    const safe = ascii ? bytes.map((byte: number): string => byte.toString(16).padStart(2, '0')).join('') :
      character.replace(/[\u0000-\u001f\u007f"*/:<>?\\|#%]/g, '_');
    const length = ascii ? safe.length : bytes.length;
    if (bytesUsed + length > 229) break;
    folder += safe;
    bytesUsed += length;
  }
  folder = folder.replace(/[. ]+$/g, '') || '(invalid)';
  return options.chapterHash ? `${folder}_${mihonMd5Hex(chapterUrl).slice(0, 6)}` : folder;
}
