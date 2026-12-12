/**
 * Pure Hub registration, pairing, and URL normalization helpers for Desktop.
 * Keeps HTTP timeouts and readable error extraction uniform and unit-testable.
 */

function normalizeHubUrl(rawUrl, fallbackUrl = "") {
  let candidate = String(rawUrl || fallbackUrl || "").trim();
  if (!candidate) return "";
  if (!/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(candidate)) {
    candidate = `http://${candidate}`;
  }
  candidate = candidate.replace(/\/+$/, "");
  try {
    const parsed = new URL(candidate);
    if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
      return "";
    }
    return candidate;
  } catch (_) {
    return "";
  }
}

async function readErrorResponse(res) {
  let body = "";
  try {
    body = await res.text();
  } catch (_) {
    return `HTTP ${res.status}`;
  }
  if (!body) return `HTTP ${res.status}`;
  try {
    const parsed = JSON.parse(body);
    if (parsed && typeof parsed.detail === "string" && parsed.detail.trim()) {
      return parsed.detail.trim();
    }
  } catch (_) {
    // Plain-text error body
  }
  return body;
}

function formatFetchError(err, cleanUrl) {
  if (!err) return "Request failed.";
  if (err.name === "TimeoutError" || err.name === "AbortError") {
    return `Timed out connecting to ${cleanUrl} (check Hub URL, Windows Firewall, or server status).`;
  }
  const causeCode = err.cause && err.cause.code ? err.cause.code : err.code;
  if (causeCode === "ECONNREFUSED") {
    return `Connection refused at ${cleanUrl}. Make sure the OneBridge Hub is running.`;
  }
  if (causeCode) {
    return `Could not reach ${cleanUrl} (${causeCode}).`;
  }
  return err.message || "Request failed.";
}

async function testHubHealth({ hubUrl, fallbackUrl = "", fetchFn = fetch, timeoutMs = 4000 }) {
  const cleanUrl = normalizeHubUrl(hubUrl, fallbackUrl);
  if (!cleanUrl) {
    return { ok: false, error: "Please enter a valid Hub URL (e.g. http://127.0.0.1:8000)." };
  }
  try {
    const res = await fetchFn(`${cleanUrl}/health`, {
      signal: AbortSignal.timeout(timeoutMs)
    });
    if (!res.ok) {
      return { ok: false, error: await readErrorResponse(res) };
    }
    const data = await res.json();
    return { ok: true, hubUrl: cleanUrl, data };
  } catch (err) {
    return { ok: false, error: formatFetchError(err, cleanUrl) };
  }
}

async function registerFirstDevice({
  hubUrl,
  fallbackUrl = "",
  deviceName,
  capabilities = [],
  fetchFn = fetch,
  timeoutMs = 5000
}) {
  const cleanUrl = normalizeHubUrl(hubUrl, fallbackUrl);
  if (!cleanUrl) {
    return { ok: false, error: "Please enter a valid Hub URL first (e.g. http://127.0.0.1:8000)." };
  }
  try {
    const res = await fetchFn(`${cleanUrl}/register-first-device`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        device_name: deviceName,
        platform: "windows",
        capabilities
      }),
      signal: AbortSignal.timeout(timeoutMs)
    });
    if (!res.ok) {
      return { ok: false, error: await readErrorResponse(res) };
    }
    const payload = await res.json();
    return {
      ok: true,
      hubUrl: cleanUrl,
      token: payload.token,
      device_id: payload.device_id,
      user_id: payload.user_id
    };
  } catch (err) {
    return { ok: false, error: formatFetchError(err, cleanUrl) };
  }
}

async function pairWithCode({
  hubUrl,
  fallbackUrl = "",
  code,
  deviceName,
  capabilities = [],
  fetchFn = fetch,
  timeoutMs = 5000
}) {
  const cleanUrl = normalizeHubUrl(hubUrl, fallbackUrl);
  if (!cleanUrl) {
    return { ok: false, error: "Please enter a valid Hub URL first (e.g. http://127.0.0.1:8000)." };
  }
  const cleanCode = String(code || "").trim().toUpperCase();
  if (!cleanCode) {
    return { ok: false, error: "Please enter the 6-character pairing code." };
  }
  try {
    const res = await fetchFn(`${cleanUrl}/pair/complete`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        code: cleanCode,
        device_name: deviceName,
        platform: "windows",
        capabilities
      }),
      signal: AbortSignal.timeout(timeoutMs)
    });
    if (!res.ok) {
      return { ok: false, error: await readErrorResponse(res) };
    }
    const payload = await res.json();
    return {
      ok: true,
      hubUrl: cleanUrl,
      token: payload.token,
      device_id: payload.device_id,
      user_id: payload.user_id
    };
  } catch (err) {
    return { ok: false, error: formatFetchError(err, cleanUrl) };
  }
}

