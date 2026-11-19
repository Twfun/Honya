import { LengthMetrics, promptAction, UIContext } from '@kit.ArkUI';
import { panelMotion } from './PageMotion';

let dialogOpen: boolean = false;
let openSheets: number = 0;

@Builder
export function sheetCloseIcon(color: ResourceColor, surface: ResourceColor) {
  Stack() {
    SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([color])
  }.width(36).height(36).borderRadius(18).backgroundColor(surface).accessibilityLevel('no-hide-descendants')
}

export function hasPageDialog(): boolean {
  return dialogOpen || openSheets > 0;
}

export function showPageAlert(ui: UIContext,
  options: AlertDialogParamWithConfirm | AlertDialogParamWithButtons | AlertDialogParamWithOptions): void {
  if (hasPageDialog()) return;
  dialogOpen = true;
  options.transition = options.transition ?? panelMotion();
  const afterDismiss = options.onDidDisappear;
  options.onDidDisappear = () => {
    dialogOpen = false;
    afterDismiss?.();
  };
  options.backgroundColor = AppStorage.get<string>('appThemeBg') ?? '#FFFBFE';
  options.backgroundBlurStyle = BlurStyle.NONE;
  try {
    ui.showAlertDialog(options);
  } catch (error) {
    dialogOpen = false;
    throw new Error(error instanceof Error ? error.message : String(error));
  }
}

export async function openPageDialog(ui: UIContext, options: promptAction.CustomDialogOptions): Promise<number> {
  if (hasPageDialog()) throw new Error('已有弹窗打开');
  dialogOpen = true;
  options.transition = options.transition ?? panelMotion();
  const afterDismiss = options.onDidDisappear;
  options.onDidDisappear = () => {
    dialogOpen = false;
    afterDismiss?.();
  };
  try {
    return await ui.getPromptAction().openCustomDialog(options);
  } catch (error) {
    dialogOpen = false;
    throw new Error(error instanceof Error ? error.message : String(error));
  }
}

export async function askPageDialog(ui: UIContext,
  options: promptAction.ShowDialogOptions): Promise<promptAction.ShowDialogSuccessResponse> {
  if (hasPageDialog()) throw new Error('已有弹窗打开');
  dialogOpen = true;
  try {
    return await ui.getPromptAction().showDialog(options);
  } finally {
    dialogOpen = false;
  }
}

export function pageSheetOptions(options: SheetOptions): SheetOptions {
  options.radius = options.radius ?? LengthMetrics.vp(28);
  options.enableOutsideInteractive = options.enableOutsideInteractive ?? false;
  const beforeShow = options.onWillAppear;
  const afterDismiss = options.onDisappear;
  options.onWillAppear = () => {
    openSheets++;
    beforeShow?.();
  };
  options.onDisappear = () => {
    openSheets = Math.max(0, openSheets - 1);
    afterDismiss?.();
  };
  return options;
}
