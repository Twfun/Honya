import { ChapterSummary } from '../../core/domain/Models';

export class ChapterListDataSource implements IDataSource {
  private chapters: ChapterSummary[] = [];
  private readonly listeners: Set<DataChangeListener> = new Set();

  totalCount(): number { return this.chapters.length; }
  getData(index: number): ChapterSummary { return this.chapters[index]; }

  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener); }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener); }

  replace(chapters: ChapterSummary[]): void {
    this.chapters = chapters;
    this.listeners.forEach((listener: DataChangeListener) =>
      listener.onDatasetChange([{ type: DataOperationType.RELOAD }]));
  }
}
