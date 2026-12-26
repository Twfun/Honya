import { SourceChapter } from '../SourceAdapterContracts';

export const TADDY_ORIGIN = 'https://taddy.org';
const UUID: string = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
interface StoryImage { base_url?: string; story?: string; }
interface Story { identifier?: string; storyImage?: StoryImage; }
interface Issue {
  identifier?: string;
  name?: string;
  datePublished?: string;
  stories?: Story[];
  scopesForExclusiveContent?: string[];
}
interface Comic { identifier?: string; url?: string; issues?: Issue[]; }
export function taddyFeedId(address: string): string {
  return new RegExp('^https://taddy\\.org/feeds/sss/comicseries/(' + UUID + ')$').exec(address)?.[1] ?? '';
}
function comicOf(body: string, address: string): Comic {
  const id = taddyFeedId(address);
  if (!id) throw new Error('Taddy 官方公开图书地址无效');
  const comic: Comic = JSON.parse(body) as Comic;
  if (comic?.identifier !== id || comic.url !== address || !Array.isArray(comic.issues) || comic.issues.length > 2000) {
    throw new Error('Taddy 官方公开图书数据无效或超过章节上限');
  }
  const seen: Set<string> = new Set<string>();
  const uuid: RegExp = new RegExp('^' + UUID + '$');
  for (const issue of comic.issues) {
    if (typeof issue?.identifier !== 'string' || !uuid.test(issue.identifier) || seen.has(issue.identifier) ||
      typeof issue.name !== 'string' || !issue.name.trim()) throw new Error('Taddy 公开章节标识无效或重复');
    seen.add(issue.identifier);
  }
  return comic;
}
export function readTaddyChapters(body: string, address: string): SourceChapter[] {
  const comic: Comic = comicOf(body, address);
  const issues: Issue[] = (comic.issues as Issue[]).slice().sort((a: Issue, b: Issue): number =>
    Date.parse(a.datePublished ?? '') - Date.parse(b.datePublished ?? ''));
  return issues.map((issue: Issue, index: number): SourceChapter => {
    const date = Date.parse(issue.datePublished ?? '');
    const name = (issue.name as string) + (isExclusive(issue) ? '（需授权）' : '');
    return { remoteId: `${address}#${issue.identifier}`, name, chapterNumber: index + 1,
      dateUploaded: Number.isFinite(date) ? date : undefined };
  }).reverse();
}
function isExclusive(issue: Issue): boolean {
  const scopes = issue.scopesForExclusiveContent;
  return scopes !== undefined && (!Array.isArray(scopes) || scopes.length > 0);
}

export function readTaddyPages(body: string, address: string, chapterAddress: string, responseAddress: string): string[] {
  const id = taddyFeedId(address);
  if (!id) throw new Error('Taddy 官方公开图书地址无效');
  const hash: number = chapterAddress.indexOf('#');
  if (hash < 0 || chapterAddress.substring(0, hash) !== address || responseAddress.split('#')[0] !== address) {
    throw new Error('Taddy 章节不属于公开图书');
  }
  const issueId: string = chapterAddress.substring(hash + 1);
  const comic: Comic = comicOf(body, address);
  const issue: Issue | undefined = comic.issues?.find((item: Issue): boolean => item.identifier === issueId);
  if (!issue || isExclusive(issue)) throw new Error('Taddy 此章节未开放游客阅读');
  const stories = issue.stories;
  if (!Array.isArray(stories) || stories.length === 0 || stories.length > 1000) throw new Error('Taddy 公开章节页图为空或超过 1000 页');
  const uuid: RegExp = new RegExp('^' + UUID + '$');
  const base: RegExp = new RegExp('^https://ay1\\.taddy\\.org/' + id + '/' + issueId + '/' + UUID + '/$');
  const seen: Set<string> = new Set<string>();
  return stories.map((story: Story): string => {
    if (typeof story?.identifier !== 'string' || !uuid.test(story.identifier) || seen.has(story.identifier) ||
      !base.test(story.storyImage?.base_url ?? '') ||
      !/^[A-Za-z0-9_-]+\.(?:webp|jpe?g|png|gif)$/.test(story.storyImage?.story ?? '')) {
      throw new Error('Taddy 官方图片来源或标识无效');
    }
    seen.add(story.identifier);
    return (story.storyImage?.base_url ?? '') + (story.storyImage?.story ?? '');
  });
}
