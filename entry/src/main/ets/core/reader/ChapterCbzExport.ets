import picker from '@ohos.file.picker';
import { Context } from '@kit.AbilityKit';
import { ChapterSummary, PageDescriptor } from '../domain/Models';
import { LibraryRepository, localComicPagePath, managedDownloadUri } from '../library/LibraryRepository';
import { safeFileWrite } from '../platform/PlatformIo';
import { writeChapterCbz } from './DownloadedCbz';

export async function exportChapterCbz(context: Context, repository: LibraryRepository,
  title: string, chapter: ChapterSummary): Promise<boolean> {
  const pages = (await repository.listPages(chapter.id)).sort((a: PageDescriptor, b: PageDescriptor): number => a.index - b.index);
  if (pages.length !== chapter.pageCount) throw new Error('本章离线图片不完整');
  const localDir = `${context.filesDir}/mihon-local-comics`;
  const downloadDir = `${context.filesDir}/mihon-downloads/`;
  const archive = await writeChapterCbz(pages, (page: PageDescriptor) =>
    managedDownloadUri(page, downloadDir)?.substring(7) ??
    localComicPagePath(page.localUri ?? '', localDir, chapter.mangaId, page.index));
  const fileName = `${title}-${chapter.name}`.replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').substring(0, 80) + '.cbz';
  const viewPicker = new picker.DocumentViewPicker(context);
  const options: picker.DocumentSaveOptions = { newFileNames: [fileName], fileSuffixChoices: ['漫画压缩包|.cbz'] };
  const uris = await viewPicker.save(options);
  if (uris.length === 0) return false;
  await safeFileWrite(uris[0], archive);
  return true;
}
