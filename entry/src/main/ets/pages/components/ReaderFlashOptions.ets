import { LengthMetrics } from '@kit.ArkUI';
import { DEFAULT_READER_FLASH, ReaderFlashMode, ReaderFlashSettings, readReaderFlashSettings,
  saveReaderFlashSettings } from '../../core/reader/ReaderDisplayPreferences';

const MODES: ReaderFlashMode[] = ['BLACK', 'WHITE', 'WHITE_BLACK'];
const LABELS: string[] = ['黑', '白', '黑白'];

@Component
export struct ReaderFlashOptions {
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeHighlight') private themeHighlight: string = '#E8DEF8';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#ECE9EF';
  @Prop highlightedSetting: string = '';
  @Prop highlightColor: ResourceColor = Color.Transparent;
  inSettings: boolean = false;
  onOpenOptions: (title: string, options: SelectOption[], selected: number, onSelect: (index: number) => void) => void =
    () => {};
  onSettingsChange: (settings: ReaderFlashSettings) => void = () => {};
  onSettingArea: (title: string, area: Area, offset: number) => void = () => {};
  private optionAreas: Map<string, Area> = new Map<string, Area>();
  private sectionOffset: number = -1;

  private reportSettingArea(title: string, area: Area): void {
    if (!this.inSettings) return;
    this.optionAreas.set(title, area);
    if (this.sectionOffset >= 0) this.onSettingArea(title, area, this.sectionOffset);
  }

  @State private settings: ReaderFlashSettings = DEFAULT_READER_FLASH;
  @State private durationPreview: number = 0;
  @State private intervalPreview: number = 0;
  @State private ready: boolean = false;
  @State private busy: boolean = false;
  @State private message: string = '';

  aboutToAppear(): void {
    this.loadSettings();
  }

