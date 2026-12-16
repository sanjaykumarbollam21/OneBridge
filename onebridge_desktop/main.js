/**
 * Beru Desktop - Main Electron Process (Phases 1-8 + UX_SPEC v1.0)
 * Enforces secure storage for device tokens via Electron safeStorage.
 * Sandboxed renderer communicates through isolated preload bridge without access to raw tokens.
 * Single WebSocket router multiplexes commands, notifications, calls, clipboard, wake, and handover.
 */

const { app, BrowserWindow, ipcMain, safeStorage, shell, Notification, clipboard, screen, dialog } = require("electron");
const path = require("path");
const fs = require("fs");
const os = require("os");
const WebSocket = require("ws");
const { v4: uuidv4 } = require("uuid");
const QRCode = require("qrcode");

const { DesktopLifecycleManager } = require("./updater");
const { resolveHubUrlEnv } = require("./env_config");
const { enrichOnlineDevices } = require("./device_telemetry");
const { DEFAULT_OVERLAY_SIZE, clampOverlayPosition } = require("./overlay_bounds");
const {
  normalizeHubUrl,
  testHubHealth,
  registerFirstDevice,
  pairWithCode,
  requestPairingCode,
  startDesktopPairingSession,
  pollDesktopPairingSession,
  isPrivateLanHttpUrl,
  recoverLocalHubUrlIfMoved
} = require("./registration_client");
const DesktopClipboardWatcher = require("./clipboard/clipboard_watcher");
const DesktopHandoverClient = require("./handover/handover_client");
const DesktopFileIndex = require("./files/file_index");
const DesktopTransferClient = require("./files/transfer_client");
const DesktopSkillExecutor = require("./skills/desktop_skills");
const DesktopNotificationClient = require("./notifications/notification_client");
const DesktopCallOverlayController = require("./calls/call_overlay");
const AudioCapture = require("./voice/audio_capture");
const TTSPlayer = require("./voice/tts_player");
const DesktopVoiceClient = require("./voice/voice_client");
const HotkeyManager = require("./voice/hotkey");
const { PersonalizationViewController } = require("./settings/personalization_view");
const { buildMirrorStopPayload } = require("./mirror_helper");

const WINDOWS_CAPABILITIES = [
  "lock",
  "lock_device",
  "ping",
  "volume",
  "set_volume",
  "open_app",
  "set_timer",
  "set_reminder",
  "media_control",
  "toggle_dnd",
  "quick_settings",
  "web_search",
  "open_website",
  "pc_file_and_system",
  "find_file",
  "send_file",
  "copy_to_device",
  "paste_from_device",
  "continue_on_device",
  "read_notifications"
];

let mainWindow = null;
let overlayWindow = null;
let wsClient = null;
let reconnectTimer = null;
let reconnectAttempts = 0;
let commandTimeoutTimer = null;
let pairingExpiryTimer = null;
let desktopSessionPollTimer = null;
let clipboardPollTimer = null;

let appState = {
  hubUrl: resolveHubUrlEnv(),
  deviceId: "",
  isRegistered: false,
  deviceRevoked: false,
  connectionStatus: "offline", // connected, reconnecting, offline
  pairingCode: "",
  pairingQrDataUrl: "",
  onlineDevices: [],
  commandStatus: "",
  pendingCommandId: null,
  pendingConfirm: null,
  orbState: "idle", // idle, listening, thinking, confirming, executing, speaking, error, disabled
  lastTranscript: "",
  lastReply: "",
  notifications: [],
  activeCall: null,
  callNotice: "",
  notifNotice: "",
  clipboardSyncEnabled: true,
  speechLanguage: "auto",
  overlayPosition: null,
  hotkeyLabel: "Super+Alt+B",
  transfers: [],
  mirrorSession: null,
  activityLog: []
};

const wsWrapper = {
  send: (data) => {
    if (wsClient && wsClient.readyState === WebSocket.OPEN) {
      wsClient.send(data);
    }
  }
};

let clipboardWatcher = null;
let handoverClient = null;
let fileIndex = null;
let skillExecutor = null;
let notificationClient = new DesktopNotificationClient();
let callOverlay = new DesktopCallOverlayController();
let audioCapture = null;
let ttsPlayer = null;
let voiceClient = null;
let hotkeyManager = null;

function getAuthFilePath() {
  return path.join(app.getPath("userData"), "onebridge_auth.enc");
}

function getLegacyAuthFilePath() {
  return path.join(app.getPath("userData"), "beru_auth.enc");
}

function getSettingsFilePath() {
  return path.join(app.getPath("userData"), "onebridge_settings.json");
}

function normalizeSpeechLanguage(lang) {
  const clean = String(lang || "auto").trim().toLowerCase();
  return ["auto", "en", "hi", "te"].includes(clean) ? clean : "auto";
}

function loadDesktopSettings() {
  try {
    const settingsPath = getSettingsFilePath();
    if (!fs.existsSync(settingsPath)) return;
    const parsed = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
    if (parsed && parsed.speechLanguage) {
      appState.speechLanguage = normalizeSpeechLanguage(parsed.speechLanguage);
    }
    if (
      parsed &&
      parsed.overlayPosition &&
      typeof parsed.overlayPosition === "object" &&
      Number.isFinite(parsed.overlayPosition.x) &&
      Number.isFinite(parsed.overlayPosition.y)
    ) {
      appState.overlayPosition = {
        x: Math.round(parsed.overlayPosition.x),
        y: Math.round(parsed.overlayPosition.y)
      };
    }
  } catch (e) {
    console.error("[Main] Error reading desktop settings:", e && e.code ? e.code : "read_error");
  }
}

function saveDesktopSettings() {
  try {
    const settingsPath = getSettingsFilePath();
    fs.writeFileSync(
      settingsPath,
      JSON.stringify({
        speechLanguage: appState.speechLanguage,
        overlayPosition: appState.overlayPosition
      }),
      "utf-8"
    );
  } catch (e) {
    console.error("[Main] Error saving desktop settings:", e && e.code ? e.code : "write_error");
  }
}

