import { backDispatcher } from '../core/navigation/BackDispatcher';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { DecodeDiagnostics, MihonBackup } from '../core/backup/BackupCodec';
import { backupDisplayName, backupFileReaderRuntime, BackupFileResult } from '../core/backup/BackupFileReader';
import { BackupPreview, BackupRestoreRuntime, RestoreOptions, RestoreReport } from '../core/backup/BackupRestoreRuntime';
import { RestoreSession } from '../core/domain/Models';
import { LibraryRepository } from '../core/library/LibraryRepository';

type BackupStage = 'idle' | 'picking' | 'preview' | 'restoring' | 'discarding' | 'done' | 'error';

/** Finished import journals older than this are dropped when the page opens. */
const RESTORE_SESSION_RETENTION_MS: number = 30 * 24 * 60 * 60 * 1000;

@Component
export struct BackupRestorePage {
  @Link open: boolean;
  @Prop pickOnOpen: boolean = false;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @State private stage: BackupStage = 'idle';
  private readonly previewScroller: Scroller = new Scroller();
  @State private filePreviewFailed: boolean = false;
  @State private message: string = '选择 Mihon 生成的 .tachibk 备份文件，先预览再确认导入。';
  @State private backup: MihonBackup | undefined = undefined;
  @State private diagnostics: DecodeDiagnostics | undefined = undefined;
  @State private preview: BackupPreview | undefined = undefined;
  @State private report: RestoreReport | undefined = undefined;
  @State private filePath: string = '';
  @State private sessionId: string = '';
  @State private fileName: string = '';
  @State private stagedPath: string = '';
  @State private resumable: RestoreSession | undefined = undefined;
  @State private progressDone: number = 0;
  @State private progressTotal: number = 0;
  @State private automaticBackupAvailable: boolean = false;
  private previewRequest: number = 0;

  aboutToAppear(): void {
    backDispatcher.register('backup', (): boolean => {
      if (this.canClosePreview()) {
        this.previewRequest++;
        this.open = false;
      }
      return true;
    });
    this.pruneSessions();
    this.loadLatestResume().then(() => {
      if (this.open && this.stage === 'idle' && !this.resumable && this.pickOnOpen) this.selectBackup(false, true);
    });
    backupFileReaderRuntime.hasAutomaticBackup().then((available: boolean) => {
      if (this.open) this.automaticBackupAvailable = available;
    });
  }

  aboutToDisappear(): void {
    this.previewRequest++;
    backDispatcher.remove('backup');
    if (this.stage !== 'restoring') backupFileReaderRuntime.discardPreview(this.stagedPath);
  }

  private canClosePreview(): boolean {
    return this.stage !== 'restoring' && this.stage !== 'discarding' &&
      (this.stage !== 'picking' || this.filePath.length > 0);
  }

  private canStartAction(): boolean {
    return this.stage !== 'picking' && this.stage !== 'restoring' && this.stage !== 'discarding';
  }

  /**
   * Drop finished import journals past their retention window, then unlink the
   * staged copy of each backup file. Deliberately fire-and-forget: housekeeping
   * must never block opening this page or surface an error on it.
   *
   * `stagedPath` exists only on the session row, so it is captured through
   * `onPruned` while the row is still readable; the unlinks then run after the
   * prune resolves.
   */
  private pruneSessions(): void {
    this.runPrune().catch((error: Error) => {
      console.error(`Restore journal cleanup failed: ${error instanceof Error ? error.message : String(error)}`);
    });
  }

  private async runPrune(): Promise<void> {
    await libraryRuntime.waitUntilReady();
    const keep: string[] = this.sessionId.length > 0 ? [this.sessionId] : [];
    const stagedPaths: string[] = [];
    const repository: LibraryRepository = libraryRuntime.getRepository();
    const pruned: string[] = await repository.pruneRestoreSessions(keep, RESTORE_SESSION_RETENTION_MS,
      (session: RestoreSession): void => {
        if (session.stagedPath.length > 0) stagedPaths.push(session.stagedPath);
      });
    if (pruned.length === 0) return;
    for (const path of stagedPaths) {
      await backupFileReaderRuntime.discardStaged(path);
    }
  }

