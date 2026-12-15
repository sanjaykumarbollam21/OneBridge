/**
 * Unit test for Beru Desktop modules.
 * Verifies module exports, instantiation, and core behaviors.
 */

const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");

// Test FileIndex
const DesktopFileIndex = require("../files/file_index");
const fileIndex = new DesktopFileIndex([__dirname]);
const results = fileIndex.findFile("test");
assert(Array.isArray(results), "FileIndex should return an array");
console.log("PASS: DesktopFileIndex verified");

// Test TransferClient (using temp directory so sandbox tests never touch user Downloads)
const DesktopTransferClient = require("../files/transfer_client");
const tempDownloadDir = path.join(os.tmpdir(), "onebridge_desktop_test_downloads");
const transferClient = new DesktopTransferClient("http://127.0.0.1:8000", "test-token", tempDownloadDir);
assert.strictEqual(transferClient.hubBaseUrl, "http://127.0.0.1:8000");
assert.strictEqual(transferClient.deriveMime("app-debug.apk"), "application/vnd.android.package-archive");
assert.strictEqual(transferClient.deriveMime("report.pdf"), "application/pdf");
const dupSeed = path.join(tempDownloadDir, "app-debug.apk");
fs.writeFileSync(dupSeed, "seed");
const uniqueDup = transferClient.resolveUniquePath("app-debug.apk");
assert.strictEqual(path.basename(uniqueDup), "app-debug (1).apk");
fs.unlinkSync(dupSeed);
const preloadSrc = fs.readFileSync(path.join(__dirname, "..", "preload.js"), "utf8");
const desktopMainSrc = fs.readFileSync(path.join(__dirname, "..", "main.js"), "utf8");
const desktopIndexSrc = fs.readFileSync(path.join(__dirname, "..", "renderer", "index.html"), "utf8");
assert.ok(preloadSrc.includes("openTransferLocation"));
assert.ok(desktopMainSrc.includes("onebridge:open-transfer-location") && desktopMainSrc.includes("Delivered to phone"));
assert.ok(desktopIndexSrc.includes("open-transfer-loc-btn") && desktopIndexSrc.includes("Open location"));
console.log("PASS: DesktopTransferClient verified");

// Test HandoverClient
const DesktopHandoverClient = require("../handover/handover_client");
const sentMsgs = [];
const mockWs = {
  send: (msg) => sentMsgs.push(JSON.parse(msg))
};
const handoverClient = new DesktopHandoverClient(mockWs, "test-pc", true);
handoverClient.handleHandoverRequest({
  handover_id: "ho-123",
  summary: "Open repo",
  context_type: "link",
  from_device: "phone"
});
assert.strictEqual(sentMsgs.length, 1);
assert.strictEqual(sentMsgs[0].type, "handover_accept");
console.log("PASS: DesktopHandoverClient verified");

// Verify Desktop wake-word is disabled and removed cleanly
assert.strictEqual(fs.existsSync(path.join(__dirname, "..", "wake")), false);
assert.ok(!preloadSrc.includes("toggleWakeWord"));
assert.ok(!desktopMainSrc.includes("DesktopWakeWordDetector"));
assert.ok(!desktopMainSrc.includes("toggle-wake-word"));
assert.ok(!desktopIndexSrc.includes('id="wakeToggle"'));
console.log("PASS: Desktop always-on wake word removed cleanly");

// Test AudioCapture and TTSPlayer
const AudioCapture = require("../voice/audio_capture");
const audioCapture = new AudioCapture();
assert.strictEqual(audioCapture.sampleRate, 16000);

let spokenText = "";
const TTSPlayer = require("../voice/tts_player");
const ttsPlayer = new TTSPlayer({ onSpeak: (t) => { spokenText = t; } });
assert.strictEqual(ttsPlayer.isPlaying, false);
ttsPlayer.speak("Hello");
assert.strictEqual(spokenText, "Hello");
assert.strictEqual(ttsPlayer.isActivePlayback, true);
ttsPlayer.stop();
assert.strictEqual(ttsPlayer.isActivePlayback, false);
console.log("PASS: AudioCapture and TTSPlayer verified");

// Test HotkeyManager: primary succeeds, fallback succeeds, and both fail (user-visible warning)
const HotkeyManager = require("../voice/hotkey");

const fakeShortcutPrimaryOk = {
  registered: [],
  register(accel) {
    this.registered.push(accel);
    return true;
  },
  unregister() {}
};
const hkPrimary = new HotkeyManager(
  { startSession() {}, endSession() {} },
  "Super+Alt+B",
  "CommandOrControl+Shift+Space",
  fakeShortcutPrimaryOk
);
assert.strictEqual(hkPrimary.register(), true);
assert.strictEqual(hkPrimary.conflictFallbackUsed, false);
assert.strictEqual(hkPrimary.activeShortcut, "Super+Alt+B");
assert.strictEqual(hkPrimary.warning, null);

