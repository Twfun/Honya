export const PANEL_MOTION_MS: number = 200;
export const SHEET_EXIT_MS: number = 320;
export const SHEET_RESIZE_MOTION: AnimateParam = { duration: 260, curve: Curve.EaseInOut };
export const SEARCH_RESULT_MOTION: AnimateParam = { duration: 180, curve: Curve.Friction };
export const TAB_MOTION_MS: number = 240;

export function tabContentOffset(index: number, from: number, to: number, progress: number): string {
  if (from < 0 || to < 0) return '0%';
  const direction: number = to > from ? 1 : -1;
  if (index === to) return `${direction * (1 - progress) * 85}%`;
  if (index === from) return `${direction * progress * -16}%`;
  return '0%';
}

export function pageMotion(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.translate({ x: 18 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 220, curve: Curve.Friction }),
    TransitionEffect.translate({ x: 12 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 160, curve: Curve.EaseIn })
  );
}

export function searchMotion(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.translate({ y: -8 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 200, curve: Curve.Friction }),
    TransitionEffect.translate({ y: -4 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 150, curve: Curve.EaseIn })
  );
}

export function searchResultMotion(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.translate({ y: 5 }).combine(TransitionEffect.opacity(0))
      .animation(SEARCH_RESULT_MOTION),
    TransitionEffect.IDENTITY
  );
}

export function panelMotion(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.translate({ y: 16 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: PANEL_MOTION_MS, curve: Curve.Friction }),
    TransitionEffect.translate({ y: 12 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 150, curve: Curve.EaseIn })
  );
}

export function bottomSheetMotion(animateExit: boolean = true): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 330, curve: Curve.EaseOut }),
    animateExit ? TransitionEffect.move(TransitionEdge.BOTTOM)
      .animation({ duration: SHEET_EXIT_MS, curve: Curve.EaseInOut }) : TransitionEffect.IDENTITY
  );
}

export function sheetMaskMotion(animateExit: boolean = true): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.animation({ duration: 230, curve: Curve.EaseInOut }),
    animateExit ? TransitionEffect.OPACITY.animation({ duration: SHEET_EXIT_MS, curve: Curve.EaseInOut }) :
      TransitionEffect.IDENTITY
  );
}

export function sheetContainerMotion(): TransitionEffect {
  return TransitionEffect.asymmetric(TransitionEffect.IDENTITY,
    TransitionEffect.opacity(0.99).animation({ duration: SHEET_EXIT_MS, curve: Curve.Linear }));
}
