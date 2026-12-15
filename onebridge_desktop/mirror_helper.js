/**
 * Pure helpers for OneBridge Desktop view-only LAN WebRTC screen mirroring.
 * Ensures zero cloud relay servers (empty iceServers), strict LAN candidate filtering,
 * and immediate view-only session teardown.
 */

const LAN_ONLY_RTC_CONFIG = Object.freeze({
  iceServers: []
});

function createLanOnlyRtcConfig() {
  return { iceServers: [] };
}

function isLanHostIceCandidate(candidateStr) {
  const raw = String(candidateStr || "").trim();
  if (!raw) return false;
  const parts = raw.split(/\s+/);
  const typIdx = parts.indexOf("typ");
  if (typIdx >= 0 && typIdx + 1 < parts.length) {
    return parts[typIdx + 1].toLowerCase() === "host";
  }
  return true;
}

function buildMirrorStopPayload(sessionId, reason = "viewer_closed") {
  return {
    type: "screen_mirror_stop",
    session_id: String(sessionId || ""),
    reason: String(reason || "viewer_closed"),
    view_only: true
  };
}

function selectMirrorTargetDevice(onlineDevices, preferredDeviceId = "") {
  const list = Array.isArray(onlineDevices) ? onlineDevices : [];
  if (preferredDeviceId) {
    const match = list.find((d) => d && d.id === preferredDeviceId);
    if (match) return match;
  }
  return list.find((d) => d && String(d.platform || "").toLowerCase() === "android") || null;
}

module.exports = {
  LAN_ONLY_RTC_CONFIG,
  buildMirrorStopPayload,
  createLanOnlyRtcConfig,
  isLanHostIceCandidate,
  selectMirrorTargetDevice
};
