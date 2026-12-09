/**
 * Desktop Notification Mirroring Client (Phase 7).
 * Stores mirrored phone notifications in memory, handles snapshot/dismiss/reply,
 * and guards against duplicate inline replies and NOTIFICATION_EXPIRED errors.
 */

class DesktopNotificationClient {
  constructor() {
    this.notifications = [];
    this._inFlightReplies = new Set();
    this.lastNotice = "";
  }

  applySnapshot(items = []) {
    this.notifications = Array.isArray(items) ? [...items] : [];
  }

  upsertNotification(item) {
    if (!item || !item.id) return;
    this.notifications = this.notifications.filter((n) => n.id !== item.id);
    this.notifications.unshift(item);
    if (this.notifications.length > 200) {
      this.notifications.length = 200;
    }
  }

  removeNotification(notifId) {
    this.notifications = this.notifications.filter((n) => n.id !== notifId);
  }

  handleActionStatus(msg) {
    const { notification_id, status, error } = msg || {};
    this._inFlightReplies.delete(notification_id);
    if (error === "NOTIFICATION_EXPIRED" || status === "expired") {
      this.removeNotification(notification_id);
      this.lastNotice = "Notification no longer active on phone";
    }
  }

  async sendAction(hubUrl, token, notifId, action, replyText = null) {
    if (!hubUrl || !token) return { ok: false, error: "Not connected" };
    if (action === "reply" && this._inFlightReplies.has(notifId)) {
      return { ok: false, error: "Reply already in progress" };
    }
    if (action === "reply") this._inFlightReplies.add(notifId);

    try {
      const res = await fetch(`${hubUrl}/notifications/${encodeURIComponent(notifId)}/action`, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${token}`,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({ action, reply_text: replyText })
      });
      if (!res.ok) {
        const body = await res.json().catch(() => ({}));
        if (body.detail === "NOTIFICATION_EXPIRED") {
          this.removeNotification(notifId);
          this.lastNotice = "Notification no longer active on phone";
        }
        return { ok: false, error: body.detail || `HTTP ${res.status}` };
      }
      if (action === "dismiss") {
        this.removeNotification(notifId);
      }
      return { ok: true };
    } catch (e) {
      return { ok: false, error: e.message };
    } finally {
      this._inFlightReplies.delete(notifId);
    }
  }
}

module.exports = DesktopNotificationClient;