const fakeShortcutFailPrimary = {
  registered: [],
  register(accel) {
    if (accel === "Super+Alt+B") return false;
    this.registered.push(accel);
    return true;
  },
  unregister() {}
};
const hk = new HotkeyManager(
  { startSession() {}, endSession() {} },
  "Super+Alt+B",
  "CommandOrControl+Shift+Space",
  fakeShortcutFailPrimary
);
assert.strictEqual(hk.register(), true);
assert.strictEqual(hk.conflictFallbackUsed, true);
assert.strictEqual(hk.activeShortcut, "CommandOrControl+Shift+Space");
assert.strictEqual(hk.warning, null);

let capturedWarning = null;
const fakeShortcutAllFail = {
  register() { return false; },
  unregister() {}
};
const hkFail = new HotkeyManager(
  { startSession() {}, endSession() {} },
  "Super+Alt+B",
  "CommandOrControl+Shift+Space",
  fakeShortcutAllFail,
  (w) => { capturedWarning = w; }
);
assert.strictEqual(hkFail.register(), false);
assert.strictEqual(hkFail.activeShortcut, null);
assert.strictEqual(hkFail.conflictFallbackUsed, false);
assert(hkFail.warning && hkFail.warning.includes("failed"), "Should set user-visible warning");
assert.strictEqual(capturedWarning, hkFail.warning);
console.log("PASS: HotkeyManager primary, fallback, and failure warning verified");

// Test DesktopClipboardWatcher loop prevention & 100 KB limit
const DesktopClipboardWatcher = require("../clipboard/clipboard_watcher");
const crypto = require("crypto");
const clipMsgs = [];
const clipWatcher = new DesktopClipboardWatcher({ send: (m) => clipMsgs.push(JSON.parse(m)) }, "test-pc");
clipWatcher.onClipboardChanged("hello world");
assert.strictEqual(clipMsgs.length, 1);
const phoneHash = crypto.createHash("sha256").update(Buffer.from("from phone", "utf-8")).digest("hex");
clipWatcher.handleIncomingClipboardPush({ text: "from phone", hash: phoneHash, from_device: "phone" });
clipWatcher.onClipboardChanged("from phone"); // same text/hash suppressed by loop prevention
clipWatcher.onClipboardChanged("x".repeat(120 * 1024)); // oversize ignored
assert.strictEqual(clipMsgs.length, 1);
console.log("PASS: DesktopClipboardWatcher verified");

// Test PersonalizationViewController
const { PersonalizationViewController } = require("../settings/personalization_view");
const pController = new PersonalizationViewController("http://127.0.0.1:8000", "test-token");
assert.strictEqual(pController.headers.Authorization, "Bearer test-token");
console.log("PASS: PersonalizationViewController verified");

