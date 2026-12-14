/**
 * Desktop Skill Execution Handlers for Windows PC (Phases 1-8).
 */

const { exec } = require("child_process");
const os = require("os");
const path = require("path");
const fs = require("fs");
const DesktopFileIndex = require("../files/file_index");

function parseDurationMs(raw) {
  const str = String(raw || "60").toLowerCase();
  const m = str.match(/\d+/);
  const num = m ? parseInt(m[0], 10) : 60;
  if (str.includes("hour") || str.includes("hr")) return num * 3600 * 1000;
  if (str.includes("min")) return num * 60 * 1000;
  return Math.max(1, num) * 1000;
}

class DesktopSkillExecutor {
  static sanitizeAppName(rawName) {
    return String(rawName || "")
      .replace(/["';&|`$<>]/g, "")
      .trim()
      .replace(/[.!?,;:\s]+$/g, "")
      .replace(/\s+app$/i, "")
      .trim();
  }

  static sanitizeWebUrl(rawUrl) {
    const raw = String(rawUrl || "").trim().replace(/[.,;!?]+$/g, "");
    if (!raw || /\s/.test(raw)) return null;
    const low = raw.toLowerCase();
    if (/^(?:javascript|file|data|vbscript|ms-[a-z-]+):/i.test(low)) {
      return null;
    }
    const withScheme = raw.includes("://") ? raw : `https://${raw}`;
    try {
      const parsed = new URL(withScheme);
      if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return null;
      if (!parsed.hostname || (!parsed.hostname.includes(".") && parsed.hostname !== "localhost")) {
        return null;
      }
      return { url: parsed.toString(), host: parsed.hostname };
    } catch (_) {
      return null;
    }
  }

  static buildLaunchCommand(rawName) {
    const clean = DesktopSkillExecutor.sanitizeAppName(rawName);
    const aliases = {
      calculator: "calc.exe",
      calc: "calc.exe",
      notepad: "notepad.exe",
      paint: "mspaint.exe",
      settings: "ms-settings:",
      "file explorer": "explorer.exe",
      explorer: "explorer.exe",
      terminal: "wt.exe",
      cmd: "cmd.exe",
      "command prompt": "cmd.exe",
      powershell: "powershell.exe",
      "task manager": "taskmgr.exe",
      chrome: "chrome",
      "google chrome": "chrome",
      edge: "msedge",
      "microsoft edge": "msedge",
      firefox: "firefox",
      brave: "brave",
      vscode: "code",
      "vs code": "code",
      "visual studio code": "code",
      word: "winword",
      "microsoft word": "winword",
      excel: "excel",
      "microsoft excel": "excel",
      powerpoint: "powerpnt",
      "microsoft powerpoint": "powerpnt",
      vlc: "vlc"
    };
    const target = aliases[clean.toLowerCase()];
    if (target) {
      return `powershell -NoProfile -Command "Start-Process '${target}'"`;
    }
    const escaped = clean.replace(/'/g, "''");
    const norm = clean.replace(/[^a-zA-Z0-9]/g, "").toLowerCase();
    const ps = `$q = '${escaped}'; $n = '${norm}'; $apps = Get-StartApps; $m = $apps | Where-Object { $_.Name -ieq $q } | Select-Object -First 1; if (-not $m -and $n) { $m = $apps | Where-Object { ($_.Name -replace '[^a-zA-Z0-9]', '').ToLower() -eq $n } | Select-Object -First 1 }; if (-not $m) { $m = $apps | Where-Object { $_.Name -ilike ('*' + $q + '*') } | Select-Object -First 1 }; if (-not $m -and $n.Length -ge 2) { $m = $apps | Where-Object { ($_.Name -replace '[^a-zA-Z0-9]', '').ToLower().Contains($n) } | Select-Object -First 1 }; if ($m) { Start-Process ('shell:AppsFolder\\' + $m.AppID) } else { Start-Process $q }`;
    return `powershell -NoProfile -Command "${ps}"`;
  }

  static WINDOW_CONTROL_OPS = new Set([
    "show_desktop",
    "minimize_window",
    "maximize_window",
    "snap_left",
    "snap_right",
    "sleep_display"
  ]);

  static buildWindowControlCommand(op) {
    const cleanOp = String(op || "").toLowerCase();
    const user32Sig = '[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c); [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags); [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr wParam, IntPtr lParam);';
    const wrapUser32 = (body) => {
      const ps = `Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class OBWin { ${user32Sig} }'; ${body}`;
      return `powershell -NoProfile -Command "${ps}"`;
    };

    switch (cleanOp) {
      case "show_desktop":
        return `powershell -NoProfile -Command "(New-Object -ComObject Shell.Application).MinimizeAll()"`;
      case "minimize_window":
        return wrapUser32("$h = [OBWin]::GetForegroundWindow(); if ($h -ne [IntPtr]::Zero) { [OBWin]::ShowWindow($h, 6) | Out-Null }");
      case "maximize_window":
        return wrapUser32("$h = [OBWin]::GetForegroundWindow(); if ($h -ne [IntPtr]::Zero) { [OBWin]::ShowWindow($h, 3) | Out-Null }");
      case "snap_left":
        return wrapUser32("Add-Type -AssemblyName System.Windows.Forms; $h = [OBWin]::GetForegroundWindow(); if ($h -ne [IntPtr]::Zero) { $wa = [System.Windows.Forms.Screen]::FromHandle($h).WorkingArea; $w = [int]($wa.Width / 2); [OBWin]::ShowWindow($h, 9) | Out-Null; [OBWin]::SetWindowPos($h, [IntPtr]::Zero, $wa.Left, $wa.Top, $w, $wa.Height, 0x0044) | Out-Null }");
      case "snap_right":
        return wrapUser32("Add-Type -AssemblyName System.Windows.Forms; $h = [OBWin]::GetForegroundWindow(); if ($h -ne [IntPtr]::Zero) { $wa = [System.Windows.Forms.Screen]::FromHandle($h).WorkingArea; $half = [int]($wa.Width / 2); $w = $wa.Width - $half; [OBWin]::ShowWindow($h, 9) | Out-Null; [OBWin]::SetWindowPos($h, [IntPtr]::Zero, ($wa.Left + $half), $wa.Top, $w, $wa.Height, 0x0044) | Out-Null }");
      case "sleep_display":
        return wrapUser32("[OBWin]::SendMessage([IntPtr]0xffff, 0x0112, [IntPtr]0xF170, [IntPtr]2) | Out-Null");
      default:
        return null;
    }
  }

  static resolveSafePath(rawInput, approvedRoots, requireFile = false) {
    const raw = String(rawInput || "").trim();
    if (!raw || DesktopFileIndex.hasUnsafePathTokens(raw)) {
      return null;
    }
    const roots = Array.isArray(approvedRoots) ? approvedRoots.map((r) => path.resolve(r)) : [];
    const candidates = path.isAbsolute(raw)
      ? [path.resolve(raw)]
      : roots.map((r) => path.resolve(path.join(r, raw)));

    for (const cand of candidates) {
      const inside = roots.some((root) => DesktopFileIndex.isPathInsideRoot(cand, root));
      if (!inside) continue;
      try {
        if (!fs.existsSync(cand)) continue;
        const stat = fs.statSync(cand);
        if (requireFile ? stat.isFile() : (stat.isDirectory() || stat.isFile())) {
          return cand;
        }
      } catch (_) {}
    }
    return null;
  }

  constructor({ fileIndex = null, openExternal = null, openPath = null, onNotify = null, execFn = null } = {}) {
    this.fileIndex = fileIndex;
    this.openExternal = openExternal;
    this.openPath = openPath;
    this.onNotify = onNotify;
    this.execFn = execFn || exec;
    this.dndEnabled = false;
    this.activeTimers = [];
  }

  async execute(action, params = {}) {
    switch (action) {
      case "ping":
        return { status: "ok", outcome: "done", result: { status: "done", pong: true, platform: "windows" } };

      case "lock":
      case "lock_device":
        return this._execCmd("rundll32.exe user32.dll,LockWorkStation", { locked: true });

      case "volume":
      case "set_volume": {
        const level = Math.max(0, Math.min(100, Number(params.level ?? 50)));
        const ps = `$obj = New-Object -ComObject WScript.Shell; 1..50 | ForEach-Object { $obj.SendKeys([char]174) }; $steps = [math]::Round(${level} / 2); 1..$steps | ForEach-Object { $obj.SendKeys([char]175) }`;
        return this._execCmd(`powershell -NoProfile -Command "${ps}"`, { volume: level });
      }

      case "open_app": {
        const appName = DesktopSkillExecutor.sanitizeAppName(params.app_name);
        if (!appName) return { status: "error", error: "Missing app_name" };
        const cmd = DesktopSkillExecutor.buildLaunchCommand(appName);
        return this._execCmd(cmd, {
          launched: appName
        });
      }

      case "web_search": {
        const query = String(params.query || "").trim();
        if (!query) return { status: "error", error: "Missing search query" };
        const engine = String(params.engine || "google").toLowerCase();
        const encoded = encodeURIComponent(query);
        let url = `https://www.google.com/search?q=${encoded}`;
        if (engine === "duckduckgo") url = `https://duckduckgo.com/?q=${encoded}`;
        else if (engine === "bing") url = `https://www.bing.com/search?q=${encoded}`;
        else if (engine === "youtube") url = `https://www.youtube.com/results?search_query=${encoded}`;

        if (!this.openExternal) {
          return {
            status: "error",
            outcome: "unsupported",
            error: "Browser opener unavailable",
            result: { status: "unsupported", missing: "openExternal" }
          };
        }
        await this.openExternal(url);
        return { status: "ok", outcome: "opened_ui", result: { status: "opened_ui", url, engine, query } };
      }

      case "open_website": {
        const parsed = DesktopSkillExecutor.sanitizeWebUrl(params.url || params.website);
        if (!parsed) {
          return { status: "error", outcome: "failed", error: "Invalid or unsupported website URL" };
        }
        if (!this.openExternal) {
          return {
            status: "error",
            outcome: "unsupported",
            error: "Browser opener unavailable",
            result: { status: "unsupported", missing: "openExternal" }
          };
        }
        await this.openExternal(parsed.url);
        return {
          status: "ok",
          outcome: "opened_ui",
          result: { status: "opened_ui", opened_website: true, url: parsed.url, host: parsed.host }
        };
      }

      case "set_timer": {
        const ms = parseDurationMs(params.duration || "60s");
        const label = params.label || "OneBridge Timer";
        const timerId = setTimeout(() => {
          if (this.onNotify) {
            this.onNotify("Timer Finished", `${label} (${params.duration || "done"})`);
          }
        }, Math.min(ms, 24 * 3600 * 1000));
        this.activeTimers.push(timerId);
        return { status: "ok", outcome: "done", result: { status: "done", timer_ms: ms, label } };
      }

      case "set_reminder": {
        if (!this.onNotify) {
          return {
            status: "error",
            outcome: "unsupported",
            error: "Notification handler unavailable",
            result: { status: "unsupported", missing: "onNotify" }
          };
        }
        const title = String(params.title || "Reminder");
        this.onNotify("Reminder Set", `${title}${params.time ? ` (${params.time})` : ""}`);
        return { status: "ok", outcome: "done", result: { status: "done", title, time: params.time || null } };
      }

      case "toggle_dnd": {
        if (!this.openExternal) {
          return {
            status: "error",
            outcome: "unsupported",
            error: "Windows Focus Assist control requires openExternal",
            result: { status: "unsupported", missing: "Focus Assist settings" }
          };
        }
        const st = String(params.state || "toggle").toLowerCase();
        if (st === "on") this.dndEnabled = true;
        else if (st === "off") this.dndEnabled = false;
        else this.dndEnabled = !this.dndEnabled;
        await this.openExternal("ms-settings:quiethours");
        return {
          status: "ok",
          outcome: "opened_ui",
          result: { status: "opened_ui", dnd: this.dndEnabled, opened_panel: "quiethours" }
        };
      }

      case "media_control": {
        const cmd = String(params.command || "toggle").toLowerCase();
        const keyMap = {
          play: 179,
          pause: 179,
          toggle: 179,
          next: 176,
          previous: 177,
          stop: 178,
          mute: 173,
          unmute: 173
        };
        const vk = keyMap[cmd];
        if (!vk) return { status: "error", error: `Unsupported media command: ${cmd}` };
        const ps = `(New-Object -ComObject WScript.Shell).SendKeys([char]${vk})`;
        return this._execCmd(`powershell -NoProfile -Command "${ps}"`, { command: cmd });
      }

      case "quick_settings": {
        const setting = String(params.setting || "").toLowerCase();
        const uriMap = {
          wifi: "ms-settings:network-wifi",
          bluetooth: "ms-settings:bluetooth",
          data: "ms-settings:network-cellular",
          mobile_data: "ms-settings:network-cellular",
          brightness: "ms-settings:display",
          hotspot: "ms-settings:network-mobilehotspot",
          airplane_mode: "ms-settings:network-airplanemode",
          battery_saver: "ms-settings:batterysaver"
        };
        const uri = uriMap[setting];
        if (!uri) {
          return {
            status: "error",
            outcome: "unsupported",
            error: `Unsupported quick_settings target: ${setting}`,
            result: { status: "unsupported", missing: setting }
          };
        }
        if (!this.openExternal) {
          return {
            status: "error",
            outcome: "unsupported",
            error: "Settings panel opener unavailable",
            result: { status: "unsupported", missing: "openExternal" }
          };
        }
        await this.openExternal(uri);
        return {
          status: "ok",
          outcome: "opened_ui",
          result: { status: "opened_ui", status_text: "opened panel", setting, state: params.state || "toggle" }
        };
      }

      case "find_file": {
        if (!this.fileIndex) {
          return { status: "error", outcome: "unsupported", error: "FileIndex unavailable", result: { status: "unsupported", missing: "fileIndex" } };
        }
        const matches = this.fileIndex.findFile(String(params.query || ""));
        return { status: "ok", outcome: "done", result: { status: "done", matches } };
      }

      case "pc_file_and_system":
        return this._handlePcSystem(params);

      case "show_desktop":
      case "minimize_window":
      case "maximize_window":
      case "snap_left":
      case "snap_right":
      case "sleep_display":
        return this._handlePcSystem({ operation: action });

      default:
        return { status: "error", outcome: "unsupported", error: "unsupported", result: { status: "unsupported", missing: action } };
    }
  }

  async _handlePcSystem(params) {
    const op = String(params.operation || "").toLowerCase();
    switch (op) {
      case "battery_status": {
        const ps = "Get-CimInstance Win32_Battery | Select-Object EstimatedChargeRemaining,BatteryStatus | ConvertTo-Json";
        return this._execCmd(`powershell -NoProfile -Command "${ps}"`, { operation: op });
      }
      case "disk_usage": {
        const ps = "Get-PSDrive -PSProvider FileSystem | Select-Object Name,Used,Free | ConvertTo-Json";
        return this._execCmd(`powershell -NoProfile -Command "${ps}"`, { operation: op });
      }
      case "open_folder": {
        const rawFolder = String(params.path || "downloads").trim();
        if (DesktopFileIndex.hasUnsafePathTokens(rawFolder)) {
          return { status: "error", outcome: "failed", error: "Unsafe folder path rejected" };
        }
        const home = os.homedir();
        const allowed = {
          downloads: path.join(home, "Downloads"),
          documents: path.join(home, "Documents"),
          desktop: path.join(home, "Desktop"),
          pictures: path.join(home, "Pictures"),
          videos: path.join(home, "Videos"),
          music: path.join(home, "Music")
        };
        const approvedRoots = Object.values(allowed);
        let targetDir = allowed[rawFolder.toLowerCase()];
        if (!targetDir) {
          targetDir = DesktopSkillExecutor.resolveSafePath(rawFolder, approvedRoots, false);
        }
        if (!targetDir || !fs.existsSync(targetDir)) {
          return { status: "error", outcome: "failed", error: "Folder not found" };
        }
        if (this.openPath) {
          const errStr = await this.openPath(targetDir);
          if (errStr) {
            return { status: "error", outcome: "failed", error: errStr, result: { status: "failed", error: errStr } };
          }
          return {
            status: "ok",
            outcome: "opened_ui",
            result: { status: "opened_ui", operation: "open_folder", opened: targetDir }
          };
        }
        return this._execCmd(`explorer "${targetDir}"`, { operation: "open_folder", opened: targetDir });
      }
      case "open_file": {
        const rawQuery = String(params.path || params.query || "").trim();
        if (!rawQuery || DesktopFileIndex.hasUnsafePathTokens(rawQuery)) {
          return { status: "error", outcome: "failed", error: "Unsafe or empty file path rejected" };
        }
        const home = os.homedir();
        const roots = this.fileIndex && Array.isArray(this.fileIndex.approvedFolders)
          ? this.fileIndex.approvedFolders
          : [path.join(home, "Downloads"), path.join(home, "Documents"), path.join(home, "Desktop")];

        let targetFile = DesktopSkillExecutor.resolveSafePath(rawQuery, roots, true);
        if (!targetFile && this.fileIndex) {
          const matches = this.fileIndex.findFile(rawQuery);
          if (matches && matches.length > 0) {
            targetFile = DesktopSkillExecutor.resolveSafePath(matches[0].path, roots, true);
          }
        }
        if (!targetFile) {
          return { status: "error", outcome: "failed", error: `File not found in approved folders: ${rawQuery}` };
        }
        if (this.openPath) {
          const errStr = await this.openPath(targetFile);
          if (errStr) {
            return { status: "error", outcome: "failed", error: errStr, result: { status: "failed", error: errStr } };
          }
          return {
            status: "ok",
            outcome: "opened_ui",
            result: {
              status: "opened_ui",
              operation: "open_file",
              opened_file: path.basename(targetFile),
              opened: targetFile
            }
          };
        }
        return {
          status: "error",
          outcome: "unsupported",
          error: "File opener unavailable",
          result: { status: "unsupported", missing: "openPath" }
        };
      }
      case "screenshot": {
        const outDir = path.join(os.homedir(), "Pictures", "BeruScreenshots");
        const outFile = path.join(outDir, `screenshot_${Date.now()}.png`);
        const ps = `New-Item -ItemType Directory -Force -Path '${outDir}' | Out-Null; Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $b = [System.Windows.Forms.SystemInformation]::VirtualScreen; $bmp = New-Object System.Drawing.Bitmap $b.Width,$b.Height; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Left,$b.Top,0,0,$bmp.Size); $bmp.Save('${outFile}');`;
        return this._execCmd(`powershell -NoProfile -Command "${ps}"`, { saved_to: outFile });
      }
      case "shutdown":
        return this._execCmd("shutdown /s /t 5", { operation: "shutdown" });
      case "restart":
        return this._execCmd("shutdown /r /t 5", { operation: "restart" });
      case "sleep":
        return this._execCmd("rundll32.exe powrprof.dll,SetSuspendState 0,1,0", { operation: "sleep" });
      case "list_processes": {
        const ps = "Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name,CPU | ConvertTo-Json";
        return this._execCmd(`powershell -NoProfile -Command "${ps}"`, { operation: op });
      }
      case "show_desktop":
      case "minimize_window":
      case "maximize_window":
      case "snap_left":
      case "snap_right":
      case "sleep_display": {
        const winCmd = DesktopSkillExecutor.buildWindowControlCommand(op);
        if (!winCmd) {
          return { status: "error", outcome: "unsupported", error: `Unsupported window operation: ${op}` };
        }
        return this._execCmd(winCmd, { operation: op });
      }
      default:
        return { status: "error", error: `Unsupported pc operation: ${op}` };
    }
  }

  _execCmd(cmd, okData) {
    return new Promise((resolve) => {
      this.execFn(cmd, { timeout: 8000 }, (err, stdout) => {
        if (err) {
          resolve({ status: "error", outcome: "failed", error: err.message, result: { status: "failed", error: err.message } });
        } else {
          resolve({ status: "ok", outcome: "done", result: { status: "done", ...okData, stdout: (stdout || "").trim() } });
        }
      });
    });
  }
}

module.exports = DesktopSkillExecutor;
