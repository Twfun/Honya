export const MIYOMI_DIRECTORY_URL: string = 'https://miyomi.app/api/extensions';

export interface MiyomiEntry {
  slug: string;
  name: string;
  types: string[];
  hosts: string[];
  manga: boolean;
  keiyoushi: boolean;
  repoUrl: string;
  sourceUrl: string;
  indexUrl: string;
}

interface MiyomiResponse {
  success?: boolean;
  data?: MiyomiRecord[];
}

interface MiyomiRecord {
  slug?: string;
  name?: string;
  status?: string;
  category?: string;
  types?: string[];
  compatibleWith?: string[];
  repoUrl?: string;
  sourceUrl?: string;
  manualUrl?: string;
}

export function decodeMiyomiDirectory(text: string): MiyomiEntry[] {
  const response = JSON.parse(text) as MiyomiResponse | null;
  if (response?.success !== true || !Array.isArray(response.data)) throw new Error('Miyomi 返回的目录格式无效');
  const entries: MiyomiEntry[] = [];
  const seen: Set<string> = new Set<string>();
  for (const item of response.data) {
    if (!item || item.status !== 'approved' || typeof item.slug !== 'string' ||
      !/^[a-z0-9-]+$/.test(item.slug) || typeof item.name !== 'string' || item.name.trim().length === 0) continue;
    const repoUrl = httpsLink(item.repoUrl);
    const indexUrl = httpsLink(item.manualUrl);
    const keiyoushi = repoUrl.replace(/\/$/, '').toLowerCase() === 'https://github.com/keiyoushi/extensions' ||
      indexUrl === 'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb';
    const key = keiyoushi ? 'upstream:keiyoushi' : item.slug;
    if (seen.has(key)) continue;
    seen.add(key);
    const types = labels(item.types);
    if (types.length === 0 && typeof item.category === 'string' && item.category.trim().length > 0) {
      types.push(item.category.trim());
    }
    entries.push({
      slug: item.slug, name: item.name.trim(), types, hosts: labels(item.compatibleWith),
      manga: types.some((type: string): boolean => type.toLowerCase() === 'manga') || item.category === 'Manga',
      keiyoushi, repoUrl, sourceUrl: httpsLink(item.sourceUrl), indexUrl
    });
  }
  return entries;
}

function labels(values: string[] | undefined): string[] {
  if (!Array.isArray(values)) return [];
  return values.filter((value: string): boolean => typeof value === 'string' && value.trim().length > 0)
    .map((value: string): string => value.trim());
}

function httpsLink(value: string | undefined): string {
  return typeof value === 'string' && /^https:\/\/[^\s]+$/.test(value) ? value : '';
}
