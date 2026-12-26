import { BookDownloadBatch, DownloadTask } from '../../core/domain/Models';
import { DownloadBatchProgress, downloadBatchProgress } from '../../core/reader/DownloadPolicy';

@Component
export struct BookDownloadProgress {
  @Prop @Watch('refreshProgress') mangaId: string = '';
  @StorageProp('bookDownloadBatches') @Watch('refreshProgress') private batches: BookDownloadBatch[] = [];
  @StorageProp('downloadProgressTasks') @Watch('refreshProgress') private tasks: DownloadTask[] = [];
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @State private progress: DownloadBatchProgress | undefined = undefined;

  aboutToAppear(): void {
    this.refreshProgress();
  }

  private refreshProgress(): void {
    const batch = this.batches.find((item: BookDownloadBatch): boolean => item.mangaId === this.mangaId);
    this.progress = batch ? downloadBatchProgress(this.tasks, batch.chapterIds, batch.downloadedChapterIds) : undefined;
  }

  build() {
    Column() {
      if (this.progress) {
        Row({ space: 10 }) {
          Text(`全书下载 ${this.progress.percent}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.themePrimary)
          Text(`已完成 ${this.progress.completed}/${this.progress.total} 章`).fontSize(12).fontColor(this.themeSubtext)
        }.width('100%').padding({ left: 16, right: 16, bottom: 8 })
      }
    }.width('100%')
  }
}
