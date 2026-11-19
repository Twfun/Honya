import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';

export class SearchKeyboardAvoidance {
  private static active?: SearchKeyboardAvoidance;
  private previousMode: KeyboardAvoidMode = KeyboardAvoidMode.OFFSET;
  private ui?: UIContext;

  static isActive(): boolean { return SearchKeyboardAvoidance.active !== undefined; }

  resize(ui: UIContext): void {
    if (SearchKeyboardAvoidance.active === this) return;
    this.previousMode = SearchKeyboardAvoidance.active?.previousMode ?? ui.getKeyboardAvoidMode();
    this.ui = ui;
    SearchKeyboardAvoidance.active = this;
    ui.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
  }

  restore(): void {
    if (SearchKeyboardAvoidance.active === this) {
      SearchKeyboardAvoidance.active = undefined;
      this.ui?.setKeyboardAvoidMode(this.previousMode);
    }
    this.ui = undefined;
  }

  dismiss(): boolean {
    if (SearchKeyboardAvoidance.active !== this || !this.ui) return false;
    this.ui.getFocusController().clearFocus();
    return true;
  }
}
