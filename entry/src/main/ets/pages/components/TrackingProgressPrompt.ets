import { UIContext } from '@kit.ArkUI';
import { mangaUpdatesRuntime } from '../../core/tracking/MangaUpdatesRuntime';
import { askPageDialog } from './PageDialogs';

export function syncMarkedReadFromPage(ui: UIContext, mangaIds: string[], chapterIds: string[]): void {
  if (chapterIds.length === 0) return;
  mangaUpdatesRuntime.syncMarkedRead(mangaIds, chapterIds, async (): Promise<boolean> => {
    const result = await askPageDialog(ui, {
      title: '同步进度记录',
      message: '将本次标记的章节同步到已绑定的进度记录服务？',
      buttons: [
        { text: '取消', color: AppStorage.get<string>('appThemeSubtext') ?? '#49454F' },
        { text: '同步', color: AppStorage.get<string>('appThemePrimary') ?? '#6750A4' }
      ]
    }).catch(() => undefined);
    return result?.index === 1;
  }).catch(() => {
    try { ui.getPromptAction().showToast({ message: '已标记为已读，进度记录同步失败' }); } catch (_) {}
  });
}
