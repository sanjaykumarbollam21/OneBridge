/**
 * Beru Desktop - Preload Script
 * Secure IPC bridge using contextIsolation: true, nodeIntegration: false.
 * Sensitive tokens and ticket requests remain strictly in the main process.
 */

const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("beruApi", {
  getInitialState: () => ipcRenderer.invoke("beru:get-state"),
  setHubUrl: (url) => ipcRenderer.invoke("beru:set-hub-url", url),
  testHubHealth: (url) => ipcRenderer.invoke("beru:test-hub-health", url),
  registerFirstDevice: (hubUrl) => ipcRenderer.invoke("beru:register-first-device", hubUrl),
  ensurePairingQr: (hubUrl) => ipcRenderer.invoke("beru:ensure-pairing-qr", hubUrl),
  generatePairingCode: (hubUrl) => ipcRenderer.invoke("beru:generate-pairing-code", hubUrl),
  clearPairingQr: () => ipcRenderer.invoke("beru:clear-pairing-qr"),
  pairWithCode: (code, hubUrl) => ipcRenderer.invoke("beru:pair-with-code", { code, hubUrl }),
  revokeDevice: (deviceId) => ipcRenderer.invoke("beru:revoke-device", deviceId),
  resetAuth: () => ipcRenderer.invoke("beru:reset-auth"),
  sendCommand: (target, action, params = {}) => ipcRenderer.invoke("beru:send-command", { target, action, params }),
  sendTextCommand: (text) => ipcRenderer.invoke("beru:text-command", text),
  confirmPending: (confirmationId) => ipcRenderer.invoke("beru:confirm-action", confirmationId),
  cancelPending: (confirmationId) => ipcRenderer.invoke("beru:cancel-action", confirmationId),
  notificationAction: (notifId, action, replyText = null) =>
    ipcRenderer.invoke("beru:notification-action", { notifId, action, replyText }),
  clearNotifications: () => ipcRenderer.invoke("beru:clear-notifications"),
  callAction: (action) => ipcRenderer.invoke("beru:call-action", action),
  chooseFile: () => ipcRenderer.invoke("beru:choose-file"),
  uploadFile: (filePath, toDevice) => ipcRenderer.invoke("beru:upload-file", { filePath, toDevice }),
  toggleVoice: () => ipcRenderer.invoke("beru:toggle-voice"),
  hideOverlay: () => ipcRenderer.invoke("beru:hide-overlay"),
  sendAudioChunk: (pcmArrayBuffer) => ipcRenderer.send("beru:audio-chunk", pcmArrayBuffer),
  reportAudioError: (errDetail) => ipcRenderer.send("beru:audio-error", errDetail),
  toggleClipboardSync: (enabled) => ipcRenderer.invoke("beru:toggle-clipboard", enabled),
  toggleWakeWord: (enabled) => ipcRenderer.invoke("beru:toggle-wake-word", enabled),
  getPersonalization: () => ipcRenderer.invoke("beru:get-personalization"),
  setPreference: (key, value) => ipcRenderer.invoke("beru:set-preference", { key, value }),
  deleteFact: (factId) => ipcRenderer.invoke("beru:delete-fact", factId),
  deleteRoutine: (name) => ipcRenderer.invoke("beru:delete-routine", name),
  resetPersonalization: () => ipcRenderer.invoke("beru:reset-personalization"),
  onStateChange: (callback) => {
    const handler = (event, data) => callback(data);
    ipcRenderer.on("beru:state-changed", handler);
    return () => ipcRenderer.removeListener("beru:state-changed", handler);
  },
  onAudioControl: (callback) => {
    const handler = (event, active) => callback(active);
    ipcRenderer.on("beru:audio-control", handler);
    return () => ipcRenderer.removeListener("beru:audio-control", handler);
  },
  onSpeakTts: (callback) => {
    const handler = (event, text) => callback(text);
    ipcRenderer.on("beru:speak-tts", handler);
    return () => ipcRenderer.removeListener("beru:speak-tts", handler);
  },
  onPlayPcm: (callback) => {
    const handler = (event, chunk) => callback(chunk);
    ipcRenderer.on("beru:play-pcm", handler);
    return () => ipcRenderer.removeListener("beru:play-pcm", handler);
  }
});
