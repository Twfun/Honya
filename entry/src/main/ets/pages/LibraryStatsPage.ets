import { SHEET_RESIZE_MOTION } from './components/PageMotion';
import { sheetCloseIcon } from './components/PageDialogs';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { updatesPreferences } from '../core/data/UpdatesPreferences';
import { MangaSummary } from '../core/domain/Models';
import { MANGA_UPDATES_TRACKER_ID } from '../core/library/LibraryRepository';
import { mangaUpdatesRuntime } from '../core/tracking/MangaUpdatesRuntime';

function formatReadDuration(ms: number): string {
  if (!Number.isFinite(ms) || ms < 1000) return '无';
  const totalSeconds: number = Math.floor(ms / 1000);
  const days: number = Math.floor(totalSeconds / 86400);
  const hours: number = Math.floor((totalSeconds % 86400) / 3600);
  const minutes: number = Math.floor((totalSeconds % 3600) / 60);
  const seconds: number = totalSeconds % 60;
  if (days > 0) return hours > 0 ? `${days}天${hours}小时` : `${days}天`;
  if (hours > 0) return minutes > 0 ? `${hours}小时${minutes}分` : `${hours}小时`;
  if (minutes > 0) return `${minutes}分`;
  return `${seconds}秒`;
}

function isLocalLibraryManga(manga: MangaSummary): boolean {
  return manga.sourceId.length === 0 || manga.sourceId === '0' || manga.id.startsWith('local');
}

@Component
export struct LibraryStatsPage {
  @Link open: boolean;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('mangaUpdatesSessionRevision') @Watch('onMangaUpdatesSessionChange') private mangaUpdatesSessionRevision: number = 0;
  @State private loading: boolean = true;
  @State private failed: boolean = false;
  @State private titles: number = 0;
  @State private readDurationLabel: string = '无';
  @State private finished: number = 0;
  @State private globalUpdateCount: number = 0;
  @State private started: number = 0;
  @State private localCount: number = 0;
  @State private chapters: number = 0;
  @State private read: number = 0;
  @State private downloaded: number = 0;
  @State private trackedTitles: number = 0;
  @State private meanScoreLabel: string = '-';
  @State private trackerCount: number = 0;
  private request: number = 0;

  aboutToAppear(): void { this.load(); }

  aboutToDisappear(): void { this.request++; }

  private onMangaUpdatesSessionChange(): void {
    if (this.open) this.load();
  }

