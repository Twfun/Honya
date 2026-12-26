import { Context } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';
import window from '@ohos.window';

export enum SecureScreenMode {
  Always,
  Incognito,
  Never
}

export const SECURE_SCREEN_LABELS: string[] = ['始终开启', '无痕模式', '关闭'];
const MODE_KEY: string = 'secure_screen_v2';

class ScreenPrivacy {
  private mainWindow?: window.Window;
  private store?: preferences.Preferences;
  private mode: SecureScreenMode = SecureScreenMode.Incognito;
  private readerIncognito: boolean = false;
  private globalIncognito: boolean = false;
  private pending: Promise<void> = Promise.resolve();
  private windowPending: Promise<void> = Promise.resolve();
  private userPrivacyRequested: boolean = false;
  private appLockPreview: boolean = false;
  private appliedPrivacy?: boolean;
  private startupFailed: boolean = false;

  async attach(context: Context, mainWindow: window.Window, globalIncognito: boolean): Promise<void> {
    if (this.mainWindow !== mainWindow) {
      this.windowPending = Promise.resolve();
      this.appliedPrivacy = false;
    }
    this.mainWindow = mainWindow;
    this.readerIncognito = false;
    this.globalIncognito = globalIncognito;
    try {
      const store = await preferences.getPreferences(context, { name: 'security' });
      const mode = await store.get(MODE_KEY, SecureScreenMode.Incognito);
      if (this.mainWindow !== mainWindow) return;
      this.store = store;
      this.mode = mode === SecureScreenMode.Always || mode === SecureScreenMode.Never ? mode : SecureScreenMode.Incognito;
      await this.apply(this.mode, this.globalIncognito);
      if (this.mainWindow === mainWindow) this.startupFailed = false;
    } catch (error) {
      if (this.mainWindow !== mainWindow) return;
      this.startupFailed = true;
      throw new Error(error instanceof Error ? error.message : String(error));
    }
  }

  detach(): void {
    this.mainWindow = undefined;
    this.userPrivacyRequested = false;
  }

  getMode(): SecureScreenMode {
    return this.mode;
  }

  didStartupFail(): boolean {
    return this.startupFailed;
  }

  setMode(mode: SecureScreenMode): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const store = this.store;
      if (!store) throw new Error('隐私界面设置尚未初始化');
      const incognito = this.readerIncognito || this.globalIncognito;
      await this.apply(mode, incognito);
      try {
        await store.put(MODE_KEY, mode);
        await store.flush();
      } catch (error) {
        await store.put(MODE_KEY, this.mode).then(() => store.flush()).catch(() => {});
        await this.apply(this.mode, incognito);
        throw new Error(error instanceof Error ? error.message : String(error));
      }
      this.mode = mode;
      this.startupFailed = false;
    });
  }

  setReaderIncognito(enabled: boolean): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      if (this.readerIncognito === enabled) return;
      const next = enabled || this.globalIncognito;
      if (this.mode === SecureScreenMode.Incognito) await this.apply(this.mode, next);
      this.readerIncognito = enabled;
    });
  }

  setGlobalIncognito(enabled: boolean): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      if (this.globalIncognito === enabled) return;
      const next = this.readerIncognito || enabled;
      if (this.mode === SecureScreenMode.Incognito) await this.apply(this.mode, next);
      this.globalIncognito = enabled;
    });
  }

  setAppLockPreview(enabled: boolean): Promise<void> {
    this.appLockPreview = enabled;
    return this.mainWindow ? this.updateWindowPrivacy() : Promise.resolve();
  }

  private async apply(mode: SecureScreenMode, incognito: boolean): Promise<void> {
    const mainWindow = this.mainWindow;
    const previous = this.userPrivacyRequested;
    this.userPrivacyRequested = mode === SecureScreenMode.Always || (mode === SecureScreenMode.Incognito && incognito);
    try {
      await this.updateWindowPrivacy();
    } catch (error) {
      if (this.mainWindow === mainWindow) this.userPrivacyRequested = previous;
      throw new Error(error instanceof Error ? error.message : String(error));
    }
  }

  private updateWindowPrivacy(): Promise<void> {
    const mainWindow = this.mainWindow;
    if (!mainWindow) return Promise.reject(new Error('无法读取主窗口'));
    const next = this.windowPending.then(async () => {
      if (this.mainWindow !== mainWindow) return;
      const requested = this.userPrivacyRequested || this.appLockPreview;
      if (this.appliedPrivacy === requested) return;
      this.appliedPrivacy = undefined;
      await mainWindow.setWindowPrivacyMode(requested);
      if (this.mainWindow === mainWindow) this.appliedPrivacy = requested;
    });
    this.windowPending = next.catch(() => {});
    return next;
  }

  private enqueue(action: () => Promise<void>): Promise<void> {
    const next = this.pending.then(action);
    this.pending = next.catch(() => {});
    return next;
  }
}

export const screenPrivacy: ScreenPrivacy = new ScreenPrivacy();