function saveToken(token, deviceId) {
  try {
    const authPath = getAuthFilePath();
    const payload = JSON.stringify({ token, deviceId, hubUrl: appState.hubUrl });
    const data = safeStorage.isEncryptionAvailable()
      ? safeStorage.encryptString(payload)
      : Buffer.from(payload, "utf-8");
    fs.writeFileSync(authPath, data);
    appState.deviceId = deviceId;
    appState.isRegistered = true;
    appState.deviceRevoked = false;
    if (clipboardWatcher) clipboardWatcher.deviceId = deviceId;
    if (handoverClient) handoverClient.deviceId = deviceId;
    if (voiceClient) voiceClient.setCredentials(appState.hubUrl, token);
  } catch (e) {
    console.error("[Main] Error saving token:", e);
  }
}

function loadToken() {
  try {
    const authPath = getAuthFilePath();
    const legacyPath = getLegacyAuthFilePath();
    const targetPath = fs.existsSync(authPath) ? authPath : (fs.existsSync(legacyPath) ? legacyPath : null);
    if (!targetPath) return null;
    const raw = fs.readFileSync(targetPath);
    const str = safeStorage.isEncryptionAvailable()
      ? safeStorage.decryptString(raw)
      : raw.toString("utf-8");
    const parsed = JSON.parse(str);
    appState.deviceId = parsed.deviceId || "";
    if (!appState.hubUrl && parsed.hubUrl) appState.hubUrl = parsed.hubUrl;
    appState.isRegistered = !!parsed.token;
    if (clipboardWatcher) clipboardWatcher.deviceId = appState.deviceId;
    if (handoverClient) handoverClient.deviceId = appState.deviceId;
    // Migrate legacy beru_auth.enc -> onebridge_auth.enc once so paired PCs stay signed in
    if (targetPath === legacyPath && parsed.token) {
      saveToken(parsed.token, appState.deviceId);
    }
    return parsed.token;
  } catch (e) {
    console.error("[Main] Error reading stored token:", e);
    return null;
  }
}

function clearToken(revoked = false) {
  try {
    const authPath = getAuthFilePath();
    const legacyPath = getLegacyAuthFilePath();
    if (fs.existsSync(authPath)) fs.unlinkSync(authPath);
    if (fs.existsSync(legacyPath)) fs.unlinkSync(legacyPath);
    appState.deviceId = "";
    appState.isRegistered = false;
    appState.deviceRevoked = revoked;
    clearPairingState();
    appState.onlineDevices = [];
    appState.connectionStatus = "offline";
    if (clipboardWatcher) clipboardWatcher.deviceId = "";
    if (handoverClient) handoverClient.deviceId = "";
    if (voiceClient) voiceClient.setCredentials(appState.hubUrl, "");
    if (reconnectTimer) clearTimeout(reconnectTimer);
    pushStateToRenderer();
  } catch (e) {
    console.error("[Main] Error clearing stored token:", e);
  }
}

function clearPairingState() {
  appState.pairingCode = "";
  appState.pairingQrDataUrl = "";
  if (pairingExpiryTimer) {
    clearTimeout(pairingExpiryTimer);
    pairingExpiryTimer = null;
  }
}

function addActivity(title, detail) {
  appState.activityLog.unshift({ title, detail, time: new Date().toLocaleTimeString() });
  if (appState.activityLog.length > 25) appState.activityLog.length = 25;
}

function buildRendererState() {
  return {
    hubUrl: appState.hubUrl,
    deviceId: appState.deviceId,
    isRegistered: appState.isRegistered,
    deviceRevoked: appState.deviceRevoked,
    connectionStatus: appState.connectionStatus,
    pairingCode: appState.pairingCode,
    pairingQrDataUrl: appState.pairingQrDataUrl,
    onlineDevices: appState.onlineDevices,
    commandStatus: appState.commandStatus,
    pendingConfirm: appState.pendingConfirm,
    orbState: appState.orbState,
    lastTranscript: appState.lastTranscript,
    lastReply: appState.lastReply,
    notifications: notificationClient.notifications,
    activeCall: callOverlay.activeCall,
    callNotice: callOverlay.statusNotice,
    notifNotice: notificationClient.lastNotice,
    clipboardSyncEnabled: appState.clipboardSyncEnabled,
    speechLanguage: appState.speechLanguage,
    hotkeyLabel: appState.hotkeyLabel,
    transfers: appState.transfers,
    mirrorSession: appState.mirrorSession,
    activityLog: appState.activityLog
  };
}

function pushStateToRenderer() {
  const snapshot = buildRendererState();
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send("onebridge:state-changed", snapshot);
  }
  if (overlayWindow && !overlayWindow.isDestroyed()) {
    overlayWindow.webContents.send("onebridge:state-changed", snapshot);
  }
}

let overlayMoveTimer = null;

