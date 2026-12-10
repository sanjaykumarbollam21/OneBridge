/**
 * Desktop Incoming Call Overlay Controller (Phase 7).
 * Displays masked caller identity (Mom ••••• 4321) and dispatches Answer/Decline.
 */

class DesktopCallOverlayController {
  constructor() {
    this.activeCall = null;
    this.statusNotice = "";
  }

  handleCallState(msg) {
    if (!msg) return;
    const state = String(msg.state || "ended").toLowerCase();
    if (state === "ended") {
      this.activeCall = null;
      this.statusNotice = "";
      return;
    }
    this.activeCall = {
      callId: msg.call_id,
      state,
      callerDisplay: msg.caller_display || `Caller ••••• ${msg.last4 || "unknown"}`,
      last4: msg.last4 || "unknown",
      timestamp: msg.timestamp || Date.now() / 1000
    };
    this.statusNotice = "";
  }

  handleCallActionStatus(msg) {
    if (!msg) return;
    if (msg.error === "CALL_ENDED" || msg.status === "ended") {
      this.activeCall = null;
      this.statusNotice = "Call already ended on device";
    }
  }

  async dispatchCallAction(hubUrl, token, action) {
    if (!this.activeCall || !hubUrl || !token) {
      return { ok: false, error: "CALL_ENDED" };
    }
    try {
      const url = `${hubUrl}/calls/${encodeURIComponent(action)}?call_id=${encodeURIComponent(this.activeCall.callId)}`;
      const res = await fetch(url, {
        method: "POST",
        headers: { "Authorization": `Bearer ${token}` }
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        if (data.detail === "CALL_ENDED") {
          this.activeCall = null;
          this.statusNotice = "Call already ended on device";
        }
        return { ok: false, error: data.detail || `HTTP ${res.status}` };
      }
      return { ok: true };
    } catch (e) {
      return { ok: false, error: e.message };
    }
  }
}

module.exports = DesktopCallOverlayController;
