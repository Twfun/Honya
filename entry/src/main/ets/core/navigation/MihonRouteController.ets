export type MihonRoute =
  | 'home'
  | 'library'
  | 'updates'
  | 'history'
  | 'browse'
  | 'globalSearch'
  | 'mangaDetails'
  | 'reader'
  | 'downloads'
  | 'extensions'
  | 'settings'
  | 'backup'
  | 'about';

export interface RouteState {
  readonly route: MihonRoute;
  readonly mangaId?: string;
  readonly title?: string;
}

export class MihonRouteController {
  private state: RouteState = { route: 'home' };
  private listeners: Array<(state: RouteState) => void> = [];

  current(): RouteState { return this.state; }

  push(route: MihonRoute, mangaId?: string, title?: string): void {
    this.state = { route, mangaId, title };
    for (const listener of this.listeners) listener(this.state);
  }

  subscribe(listener: (state: RouteState) => void): () => void {
    this.listeners.push(listener);
    listener(this.state);
    return () => { this.listeners = this.listeners.filter(item => item !== listener); };
  }
}
