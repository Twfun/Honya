import { Context } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';

export class PreferenceStore {
  private readonly store: preferences.Preferences;

  private constructor(store: preferences.Preferences) {
    this.store = store;
  }

  static async open(context: Context, name: string, reload: boolean = false): Promise<PreferenceStore> {
    try {
      if (reload) await preferences.removePreferencesFromCache(context, name);
      return new PreferenceStore(await preferences.getPreferences(context, { name }));
    } catch (error) {
      throw error instanceof Error ? error : new Error('无法打开偏好设置');
    }
  }

  async get(key: string, fallback: preferences.ValueType): Promise<preferences.ValueType> {
    try { return await this.store.get(key, fallback); }
    catch (error) { throw error instanceof Error ? error : new Error('无法读取偏好设置'); }
  }

  async getAll(): Promise<Object> {
    try { return await this.store.getAll(); }
    catch (error) { throw error instanceof Error ? error : new Error('无法读取偏好设置列表'); }
  }

  async put(key: string, value: preferences.ValueType): Promise<void> {
    try { await this.store.put(key, value); }
    catch (error) { throw error instanceof Error ? error : new Error('无法写入偏好设置'); }
  }

  async delete(key: string): Promise<void> {
    try { await this.store.delete(key); }
    catch (error) { throw error instanceof Error ? error : new Error('无法删除偏好设置'); }
  }

  async flush(): Promise<void> {
    try { await this.store.flush(); }
    catch (error) { throw error instanceof Error ? error : new Error('无法保存偏好设置'); }
  }
}