// Test Phase 7 & 8 DesktopSkillExecutor, NotificationClient, CallOverlayController
(async () => {
  const DesktopSkillExecutor = require("../skills/desktop_skills");
  let openedUrl = "";
  const executor = new DesktopSkillExecutor({
    fileIndex,
    openExternal: async (url) => { openedUrl = url; }
  });
  const pingRes = await executor.execute("ping");
  assert.strictEqual(pingRes.status, "ok");
  assert.strictEqual(pingRes.result.pong, true);

  const searchRes = await executor.execute("web_search", { query: "Beru Assistant", engine: "google" });
  assert.strictEqual(searchRes.status, "ok");
  assert(openedUrl.includes("google.com/search"));

  for (const setting of ["wifi", "bluetooth", "data", "mobile_data"]) {
    const qsRes = await executor.execute("quick_settings", { setting });
    assert.strictEqual(qsRes.status, "ok");
    assert.strictEqual(qsRes.outcome, "opened_ui");
    assert.strictEqual(qsRes.result.status_text, "opened panel");
  }

  const dndRes = await executor.execute("toggle_dnd", { state: "on" });
  assert.strictEqual(dndRes.status, "ok");
  assert.strictEqual(dndRes.outcome, "opened_ui");
  assert.strictEqual(dndRes.result.opened_panel, "quiethours");

  assert.strictEqual(DesktopSkillExecutor.sanitizeAppName("WhatsApp."), "WhatsApp");
  assert.strictEqual(DesktopSkillExecutor.sanitizeAppName("  Notepad! "), "Notepad");
  assert.strictEqual(DesktopSkillExecutor.sanitizeAppName("Spotify app"), "Spotify");
  assert.strictEqual(DesktopSkillExecutor.sanitizeAppName("WhatsApp app."), "WhatsApp");
  const waCmd = DesktopSkillExecutor.buildLaunchCommand("WhatsApp.");
  assert(waCmd.includes("Get-StartApps"));
  assert(waCmd.includes("shell:AppsFolder"));
  assert(!waCmd.includes("WhatsApp."));
  const codeCmd = DesktopSkillExecutor.buildLaunchCommand("VS Code");
  assert(codeCmd.includes("Start-Process 'code'"));
  const chromeCmd = DesktopSkillExecutor.buildLaunchCommand("Google Chrome app");
  assert(chromeCmd.includes("Start-Process 'chrome'"));

  // Without handlers, actions must honestly return unsupported instead of faking ok
  const noOpExecutor = new DesktopSkillExecutor();
  const qsNoOp = await noOpExecutor.execute("quick_settings", { setting: "wifi" });
  assert.strictEqual(qsNoOp.status, "error");
  assert.strictEqual(qsNoOp.outcome, "unsupported");
  const searchNoOp = await noOpExecutor.execute("web_search", { query: "Beru" });
  assert.strictEqual(searchNoOp.status, "error");
  assert.strictEqual(searchNoOp.outcome, "unsupported");
  const dndNoOp = await noOpExecutor.execute("toggle_dnd", { state: "on" });
  assert.strictEqual(dndNoOp.status, "error");
  assert.strictEqual(dndNoOp.outcome, "unsupported");

  const DesktopNotificationClient = require("../notifications/notification_client");
  const notifClient = new DesktopNotificationClient();
  notifClient.upsertNotification({ id: "n1", package_name: "com.whatsapp", title: "Mom", body: "Hi", can_reply: true });
  assert.strictEqual(notifClient.notifications.length, 1);
  notifClient.handleActionStatus({ notification_id: "n1", error: "NOTIFICATION_EXPIRED" });
  assert.strictEqual(notifClient.notifications.length, 0);

  const DesktopCallOverlayController = require("../calls/call_overlay");
  const callCtrl = new DesktopCallOverlayController();
  callCtrl.handleCallState({ call_id: "c1", state: "ringing", caller_display: "Mom ••••• 4321", last4: "4321" });
  assert.strictEqual(callCtrl.activeCall.callerDisplay, "Mom ••••• 4321");
  assert.strictEqual(callCtrl.activeCall.direction, "incoming");
  assert.strictEqual(callCtrl.activeCall.label, "Incoming Call");
  callCtrl.handleCallState({ call_id: "c1", state: "active", caller_display: "Mom ••••• 4321", last4: "4321" });
  assert.strictEqual(callCtrl.activeCall.direction, "incoming");
  assert.strictEqual(callCtrl.activeCall.label, "Ongoing Call");
  callCtrl.handleCallActionStatus({ call_id: "c1", error: "CALL_ENDED" });
  assert.strictEqual(callCtrl.activeCall, null);

  // Outgoing call (OFFHOOK without prior RINGING) must never show Incoming Call
  callCtrl.handleCallState({ call_id: "c-out", state: "active", direction: "outgoing", caller_display: "Alex ••••• 1234", last4: "1234" });
  assert.strictEqual(callCtrl.activeCall.direction, "outgoing");
  assert.strictEqual(callCtrl.activeCall.label, "Outgoing Call");
  callCtrl.handleCallState({ call_id: "c-out", state: "ended", direction: "outgoing" });
  assert.strictEqual(callCtrl.activeCall, null);

  // Fallback inference if direction field omitted on direct OFFHOOK -> active
  callCtrl.handleCallState({ call_id: "c-out-2", state: "active", caller_display: "Caller ••••• unknown", last4: "unknown" });
  assert.strictEqual(callCtrl.activeCall.direction, "outgoing");
  assert.strictEqual(callCtrl.activeCall.label, "Outgoing Call");
  callCtrl.handleCallState({ call_id: "c-out-2", state: "ended" });
  assert.strictEqual(callCtrl.activeCall, null);

  const fs = require("fs");
  const path = require("path");
  const indexHtml = fs.readFileSync(path.join(__dirname, "..", "renderer", "index.html"), "utf8");
  const overlayHtml = fs.readFileSync(path.join(__dirname, "..", "renderer", "overlay.html"), "utf8");
  assert.ok(indexHtml.includes("Outgoing Call") && indexHtml.includes("End Call"));
  assert.ok(overlayHtml.includes("Outgoing Call") && overlayHtml.includes("End Call"));

  console.log("PASS: DesktopSkillExecutor, NotificationClient, and CallOverlayController verified");

  // Stage 1C env var alias & deprecation warning tests
  const { resolveHubUrlEnv } = require("../env_config");
  const envWarnings = [];
  assert.strictEqual(
    resolveHubUrlEnv({ ONEBRIDGE_HUB_URL: "https://hub.local", BERU_HUB_URL: "http://legacy.local" }, (w) => envWarnings.push(w)),
    "https://hub.local"
  );
  assert.strictEqual(envWarnings.length, 0);
  assert.strictEqual(
    resolveHubUrlEnv({ BERU_HUB_URL: "http://legacy.local" }, (w) => envWarnings.push(w)),
    "http://legacy.local"
  );
  assert.strictEqual(envWarnings.length, 1);
  assert(envWarnings[0].includes("BERU_HUB_URL") && envWarnings[0].includes("ONEBRIDGE_HUB_URL"));
  assert.strictEqual(resolveHubUrlEnv({}, (w) => envWarnings.push(w)), "");
  console.log("PASS: Stage 1C resolveHubUrlEnv alias & deprecation verified");

  // DesktopVoiceClient credential sync, unregistered guard, and WS 403/error safety
  const DesktopVoiceClient = require("../voice/voice_client");
  const { EventEmitter } = require("events");
  const voiceEvents = [];
  const voiceClient = new DesktopVoiceClient("", "", audioCapture, ttsPlayer);
  voiceClient.onEvent = (ev) => voiceEvents.push(ev);
  await voiceClient.startSession();
  assert.strictEqual(voiceEvents.length, 1);
  assert.strictEqual(voiceEvents[0].code, "not_registered");
  voiceClient.setCredentials("http://192.168.88.10:8000", "tok-123");
  assert.strictEqual(voiceClient.hubUrl, "ws://192.168.88.10:8000");
  assert.strictEqual(voiceClient.token, "tok-123");
  const fakeSock = new EventEmitter();
  fakeSock.readyState = 1;
  let lastSentPayload = "";
  fakeSock.send = (msg) => { lastSentPayload = String(msg || ""); };
  voiceClient.ws = fakeSock;
  voiceClient.setLanguage("te");
  voiceClient._attachSocketHandlers(fakeSock);
  fakeSock.emit("unexpected-response", {}, { statusCode: 403, resume() {} });
  fakeSock.emit("error", new Error("Unexpected server response: 403"));
  assert.strictEqual(voiceClient.inSession, false);
  assert(voiceEvents.some((e) => e.code === "ws_rejected"));
  assert(voiceEvents.some((e) => e.code === "ws_error"));
  let audioStartedCount = 0;
  let audioStoppedCount = 0;
  audioCapture.on("started", () => { audioStartedCount += 1; });
  audioCapture.on("stopped", () => { audioStoppedCount += 1; });
  fakeSock.emit("open");
  assert(JSON.parse(lastSentPayload).language === "te");
  assert.strictEqual(audioStartedCount, 1);
  voiceClient.handleControlMessage({ type: "thinking" });
  assert.strictEqual(audioStoppedCount, 1);
  voiceClient.handleControlMessage({ type: "listening" });
  assert.strictEqual(audioStartedCount, 2);
  let sockClosedCount = 0;
  fakeSock.close = () => { sockClosedCount += 1; };
  voiceClient.handleControlMessage({ type: "error", code: "stt_failed", message: "boom" });
  assert.strictEqual(audioStoppedCount, 2);
  assert.strictEqual(sockClosedCount, 1);

  // Anti-echo TTS ducking + pre-roll forwarding on DesktopVoiceClient
  let vcNow = 5000;
  const sentFrames = [];
  const echoCapture = new AudioCapture();
  const echoTts = new TTSPlayer({ onSpeak: () => {} });
  const echoClient = new DesktopVoiceClient("http://192.168.88.10:8000", "tok-echo", echoCapture, echoTts, "auto", {
    echoCooldownMs: 450,
    nowFn: () => vcNow
  });
  const echoSock = new EventEmitter();
  echoSock.readyState = 1;
  echoSock.send = (frame) => sentFrames.push(frame);
  echoClient.ws = echoSock;
  echoClient._pendingPreRoll = Buffer.from([1, 2, 3, 4]);
  echoClient._attachSocketHandlers(echoSock, "push_to_talk");
  echoSock.emit("open");
  assert.strictEqual(JSON.parse(sentFrames[0]).mode, "push_to_talk");
  // Expect voice_start JSON + pre-roll binary
  assert.strictEqual(sentFrames.length, 2);
  assert.ok(Buffer.isBuffer(sentFrames[1]) && sentFrames[1].length === 4);

  // Stopping cleanly before open cancels pending handshake without leaving mic open
  const stopEarlyCapture = new AudioCapture();
  const stopEarlyClient = new DesktopVoiceClient("http://192.168.88.10:8000", "tok-early", stopEarlyCapture, echoTts);
  const earlySock = new EventEmitter();
  earlySock.readyState = 0; // CONNECTING
  earlySock.close = () => { earlySock.readyState = 3; };
  stopEarlyClient.ws = earlySock;
  stopEarlyClient._isStarting = true;
  stopEarlyClient._attachSocketHandlers(earlySock, "push_to_talk");
  stopEarlyClient.endSession();
  earlySock.emit("open");
  assert.strictEqual(stopEarlyClient.inSession, false);
  assert.strictEqual(stopEarlyCapture.isCapturing, false);

  // While TTS speaks, mic PCM chunks are suppressed
  echoTts.speak("Confirm action?");
  echoCapture.pushChunk(Buffer.from([5, 6]));
  assert.strictEqual(sentFrames.length, 2);
  // Cooldown right after TTS stops also blocks tail echo
  echoTts.setSpeechActive(false);
  vcNow += 200;
  echoCapture.pushChunk(Buffer.from([7, 8]));
  assert.strictEqual(sentFrames.length, 2);
  // After cooldown expires, mic frames stream again
  vcNow += 300;
  echoCapture.pushChunk(Buffer.from([9, 10]));
  assert.strictEqual(sentFrames.length, 3);
  echoTts.stop();
  console.log("PASS: DesktopVoiceClient manual start/stop, 403/error safety & anti-echo ducking verified");

  // Desktop registration_client URL normalization, timeouts, and error extraction
  const regClient = require("../registration_client");
  assert.strictEqual(regClient.normalizeHubUrl("192.168.88.10:8000/"), "http://192.168.88.10:8000");
  assert.strictEqual(regClient.normalizeHubUrl(" https://hub.local/ "), "https://hub.local");
  assert.strictEqual(regClient.normalizeHubUrl("not a url://bad"), "");

  const regMissingUrl = await regClient.registerFirstDevice({ hubUrl: "", deviceName: "TestPC" });
  assert.strictEqual(regMissingUrl.ok, false);
  assert(regMissingUrl.error.includes("Hub URL"));

  const regAlready = await regClient.registerFirstDevice({
    hubUrl: "127.0.0.1:8000",
    deviceName: "TestPC",
    fetchFn: async (url) => {
      assert.strictEqual(url, "http://127.0.0.1:8000/register-first-device");
      return {
        ok: false,
        status: 400,
        async text() { return JSON.stringify({ detail: "First device has already been registered for this user" }); }
      };
    }
  });
  assert.strictEqual(regAlready.ok, false);
  assert.strictEqual(regAlready.error, "First device has already been registered for this user");

  const regTimeout = await regClient.registerFirstDevice({
    hubUrl: "http://127.0.0.1:8000",
    deviceName: "TestPC",
    fetchFn: async () => {
      const err = new Error("Aborted");
      err.name = "TimeoutError";
      throw err;
    }
  });
  assert.strictEqual(regTimeout.ok, false);
  assert(regTimeout.error.includes("Timed out"));

  const pairOk = await regClient.pairWithCode({
    hubUrl: "127.0.0.1:8000",
    code: " ab12cd ",
    deviceName: "TestPC",
    fetchFn: async (url, opts) => {
      assert.strictEqual(url, "http://127.0.0.1:8000/pair/complete");
      const parsedBody = JSON.parse(opts.body);
      assert.strictEqual(parsedBody.code, "AB12CD");
      return {
        ok: true,
        async json() { return { token: "tok-new", device_id: "dev-2", user_id: "u-1" }; }
      };
    }
  });
  assert.strictEqual(pairOk.ok, true);
  assert.strictEqual(pairOk.token, "tok-new");
  assert.strictEqual(pairOk.hubUrl, "http://127.0.0.1:8000");

  const healthRefused = await regClient.testHubHealth({
    hubUrl: "http://127.0.0.1:8000",
    fetchFn: async () => {
      const err = new Error("fetch failed");
      err.cause = { code: "ECONNREFUSED" };
      throw err;
    }
  });
  assert.strictEqual(healthRefused.ok, false);
  assert(healthRefused.error.includes("Connection refused"));

  // Desktop unregistered QR session & poll
  const sessStart = await regClient.startDesktopPairingSession({
    hubUrl: "127.0.0.1:8000",
    deviceName: "TestPC",
    capabilities: ["lock"],
    fetchFn: async (url) => {
      assert.strictEqual(url, "http://127.0.0.1:8000/pair/desktop-session");
      return {
        ok: true,
        async json() {
          return {
            session_id: "ABCD1234",
            poll_secret: "sec-xyz",
            qr_payload: "onebridge://link?session_id=ABCD1234&hub=http://127.0.0.1:8000"
          };
        }
      };
    }
  });
  assert.strictEqual(sessStart.ok, true);
  assert.strictEqual(sessStart.session_id, "ABCD1234");
  assert.strictEqual(sessStart.poll_secret, "sec-xyz");

  const sessPollPaired = await regClient.pollDesktopPairingSession({
    hubUrl: "http://127.0.0.1:8000",
    sessionId: "ABCD1234",
    pollSecret: "sec-xyz",
    fetchFn: async () => ({
      ok: true,
      async json() { return { status: "paired", token: "tok-desk", device_id: "dev-desk", user_id: "u1" }; }
    })
  });
  assert.strictEqual(sessPollPaired.ok, true);
  assert.strictEqual(sessPollPaired.status, "paired");
  assert.strictEqual(sessPollPaired.token, "tok-desk");

  const sessPollExpired = await regClient.pollDesktopPairingSession({
    hubUrl: "http://127.0.0.1:8000",
    sessionId: "ABCD1234",
    pollSecret: "sec-xyz",
    fetchFn: async () => ({ ok: false, status: 404, async text() { return "Expired"; } })
  });
  assert.strictEqual(sessPollExpired.ok, false);
  assert.strictEqual(sessPollExpired.expired, true);
  console.log("PASS: Desktop registration_client helpers verified");

  // LAN DHCP shift recovery helper checks
  assert.strictEqual(
    regClient.pickPrimaryLanIp({
      "vEthernet (WSL)": [{ family: "IPv4", internal: false, address: "172.25.0.1" }],
      "Wi-Fi": [{ family: "IPv4", internal: false, address: "192.168.88.11" }]
    }),
    "192.168.88.11"
  );
  const movedUrl = await regClient.recoverLocalHubUrlIfMoved("http://192.168.88.9:8000", {
    interfacesFn: () => ({
      "Wi-Fi": [{ family: "IPv4", internal: false, address: "192.168.88.11" }]
    }),
    fetchFn: async (url) => ({
      ok: url === "http://127.0.0.1:8000/health" || url === "http://192.168.88.11:8000/health"
    })
  });
  assert.strictEqual(movedUrl, "http://192.168.88.11:8000");
  const deadUrl = await regClient.recoverLocalHubUrlIfMoved("http://192.168.88.9:8000", {
    interfacesFn: () => ({}),
    fetchFn: async () => { throw new Error("ECONNREFUSED"); }
  });
  assert.strictEqual(deadUrl, null);
  console.log("PASS: Desktop LAN Hub IP shift recovery verified");

  // 3D Acoustic Home Stage markup & CSS token checks
  const htmlSrc = fs.readFileSync(path.join(__dirname, "../renderer/index.html"), "utf8");
  const cssSrc = fs.readFileSync(path.join(__dirname, "../renderer/desktop-app.css"), "utf8");
  assert(htmlSrc.includes('id="voiceStageScene"'));
  assert(htmlSrc.includes('class="ob-stage-plinth"'));
  assert(htmlSrc.includes('class="ob-stage-contact-shadow"'));
  assert(cssSrc.includes("--d-stage-well-core"));
  assert(cssSrc.includes("prefers-reduced-motion: reduce"));
  assert(htmlSrc.includes('id="speechLangSelect"'));
  console.log("PASS: Desktop 3D Acoustic Stage markup and tokens verified");

  // Phone battery & Wi-Fi telemetry formatting and Desktop Devices surface
  const { formatDeviceTelemetry, enrichOnlineDevices } = require("../device_telemetry");
  const chargingTel = formatDeviceTelemetry({
    id: "dev-phone",
    platform: "android",
    telemetry: { battery_pct: 84, charging: true, wifi_connected: true }
  });
  assert.strictEqual(chargingTel.batteryText, "84% Charging");
  assert.strictEqual(chargingTel.wifiText, "Wi-Fi");
  assert.strictEqual(chargingTel.badgeText, "Battery 84% Charging · Wi-Fi");

  const enriched = enrichOnlineDevices([
    { id: "dev-phone", name: "Phone", platform: "android", telemetry: { battery_pct: 52, charging: false, wifi_connected: false } },
    { id: "dev-pc", name: "PC", platform: "windows" }
  ]);
  assert.strictEqual(enriched[0].telemetrySummary, "Battery 52% · Mobile/No Wi-Fi");
  assert.strictEqual(enriched[1].telemetrySummary, "");
  assert(htmlSrc.includes("device-telemetry-pill"));
  console.log("PASS: Desktop phone telemetry formatting and Devices card badge verified");

  // Task 3: Floating overlay clamping + UI polish + safe PC window control skills
  const { clampOverlayPosition, isOverlayInteractiveState, DEFAULT_OVERLAY_SIZE } = require("../overlay_bounds");
  const waPrimary = { x: 0, y: 0, width: 1920, height: 1040 };
  const defPos = clampOverlayPosition(null, waPrimary, DEFAULT_OVERLAY_SIZE);
  assert.strictEqual(defPos.x, 740);
  assert.strictEqual(defPos.y, 832);
  const clampedNegative = clampOverlayPosition({ x: -120, y: -50 }, waPrimary, DEFAULT_OVERLAY_SIZE);
  assert.deepStrictEqual(clampedNegative, { x: 8, y: 8 });
  const clampedOverflow = clampOverlayPosition({ x: 3000, y: 2000 }, waPrimary, DEFAULT_OVERLAY_SIZE);
  assert.deepStrictEqual(clampedOverflow, { x: 1472, y: 848 });
  const secMonitor = { x: 1920, y: 0, width: 1280, height: 720 };
  const clampedSec = clampOverlayPosition({ x: 2500, y: 900 }, secMonitor, DEFAULT_OVERLAY_SIZE);
  assert.deepStrictEqual(clampedSec, { x: 2500, y: 528 });

  assert.strictEqual(isOverlayInteractiveState({ orbState: "idle" }), false);
  assert.strictEqual(isOverlayInteractiveState({ orbState: "disabled" }), false);
  assert.strictEqual(isOverlayInteractiveState({ orbState: "listening" }), true);
  assert.strictEqual(isOverlayInteractiveState({ orbState: "idle", activeCall: { call_id: "c1" } }), true);
  assert.strictEqual(isOverlayInteractiveState({ orbState: "idle", pendingConfirm: { confirmationId: "p1" } }), true);

  assert.ok(overlayHtml.includes("is-idle") && overlayHtml.includes("is-active"));
  assert.ok(overlayHtml.includes("-webkit-app-region: drag"));
  assert.ok(overlayHtml.includes('id="talkToggleBtn"') && overlayHtml.includes('id="closeOvBtn"'));
  assert.ok(desktopMainSrc.includes("overlayPosition") && desktopMainSrc.includes("clampOverlayPosition"));

  const executedWinCmds = [];
  const winExec = new DesktopSkillExecutor({
    execFn: (cmd, _opts, cb) => {
      executedWinCmds.push(cmd);
      cb(null, "");
    }
  });
  const allowedWinOps = [
    "show_desktop",
    "minimize_window",
    "maximize_window",
    "snap_left",
    "snap_right",
    "sleep_display"
  ];
  for (const op of allowedWinOps) {
    const built = DesktopSkillExecutor.buildWindowControlCommand(op);
    assert(built && built.startsWith("powershell"), `Expected PowerShell command for ${op}`);
    const execRes = await winExec.execute("pc_file_and_system", { operation: op });
    assert.strictEqual(execRes.status, "ok");
    assert.strictEqual(execRes.outcome, "done");
    assert.strictEqual(execRes.result.operation, op);
  }
  assert.strictEqual(executedWinCmds.length, 6);
  assert.strictEqual(DesktopSkillExecutor.buildWindowControlCommand("type_text"), null);
  const blockedMouse = await winExec.execute("mouse_click", {});
  assert.strictEqual(blockedMouse.status, "error");
  assert.strictEqual(blockedMouse.outcome, "unsupported");
  console.log("PASS: Desktop floating overlay clamping, polish & safe PC window skills verified");

  // Slice 3: Safe DesktopFileIndex search, open_file, open_folder & path-traversal rejection
  const safeTmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "ob_slice3_"));
  const safeSubDir = path.join(safeTmpRoot, "Projects");
  fs.mkdirSync(safeSubDir, { recursive: true });
  const samplePdf = path.join(safeSubDir, "resume_2026.pdf");
  const sampleTxt = path.join(safeTmpRoot, "notes.txt");
  fs.writeFileSync(samplePdf, "pdf");
  fs.writeFileSync(sampleTxt, "txt");

  const scopedIndex = new DesktopFileIndex([safeTmpRoot]);
  const rankedMatches = scopedIndex.findFile("resume pdf");
  assert.strictEqual(rankedMatches.length, 1);
  assert.strictEqual(rankedMatches[0].name, "resume_2026.pdf");
  assert.deepStrictEqual(scopedIndex.findFile("..\\..\\Windows\\System32\\cmd.exe"), []);
  assert.deepStrictEqual(scopedIndex.findFile("\\\\evilserver\\share\\x"), []);

  const openedPaths = [];
  const fileExec = new DesktopSkillExecutor({
    fileIndex: scopedIndex,
    openPath: async (target) => {
      openedPaths.push(target);
      return "";
    }
  });
  const openByQuery = await fileExec.execute("pc_file_and_system", { operation: "open_file", path: "resume pdf" });
  assert.strictEqual(openByQuery.status, "ok");
  assert.strictEqual(openByQuery.outcome, "opened_ui");
  assert.strictEqual(openByQuery.result.opened_file, "resume_2026.pdf");
  assert.strictEqual(openedPaths[0], path.resolve(samplePdf));

  const traversalRes = await fileExec.execute("pc_file_and_system", { operation: "open_file", path: "..\\secret.txt" });
  assert.strictEqual(traversalRes.status, "error");
  const outsideRes = await fileExec.execute("pc_file_and_system", { operation: "open_file", path: "C:\\Windows\\System32\\drivers\\etc\\hosts" });
  assert.strictEqual(outsideRes.status, "error");
  const unsafeFolder = await fileExec.execute("pc_file_and_system", { operation: "open_folder", path: "..\\.." });
  assert.strictEqual(unsafeFolder.status, "error");

  fs.rmSync(safeTmpRoot, { recursive: true, force: true });
  console.log("PASS: Slice 3 DesktopFileIndex bounded search, open_file & path-safety verified");

  // Slice 4: open_website sanitization & execution
  let lastOpenedSite = "";
  const webExec = new DesktopSkillExecutor({
    openExternal: async (url) => { lastOpenedSite = url; }
  });
  const okSite = await webExec.execute("open_website", { url: "github.com" });
  assert.strictEqual(okSite.status, "ok");
  assert.strictEqual(okSite.outcome, "opened_ui");
  assert.strictEqual(okSite.result.opened_website, true);
  assert.strictEqual(okSite.result.host, "github.com");
  assert.strictEqual(lastOpenedSite, "https://github.com/");
  const badSite = await webExec.execute("open_website", { url: "javascript:alert(1)" });
  assert.strictEqual(badSite.status, "error");
  const badFileScheme = await webExec.execute("open_website", { url: "file:///C:/Windows/system.ini" });
  assert.strictEqual(badFileScheme.status, "error");
  console.log("PASS: Slice 4 open_website sanitization & execution verified");

  // Voice hardening: HotkeyManager state sync with voiceClient.isBusy & live setLanguage
  let syncStarts = 0;
  let syncEnds = 0;
  const syncVc = {
    isBusy: false,
    startSession() { syncStarts++; this.isBusy = true; },
    endSession() { syncEnds++; this.isBusy = false; }
  };
  const syncHk = new HotkeyManager(syncVc, "Super+Alt+B", "CommandOrControl+Shift+Space", fakeShortcutPrimaryOk);
  syncHk.toggleVoice(); // starts
  assert.strictEqual(syncStarts, 1);
  // Session stops externally via VAD / done without hotkey press:
  syncVc.isBusy = false;
  syncHk.toggleVoice(); // must start cleanly (no double-tap inversion)
  assert.strictEqual(syncStarts, 2);
  syncHk.toggleVoice(); // stops
  assert.strictEqual(syncEnds, 1);

  const langEvents = [];
  const langSock = new EventEmitter();
  langSock.readyState = 1;
  langSock.send = (m) => langEvents.push(JSON.parse(String(m)));
  const langVc = new DesktopVoiceClient("http://192.168.88.10:8000", "tok", audioCapture, ttsPlayer, "en");
  langVc.ws = langSock;
  langVc.inSession = true;
  langVc.setLanguage("hi");
  assert.strictEqual(langEvents.length, 1);
  assert.deepStrictEqual(langEvents[0], { type: "set_language", language: "hi" });
  console.log("PASS: Desktop voice hardening (HotkeyManager isBusy sync & live setLanguage) verified");

  // View-only LAN WebRTC mirror helpers
  const {
    createLanOnlyRtcConfig,
    isLanHostIceCandidate,
    buildMirrorStopPayload,
    selectMirrorTargetDevice
  } = require("../mirror_helper");
  const rtcCfg = createLanOnlyRtcConfig();
  assert.deepStrictEqual(rtcCfg, { iceServers: [] });
  assert.strictEqual(isLanHostIceCandidate("candidate:1 1 udp 2122260223 192.168.1.10 54321 typ host"), true);
  assert.strictEqual(isLanHostIceCandidate("candidate:2 1 udp 1686052607 203.0.113.5 54321 typ srflx"), false);
  assert.strictEqual(isLanHostIceCandidate("candidate:3 1 udp 41885439 198.51.100.2 3478 typ relay"), false);
  assert.deepStrictEqual(buildMirrorStopPayload("sm-1", "viewer_closed"), {
    type: "screen_mirror_stop",
    session_id: "sm-1",
    reason: "viewer_closed",
    view_only: true
  });
  const selectedPhone = selectMirrorTargetDevice([
    { id: "pc-1", platform: "windows", name: "PC" },
    { id: "ph-1", platform: "android", name: "Phone" }
  ]);
  assert.strictEqual(selectedPhone && selectedPhone.id, "ph-1");
  console.log("PASS: Desktop view-only LAN WebRTC helpers verified");

  console.log("\nALL DESKTOP UNIT TESTS PASSED!");
})();
