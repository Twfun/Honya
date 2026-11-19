export enum FeatureState {
  SUPPORTED = 'supported',
  UNSUPPORTED = 'unsupported',
  PERMISSION_REQUIRED = 'permission_required',
  UNAVAILABLE = 'unavailable',
  ERROR = 'error'
}

export interface FeatureCapability {
  readonly state: FeatureState;
  readonly reason?: string;
}

export interface MaterialFeature {
  readonly capability: FeatureCapability;
  readonly enabled: boolean;
}

/**
 * Harmony enhancement surface.
 *
 * Only immersive material remains. The grip-sensing (智感握姿) and gaze-turning
 * (眼动翻页) enhancements were removed by user request: neither has a public
 * third-party API on the target platform, so both could only ever report
 * "unavailable" — a permanent dead toggle is worse than no toggle.
 */
export interface HarmonyFeatureSnapshot {
  readonly material: MaterialFeature;
}

export interface HarmonyFeatureService {
  getSnapshot(): Promise<HarmonyFeatureSnapshot>;
  setMaterialEnabled(enabled: boolean): Promise<void>;
}
