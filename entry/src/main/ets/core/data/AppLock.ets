import { Context } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';
import systemDateTime from '@ohos.systemDateTime';
import userAuth from '@ohos.userIAM.userAuth';
import { createAuthChallenge } from '../platform/PlatformCrypto';
import { screenPrivacy } from './ScreenPrivacy';

const LOCK_ENABLED: string = 'use_biometric_lock';
const LOCK_DELAY: string = 'lock_app_after';
export const APP_LOCK_DELAYS: number[] = [0, 1, 2, 5, 10, -1];
export const APP_LOCK_DELAY_LABELS: string[] = ['始终开启', '1 分钟后', '2 分钟后', '5 分钟后', '10 分钟后', '关闭'];
const TRUST_LEVEL: userAuth.AuthTrustLevel = userAuth.AuthTrustLevel.ATL2;

class AppLock {
  private context?: Context;
  private store?: preferences.Preferences;
  private initialized: boolean = false;
  private ready: boolean = false;
  private windowGeneration: number = 0;
  private previewInactive: boolean = false;
  private foreground: boolean = false;
  private enabled: boolean = false;
  private delay: number = 0;
  private locked: boolean = true;
  private backgroundAt?: number;
  private authenticating: boolean = false;
  private authBackgrounded: boolean = false;
  private cancelAuthentication?: () => void;
  private preferenceChange?: Promise<boolean>;

  async initialize(context: Context): Promise<void> {
    const generation = ++this.windowGeneration;
    this.context = context;
    this.initialized = false;
    this.cancelAuthentication?.();
    this.publish();
    try {
      if (this.preferenceChange) await this.preferenceChange.catch(() => {});
      if (generation !== this.windowGeneration) return;
      const store = await preferences.getPreferences(context, { name: 'security' });
      const enabled = await store.get(LOCK_ENABLED, false) === true;
      const delay = await store.get(LOCK_DELAY, 0);
      if (generation !== this.windowGeneration) return;
      this.enabled = enabled;
      this.delay = typeof delay === 'number' && APP_LOCK_DELAYS.includes(delay) ? delay : 0;
      this.store = store;
      this.locked = this.enabled;
      this.backgroundAt = undefined;
      this.initialized = true;
      AppStorage.setOrCreate('appLockError', '');
      this.publish();
    } catch (_) {
      if (generation === this.windowGeneration) AppStorage.setOrCreate('appLockError', '无法读取应用锁设置');
    }
  }

  setWindowReady(ready: boolean): void {
    this.ready = ready;
    if (!ready) {
      this.windowGeneration++;
      this.initialized = false;
      this.authBackgrounded = false;
      this.cancelAuthentication?.();
      this.publish();
    }
    if (ready && this.foreground) this.unlock();
  }

  setPreviewInactive(inactive: boolean): void {
    this.previewInactive = inactive;
    this.publishPreview();
  }

  onForeground(): void {
    this.foreground = true;
    const returningFromAuth = this.authBackgrounded;
    this.authBackgrounded = false;
    if (this.backgroundAt !== undefined) {
      if (this.enabled && this.delay >= 0 && (this.delay === 0 || this.uptime() - this.backgroundAt >= this.delay * 60_000)) {
        this.locked = true;
      }
      this.backgroundAt = undefined;
    }
    this.publish();
    if (this.ready && !returningFromAuth) this.unlock();
  }

  onBackground(): void {
    this.foreground = false;
    if (this.authenticating) this.authBackgrounded = true;
    if (!this.locked && !this.authenticating && this.backgroundAt === undefined) this.backgroundAt = this.uptime();
    this.publish();
  }

  getEnabled(): boolean { return this.enabled; }
  getDelay(): number { return this.delay; }
  isSupported(): boolean { return this.authTypes().length > 0; }

  setEnabled(enabled: boolean): Promise<boolean> {
    return this.changeLockPreference(LOCK_ENABLED, enabled, '确认更改应用锁');
  }

  setDelay(delay: number): Promise<boolean> {
    if (!this.enabled || !APP_LOCK_DELAYS.includes(delay)) return Promise.resolve(false);
    return this.changeLockPreference(LOCK_DELAY, delay, '确认更改锁定时间');
  }

