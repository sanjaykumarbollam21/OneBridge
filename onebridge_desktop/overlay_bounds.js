/**
 * Pure screen-clamping and state helpers for the OneBridge Desktop floating overlay.
 */

const DEFAULT_OVERLAY_SIZE = { width: 440, height: 184 };
const OVERLAY_EDGE_MARGIN = 8;

function clampOverlayPosition(pos, workArea, overlaySize = DEFAULT_OVERLAY_SIZE) {
  const wa = workArea || { x: 0, y: 0, width: 1280, height: 720 };
  const waX = Number.isFinite(wa.x) ? wa.x : 0;
  const waY = Number.isFinite(wa.y) ? wa.y : 0;
  const waW = Math.max(200, Number.isFinite(wa.width) ? wa.width : 1280);
  const waH = Math.max(120, Number.isFinite(wa.height) ? wa.height : 720);

  const w = Math.max(160, Number.isFinite(overlaySize && overlaySize.width) ? overlaySize.width : DEFAULT_OVERLAY_SIZE.width);
  const h = Math.max(80, Number.isFinite(overlaySize && overlaySize.height) ? overlaySize.height : DEFAULT_OVERLAY_SIZE.height);

  const minX = waX + OVERLAY_EDGE_MARGIN;
  const maxX = Math.max(minX, waX + waW - w - OVERLAY_EDGE_MARGIN);
  const minY = waY + OVERLAY_EDGE_MARGIN;
  const maxY = Math.max(minY, waY + waH - h - OVERLAY_EDGE_MARGIN);

  const hasSaved = pos && typeof pos === "object" && Number.isFinite(pos.x) && Number.isFinite(pos.y);
  const rawX = hasSaved ? Math.round(pos.x) : Math.round(waX + (waW - w) / 2);
  const rawY = hasSaved ? Math.round(pos.y) : Math.round(waY + waH - h - 24);

  return {
    x: Math.max(minX, Math.min(maxX, rawX)),
    y: Math.max(minY, Math.min(maxY, rawY))
  };
}

function isOverlayInteractiveState(st) {
  const s = st || {};
  if (s.activeCall || s.pendingConfirm) return true;
  const orb = String(s.orbState || "idle").toLowerCase();
  return orb !== "idle" && orb !== "disabled";
}

module.exports = {
  DEFAULT_OVERLAY_SIZE,
  OVERLAY_EDGE_MARGIN,
  clampOverlayPosition,
  isOverlayInteractiveState
};