function showOverlayWindow() {
  if (!overlayWindow || overlayWindow.isDestroyed()) {
    const disp = appState.overlayPosition
      ? screen.getDisplayNearestPoint(appState.overlayPosition)
      : screen.getPrimaryDisplay();
    const w = DEFAULT_OVERLAY_SIZE.width;
    const h = DEFAULT_OVERLAY_SIZE.height;
    const pos = clampOverlayPosition(appState.overlayPosition, disp.workArea, { width: w, height: h });
    appState.overlayPosition = { x: pos.x, y: pos.y };
    overlayWindow = new BrowserWindow({
      width: w,
      height: h,
      x: pos.x,
      y: pos.y,
      frame: false,
      transparent: true,
      alwaysOnTop: true,
      resizable: false,
      skipTaskbar: true,
      show: false,
      webPreferences: {
        contextIsolation: true,
        nodeIntegration: false,
        sandbox: true,
        preload: path.join(__dirname, "preload.js")
      }
    });
    overlayWindow.loadFile(path.join(__dirname, "renderer", "overlay.html"));
    overlayWindow.on("moved", () => {
      if (!overlayWindow || overlayWindow.isDestroyed()) return;
      if (overlayMoveTimer) clearTimeout(overlayMoveTimer);
      overlayMoveTimer = setTimeout(() => {
        if (!overlayWindow || overlayWindow.isDestroyed()) return;
        const bounds = overlayWindow.getBounds();
        const matchDisp = screen.getDisplayMatching(bounds);
        const clamped = clampOverlayPosition(
          { x: bounds.x, y: bounds.y },
          matchDisp.workArea,
          { width: bounds.width, height: bounds.height }
        );
        if (clamped.x !== bounds.x || clamped.y !== bounds.y) {
          overlayWindow.setPosition(clamped.x, clamped.y);
        }
        appState.overlayPosition = { x: clamped.x, y: clamped.y };
        saveDesktopSettings();
      }, 120);
    });
    overlayWindow.on("closed", () => {
      if (overlayMoveTimer) {
        clearTimeout(overlayMoveTimer);
        overlayMoveTimer = null;
      }
      overlayWindow = null;
    });
  } else if (appState.overlayPosition) {
    const bounds = overlayWindow.getBounds();
    const disp = screen.getDisplayNearestPoint(appState.overlayPosition);
    const clamped = clampOverlayPosition(appState.overlayPosition, disp.workArea, {
      width: bounds.width,
      height: bounds.height
    });
    overlayWindow.setPosition(clamped.x, clamped.y);
  }
  if (!overlayWindow.isVisible()) {
    overlayWindow.showInactive();
  }
}

function hideOverlayWindow() {
  if (overlayWindow && !overlayWindow.isDestroyed() && overlayWindow.isVisible()) {
    overlayWindow.hide();
  }
}

// --- WebSocket & Ticket Flow ---

