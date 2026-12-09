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
  registerFirstDevice: () => ipcRenderer.invoke("beru:register-first-device"),
  generatePairingCode: () => ipcRenderer.invoke("beru:generate-pairing-code"),
  pairWithCode: (code) => ipcRenderer.invoke("beru:pair-with-code", code),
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
  uploadFile: (filePath, toDevice) => ipcRenderer.invoke("beru:upload-file", { filePath, toDevice }),
  toggleVoice: () => ipcRenderer.invoke("beru:toggle-voice"),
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
  }
});
