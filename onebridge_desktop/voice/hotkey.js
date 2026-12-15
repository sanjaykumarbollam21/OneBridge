/**
 * Global hotkey manager for Beru Desktop.
 * UX_SPEC Section 7: Defaults to Super+Alt+B (Win+Alt+B) with conflict fallback to CommandOrControl+Shift+Space.
 */

let electronGlobalShortcut = null;
try {
  const electronMod = require("electron");
  if (electronMod && typeof electronMod === "object" && electronMod.globalShortcut) {
    electronGlobalShortcut = electronMod.globalShortcut;
  }
} catch (_) {
  electronGlobalShortcut = null;
}

class HotkeyManager {
  constructor(
    voiceClient,
    shortcut = "Super+Alt+B",
    fallbackShortcut = "CommandOrControl+Shift+Space",
    globalShortcutImpl = electronGlobalShortcut,
    onWarning = null
  ) {
    this.voiceClient = voiceClient;
    this.shortcut = shortcut;
    this.fallbackShortcut = fallbackShortcut;
    this.globalShortcut = globalShortcutImpl;
    this.onWarning = onWarning;
    this.activeShortcut = null;
    this.conflictFallbackUsed = false;
    this.warning = null;
    this.isListening = false;
  }

  _emitWarning(warnStr) {
    this.warning = warnStr;
    console.warn(warnStr);
    if (typeof this.onWarning === "function") {
      this.onWarning(warnStr);
    }
  }

  register() {
    this.warning = null;
    this.activeShortcut = null;
    this.conflictFallbackUsed = false;

    if (!this.globalShortcut) {
      this._emitWarning(
        `Global hotkey unavailable: could not register ${this.shortcut} or ${this.fallbackShortcut}.`
      );
      return false;
    }

    let success = false;
    try {
      success = this.globalShortcut.register(this.shortcut, () => this.toggleVoice());
    } catch (_) {
      success = false;
    }

    if (success) {
      this.activeShortcut = this.shortcut;
      this.conflictFallbackUsed = false;
      console.log(`OneBridge global hotkey registered: ${this.shortcut}`);
      return true;
    }

    console.warn(`Hotkey ${this.shortcut} conflicted; falling back to ${this.fallbackShortcut}`);
    try {
      const fbSuccess = this.globalShortcut.register(this.fallbackShortcut, () => this.toggleVoice());
      if (fbSuccess) {
        this.activeShortcut = this.fallbackShortcut;
        this.conflictFallbackUsed = true;
        return true;
      }
    } catch (_) {}

    this._emitWarning(
      `Global hotkey registration failed for both ${this.shortcut} and ${this.fallbackShortcut}.`
    );
    return false;
  }

  toggleVoice() {
    if (!this.voiceClient) return;
    const currentlyActive =
      typeof this.voiceClient.isBusy === "boolean"
        ? this.voiceClient.isBusy
        : this.isListening;
    if (!currentlyActive) {
      this.isListening = true;
      this.voiceClient.startSession("push_to_talk");
    } else {
      this.isListening = false;
      this.voiceClient.endSession();
    }
  }

  reset() {
    this.isListening = false;
  }

  unregister() {
    if (this.globalShortcut && this.activeShortcut) {
      this.globalShortcut.unregister(this.activeShortcut);
    }
  }
}

module.exports = HotkeyManager;