  private async load(): Promise<void> {
    const request = ++this.request;
    this.loading = true;
    this.failed = false;
    try {
      await libraryRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const manga = await repository.listManga();
      const readDurationMs = await updatesPreferences.getTotalReadDurationMs().catch(() => 0);
      const accountId = await mangaUpdatesRuntime.getAccountId().catch((): string => '');
      if (request !== this.request) return;
      let started = 0;
      let finished = 0;
      let localCount = 0;
      let globalUpdateCount = 0;
      let chapters = 0;
      let read = 0;
      let downloaded = 0;
      let trackedTitles = 0;
      let scoreSum = 0;
      let scoreCount = 0;
      for (const title of manga) {
        const rows = await repository.listChapters(title.id);
        if (request !== this.request) return;
        const readCount = rows.filter((row) => row.read).length;
        downloaded += rows.filter((row) => row.downloaded).length;
        if (!title.favorite) continue;
        if (isLocalLibraryManga(title)) localCount++;
        else globalUpdateCount++;
        chapters += rows.length;
        read += readCount;
        if (readCount > 0) started++;
        if (title.backupDetails?.status === 2 && rows.length > 0 && readCount === rows.length) finished++;
        const tracks = (title.backupDetails?.tracking ?? []).filter((track): boolean =>
          track.syncId !== MANGA_UPDATES_TRACKER_ID || (accountId.length > 0 && track.localAccountId === accountId));
        if (tracks.length > 0) {
          trackedTitles++;
          for (const track of tracks) {
            if (typeof track.score === 'number' && Number.isFinite(track.score) && track.score > 0) {
              scoreSum += track.score;
              scoreCount++;
            }
          }
        }
      }
      this.titles = manga.filter((title: MangaSummary): boolean => title.favorite).length;
      this.readDurationLabel = formatReadDuration(readDurationMs);
      this.finished = finished;
      this.globalUpdateCount = globalUpdateCount;
      this.started = started;
      this.localCount = localCount;
      this.chapters = chapters;
      this.read = read;
      this.downloaded = downloaded;
      this.trackedTitles = trackedTitles;
      this.meanScoreLabel = scoreCount > 0 ? (scoreSum / scoreCount).toFixed(1) : '-';
      this.trackerCount = accountId.length > 0 ? 1 : 0;
    } catch (_) {
      if (request === this.request) this.failed = true;
    } finally {
      if (request === this.request) {
        this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.loading = false; });
      }
    }
  }

  @Builder
  private overviewMetric(label: string, value: string, icon?: Resource, symbol?: Resource) {
    Flex({ direction: FlexDirection.Column, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
      Column({ space: 8 }) {
        Text(value).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.themeText)
          .textAlign(TextAlign.Center).wordBreak(WordBreak.BREAK_ALL)
        Text(label).fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
      }.width('100%').padding({ bottom: 8 })
      if (icon) {
        Image(icon).width(24).height(24).fillColor(this.themePrimary)
          .accessibilityLevel('no')
      } else if (symbol) {
        SymbolGlyph(symbol).fontSize(24).fontColor([this.themePrimary]).accessibilityLevel('no')
      }
    }.layoutWeight(1)
  }

  @Builder
  private metric(label: string, value: string) {
    Column({ space: 8 }) {
      Text(value).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.themeText)
        .textAlign(TextAlign.Center).wordBreak(WordBreak.BREAK_ALL)
      Text(label).fontSize(11).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
    }.layoutWeight(1)
  }

  build() {
    Column() {
      Row() {
        Text('统计').fontSize(22).fontColor(this.themeText).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Button({ type: ButtonType.Circle }) {
          sheetCloseIcon(() => this.themeText, () => this.themeCardBg)
        }.width(44).height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('关闭统计')
          .onClick(() => { this.open = false; })
      }.width('100%').height(64).padding({ left: 16, right: 16 })
      if (this.loading) {
        Stack() {
          LoadingProgress().width(32).height(32).accessibilityText('正在读取统计')
        }.width('100%').padding(24).alignContent(Alignment.Center)
      } else if (this.failed) {
        Column({ space: 12 }) {
          Text('无法读取统计').fontSize(16).fontColor(this.themeText).textAlign(TextAlign.Center)
          Button('重试').onClick(() => { this.load(); })
        }.width('100%').justifyContent(FlexAlign.Center).padding(16)
      } else {
        Scroll() {
          Column({ space: 8 }) {
            Text('概览').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%').padding({ left: 16, right: 16 })
            Flex({ alignItems: ItemAlign.Stretch }) {
              this.overviewMetric('在书架中', String(this.titles), $r('app.media.stats_collections_bookmark'))
              this.overviewMetric('阅读时长', this.readDurationLabel, undefined, $r('sys.symbol.clock'))
              this.overviewMetric('读完的作品数', String(this.finished), $r('app.media.stats_local_library'))
            }.width('100%').padding(16).borderRadius(28).backgroundColor(this.themeCardBg).margin({ bottom: 8 })
            Text('作品').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%').padding({ left: 16, right: 16 })
            Row({ space: 8 }) {
              this.metric('在全局更新中', String(this.globalUpdateCount))
              this.metric('阅读过', String(this.started))
              this.metric('本地作品', String(this.localCount))
            }.width('100%').alignItems(VerticalAlign.Top).padding(16).borderRadius(28).backgroundColor(this.themeCardBg).margin({ bottom: 8 })
            Text('章节').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%').padding({ left: 16, right: 16 })
            Row({ space: 8 }) {
              this.metric('总数', String(this.chapters))
              this.metric('已读', String(this.read))
              this.metric('已下载', String(this.downloaded))
            }.width('100%').alignItems(VerticalAlign.Top).padding(16).borderRadius(28).backgroundColor(this.themeCardBg).margin({ bottom: 8 })
            Text('进度记录').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%').padding({ left: 16, right: 16 })
            Row({ space: 8 }) {
              this.metric('已绑定作品', String(this.trackedTitles))
              this.metric('平均评分', this.meanScoreLabel)
              this.metric('已用平台', String(this.trackerCount))
            }.width('100%').alignItems(VerticalAlign.Top).padding(16).borderRadius(28).backgroundColor(this.themeCardBg).margin({ bottom: 8 })
          }.width('100%').padding({ left: 16, right: 16, bottom: 16 + this.bottomInset })
        }.width('100%').flexShrink(1).align(Alignment.Top)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }.width('100%').height(LayoutPolicy.wrapContent)
  }
}
