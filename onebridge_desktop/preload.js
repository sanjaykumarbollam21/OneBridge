/**
 * Beru Desktop - Preload Script
 * Secure IPC bridge using contextIsolation: true, nodeIntegration: false.
 * Sensitive tokens and ticket requests remain strictly in the main process.
 */

const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("onebridgeApi", {
  getInitialState: () => ipcRenderer.invoke("onebridge:get-state"),
  setHubUrl: (url) => ipcRenderer.invoke("onebridge:set-hub-url", url),
  testHubHealth: (url) => ipcRenderer.invoke("onebridge:test-hub-health", url),
  registerFirstDevice: (hubUrl) => ipcRenderer.invoke("onebridge:register-first-device", hubUrl),
  ensurePairingQr: (hubUrl) => ipcRenderer.invoke("onebridge:ensure-pairing-qr", hubUrl),
  generatePairingCode: (hubUrl) => ipcRenderer.invoke("onebridge:generate-pairing-code", hubUrl),
  clearPairingQr: () => ipcRenderer.invoke("onebridge:clear-pairing-qr"),
  pairWithCode: (code, hubUrl) => ipcRenderer.invoke("onebridge:pair-with-code", { code, hubUrl }),
  revokeDevice: (deviceId) => ipcRenderer.invoke("onebridge:revoke-device", deviceId),
  resetAuth: () => ipcRenderer.invoke("onebridge:reset-auth"),
  sendCommand: (target, action, params = {}) => ipcRenderer.invoke("onebridge:send-command", { target, action, params }),
  sendTextCommand: (text) => ipcRenderer.invoke("onebridge:text-command", text),
  confirmPending: (confirmationId) => ipcRenderer.invoke("onebridge:confirm-action", confirmationId),
  cancelPending: (confirmationId) => ipcRenderer.invoke("onebridge:cancel-action", confirmationId),
  notificationAction: (notifId, action, replyText = null) =>
    ipcRenderer.invoke("onebridge:notification-action", { notifId, action, replyText }),
  clearNotifications: () => ipcRenderer.invoke("onebridge:clear-notifications"),
  callAction: (action) => ipcRenderer.invoke("onebridge:call-action", action),
  chooseFile: () => ipcRenderer.invoke("onebridge:choose-file"),
  uploadFile: (filePath, toDevice) => ipcRenderer.invoke("onebridge:upload-file", { filePath, toDevice }),
  openTransferLocation: (filePath) => ipcRenderer.invoke("onebridge:open-transfer-location", filePath),
  toggleVoice: () => ipcRenderer.invoke("onebridge:toggle-voice"),
  hideOverlay: () => ipcRenderer.invoke("onebridge:hide-overlay"),
  requestScreenMirror: (targetDeviceId) => ipcRenderer.invoke("onebridge:mirror-request", { targetDeviceId }),
  stopScreenMirror: (sessionId, reason = "viewer_closed") => ipcRenderer.invoke("onebridge:mirror-stop", { sessionId, reason }),
  sendMirrorAnswer: (sessionId, sdp) => ipcRenderer.invoke("onebridge:mirror-answer", { sessionId, sdp }),
  sendMirrorIce: (payload) => ipcRenderer.invoke("onebridge:mirror-ice", payload),
  onMirrorSignal: (callback) => {
    const handler = (_event, signal) => callback(signal);
    ipcRenderer.on("onebridge:mirror-signal", handler);
    return () => ipcRenderer.removeListener("onebridge:mirror-signal", handler);
  },
  sendAudioChunk: (pcmArrayBuffer) => ipcRenderer.send("onebridge:audio-chunk", pcmArrayBuffer),
  reportAudioError: (errDetail) => ipcRenderer.send("onebridge:audio-error", errDetail),
  reportTtsState: (active) => ipcRenderer.send("onebridge:tts-state", !!active),
  toggleClipboardSync: (enabled) => ipcRenderer.invoke("onebridge:toggle-clipboard", enabled),
  setSpeechLanguage: (language) => ipcRenderer.invoke("onebridge:set-speech-language", language),
  getPersonalization: () => ipcRenderer.invoke("onebridge:get-personalization"),
  setPreference: (key, value) => ipcRenderer.invoke("onebridge:set-preference", { key, value }),
  deleteFact: (factId) => ipcRenderer.invoke("onebridge:delete-fact", factId),
  deleteRoutine: (name) => ipcRenderer.invoke("onebridge:delete-routine", name),
  resetPersonalization: () => ipcRenderer.invoke("onebridge:reset-personalization"),
  onStateChange: (callback) => {
    const handler = (event, data) => callback(data);
    ipcRenderer.on("onebridge:state-changed", handler);
    return () => ipcRenderer.removeListener("onebridge:state-changed", handler);
  },
  onAudioControl: (callback) => {
    const handler = (event, active) => callback(active);
    ipcRenderer.on("onebridge:audio-control", handler);
    return () => ipcRenderer.removeListener("onebridge:audio-control", handler);
  },
  onSpeakTts: (callback) => {
    const handler = (event, text) => callback(text);
    ipcRenderer.on("onebridge:speak-tts", handler);
    return () => ipcRenderer.removeListener("onebridge:speak-tts", handler);
  },
  onPlayPcm: (callback) => {
    const handler = (event, chunk) => callback(chunk);
    ipcRenderer.on("onebridge:play-pcm", handler);
    return () => ipcRenderer.removeListener("onebridge:play-pcm", handler);
  }
});
