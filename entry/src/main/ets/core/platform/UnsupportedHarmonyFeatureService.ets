import uiMaterial from '@ohos.arkui.uiMaterial';
import { FeatureCapability, FeatureState, HarmonyFeatureService, HarmonyFeatureSnapshot, MaterialFeature } from './HarmonyFeatures';

/**
 * API 26 capability adapter.
 *
 * The grip-sensing (智感握姿) and gaze-turning (眼动翻页) enhancements were removed
 * by user request: neither exposes a public third-party API on this platform, so
 * both could only ever report `UNAVAILABLE` — a permanent dead toggle. The
 * immersive-material capability stays because it is really queried from the SDK.
 */
class CapabilityValue implements FeatureCapability {
  readonly state: FeatureState;
  readonly reason?: string;

  constructor(state: FeatureState, reason?: string) {
    this.state = state;
    this.reason = reason;
  }
}

class MaterialFeatureValue implements MaterialFeature {
  readonly capability: FeatureCapability;
  readonly enabled: boolean;

  constructor(capability: FeatureCapability, enabled: boolean) {
    this.capability = capability;
    this.enabled = enabled;
  }
}

export class UnsupportedHarmonyFeatureService implements HarmonyFeatureService {
  private materialEnabled: boolean = false;

  async getSnapshot(): Promise<HarmonyFeatureSnapshot> {
    const materialCapability: FeatureCapability = this.materialCapability();
    const material: MaterialFeature = new MaterialFeatureValue(materialCapability, this.materialEnabled && materialCapability.state === FeatureState.SUPPORTED);
    const snapshot: HarmonyFeatureSnapshot = { material };
    return snapshot;
  }

  async setMaterialEnabled(enabled: boolean): Promise<void> {
    const capability = this.materialCapability();
    this.materialEnabled = enabled && capability.state === FeatureState.SUPPORTED;
  }

  private materialCapability(): FeatureCapability {
    try {
      if (!uiMaterial.isImmersiveMaterialSupported()) {
        return new CapabilityValue(FeatureState.UNAVAILABLE, 'This device does not report ImmersiveMaterial support');
      }
      const info = uiMaterial.getMaterialInfo();
      if (info.state === uiMaterial.MaterialState.DISABLE) {
        return new CapabilityValue(FeatureState.UNSUPPORTED, 'Application material configuration is disabled');
      }
      return new CapabilityValue(FeatureState.SUPPORTED, `API 26 material type ${info.type}`);
    } catch (error) {
      return new CapabilityValue(FeatureState.ERROR, `Material capability query failed: ${error instanceof Error ? error.message : String(error)}`);
    }
  }
}