  private loadLatestResume(): Promise<void> {
    return libraryRuntime.waitUntilReady().then(() => libraryRuntime.getRepository().getLatestRunningRestoreSession())
      .then((session: RestoreSession | undefined) => {
        if (this.open && (this.stage === 'idle' || this.stage === 'error')) this.resumable = session;
      }).catch((error: Error) => console.error(`Read restore journal failed: ${error.message}`));
  }

  private async selectBackup(useStaged: boolean = false, closeOnCancel: boolean = false,
    automatic: boolean = false): Promise<void> {
    if (!this.canStartAction()) return;
    const resume = this.resumable;
    if (useStaged && !resume) return;
    const request = ++this.previewRequest;
    const previousPath = this.stagedPath;
    this.stagedPath = '';
    this.previewScroller.scrollEdge(Edge.Top);
    this.stage = 'picking';
    this.filePreviewFailed = false;
    this.message = useStaged ? '正在读取暂存备份…' : automatic ? '正在读取自动备份…' : '请选择备份文件。';
    this.fileName = useStaged && resume ? resume.fileName : '';
    this.filePath = useStaged && resume ? resume.stagedPath : '';
    this.backup = undefined;
    this.preview = undefined;
    this.report = undefined;
    const onPicked = (uri: string, fileName: string): void => {
      if (request !== this.previewRequest) return;
      this.filePath = uri;
      this.fileName = fileName;
      this.message = '正在读取备份文件…';
    };
    let file: BackupFileResult | undefined;
    try {
      await backupFileReaderRuntime.discardPreview(previousPath);
      if (request !== this.previewRequest) return;
      file = useStaged && resume
        ? await backupFileReaderRuntime.decodeStaged(resume.stagedPath, resume.id, resume.fileName)
        : automatic ? await backupFileReaderRuntime.decodeAutomatic(onPicked) : await backupFileReaderRuntime.pickAndDecode(onPicked);
      if (request !== this.previewRequest) return;
      if (!file) {
        this.stage = 'idle';
        this.message = '已取消文件选择。';
        if (closeOnCancel) this.open = false;
        return;
      }
      this.filePath = file.uri;
      this.fileName = file.fileName;
      this.message = '正在生成备份预览…';
      await libraryRuntime.waitUntilReady();
      await sourceRuntime.waitUntilReady();
      if (request !== this.previewRequest) return;
      const runtime = new BackupRestoreRuntime(libraryRuntime.getRepository(), sourceRuntime.getCatalog());
      const session = await runtime.findResumableSession(file.sessionId);
      const preview = await runtime.buildPreview(file.result.backup, file.result.diagnostics);
      if (request !== this.previewRequest) return;
      this.sessionId = file.sessionId;
      this.stagedPath = file.stagedPath;
      this.backup = file.result.backup;
      this.diagnostics = file.result.diagnostics;
      this.resumable = session;
      this.preview = preview;
      this.stage = 'preview';
      this.message = session
        ? `检测到未完成的导入（已完成 ${session.doneManga}/${session.totalManga} 部），确认后从断点继续。`
        : this.hasRestorableContent() ? '预览已生成，请核对后再确认导入。' : '此备份未包含可还原的作品或分类。请选择另一份备份。';
    } catch (error) {
      if (request !== this.previewRequest) return;
      this.stage = 'error';
      this.filePreviewFailed = !useStaged && this.filePath.length > 0;
      this.message = useStaged ? '无法读取暂存备份，请重新选择原备份文件以继续。'
        : `无法读取备份文件：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      if (file && this.stagedPath !== file.stagedPath) await backupFileReaderRuntime.discardPreview(file.stagedPath);
    }
  }

  private hasRestorableContent(): boolean {
    return !!this.preview && (this.preview.mangaCount > 0 || this.preview.categoryCount > 0);
  }

  private async confirmRestore(): Promise<void> {
    if (this.stage !== 'preview') return;
    if (!this.backup || !this.hasRestorableContent()) {
      this.stage = 'error';
      this.message = '没有可导入的备份内容';
      return;
    }
    if (!libraryRuntime.getDatabase()) {
      this.stage = 'error';
      this.message = '书架数据库暂不可用，请重启 Honya 后重试。';
      return;
    }
    const repository = libraryRuntime.getRepository();
    const runtime = new BackupRestoreRuntime(repository, sourceRuntime.getCatalog());
    const backup: MihonBackup = this.backup;
    this.stage = 'restoring';
    this.progressDone = 0;
    this.progressTotal = backup.manga.length;
    this.message = '正在合并写入书架…';
    const sessionId = this.sessionId;
    let previousPath: string = '';
    let stagedPath: string = '';
    try {
      previousPath = (await repository.getRestoreSession(sessionId))?.stagedPath ?? '';
      stagedPath = await backupFileReaderRuntime.retainForRestore(this.stagedPath, sessionId);
      this.stagedPath = stagedPath;
      const options: RestoreOptions = {
        sessionId: sessionId,
        fileName: this.fileName,
        stagedPath: stagedPath,
        batchSize: 20,
        onProgress: (done: number, total: number) => {
          this.progressDone = done;
          this.progressTotal = total;
        }
      };
      const r = await runtime.restore(backup, options);
      this.report = r;
      this.resumable = await runtime.findResumableSession(sessionId);
      const parts: string[] = [];
      parts.push(`新增漫画 ${r.mangaAdded}、合并漫画 ${r.mangaMerged}`);
      parts.push(`新增章节 ${r.chaptersAdded}、已读合并 ${r.chaptersMergedRead}`);
      parts.push(`恢复进度 ${r.progressRestored}、保留本机较新进度 ${r.progressConflicts}`);
      parts.push(`新增分类 ${r.categoriesAdded}、合并分类 ${r.categoriesMerged}、归类漫画 ${r.mangaCategorized}`);
      parts.push(`排序元数据 ${r.sortMetaPopulated}`);
      if (this.resumable) parts.push(`失败 ${this.resumable.failedManga} 部，可从断点继续`);
      else if (r.errors.length > 0) parts.push(`有 ${r.errors.length} 条提示，详见导入结果`);
      this.message = parts.join('；');
      if (!this.resumable) {
        try {
          await runtime.abandonSession(sessionId);
        } catch (_) {
          this.message += '。暂存备份清理失败。';
        }
      }
      this.stage = 'done';
      this.previewScroller.scrollEdge(Edge.Top);
    } catch (error) {
      this.resumable = undefined;
      try {
        this.resumable = await runtime.findResumableSession(sessionId);
      } catch (lookupError) {
        console.error(`Read restore journal failed: ${String(lookupError)}`);
      }
      this.stage = 'error';
      this.message = `导入中断：${error instanceof Error ? error.message : String(error)}。`;
      this.previewScroller.scrollEdge(Edge.Top);
    } finally {
      if (stagedPath.length > 0) {
        try {
          const retainedPath = (await repository.getRestoreSession(sessionId))?.stagedPath;
          if (previousPath && previousPath !== stagedPath && previousPath !== retainedPath) {
            await backupFileReaderRuntime.discardStaged(previousPath);
          }
          if (stagedPath !== retainedPath) await backupFileReaderRuntime.discardStaged(stagedPath);
        } catch (error) {
          console.error(`Restore file cleanup deferred: ${String(error)}`);
        }
      }
    }
  }

  private discardResume(): void {
    if (!this.resumable || !this.canStartAction()) return;
    const id: string = this.resumable.id;
    const staged: string = this.resumable.stagedPath;
    this.stage = 'discarding';
    this.filePreviewFailed = false;
    this.message = '正在清理备份断点…';
    libraryRuntime.getRepository().clearRestoreSession(id).then(() => {
      return backupFileReaderRuntime.discardStaged(staged);
    }).then(() => {
      this.resumable = undefined;
      this.stage = 'idle';
      this.backup = undefined;
      this.preview = undefined;
      this.loadLatestResume();
      this.message = '已放弃本次导入的断点，可重新选择文件。';
    }).catch((error: Error) => {
      this.stage = 'error';
      this.message = `无法清理暂存备份：${error instanceof Error ? error.message : String(error)}`;
    });
  }

  private missingSourceLabels(ids: string[]): string[] {
    const names = new Map<string, string>();
    for (const source of this.backup?.sources ?? []) {
      const name = source.name.trim();
      if (name) names.set(source.sourceId, name);
    }
    return ids.map((id: string) => {
      const name = names.get(id);
      return name ? `${name}（${id}）` : id;
    });
  }

  @Builder
  private countRow(label: string, value: number): void {
    Row({ space: 12 }) {
      Text(label).fontSize(15).layoutWeight(1).wordBreak(WordBreak.BREAK_WORD)
      Text(`${value}`).fontSize(15).fontColor(this.themePrimary).textAlign(TextAlign.End)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .accessibilityGroup(true)
    .accessibilityText(`${label}，${value}`)
    .padding({ top: 8, bottom: 8 })
  }

  @Builder
  private warningList(warnings: string[]): void {
    Column() {
      ForEach(warnings, (item: string) => {
        Row() {
          Text('–').fontSize(14).fontColor(this.themeSubtext).margin({ right: 8 }).accessibilityLevel('no')
          Text(item).fontSize(14).fontColor(this.themeSubtext).layoutWeight(1).wordBreak(WordBreak.BREAK_WORD)
            .copyOption(CopyOptions.LocalDevice)
        }
        .width('100%').alignItems(VerticalAlign.Top)
        .padding({ top: 4, bottom: 4 })
      }, (item: string, index: number) => `${index}:${item}`)
    }
    .width('100%')
  }

  build() {
    Column() {
      Row() {
        Button() {
          SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(24).fontColor([this.themeText]).accessibilityLevel('no')
        }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('返回')
          .enabled(this.canClosePreview())
          .onClick(() => { backDispatcher.dispatch(['backup']); })
        Text('还原备份').fontSize(22).fontWeight(FontWeight.Medium)
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%').height(64).padding({ left: 4, right: 16 })
      Divider()

      Scroll(this.previewScroller) {
        Column() {
          Text(this.stage === 'error' ? '还原备份遇到问题' : this.stage === 'done' ?
            (this.resumable ? '部分导入完成，可从断点继续' :
              (this.report?.errors.length ?? 0) > 0 ? '导入完成，有提示' : '导入完成') :
            this.stage === 'preview' && !this.hasRestorableContent() ? '没有可还原的内容' : '导入说明')
            .fontSize(14)
            .fontColor(this.themeSubtext)
            .margin({ bottom: 8 })
          Column() {
            if (this.stage === 'discarding' || (this.stage === 'picking' && this.filePath.length > 0)) {
              LoadingProgress().width(28).height(28).margin({ top: 12 }).accessibilityLevel('no')
            }
            if (this.stage === 'error' && this.filePreviewFailed) {
              Column({ space: 8 }) {
                Text('无法读取备份文件：').fontSize(14).fontWeight(FontWeight.Bold).width('100%')
                Text(backupDisplayName(this.fileName) || this.filePath).fontSize(14).width('100%').wordBreak(WordBreak.BREAK_ALL)
                  .copyOption(CopyOptions.LocalDevice)
                Text('完整错误信息：').fontSize(14).fontWeight(FontWeight.Bold).width('100%')
                Text(this.message.replace('无法读取备份文件：', '')).fontSize(14).width('100%')
                  .wordBreak(WordBreak.BREAK_WORD).copyOption(CopyOptions.LocalDevice)
              }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
            } else {
              Text(this.message)
                .copyOption(this.stage === 'error' ? CopyOptions.LocalDevice : CopyOptions.None)
                .fontSize(14)
                .fontColor(this.stage === 'error' ? this.themeError : this.themeText)
                .width('100%').wordBreak(WordBreak.BREAK_ALL)
                .padding(16)
              if (this.filePath.length > 0) {
                Text(backupDisplayName(this.fileName) || this.filePath).fontSize(12).fontColor(this.themeSubtext)
                  .width('100%').wordBreak(WordBreak.BREAK_ALL).padding({ left: 16, right: 16, bottom: 12 })
                  .copyOption(this.stage === 'error' ? CopyOptions.LocalDevice : CopyOptions.None)
              }
            }
          }
          .width('100%')
          .backgroundColor(this.themeCardBg)
          .borderRadius(28)

          if (this.resumable && this.canStartAction()) {
            Text('断点续传').fontSize(14).fontColor(this.themeSubtext).margin({ top: 22, bottom: 8 })
            Column() {
              Text(`上次导入未完成：已完成 ${this.resumable.doneManga}/${this.resumable.totalManga} 部，失败 ${this.resumable.failedManga} 部。`)
                .fontSize(14)
                .padding({ top: 12, left: 16, right: 16 })
              Text(`暂存文件：${backupDisplayName(this.resumable.fileName)}`)
                .width('100%').wordBreak(WordBreak.BREAK_ALL)
                .fontSize(12)
                .fontColor(this.themeSubtext)
                .padding({ top: 4, left: 16, right: 16, bottom: 8 })
              Text('已提交的漫画不会重复写入；确认后继续处理剩余条目。')
                .fontSize(13)
                .fontColor(this.themeSubtext)
                .padding({ left: 16, right: 16, bottom: 12 })
              if (this.stage !== 'preview' && this.resumable.stagedPath.length > 0) {
                Button('读取暂存备份')
                  .width('100%')
                  .margin({ bottom: 8 })
                  .onClick(() => this.selectBackup(true))
              }
              Button('放弃断点并清理暂存文件', { type: ButtonType.Capsule })
                .backgroundColor(this.themeBg)
                .fontColor(this.themeError)
                .width('100%')
                .margin({ bottom: 12 })
                .onClick(() => this.discardResume())
            }
            .width('100%')
            .backgroundColor(this.themeCardBg)
            .borderRadius(28)
          }

          if (this.preview && this.stage !== 'done') {
            Text('导入预览').fontSize(14).fontColor(this.themeSubtext).margin({ top: 22, bottom: 8 })
            Column() {
              this.countRow('漫画', this.preview.mangaCount)
              this.countRow('章节', this.preview.chapterCount)
              this.countRow('阅读历史', this.preview.historyCount)
              this.countRow('分类', this.preview.categoryCount)
              this.countRow('来源', this.preview.sourceCount)
              this.countRow('重复漫画', this.preview.duplicateMangaIds.length)
              this.countRow('备份中的进度记录', this.preview.trackingCount)
              this.countRow('未执行的扩展仓库', this.preview.extensionStoreCount)
              Divider().margin({ top: 8, bottom: 8 })
              Text(this.preview.diagnosticsLine).fontSize(13).fontColor(this.themeSubtext)
                .width('100%').wordBreak(WordBreak.BREAK_WORD).copyOption(CopyOptions.LocalDevice)
              if (this.preview.warnings.length > 0) {
                Divider().margin({ top: 8, bottom: 8 })
                this.warningList(this.preview.warnings)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 14 })
            .backgroundColor(this.themeCardBg)
            .borderRadius(28)
          }

          if (this.preview && this.stage !== 'done' && this.preview.missingSourceIds.length > 0) {
            Column({ space: 8 }) {
              Text('这些图源的作品会作为离线条目还原。要重新从来源获取内容，请先添加对应图源。')
                .fontSize(14).width('100%')
              Text('图源缺失：').fontSize(14).fontWeight(FontWeight.Bold)
              this.warningList(this.missingSourceLabels(this.preview.missingSourceIds))
            }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
              .margin({ top: 12 }).backgroundColor(this.themeCardBg).borderRadius(28)
          }

          if (this.report) {
            Text('导入结果').fontSize(14).fontColor(this.themeSubtext).margin({ top: 22, bottom: 8 })
            Column() {
              this.countRow('新增漫画', this.report.mangaAdded)
              this.countRow('合并漫画', this.report.mangaMerged)
              this.countRow('新增章节', this.report.chaptersAdded)
              this.countRow('已读状态合并', this.report.chaptersMergedRead)
              this.countRow('恢复阅读进度', this.report.progressRestored)
              this.countRow('保留本机较新进度', this.report.progressConflicts)
              this.countRow('新增分类', this.report.categoriesAdded)
              this.countRow('合并分类', this.report.categoriesMerged)
              this.countRow('归类漫画', this.report.mangaCategorized)
              this.countRow('排序元数据', this.report.sortMetaPopulated)
              if (this.report.errors.length > 0) {
                Divider().margin({ top: 8, bottom: 8 })
                this.warningList(this.report.errors)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 14 })
            .backgroundColor(this.themeCardBg)
            .borderRadius(28)
          }

          if (this.stage === 'preview' && this.hasRestorableContent()) {
            Text(this.preview?.mangaCount === 0 ? '分类按名称合并，同名分类只保留一份。' :
              '默认合并：收藏与已读取并集、历史取较新值；不自动安装扩展，不导入登录令牌。每批 20 部在一个事务内写入，中断后可续传。')
              .fontSize(13)
              .fontColor(this.themeSubtext)
              .margin({ top: 12 })
          }
        }
        .width('100%')
        .padding(16)
      }
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      Divider()
      Column({ space: 8 }) {
        if (this.stage === 'restoring' && this.progressTotal > 0) {
          Progress({ value: this.progressDone, total: this.progressTotal, type: ProgressType.Linear })
            .width('100%')
            .accessibilityText(`已处理 ${this.progressDone} / ${this.progressTotal} 部漫画`)
          Text(`${this.progressDone} / ${this.progressTotal} 部漫画`).fontSize(12).fontColor(this.themeSubtext)
            .accessibilityLevel('no')
        }
        if ((this.stage === 'preview' && this.hasRestorableContent()) || this.stage === 'restoring') {
          Button(this.stage === 'restoring' ? '正在还原…' : this.resumable ? '从断点继续导入' : '还原', { type: ButtonType.Capsule })
            .width('100%').constraintSize({ minHeight: 48 })
            .fontSize(14).fontWeight(FontWeight.Medium).backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
            .enabled(this.stage === 'preview')
            .onClick(() => this.confirmRestore())
        } else {
          if (this.automaticBackupAvailable) {
            Button('查看最近一次自动备份', { type: ButtonType.Capsule })
              .width('100%').constraintSize({ minHeight: 48 })
              .fontSize(14).backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
              .enabled(this.canStartAction()).onClick(() => this.selectBackup(false, false, true))
          }
          Button((this.stage === 'error' || this.stage === 'preview') ? '重新选择备份文件' :
            this.stage === 'done' ? '再导入一份备份' : '选择备份文件', { type: ButtonType.Capsule })
            .width('100%').constraintSize({ minHeight: 48 })
            .fontSize(14).fontWeight(FontWeight.Medium).backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
            .enabled(this.canStartAction()).onClick(() => this.selectBackup())
        }
      }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 + this.bottomInset })
    }
    .width('100%')
    .height(LayoutPolicy.matchParent)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.themeBg)
  }
}