  private async loadSettings(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.busy) return;
    this.busy = true;
    this.message = '';
    try {
      this.settings = await readReaderFlashSettings(context);
      this.ready = true;
      this.onSettingsChange(this.settings);
    } catch (_) {
      this.message = '无法读取闪烁设置';
    } finally {
      this.busy = false;
    }
  }

  private async update(enabled: boolean, duration: number, interval: number, mode: ReaderFlashMode): Promise<void> {
    const context = this.getUIContext().getHostContext();
    const current = this.settings;
    if (!context || !this.ready || this.busy || (current.enabled === enabled && current.duration === duration &&
      current.interval === interval && current.mode === mode)) return;
    const next: ReaderFlashSettings = { enabled, duration, interval, mode };
    this.busy = true;
    this.message = '';
    try {
      await saveReaderFlashSettings(context, current, next);
      if (!next.enabled && !this.inSettings) {
        this.optionAreas.delete('闪烁时间');
        this.optionAreas.delete('闪烁时间间隔');
        this.optionAreas.delete('闪烁于');
      }
      this.settings = next;
      this.onSettingsChange(next);
    } catch (_) {
      this.message = '无法保存闪烁设置';
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 8 }) {
      if (this.inSettings) {
        Text('E-Ink').fontSize(14).fontColor(this.themePrimary).width('100%')
          .backgroundColor(this.highlightedSetting === '阅读器E-Ink分组' ? this.highlightColor : Color.Transparent)
          .onAreaChange((_: Area, area: Area) => this.reportSettingArea('阅读器E-Ink分组', area))
        Divider().color(this.themeDivider)
      }
      Row() {
        Column({ space: 4 }) {
          Text('翻页时闪烁').fontSize(15).fontColor(this.themeText)
          if (this.inSettings) {
            Text('减轻墨水屏上的残影').fontSize(13).fontColor(this.themeSubtext)
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          .enabled(this.ready && !this.busy)
          .onClick(() => {
            this.update(!this.settings.enabled, this.settings.duration, this.settings.interval, this.settings.mode);
          })
        Toggle({ type: ToggleType.Switch, isOn: this.settings.enabled })
          .selectedColor(this.themePrimary)
          .accessibilityText('翻页时闪烁').enabled(this.ready && !this.busy)
          .onChange((enabled: boolean) => {
            this.update(enabled, this.settings.duration, this.settings.interval, this.settings.mode);
          })
      }.width('100%')
          .backgroundColor(this.highlightedSetting === '翻页时闪烁' ? this.highlightColor : Color.Transparent)
          .onAreaChange((_: Area, area: Area) => this.reportSettingArea('翻页时闪烁', area))
      if (this.inSettings || this.settings.enabled) {
        Divider().color(this.themeDivider)
        Column({ space: this.inSettings ? 2 : 8 }) {
          Row() {
            Text('闪烁时间').fontSize(15).fontColor(this.themeText).layoutWeight(1)
            Text(`${this.durationPreview || this.settings.duration} 毫秒`).fontSize(14).fontColor(this.themeText)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(12).backgroundColor(this.themeCardBg)
          }.width('100%')
          Slider({ min: 100, max: 1500, step: 100, value: this.durationPreview || this.settings.duration }).width('100%')
            .accessibilityText('闪烁时间').enabled(this.ready && !this.busy && this.settings.enabled).showTips(!this.inSettings)
            .onChange((value: number, change: SliderChangeMode) => {
              if (this.busy) return;
              if (change === SliderChangeMode.Moving) this.durationPreview = value;
              if (change === SliderChangeMode.End || change === SliderChangeMode.Click) {
                this.durationPreview = value;
                this.update(this.settings.enabled, value, this.settings.interval, this.settings.mode)
                  .finally(() => { this.durationPreview = 0; });
              }
            })
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Cancel && !this.busy) this.durationPreview = 0;
            })
        }.width('100%')
          .backgroundColor(this.highlightedSetting === '闪烁时间' ? this.highlightColor : Color.Transparent)
          .onAreaChange((_: Area, area: Area) => this.reportSettingArea('闪烁时间', area))
        Divider().color(this.themeDivider)
        Column({ space: this.inSettings ? 2 : 8 }) {
          Row() {
            Text('闪烁时间间隔').fontSize(15).fontColor(this.themeText).layoutWeight(1)
            Text(`${this.intervalPreview || this.settings.interval} 页`).fontSize(14).fontColor(this.themeText)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(12).backgroundColor(this.themeCardBg)
          }.width('100%')
          Slider({ min: 1, max: 10, step: 1, value: this.intervalPreview || this.settings.interval }).width('100%')
            .accessibilityText('闪烁时间间隔').enabled(this.ready && !this.busy && this.settings.enabled).showTips(!this.inSettings)
            .onChange((value: number, change: SliderChangeMode) => {
              if (this.busy) return;
              if (change === SliderChangeMode.Moving) this.intervalPreview = value;
              if (change === SliderChangeMode.End || change === SliderChangeMode.Click) {
                this.intervalPreview = value;
                this.update(this.settings.enabled, this.settings.duration, value, this.settings.mode)
                  .finally(() => { this.intervalPreview = 0; });
              }
            })
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Cancel && !this.busy) this.intervalPreview = 0;
            })
        }.width('100%')
          .backgroundColor(this.highlightedSetting === '闪烁时间间隔' ? this.highlightColor : Color.Transparent)
          .onAreaChange((_: Area, area: Area) => this.reportSettingArea('闪烁时间间隔', area))
        Divider().color(this.themeDivider)
        if (this.inSettings) {
          Button({ type: ButtonType.Normal }) {
            Column({ space: 4 }) {
              Text('闪烁于').fontSize(16).fontColor(this.themeText).width('100%')
              Text(LABELS[MODES.indexOf(this.settings.mode)]).fontSize(13).fontColor(this.themeSubtext).width('100%')
            }.alignItems(HorizontalAlign.Start).width('100%')
          }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
          .backgroundColor(this.highlightedSetting === '闪烁于' ? this.highlightColor : Color.Transparent)
          .accessibilityText('闪烁于，' + LABELS[MODES.indexOf(this.settings.mode)])
          .enabled(this.ready && !this.busy && this.settings.enabled)
          .onClick(() => this.onOpenOptions('闪烁于',
            LABELS.map((value: string): SelectOption => ({ value })), MODES.indexOf(this.settings.mode),
            (index: number) => this.update(this.settings.enabled, this.settings.duration, this.settings.interval,
              MODES[index])))
          .onAreaChange((_: Area, area: Area) => this.reportSettingArea('闪烁于', area))
        } else {
          Text('闪烁于').fontSize(15).fontColor(this.themeText).width('100%')
          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
            ForEach(MODES, (mode: ReaderFlashMode, index: number) => {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 6 }) {
                  if (this.settings.mode === mode) {
                    SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.themeText])
                      .accessibilityLevel('no')
                  }
                  Text(LABELS[index]).fontSize(13).fontColor(this.settings.mode === mode ? this.themeText : this.themeSubtext)
                }.padding({ left: 12, right: 12, top: 6, bottom: 6 })
              }
                .constraintSize({ minHeight: 34, maxWidth: '100%' })
                .border({ width: 1, radius: 8, color: this.settings.mode === mode ? Color.Transparent : this.themeSubtext })
                .backgroundColor(this.settings.mode === mode ? this.themeHighlight : Color.Transparent)
                .enabled(this.ready && !this.busy)
                .accessibilityText(LABELS[index])
                .accessibilitySelected(this.settings.mode === mode)
                .onClick(() => this.update(this.settings.enabled, this.settings.duration, this.settings.interval, mode))
            }, (mode: ReaderFlashMode) => `${mode}:${this.settings.mode === mode}`)
          }.width('100%')
        }
      }
      if (this.message) {
        Row({ space: 12 }) {
          Text(this.message).fontSize(13).fontColor(this.themeError).layoutWeight(1)
          if (!this.ready) {
            Button('重试').onClick(() => { this.loadSettings(); })
          }
        }.width('100%')
      }
    }
    .width('100%').padding({ top: 20, bottom: 8 })
    .onAreaChange((_: Area, area: Area) => {
      this.sectionOffset = Number(area.position.y);
      this.optionAreas.forEach((option: Area, title: string) => {
        this.onSettingArea(title, option, this.sectionOffset);
      });
    })
  }
}
