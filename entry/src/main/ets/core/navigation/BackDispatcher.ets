/** Synchronous back handlers, deepest mounted browse screen first. */
export class BackDispatcher {
  private handlers: Map<string, () => boolean> = new Map();

  register(key: string, handler: () => boolean): void { this.handlers.set(key, handler); }
  remove(key: string): void { this.handlers.delete(key); }

  dispatch(keys: string[]): boolean {
    for (const key of keys) {
      const handler: (() => boolean) | undefined = this.handlers.get(key);
      if (handler && handler()) return true;
    }
    return false;
  }
}
export const backDispatcher: BackDispatcher = new BackDispatcher();
