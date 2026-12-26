import { ComponentContent, LengthMetrics, promptAction, UIContext } from '@kit.ArkUI';
import { panelMotion } from './PageMotion';

interface OpenDialog {
  close?: () => void;
}

let activeDialog: OpenDialog | undefined;
let lockRevision: number = 0;
const openSheets = new Map<string, () => void>();

function appLocked(): boolean {
  return AppStorage.get<boolean>('appLockBlocked') === true || AppStorage.get<boolean>('appLockPreviewMasked') === true;
}

export function dismissPageDialogsForLock(): void {
  lockRevision++;
  activeDialog?.close?.();
  openSheets.forEach((close: () => void) => { close(); });
}

@Builder
export function sheetCloseIcon(color: () => ResourceColor, surface: () => ResourceColor) {
  Stack() {
    SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([color()])
  }.width(36).height(36).borderRadius(18).backgroundColor(surface()).accessibilityLevel('no-hide-descendants')
}

export function hasPageDialog(): boolean {
  return appLocked() || activeDialog !== undefined || openSheets.size > 0;
}

function clearDialog(dialog: OpenDialog): void {
  if (activeDialog === dialog) activeDialog = undefined;
}

export async function openPageDialog(ui: UIContext, options: promptAction.CustomDialogOptions): Promise<number> {
  if (hasPageDialog()) throw new Error('已有弹窗打开');
  const prompt = ui.getPromptAction();
  const dialog: OpenDialog = {};
  activeDialog = dialog;
  const revision = lockRevision;
  options.transition = options.transition ?? panelMotion();
  const afterDismiss = options.onDidDisappear;
  options.onDidDisappear = () => {
    clearDialog(dialog);
    afterDismiss?.();
  };
  let id: number;
  try {
    id = await prompt.openCustomDialog(options);
  } catch (error) {
    clearDialog(dialog);
    throw new Error(error instanceof Error ? error.message : String(error));
  }
  if (activeDialog !== dialog) throw new Error('弹窗已关闭');
  dialog.close = () => {
    try { prompt.closeCustomDialog(id); } catch (_) {}
  };
  if (appLocked() || revision !== lockRevision) {
    dialog.close();
    throw new Error('应用已锁定');
  }
  return id;
}

interface PageAlertOptions {
  title?: ResourceStr;
  message?: ResourceStr;
  confirm?: AlertDialogButtonOptions;
  primaryButton?: AlertDialogButtonOptions;
  secondaryButton?: AlertDialogButtonOptions;
  buttons?: AlertDialogButtonOptions[];
  autoCancel?: boolean;
}

export function showPageAlert(ui: UIContext, options: PageAlertOptions): void {
  if (hasPageDialog()) return;
  const buttons = options.buttons?.slice() ?? [];
  if (options.confirm) buttons.push(options.confirm);
  if (options.primaryButton) buttons.push(options.primaryButton);
  if (options.secondaryButton) buttons.push(options.secondaryButton);
  askPageDialog(ui, {
    title: options.title, message: options.message,
    buttons: buttons.map((button: AlertDialogButtonOptions): promptAction.Button => ({
      text: button.value, color: AppStorage.get<string>('appThemePrimary') ?? '#6750A4'
    }))
  }, options.autoCancel ?? true).then((result: promptAction.ShowDialogSuccessResponse) => {
    if (!appLocked()) buttons[result.index]?.action();
  }).catch(() => {});
}

interface ChoiceDialogContent {
  title?: ResourceStr;
  message?: ResourceStr;
  buttons: promptAction.Button[];
  onChoose: (index: number) => void;
}

@Builder
function choiceDialogContent(content: ChoiceDialogContent) {
  Column({ space: 12 }) {
    if (content.title) {
      Text(content.title).width('100%').fontSize(22).fontWeight(FontWeight.Medium)
        .fontColor(AppStorage.get<string>('appThemeText') ?? '#1D1B20')
    }
    if (content.message) {
      Scroll() {
        Text(content.message).width('100%').fontSize(16)
          .fontColor(AppStorage.get<string>('appThemeSubtext') ?? '#49454F')
      }.width('100%').constraintSize({ maxHeight: '55%' })
    }
    Flex({ direction: content.buttons.length > 2 ? FlexDirection.Column : FlexDirection.Row,
      justifyContent: FlexAlign.End }) {
      ForEach(content.buttons, (button: promptAction.Button, index: number) => {
        Button(button.text, { type: ButtonType.Normal }).fontSize(14).fontColor(button.color)
          .buttonStyle(ButtonStyleMode.TEXTUAL).constraintSize({ minHeight: 48 })
          .layoutWeight(content.buttons.length > 2 ? 0 : 1)
          .onClick(() => { content.onChoose(index); })
      }, (_: promptAction.Button, index: number) => String(index))
    }.width('100%')
  }.width('90%').constraintSize({ maxWidth: 420 }).padding(24).borderRadius(28)
    .backgroundColor(AppStorage.get<string>('appThemeBg') ?? '#FFFBFE')
}

export async function askPageDialog(ui: UIContext,
  options: promptAction.ShowDialogOptions, autoCancel: boolean = true): Promise<promptAction.ShowDialogSuccessResponse> {
  if (hasPageDialog()) throw new Error('已有弹窗打开');
  const prompt = ui.getPromptAction();
  const dialog: OpenDialog = {};
  const revision = lockRevision;
  const controller = new promptAction.DialogController();
  dialog.close = () => {
    try { controller.close(); } catch (_) {}
  };
  let selection = -1;
  const content = new ComponentContent<ChoiceDialogContent>(ui, wrapBuilder(choiceDialogContent), {
    title: options.title, message: options.message, buttons: options.buttons ?? [],
    onChoose: (index: number) => {
      if (selection < 0 && !appLocked() && revision === lockRevision) {
        selection = index;
        dialog.close?.();
      }
    }
  });
  activeDialog = dialog;
  return new Promise<promptAction.ShowDialogSuccessResponse>((resolve, reject) => {
    Promise.resolve().then(() => {
      if (appLocked() || revision !== lockRevision) throw new Error('应用已锁定');
      return prompt.openCustomDialogWithController(content, controller, {
        autoCancel, transition: panelMotion(),
        onDidDisappear: () => {
          clearDialog(dialog);
          content.dispose();
          if (selection >= 0 && !appLocked() && revision === lockRevision) resolve({ index: selection });
          else reject(new Error('弹窗已关闭'));
        }
      });
    }).then(() => {
      if (appLocked() || revision !== lockRevision) dialog.close?.();
    }).catch((error: Error) => {
      clearDialog(dialog);
      content.dispose();
      reject(error);
    });
  });
}

export function pageSheetOptions(options: SheetOptions, name: string, close: () => void): SheetOptions {
  options.radius = options.radius ?? LengthMetrics.vp(28);
  options.enableOutsideInteractive = options.enableOutsideInteractive ?? false;
  const beforeShow = options.onWillAppear;
  const afterDismiss = options.onDisappear;
  options.onWillAppear = () => {
    openSheets.set(name, close);
    beforeShow?.();
    if (appLocked()) close();
  };
  options.onDisappear = () => {
    openSheets.delete(name);
    afterDismiss?.();
  };
  return options;
}