async function connectWebSocket(allowLocalRecovery = true) {
  const token = loadToken();
  if (!token || !appState.hubUrl) return;

  if (reconnectTimer) clearTimeout(reconnectTimer);
  appState.connectionStatus = reconnectAttempts > 0 ? "reconnecting" : "offline";
  pushStateToRenderer();

  try {
    const ticketRes = await fetch(`${appState.hubUrl}/auth/ticket`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${token}`,
        "Content-Type": "application/json"
      },
      signal: AbortSignal.timeout(5000)
    });

    if (!ticketRes.ok) {
      if (ticketRes.status === 401) {
        clearToken(true);
        return;
      }
      throw new Error(`Ticket failed: ${ticketRes.status}`);
    }

    const { ticket } = await ticketRes.json();
    const wsBaseUrl = appState.hubUrl.replace(/^http:/, "ws:").replace(/^https:/, "wss:");
    const wsUrl = `${wsBaseUrl}/ws?ticket=${ticket}&protocol_version=2.0`;

    if (wsClient) {
      try { wsClient.close(); } catch (_) {}
    }

    wsClient = new WebSocket(wsUrl);

    wsClient.on("open", () => {
      reconnectAttempts = 0;
      appState.connectionStatus = "connected";
      appState.orbState = "idle";
      pushStateToRenderer();
    });

    wsClient.on("message", (data) => handleWsMessage(data));

    wsClient.on("close", (code) => {
      if (code === 1008) {
        clearToken(true);
      } else {
        handleWsDisconnect();
      }
    });

    wsClient.on("unexpected-response", (_req, res) => {
      const statusCode = res ? res.statusCode : 0;
      console.error("[WS] Unexpected HTTP upgrade status:", statusCode);
      if (res && typeof res.resume === "function") res.resume();
      if (statusCode === 401 || statusCode === 403) {
        clearToken(true);
      } else {
        handleWsDisconnect();
      }
    });

    wsClient.on("error", (err) => {
      console.error("[WS] Error:", err && err.code ? err.code : "ws_error");
      handleWsDisconnect();
    });
  } catch (e) {
    const reason =
      e && (e.name === "TimeoutError" || e.code === 23)
        ? "timeout"
        : (e && e.code ? String(e.code) : "ws_connect_failed");
    console.error("[WS] Connection attempt failed:", reason);
    if (allowLocalRecovery && isPrivateLanHttpUrl(appState.hubUrl)) {
      const recovered = await recoverLocalHubUrlIfMoved(appState.hubUrl, {
        interfacesFn: () => os.networkInterfaces()
      });
      if (recovered && recovered !== appState.hubUrl) {
        console.log(`[WS] Local Hub detected at ${recovered}; updating Hub URL and reconnecting.`);
        appState.hubUrl = recovered;
        saveToken(token, appState.deviceId);
        return connectWebSocket(false);
      }
    }
    handleWsDisconnect();
  }
}

function handleWsDisconnect() {
  if (appState.mirrorSession) {
    const sid = appState.mirrorSession.sessionId;
    appState.mirrorSession = null;
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send("onebridge:mirror-signal", {
        type: "screen_mirror_stop",
        session_id: sid,
        reason: "disconnected"
      });
    }
  }
  if (!appState.isRegistered) return;
  appState.connectionStatus = "reconnecting";
  pushStateToRenderer();

  reconnectAttempts++;
  const baseDelay = Math.min(16, Math.pow(2, reconnectAttempts));
  const delaySec = baseDelay + Math.random() * 0.5 * baseDelay;

  if (reconnectTimer) clearTimeout(reconnectTimer);
  reconnectTimer = setTimeout(() => connectWebSocket(), delaySec * 1000);
}

// --- Main Message Router ---

function handleWsMessage(raw) {
  try {
    const msg = JSON.parse(raw.toString());
    const type = msg.type;

    if (type === "devices") {
      appState.onlineDevices = enrichOnlineDevices(msg.online || []);
      if (appState.pairingCode) clearPairingState();
      pushStateToRenderer();
    } else if (type === "notification_snapshot") {
      notificationClient.applySnapshot(msg.notifications || []);
      pushStateToRenderer();
    } else if (type === "notification_mirror") {
      notificationClient.upsertNotification(msg.notification);
      if (Notification.isSupported() && msg.notification) {
        new Notification({
          title: `${msg.notification.app_name || "Phone"}: ${msg.notification.title || ""}`,
          body: msg.notification.body || ""
        }).show();
      }
      pushStateToRenderer();
    } else if (type === "notification_dismissed") {
      notificationClient.removeNotification(msg.notification_id);
      pushStateToRenderer();
    } else if (type === "notification_action_status") {
      notificationClient.handleActionStatus(msg);
      pushStateToRenderer();
    } else if (type === "call_state") {
      callOverlay.handleCallState(msg);
      const isIncomingRinging =
        msg.state === "ringing" &&
        callOverlay.activeCall &&
        callOverlay.activeCall.direction !== "outgoing";
      if (isIncomingRinging) {
        showOverlayWindow();
        if (Notification.isSupported()) {
          new Notification({
            title: "Incoming Call",
            body: msg.caller_display || "Incoming call on phone"
          }).show();
        }
      } else if (msg.state === "ended") {
        hideOverlayWindow();
      }
      pushStateToRenderer();
    } else if (type === "call_action_status") {
      callOverlay.handleCallActionStatus(msg);
      pushStateToRenderer();
    } else if (type === "confirm_request") {
      appState.orbState = "confirming";
      appState.pendingConfirm = {
        confirmationId: msg.confirmation_id,
        level: msg.confirmation_level || "hard",
        skill: msg.skill,
        target: msg.target,
        params: msg.params || {},
        prompt: msg.prompt || "Confirm action?"
      };
      pushStateToRenderer();
    } else if (type === "clarify") {
      appState.orbState = "idle";
      appState.lastReply = msg.question || "";
      addActivity("OneBridge", appState.lastReply);
      pushStateToRenderer();
    } else if (type === "command_status") {
      if (msg.command_id && msg.command_id === appState.pendingCommandId) {
        if (commandTimeoutTimer) clearTimeout(commandTimeoutTimer);
        appState.commandStatus = msg.status || "unknown";
      } else {
        const ok = msg.status === "ok";
        const steps = (msg.data && msg.data.completed_steps) || [];
        const lastStepData = steps.length ? ((steps[steps.length - 1].result || {}).data || {}) : {};
        let replyText;
        if (msg.reply) {
          replyText = String(msg.reply);
        } else if (!ok) {
          replyText = msg.error || (msg.data && msg.data.error) || `Command ${msg.status}`;
        } else if (lastStepData.opened_whatsapp) {
          replyText = "Message is ready, tap send.";
        } else if (lastStepData.status_text === "opened panel") {
          replyText = `Opened ${lastStepData.setting || "settings"} panel.`;
        } else if (lastStepData.summary) {
          replyText = String(lastStepData.summary);
        } else if (lastStepData.launched || lastStepData.app_name) {
          replyText = `Opening ${lastStepData.app_name || lastStepData.launched}.`;
        } else {
          replyText = "Done.";
        }
        appState.orbState = ok ? "executing" : "error";
        appState.lastReply = replyText;
        addActivity("Command", appState.lastReply);
        setTimeout(() => {
          appState.orbState = "idle";
          pushStateToRenderer();
        }, 2000);
      }
      pushStateToRenderer();
    } else if (type === "execute") {
      handleExecuteCommand(msg);
    } else if (type === "clipboard_push" || type === "clipboard_update") {
      if (appState.clipboardSyncEnabled && clipboardWatcher) {
        clipboardWatcher.handleIncomingClipboardPush(msg);
        if (msg.text) clipboard.writeText(msg.text);
      }
    } else if (type === "handover_request") {
      if (handoverClient) handoverClient.handleHandoverRequest(msg);
    } else if (type === "handover_state") {
      if (handoverClient) handoverClient.handleHandoverState(msg);
      const url = msg.state && msg.state.url;
      if (url) shell.openExternal(url);
    } else if (type === "file_ready") {
      handleIncomingFileReady(msg);
    } else if (type === "file_ack") {
      const idx = appState.transfers.findIndex(t => t.id === msg.transfer_id);
      if (idx >= 0) {
        const fileName = appState.transfers[idx].name || "File";
        appState.transfers[idx] = { ...appState.transfers[idx], direction: "sent", status: "delivered", detail: "Delivered to phone" };
        addActivity("File Delivered", `${fileName} delivered to phone`);
        if (Notification.isSupported()) {
          new Notification({
            title: "File delivered",
            body: `${fileName} delivered to your phone.`
          }).show();
        }
        pushStateToRenderer();
      }
    } else if (
      type === "screen_mirror_status" ||
      type === "screen_mirror_offer" ||
      type === "screen_mirror_ice" ||
      type === "screen_mirror_stop"
    ) {
      if (type === "screen_mirror_status") {
        const st = String(msg.status || "");
        if (st === "pending_consent" || st === "active") {
          appState.mirrorSession = {
            sessionId: msg.session_id,
            status: st,
            sourceName: msg.source_name || "Phone",
            sourceDeviceId: msg.source_device_id || "",
            viewOnly: true
          };
        } else {
          appState.mirrorSession = null;
        }
      } else if (type === "screen_mirror_stop") {
        appState.mirrorSession = null;
      }
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send("onebridge:mirror-signal", msg);
      }
      pushStateToRenderer();
    }
  } catch (e) {
    console.error("[WS] Message routing error:", e);
  }
}

async function handleIncomingFileReady(msg) {
  const token = loadToken();
  if (!token || !appState.hubUrl) return;
  try {
    const client = new DesktopTransferClient(appState.hubUrl, token);
    const dest = await client.downloadAndVerifyFile(msg.transfer_id, msg.sha256, msg.name);
    const savedName = path.basename(dest);
    appState.transfers.unshift({ name: savedName, direction: "received", status: "received", detail: dest, path: dest });
    addActivity("File Received", `${savedName} saved to ${dest}`);
    if (Notification.isSupported()) {
      new Notification({
        title: "File received",
        body: `${savedName} saved to ${dest}`
      }).show();
    }
    pushStateToRenderer();
  } catch (e) {
    appState.transfers.unshift({ name: msg.name, status: "failed", error: e.message });
    pushStateToRenderer();
  }
}

async function handleExecuteCommand(msg) {
  const { command_id, action, params } = msg;
  const res = await skillExecutor.execute(action, params || {});
  addActivity(`Executed ${action}`, res.status);
  pushStateToRenderer();
  if (wsClient && wsClient.readyState === WebSocket.OPEN) {
    wsClient.send(JSON.stringify({
      type: "result",
      command_id: command_id,
      status: res.status,
      outcome: res.outcome || (res.result && res.result.status) || (res.status === "ok" ? "done" : "failed"),
      data: res.result || {},
      error: res.error || null
    }));
  }
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1080,
    height: 760,
    minWidth: 820,
    minHeight: 620,
    show: true,
    backgroundColor: "#1A120E",
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      preload: path.join(__dirname, "preload.js")
    }
  });

  mainWindow.loadFile(path.join(__dirname, "renderer", "index.html"));
  mainWindow.on("closed", () => { mainWindow = null; });
}

function getLocalDeviceName() {
  const host = os.hostname();
  return host ? `${host} (PC)` : "Windows PC";
}

// --- IPC Handlers ---

ipcMain.handle("onebridge:get-state", () => buildRendererState());

function stopDesktopSessionPoll() {
  if (desktopSessionPollTimer) {
    clearInterval(desktopSessionPollTimer);
    desktopSessionPollTimer = null;
  }
}

async function generateAndStorePairingQr(hubUrlArg, autoRefresh = false) {
  const token = loadToken();
  const targetHub = normalizeHubUrl(hubUrlArg, appState.hubUrl || "http://127.0.0.1:8000");
  if (!targetHub) {
    return { ok: false, error: "Please enter a valid Hub URL (e.g. http://127.0.0.1:8000)." };
  }
  appState.hubUrl = targetHub;

  if (token) {
    stopDesktopSessionPoll();
    const result = await requestPairingCode({ hubUrl: targetHub, token });
    if (!result.ok) {
      return result;
    }
    try {
      const code = result.code;
      appState.pairingCode = code;
      appState.pairingQrDataUrl = await QRCode.toDataURL(
        JSON.stringify({
          type: "pair_code",
          code,
          hub_url: targetHub,
          host_device_id: appState.deviceId || ""
        }),
        { width: 190, margin: 1, color: { dark: "#1A120E", light: "#FAF6F0" } }
      );
      if (pairingExpiryTimer) clearTimeout(pairingExpiryTimer);
      pairingExpiryTimer = setTimeout(() => {
        clearPairingState();
        pushStateToRenderer();
        if (autoRefresh && mainWindow && !mainWindow.isDestroyed()) {
          generateAndStorePairingQr(appState.hubUrl, true);
        }
      }, 55_000);
      pushStateToRenderer();
      return { ok: true, mode: "registered", code, qr: appState.pairingQrDataUrl };
    } catch (e) {
      return { ok: false, error: e.message };
    }
  }

  // Unregistered Desktop: request a short-lived desktop pairing session QR so an
  // already-registered mobile app can scan Desktop's QR immediately.
  stopDesktopSessionPoll();
  const sessRes = await startDesktopPairingSession({
    hubUrl: targetHub,
    deviceName: getLocalDeviceName(),
    capabilities: WINDOWS_CAPABILITIES
  });
  if (!sessRes.ok) {
    return sessRes;
  }

  try {
    appState.pairingCode = sessRes.session_id;
    appState.pairingQrDataUrl = await QRCode.toDataURL(
      JSON.stringify({
        type: "desktop_link",
        session_id: sessRes.session_id,
        hub_url: sessRes.hubUrl
      }),
      { width: 190, margin: 1, color: { dark: "#1A120E", light: "#FAF6F0" } }
    );
    if (pairingExpiryTimer) clearTimeout(pairingExpiryTimer);
    pairingExpiryTimer = setTimeout(() => {
      stopDesktopSessionPoll();
      clearPairingState();
      pushStateToRenderer();
      if (autoRefresh && !appState.isRegistered && mainWindow && !mainWindow.isDestroyed()) {
        generateAndStorePairingQr(appState.hubUrl, true);
      }
    }, 55_000);

    desktopSessionPollTimer = setInterval(async () => {
      if (appState.isRegistered) {
        stopDesktopSessionPoll();
        return;
      }
      const poll = await pollDesktopPairingSession({
        hubUrl: sessRes.hubUrl,
        sessionId: sessRes.session_id,
        pollSecret: sessRes.poll_secret
      });
      if (poll.ok && poll.status === "paired" && poll.token) {
        stopDesktopSessionPoll();
        if (pairingExpiryTimer) clearTimeout(pairingExpiryTimer);
        saveToken(poll.token, poll.device_id);
        addActivity("Device Paired", `Paired ${getLocalDeviceName()} via phone QR scan`);
        pushStateToRenderer();
        connectWebSocket();
      } else if (!poll.ok && poll.expired) {
        stopDesktopSessionPoll();
      }
    }, 2000);

    pushStateToRenderer();
    return { ok: true, mode: "desktop_link", code: sessRes.session_id, qr: appState.pairingQrDataUrl };
  } catch (e) {
    return { ok: false, error: e.message };
  }
}

ipcMain.handle("onebridge:set-hub-url", (event, url) => {
  const clean = normalizeHubUrl(url);
  if (!clean) {
    return { ok: false, error: "Please enter a valid Hub URL (e.g. http://127.0.0.1:8000)." };
  }
  appState.hubUrl = clean;
  if (voiceClient) voiceClient.setCredentials(appState.hubUrl, loadToken() || "");
  pushStateToRenderer();
  if (appState.isRegistered) connectWebSocket();
  return { ok: true, hubUrl: clean };
});

ipcMain.handle("onebridge:test-hub-health", async (event, url) => {
  const result = await testHubHealth({ hubUrl: url, fallbackUrl: appState.hubUrl });
  if (result.ok) {
    appState.hubUrl = result.hubUrl;
    if (voiceClient) voiceClient.setCredentials(appState.hubUrl, loadToken() || "");
    pushStateToRenderer();
  }
  return result;
});

ipcMain.handle("onebridge:register-first-device", async (event, hubUrlArg) => {
  stopDesktopSessionPoll();
  const result = await registerFirstDevice({
    hubUrl: hubUrlArg,
    fallbackUrl: appState.hubUrl,
    deviceName: getLocalDeviceName(),
    capabilities: WINDOWS_CAPABILITIES
  });
  if (!result.ok) {
    addActivity("Registration Failed", result.error);
    pushStateToRenderer();
    return result;
  }
  appState.hubUrl = result.hubUrl;
  saveToken(result.token, result.device_id);
  addActivity("Device Registered", `Registered ${getLocalDeviceName()}`);
  pushStateToRenderer();
  connectWebSocket();
  return { ok: true, hubUrl: result.hubUrl, deviceId: result.device_id };
});

ipcMain.handle("onebridge:ensure-pairing-qr", async (event, hubUrlArg) => {
  if (appState.pairingCode && appState.pairingQrDataUrl) {
    return { ok: true, code: appState.pairingCode, qr: appState.pairingQrDataUrl };
  }
  return generateAndStorePairingQr(hubUrlArg || appState.hubUrl, false);
});

ipcMain.handle("onebridge:generate-pairing-code", async (event, hubUrlArg) => {
  return generateAndStorePairingQr(hubUrlArg || appState.hubUrl, false);
});

ipcMain.handle("onebridge:clear-pairing-qr", () => {
  stopDesktopSessionPoll();
  if (pairingExpiryTimer) clearTimeout(pairingExpiryTimer);
  clearPairingState();
  pushStateToRenderer();
  return { ok: true };
});

ipcMain.handle("onebridge:pair-with-code", async (event, payload) => {
  stopDesktopSessionPoll();
  const code = typeof payload === "object" && payload !== null ? payload.code : payload;
  const hubUrlArg = typeof payload === "object" && payload !== null ? payload.hubUrl : undefined;
  const result = await pairWithCode({
    hubUrl: hubUrlArg,
    fallbackUrl: appState.hubUrl,
    code,
    deviceName: getLocalDeviceName(),
    capabilities: WINDOWS_CAPABILITIES
  });
  if (!result.ok) {
    addActivity("Pairing Failed", result.error);
    pushStateToRenderer();
    return result;
  }
  appState.hubUrl = result.hubUrl;
  saveToken(result.token, result.device_id);
  addActivity("Device Paired", `Paired ${getLocalDeviceName()}`);
  pushStateToRenderer();
  connectWebSocket();
  return { ok: true, hubUrl: result.hubUrl, deviceId: result.device_id };
});

ipcMain.handle("onebridge:revoke-device", async (event, deviceId) => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false, error: "Not registered" };
  try {
    const res = await fetch(`${appState.hubUrl}/devices/${deviceId}`, {
      method: "DELETE",
      headers: { "Authorization": `Bearer ${token}` },
      signal: AbortSignal.timeout(5000)
    });
    if (!res.ok) throw new Error(await res.text());
    return { ok: true };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle("onebridge:reset-auth", () => {
  stopDesktopSessionPoll();
  if (pairingExpiryTimer) clearTimeout(pairingExpiryTimer);
  if (wsClient) {
    try { wsClient.close(); } catch (_) {}
  }
  clearToken(false);
  return { ok: true };
});

ipcMain.handle("onebridge:send-command", (event, { target, action, params }) => {
  if (!wsClient || wsClient.readyState !== WebSocket.OPEN) {
    return { ok: false, error: "WebSocket offline" };
  }
  const cmdId = uuidv4();
  appState.pendingCommandId = cmdId;
  appState.commandStatus = "sending...";
  pushStateToRenderer();

  if (commandTimeoutTimer) clearTimeout(commandTimeoutTimer);
  commandTimeoutTimer = setTimeout(() => {
    if (appState.pendingCommandId === cmdId && appState.commandStatus === "sending...") {
      appState.commandStatus = "timeout";
      pushStateToRenderer();
    }
  }, 10000);

  wsClient.send(JSON.stringify({
    type: "command",
    id: cmdId,
    target,
    action,
    params: params || {}
  }));
  return { ok: true, commandId: cmdId };
});

ipcMain.handle("onebridge:text-command", async (event, text) => {
  if (!text || !text.trim()) return { ok: false };
  addActivity("You", text.trim());
  appState.orbState = "thinking";
  pushStateToRenderer();
  if (wsClient && wsClient.readyState === WebSocket.OPEN) {
    wsClient.send(JSON.stringify({ type: "text_command", text: text.trim() }));
    return { ok: true };
  }
  return { ok: false, error: "WebSocket offline" };
});

ipcMain.handle("onebridge:confirm-action", (event, confirmationId) => {
  appState.pendingConfirm = null;
  appState.orbState = "executing";
  pushStateToRenderer();
  if (wsClient && wsClient.readyState === WebSocket.OPEN) {
    wsClient.send(JSON.stringify({ type: "confirm", confirmation_id: confirmationId }));
  }
  return { ok: true };
});

ipcMain.handle("onebridge:cancel-action", (event, confirmationId) => {
  appState.pendingConfirm = null;
  appState.orbState = "idle";
  pushStateToRenderer();
  if (wsClient && wsClient.readyState === WebSocket.OPEN) {
    wsClient.send(JSON.stringify({ type: "cancel", confirmation_id: confirmationId }));
  }
  return { ok: true };
});

ipcMain.handle("onebridge:notification-action", async (event, { notifId, action, replyText }) => {
  const token = loadToken();
  const res = await notificationClient.sendAction(appState.hubUrl, token, notifId, action, replyText);
  pushStateToRenderer();
  return res;
});

ipcMain.handle("onebridge:clear-notifications", async () => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false };
  await fetch(`${appState.hubUrl}/notifications`, {
    method: "DELETE",
    headers: { "Authorization": `Bearer ${token}` }
  });
  notificationClient.applySnapshot([]);
  pushStateToRenderer();
  return { ok: true };
});

ipcMain.handle("onebridge:call-action", async (event, action) => {
  const token = loadToken();
  const res = await callOverlay.dispatchCallAction(appState.hubUrl, token, action);
  pushStateToRenderer();
  return res;
});

ipcMain.handle("onebridge:choose-file", async () => {
  try {
    const res = await dialog.showOpenDialog(mainWindow || undefined, {
      properties: ["openFile"],
      title: "Choose file to send to phone"
    });
    if (res.canceled || !res.filePaths || !res.filePaths.length) {
      return { ok: false, canceled: true };
    }
    return { ok: true, filePath: res.filePaths[0] };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle("onebridge:upload-file", async (event, { filePath, toDevice }) => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false, error: "Not connected" };
  try {
    const client = new DesktopTransferClient(appState.hubUrl, token);
    const id = await client.uploadFile(filePath, toDevice || "android");
    appState.transfers.unshift({ name: path.basename(filePath), direction: "sent", status: "sent", detail: "Sent to phone", id });
    addActivity("File Sent", path.basename(filePath));
    pushStateToRenderer();
    return { ok: true, transferId: id };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle("onebridge:open-transfer-location", async (_event, filePath) => {
  const clean = String(filePath || "").trim();
  if (!clean) return { ok: false, error: "Missing file path" };
  try {
    if (fs.existsSync(clean)) {
      shell.showItemInFolder(clean);
      return { ok: true };
    }
    const dir = path.dirname(clean);
    if (dir && fs.existsSync(dir)) {
      const err = await shell.openPath(dir);
      return { ok: !err, error: err || null };
    }
    return { ok: false, error: "File location not found" };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle("onebridge:toggle-voice", () => {
  if (hotkeyManager) {
    hotkeyManager.toggleVoice();
  }
  return { ok: true };
});

ipcMain.handle("onebridge:hide-overlay", () => {
  hideOverlayWindow();
  return { ok: true };
});

ipcMain.on("onebridge:audio-error", (_event, errDetail) => {
  if (hotkeyManager) hotkeyManager.reset();
  if (voiceClient && voiceClient.isBusy) {
    voiceClient.cancelSession();
  }
  appState.orbState = "error";
  const detailLow = String(errDetail || "").toLowerCase();
  appState.lastReply = detailLow.includes("permission") || detailLow.includes("notallowed")
    ? "Microphone permission denied. Allow microphone access in Windows Settings."
    : "Microphone unavailable. Check your Windows audio input device.";
  pushStateToRenderer();
});

ipcMain.on("onebridge:tts-state", (_event, active) => {
  if (ttsPlayer) {
    ttsPlayer.setSpeechActive(!!active);
  }
});

ipcMain.on("onebridge:audio-chunk", (_event, arrayBuffer) => {
  if (audioCapture && audioCapture.isCapturing && arrayBuffer) {
    audioCapture.pushChunk(Buffer.from(arrayBuffer));
  }
});

ipcMain.handle("onebridge:toggle-clipboard", (event, enabled) => {
  appState.clipboardSyncEnabled = !!enabled;
  pushStateToRenderer();
  return { ok: true };
});

ipcMain.handle("onebridge:get-personalization", async () => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false, error: "Not connected" };
  try {
    const ctrl = new PersonalizationViewController(appState.hubUrl, token);
    const data = await ctrl.loadAll();
    let quota = null;
    try {
      const qRes = await fetch(`${appState.hubUrl}/sms/quota`, { headers: { "Authorization": `Bearer ${token}` } });
      if (qRes.ok) quota = await qRes.json();
    } catch (_) {}
    return { ok: true, data, quota };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle("onebridge:set-preference", async (event, { key, value }) => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false };
  const ctrl = new PersonalizationViewController(appState.hubUrl, token);
  await ctrl.setPreference(key, value);
  return { ok: true };
});

ipcMain.handle("onebridge:set-speech-language", async (_event, language) => {
  const clean = normalizeSpeechLanguage(language);
  appState.speechLanguage = clean;
  saveDesktopSettings();
  if (voiceClient) voiceClient.setLanguage(clean);
  pushStateToRenderer();
  const token = loadToken();
  if (token && appState.hubUrl) {
    try {
      const ctrl = new PersonalizationViewController(appState.hubUrl, token);
      await ctrl.setPreference("speech_language", clean);
    } catch (_) {}
  }
  return { ok: true, language: clean };
});

ipcMain.handle("onebridge:delete-fact", async (event, factId) => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false };
  const ctrl = new PersonalizationViewController(appState.hubUrl, token);
  await ctrl.deleteFact(factId);
  return { ok: true };
});

ipcMain.handle("onebridge:delete-routine", async (event, name) => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false };
  const ctrl = new PersonalizationViewController(appState.hubUrl, token);
  await ctrl.deleteRoutine(name);
  return { ok: true };
});

ipcMain.handle("onebridge:reset-personalization", async () => {
  const token = loadToken();
  if (!token || !appState.hubUrl) return { ok: false, error: "Not connected" };
  const ctrl = new PersonalizationViewController(appState.hubUrl, token);
  await ctrl.resetAll();
  return { ok: true };
});

ipcMain.handle("onebridge:mirror-request", (_event, { targetDeviceId } = {}) => {
  if (!wsClient || wsClient.readyState !== WebSocket.OPEN) {
    return { ok: false, error: "Not connected to Hub" };
  }
  wsClient.send(JSON.stringify({
    type: "screen_mirror_request",
    target_device_id: targetDeviceId || ""
  }));
  return { ok: true };
});

ipcMain.handle("onebridge:mirror-stop", (_event, { sessionId, reason } = {}) => {
  const sid = sessionId || (appState.mirrorSession && appState.mirrorSession.sessionId) || "";
  appState.mirrorSession = null;
  if (wsClient && wsClient.readyState === WebSocket.OPEN && sid) {
    wsClient.send(JSON.stringify(buildMirrorStopPayload(sid, reason || "viewer_closed")));
  }
  pushStateToRenderer();
  return { ok: true };
});

ipcMain.handle("onebridge:mirror-answer", (_event, { sessionId, sdp } = {}) => {
  if (!wsClient || wsClient.readyState !== WebSocket.OPEN || !sessionId || !sdp) {
    return { ok: false };
  }
  wsClient.send(JSON.stringify({
    type: "screen_mirror_answer",
    session_id: sessionId,
    sdp
  }));
  return { ok: true };
});

ipcMain.handle("onebridge:mirror-ice", (_event, { sessionId, candidate, sdpMid, sdpMLineIndex } = {}) => {
  if (!wsClient || wsClient.readyState !== WebSocket.OPEN || !sessionId || !candidate) {
    return { ok: false };
  }
  wsClient.send(JSON.stringify({
    type: "screen_mirror_ice",
    session_id: sessionId,
    candidate,
    sdpMid: sdpMid || "0",
    sdpMLineIndex: Number.isInteger(sdpMLineIndex) ? sdpMLineIndex : 0
  }));
  return { ok: true };
});

app.whenReady().then(() => {
  fileIndex = new DesktopFileIndex();
  skillExecutor = new DesktopSkillExecutor({
    fileIndex,
    openExternal: (url) => shell.openExternal(url),
    openPath: (targetPath) => shell.openPath(targetPath),
    onNotify: (title, body) => {
      if (Notification.isSupported()) new Notification({ title, body }).show();
    }
  });
  clipboardWatcher = new DesktopClipboardWatcher(wsWrapper, appState.deviceId);
  handoverClient = new DesktopHandoverClient(wsWrapper, appState.deviceId);
  audioCapture = new AudioCapture();
  audioCapture.on("started", () => {
    appState.orbState = "listening";
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send("onebridge:audio-control", true);
    }
    showOverlayWindow();
    pushStateToRenderer();
  });
  audioCapture.on("stopped", () => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send("onebridge:audio-control", false);
    }
  });
  ttsPlayer = new TTSPlayer({
    onSpeak: (text) => {
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send("onebridge:speak-tts", text);
      }
    },
    onPlayChunk: (chunk) => {
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send("onebridge:play-pcm", chunk);
      }
    }
  });

  loadDesktopSettings();
  const token = loadToken();
  voiceClient = new DesktopVoiceClient(
    appState.hubUrl || "http://127.0.0.1:8000",
    token || "",
    audioCapture,
    ttsPlayer,
    appState.speechLanguage
  );
  voiceClient.onEvent = (msg) => {
    if (msg.type === "connecting" || msg.type === "listening") {
      appState.orbState = "listening";
      showOverlayWindow();
    } else if (msg.type === "thinking") {
      appState.orbState = "thinking";
    } else if (msg.type === "partial_transcript" || msg.type === "final_transcript") {
      appState.lastTranscript = msg.text || "";
    } else if (msg.type === "reply") {
      appState.lastReply = msg.text || "";
      appState.orbState = msg.expect_reply ? "listening" : "speaking";
    } else if (msg.type === "done") {
      appState.orbState = "idle";
      if (hotkeyManager) hotkeyManager.reset();
      if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send("onebridge:audio-control", false);
    } else if (msg.type === "error") {
      appState.orbState = "error";
      appState.lastReply = msg.message || "Voice error";
      if (hotkeyManager) hotkeyManager.reset();
      if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send("onebridge:audio-control", false);
    }
    pushStateToRenderer();
  };
  hotkeyManager = new HotkeyManager(
    voiceClient,
    "Super+Alt+B",
    "CommandOrControl+Shift+Space",
    undefined,
    (warnStr) => {
      appState.lastReply = warnStr;
      addActivity("Hotkey Warning", warnStr);
      if (Notification.isSupported()) {
        new Notification({ title: "OneBridge Hotkey Warning", body: warnStr }).show();
      }
    }
  );
  const hotkeyOk = hotkeyManager.register();
  appState.hotkeyLabel = hotkeyManager.activeShortcut || (hotkeyOk ? "Super+Alt+B" : "Unavailable");
  appState.hotkeyWarning = hotkeyManager.warning;

  // Poll desktop clipboard every 2s for cross-device sync (loop-prevented)
  let lastClip = "";
  clipboardPollTimer = setInterval(() => {
    if (!appState.clipboardSyncEnabled || !appState.isRegistered) return;
    const text = clipboard.readText();
    if (text && text !== lastClip) {
      lastClip = text;
      clipboardWatcher.onClipboardChanged(text);
    }
  }, 2000);

  createWindow();
  const lifecycle = new DesktopLifecycleManager(null);
  lifecycle.init();

  if (appState.isRegistered && appState.hubUrl) {
    connectWebSocket();
  }
});

app.on("will-quit", () => {
  stopDesktopSessionPoll();
  if (pairingExpiryTimer) clearTimeout(pairingExpiryTimer);
  if (hotkeyManager) hotkeyManager.unregister();
  if (clipboardPollTimer) clearInterval(clipboardPollTimer);
  if (overlayMoveTimer) clearTimeout(overlayMoveTimer);
});

app.on("window-all-closed", () => {
  if (process.platform !== "darwin") app.quit();
});

module.exports = {
  saveToken,
  loadToken
};
