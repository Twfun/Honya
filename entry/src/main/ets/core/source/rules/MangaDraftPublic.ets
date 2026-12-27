export const DRAFT_ORIGIN = 'https://www.mangadraft.com';
const WORK = /^https:\/\/www\.mangadraft\.com\/(?:manga|comic|webtoon|bd)\/([a-z0-9_-]{1,180})$/i;
const READER = /^\/reader\/([a-z0-9_-]{1,180})\/(c\.)?([1-9]\d{0,11})$/i;
const PAGE = /^https:\/\/www\.mangadraft\.com\/image\/page\/[a-zA-Z0-9_-]{6,96}$/;

interface DraftPage {
  id: number;
  number: number;
  cat: number | null;
  url: string;
  type: string;
  paying: number;
  delayed: boolean;
}

export function draftFirstPage(remoteId: string, chapter: string, address: string): number {
  const slug = WORK.exec(remoteId)?.[1];
  const requested = READER.exec(chapter);
  const resolved = address.startsWith(DRAFT_ORIGIN + '/') ? READER.exec(address.substring(DRAFT_ORIGIN.length)) : null;
  if (!slug || !requested || !resolved || requested[1] !== slug || resolved[1] !== slug || resolved[2] ||
    (!requested[2] && requested[3] !== resolved[3])) throw new Error('MangaDraft 作品或章节地址无效');
  return Number(resolved[3]);
}

export function readDraftPages(json: Object | undefined, chapter: string, first: number): string[] {
  const match = READER.exec(chapter);
  if (!match || !json || Array.isArray(json)) throw new Error('MangaDraft 目录无效');
  const groups = json as Record<string, DraftPage[]>;
  const key = match[2] ? match[3] : Object.keys(groups).find((id: string): boolean =>
    Array.isArray(groups[id]) && groups[id][0]?.id === first);
  const pages = key ? groups[key] : undefined;
  if (!Array.isArray(pages) || !pages.length || pages.length > 2000 || pages[0]?.id !== first) {
    throw new Error('MangaDraft 章节与页码不匹配');
  }
  const seen = new Set<number>();
  return pages.map((page: DraftPage, index: number): string => {
    if (page?.paying !== 0 || page.delayed !== false || page.type !== 'img' || !Number.isSafeInteger(page.id) ||
      seen.has(page.id) || (match[2] && page.cat !== Number(key)) || !Number.isSafeInteger(page.number) || page.number !== pages[0].number + index || !PAGE.test(page.url)) {
      throw new Error('MangaDraft 本章含未公开或不连续的页图');
    }
    seen.add(page.id);
    return page.url + '?size=full';
  });
}
