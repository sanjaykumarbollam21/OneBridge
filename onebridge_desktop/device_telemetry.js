/**
 * Pure formatting helpers for live phone/device telemetry surfaced on Desktop.
 */

function formatDeviceTelemetry(dev) {
  const tel = (dev && typeof dev === "object" && dev.telemetry && typeof dev.telemetry === "object")
    ? dev.telemetry
    : {};

  let batteryText = null;
  if (typeof tel.battery_pct === "number" && Number.isFinite(tel.battery_pct)) {
    const pct = Math.max(0, Math.min(100, Math.round(tel.battery_pct)));
    batteryText = tel.charging === true ? `${pct}% Charging` : `${pct}%`;
  }

  let wifiText = null;
  if (tel.wifi_connected === true) {
    wifiText = "Wi-Fi";
  } else if (tel.wifi_connected === false) {
    wifiText = "Mobile/No Wi-Fi";
  }

  const parts = [];
  if (batteryText) parts.push(`Battery ${batteryText}`);
  if (wifiText) parts.push(wifiText);

  return {
    batteryText,
    wifiText,
    badgeText: parts.join(" · "),
  };
}

function enrichOnlineDevices(devices) {
  if (!Array.isArray(devices)) return [];
  return devices.map((dev) => {
    const formatted = formatDeviceTelemetry(dev);
    return {
      ...dev,
      telemetrySummary: formatted.badgeText,
    };
  });
}

module.exports = {
  formatDeviceTelemetry,
  enrichOnlineDevices,
};
