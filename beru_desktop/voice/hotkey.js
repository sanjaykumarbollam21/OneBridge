/**
 * Global hotkey manager for Beru Desktop.
 * UX_SPEC Section 7: Defaults to Super+Alt+B (Win+Alt+B) with conflict fallback to CommandOrControl+Shift+Space.
 */

const { globalShortcut } = require("electron");

class HotkeyManager {
  constructor(voiceClient, shortcut = "Super+Alt+B", fallbackShortcut = "CommandOrControl+Shift+Space") {
    this.voiceClient = voiceClient;
    this.shortcut = shortcut;
    this.fallbackShortcut = fallbackShortcut;
    this.activeShortcut = null;
    this.conflictFallbackUsed = false;
    this.isListening = false;
  }

  register() {
    if (!globalShortcut) return false;
    let success = false;
    try {
      success = globalShortcut.register(this.shortcut, () => this.toggleVoice());
    } catch (_) {
      success = false;
    }

    if (success) {
      this.activeShortcut = this.shortcut;
      this.conflictFallbackUsed = false;
      console.log(`Beru global hotkey registered: ${this.shortcut}`);
      return true;
    }

    console.warn(`Hotkey ${this.shortcut} conflicted; falling back to ${this.fallbackShortcut}`);
    try {
      const fbSuccess = globalShortcut.register(this.fallbackShortcut, () => this.toggleVoice());
      if (fbSuccess) {
        this.activeShortcut = this.fallbackShortcut;
        this.conflictFallbackUsed = true;
        return true;
      }
    } catch (_) {}
    return false;
  }

  toggleVoice() {
    if (!this.voiceClient) return;
    if (!this.isListening) {
      this.isListening = true;
      this.voiceClient.startSession("hotkey");
    } else {
      this.isListening = false;
      this.voiceClient.endSession();
    }
  }

  reset() {
    this.isListening = false;
  }

  unregister() {
    if (globalShortcut && this.activeShortcut) {
      globalShortcut.unregister(this.activeShortcut);
    }
  }
}

module.exports = HotkeyManager;