async function requestPairingCode({
  hubUrl,
  token,
  fetchFn = fetch,
  timeoutMs = 5000
}) {
  const cleanUrl = normalizeHubUrl(hubUrl);
  if (!token || !cleanUrl) {
    return { ok: false, error: "Device must be registered with a valid Hub URL first." };
  }
  try {
    const res = await fetchFn(`${cleanUrl}/pair/start`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${token}`,
        "Content-Type": "application/json"
      },
      signal: AbortSignal.timeout(timeoutMs)
    });
    if (!res.ok) {
      return { ok: false, error: await readErrorResponse(res) };
    }
    const payload = await res.json();
    return { ok: true, hubUrl: cleanUrl, code: payload.code };
  } catch (err) {
    return { ok: false, error: formatFetchError(err, cleanUrl) };
  }
}

async function startDesktopPairingSession({
  hubUrl,
  fallbackUrl = "",
  deviceName,
  capabilities = [],
  fetchFn = fetch,
  timeoutMs = 5000
}) {
  const cleanUrl = normalizeHubUrl(hubUrl, fallbackUrl);
  if (!cleanUrl) {
    return { ok: false, error: "Please enter a valid Hub URL first (e.g. http://127.0.0.1:8000)." };
  }
  try {
    const res = await fetchFn(`${cleanUrl}/pair/desktop-session`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        device_name: deviceName,
        platform: "windows",
        capabilities
      }),
      signal: AbortSignal.timeout(timeoutMs)
    });
    if (!res.ok) {
      return { ok: false, error: await readErrorResponse(res) };
    }
    const payload = await res.json();
    return {
      ok: true,
      hubUrl: cleanUrl,
      session_id: payload.session_id,
      poll_secret: payload.poll_secret,
      qr_payload: payload.qr_payload
    };
  } catch (err) {
    return { ok: false, error: formatFetchError(err, cleanUrl) };
  }
}

async function pollDesktopPairingSession({
  hubUrl,
  sessionId,
  pollSecret,
  fetchFn = fetch,
  timeoutMs = 4000
}) {
  const cleanUrl = normalizeHubUrl(hubUrl);
  if (!cleanUrl || !sessionId || !pollSecret) {
    return { ok: false, error: "Missing desktop pairing session credentials." };
  }
  try {
    const url = `${cleanUrl}/pair/desktop-session/${encodeURIComponent(sessionId)}?poll_secret=${encodeURIComponent(pollSecret)}`;
    const res = await fetchFn(url, { signal: AbortSignal.timeout(timeoutMs) });
    if (!res.ok) {
      return {
        ok: false,
        expired: res.status === 404,
        error: await readErrorResponse(res)
      };
    }
    const payload = await res.json();
    return {
      ok: true,
      hubUrl: cleanUrl,
      status: payload.status,
      token: payload.token || null,
      device_id: payload.device_id || null,
      user_id: payload.user_id || null
    };
  } catch (err) {
    return { ok: false, error: formatFetchError(err, cleanUrl) };
  }
}

function isPrivateLanHttpUrl(hubUrl) {
  const clean = normalizeHubUrl(hubUrl);
  if (!clean) return null;
  try {
    const parsed = new URL(clean);
    if (parsed.protocol !== "http:") return null;
    const host = parsed.hostname;
    const isPrivate =
      host === "127.0.0.1" ||
      host === "localhost" ||
      /^192\.168\.\d+\.\d+$/.test(host) ||
      /^10\.\d+\.\d+\.\d+$/.test(host) ||
      /^172\.(1[6-9]|2\d|3[01])\.\d+\.\d+$/.test(host);
    if (!isPrivate) return null;
    return { cleanUrl: clean, host, port: parsed.port || "80" };
  } catch (_) {
    return null;
  }
}

function pickPrimaryLanIp(interfacesMap) {
  if (!interfacesMap || typeof interfacesMap !== "object") return "";
  const virtualAlias = /Loopback|vEthernet|WSL|VMware|Virtual|Hyper-V|Bluetooth/i;
  const preferred = [];
  const fallback = [];
  for (const [name, entries] of Object.entries(interfacesMap)) {
    if (!Array.isArray(entries)) continue;
    for (const info of entries) {
      if (!info || info.internal) continue;
      if (info.family !== "IPv4" && info.family !== 4) continue;
      const addr = String(info.address || "");
      if (
        !addr ||
        addr.startsWith("127.") ||
        addr.startsWith("169.254.") ||
        addr.startsWith("192.168.236.") ||
        addr.startsWith("192.168.245.")
      ) {
        continue;
      }
      if (virtualAlias.test(name)) {
        fallback.push(addr);
      } else {
        preferred.push(addr);
      }
    }
  }
  return preferred[0] || fallback[0] || "";
}

async function recoverLocalHubUrlIfMoved(
  configuredHubUrl,
  { fetchFn = fetch, interfacesFn = null, timeoutMs = 1500 } = {}
) {
  const info = isPrivateLanHttpUrl(configuredHubUrl);
  if (!info) return null;
  const localUrl = `http://127.0.0.1:${info.port}`;
  try {
    const localRes = await fetchFn(`${localUrl}/health`, {
      signal: AbortSignal.timeout(timeoutMs)
    });
    if (!localRes.ok) return null;
  } catch (_) {
    return null;
  }

  const lanIp = typeof interfacesFn === "function" ? pickPrimaryLanIp(interfacesFn()) : "";
  const candidateUrl = lanIp ? `http://${lanIp}:${info.port}` : localUrl;
  if (candidateUrl === info.cleanUrl) return null;

  if (candidateUrl !== localUrl) {
    try {
      const lanRes = await fetchFn(`${candidateUrl}/health`, {
        signal: AbortSignal.timeout(timeoutMs)
      });
      if (lanRes.ok) return candidateUrl;
    } catch (_) {
      // Fall back to loopback for same-PC reliability
    }
  }
  return localUrl === info.cleanUrl ? null : localUrl;
}

module.exports = {
  normalizeHubUrl,
  readErrorResponse,
  formatFetchError,
  testHubHealth,
  registerFirstDevice,
  pairWithCode,
  requestPairingCode,
  startDesktopPairingSession,
  pollDesktopPairingSession,
  isPrivateLanHttpUrl,
  pickPrimaryLanIp,
  recoverLocalHubUrlIfMoved
};
