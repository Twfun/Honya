import { Context } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';
import systemDateTime from '@ohos.systemDateTime';
import cryptoFramework from '@ohos.security.cryptoFramework';
import userAuth from '@ohos.userIAM.userAuth';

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
  private foreground: boolean = false;
  private enabled: boolean = false;
  private delay: number = 0;
  private locked: boolean = true;
  private backgroundAt?: number;
  private authenticating: boolean = false;
  private authBackgrounded: boolean = false;
  private cancelAuthentication?: () => void;

  async initialize(context: Context): Promise<void> {
    this.context = context;
    this.initialized = false;
    this.publish();
    try {
      const store = await preferences.getPreferences(context, { name: 'security' });
      this.enabled = await store.get(LOCK_ENABLED, false) === true;
      const delay = await store.get(LOCK_DELAY, 0);
      this.delay = typeof delay === 'number' && APP_LOCK_DELAYS.includes(delay) ? delay : 0;
      this.store = store;
      this.locked = this.enabled;
      this.backgroundAt = undefined;
      this.initialized = true;
      AppStorage.setOrCreate('appLockError', '');
      this.publish();
    } catch (_) {
      AppStorage.setOrCreate('appLockError', '无法读取应用锁设置');
    }
  }

  setWindowReady(ready: boolean): void {
    this.ready = ready;
    if (!ready) {
      this.authBackgrounded = false;
      this.cancelAuthentication?.();
    }
    if (ready && this.foreground) this.unlock();
  }

  onForeground(): void {
    this.foreground = true;
    const returningFromAuth = this.authBackgrounded;
    this.authBackgrounded = false;
    if (this.backgroundAt !== undefined) {
      if (this.delay >= 0 && (this.delay === 0 || this.uptime() - this.backgroundAt >= this.delay * 60_000)) {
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
    if (this.enabled && !this.locked && !this.authenticating) this.backgroundAt = this.uptime();
    this.publish();
  }

  getEnabled(): boolean { return this.enabled; }
  getDelay(): number { return this.delay; }
  isSupported(): boolean { return this.authTypes().length > 0; }

  async setEnabled(enabled: boolean): Promise<boolean> {
    const store = this.store;
    if (!this.initialized || !store || this.locked || !await this.authenticate('确认更改应用锁')) return false;
    await store.put(LOCK_ENABLED, enabled);
    await store.flush();
    this.enabled = enabled;
    this.locked = false;
    this.backgroundAt = undefined;
    this.publish();
    return true;
  }

  async setDelay(delay: number): Promise<boolean> {
    const store = this.store;
    if (!store || !this.enabled || this.locked || !APP_LOCK_DELAYS.includes(delay) ||
      !await this.authenticate('确认更改锁定时间')) return false;
    await store.put(LOCK_DELAY, delay);
    await store.flush();
    this.delay = delay;
    return true;
  }

  async unlock(): Promise<void> {
    if (!this.ready || !this.foreground || this.authenticating) return;
    if (!this.initialized && this.context) await this.initialize(this.context);
    if (!this.ready || !this.foreground || !this.initialized || !this.enabled || !this.locked || this.authenticating) return;
    AppStorage.setOrCreate('appLockError', '');
    try {
      if (!await this.authenticate('解锁 Honya')) {
        AppStorage.setOrCreate('appLockError', '认证未完成');
        return;
      }
      this.locked = false;
      this.backgroundAt = undefined;
      this.publish();
    } catch (error) {
      AppStorage.setOrCreate('appLockError', error instanceof Error ? error.message : '系统认证失败');
    }
  }

  private publish(): void {
    AppStorage.setOrCreate('appLockBlocked', !this.initialized || (this.enabled && (this.locked || !this.foreground)));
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
      const challenge = cryptoFramework.createRandom().generateRandomSync(32).data;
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
    } finally {
      this.cancelAuthentication = undefined;
      this.authenticating = false;
      AppStorage.setOrCreate('appLockBusy', false);
    }
  }
}

export const appLock: AppLock = new AppLock();