  private changeLockPreference(key: string, value: boolean | number, title: string): Promise<boolean> {
    const store = this.store;
    if (!this.ready || !this.initialized || !store || this.locked || this.preferenceChange) return Promise.resolve(false);
    const generation = this.windowGeneration;
    const previous = typeof value === 'boolean' ? this.enabled : this.delay;
    const change = this.authenticate(title).then(async (accepted: boolean): Promise<boolean> => {
      if (!accepted || generation !== this.windowGeneration || this.locked) return false;
      await this.saveLockPreference(store, key, value, previous);
      if (generation === this.windowGeneration) {
        if (typeof value === 'boolean') {
          this.enabled = value;
          if (!value) {
            this.locked = false;
            this.backgroundAt = undefined;
          }
          this.publish();
        } else {
          this.delay = value;
        }
      }
      return true;
    });
    this.preferenceChange = change;
    return change.finally(() => { this.preferenceChange = undefined; });
  }

  private async saveLockPreference(store: preferences.Preferences, key: string,
    value: boolean | number, previous: boolean | number): Promise<void> {
    try {
      await store.put(key, value);
      await store.flush();
    } catch (error) {
      try {
        store.putSync(key, previous);
        await store.flush();
      } catch (_) {}
      throw new Error(error instanceof Error ? error.message : String(error));
    }
  }

  async unlock(): Promise<void> {
    if (!this.ready || !this.foreground || this.authenticating) return;
    if (!this.initialized && this.context) {
      const initialization = this.initialize(this.context);
      const generation = this.windowGeneration;
      await initialization;
      if (generation !== this.windowGeneration) return;
    }
    if (!this.ready || !this.foreground || !this.initialized || !this.enabled || !this.locked || this.authenticating) return;
    const generation = this.windowGeneration;
    AppStorage.setOrCreate('appLockError', '');
    try {
      const accepted = await this.authenticate('解锁 Honya');
      if (generation !== this.windowGeneration) return;
      if (!accepted) {
        AppStorage.setOrCreate('appLockError', '认证未完成');
        return;
      }
      this.locked = false;
      this.backgroundAt = undefined;
      this.publish();
    } catch (error) {
      if (generation === this.windowGeneration) {
        AppStorage.setOrCreate('appLockError', error instanceof Error ? error.message : '系统认证失败');
      }
    }
  }

  private publish(): void {
    this.publishPreview();
    AppStorage.setOrCreate('appLockBlocked', !this.initialized || (this.enabled && (this.locked || !this.foreground)));
  }

  private publishPreview(): void {
    const masked = this.enabled && this.previewInactive;
    screenPrivacy.setAppLockPreview(masked).catch(() => {
      console.warn('无法更新最近任务的隐私保护');
    });
    AppStorage.setOrCreate('appLockPreviewMasked', masked);
  }

  private uptime(): number {
    return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP);
  }

  private authTypes(): userAuth.UserAuthType[] {
    const enrolled: userAuth.UserAuthType[] = [];
    for (const type of [userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.FACE, userAuth.UserAuthType.PIN]) {
      try {
        userAuth.getAvailableStatus(type, TRUST_LEVEL);
        enrolled.push(type);
      } catch (_) {}
    }
    return enrolled;
  }

  private async authenticate(title: string): Promise<boolean> {
    if (!this.foreground || this.authenticating) return false;
    const authType = this.authTypes();
    if (authType.length === 0) throw new Error('请在系统设置中配置设备凭据后再试');
    this.authenticating = true;
    AppStorage.setOrCreate('appLockBusy', true);
    try {
      const challenge = createAuthChallenge();
      const instance = userAuth.getUserAuthInstance({ challenge, authType, authTrustLevel: TRUST_LEVEL }, { title });
      return await new Promise<boolean>((resolve, reject) => {
        let canceled = false;
        const callback: userAuth.IAuthCallback = {
          onResult: (result: userAuth.UserAuthResult): void => {
            try { instance.off('result', callback); } catch (_) {}
            resolve(!canceled && result.result === userAuth.UserAuthResultCode.SUCCESS);
          }
        };
        this.cancelAuthentication = () => {
          canceled = true;
          try { instance.off('result', callback); } catch (_) {}
          try { instance.cancel(); } catch (_) {}
          resolve(false);
        };
        try {
          instance.on('result', callback);
          instance.start();
        } catch (error) {
          try { instance.off('result', callback); } catch (_) {}
          reject(new Error(error instanceof Error ? error.message : '系统认证失败'));
        }
      });
    } catch (error) {
      throw error instanceof Error ? error : new Error('系统认证失败');
    } finally {
      this.cancelAuthentication = undefined;
      this.authenticating = false;
      AppStorage.setOrCreate('appLockBusy', false);
    }
  }
}

export const appLock: AppLock = new AppLock();
