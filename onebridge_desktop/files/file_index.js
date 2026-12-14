/**
 * Desktop File Search Indexer for Electron / Node.js.
 * Searches approved user folders up to a bounded depth and returns up to 5 matching candidates.
 */

const fs = require("fs");
const os = require("os");
const path = require("path");

const SKIP_DIRS = new Set(["node_modules", ".git", "__pycache__", ".venv", ".dart_tool"]);

class DesktopFileIndex {
  constructor(approvedFolders = []) {
    const home = os.homedir() || process.env.USERPROFILE || process.env.HOME || ".";
    this.approvedFolders = approvedFolders.length > 0 ? approvedFolders.map((f) => path.resolve(f)) : [
      path.resolve(path.join(home, "Downloads")),
      path.resolve(path.join(home, "Documents")),
      path.resolve(path.join(home, "Desktop"))
    ];
  }

  static isPathInsideRoot(candidatePath, rootPath) {
    const rel = path.relative(path.resolve(rootPath), path.resolve(candidatePath));
    return rel === "" || (!rel.startsWith("..") && !path.isAbsolute(rel));
  }

  static hasUnsafePathTokens(rawQuery) {
    const raw = String(rawQuery || "").trim();
    if (!raw) return true;
    if (raw.includes("\0") || raw.includes("..")) return true;
    if (/^[\\/]{2}/.test(raw)) return true; // UNC network path
    if (/%[^%]+%/.test(raw) || /\$env:/i.test(raw)) return true;
    return false;
  }

  findFile(query, maxDepth = 2) {
    const rawQuery = String(query || "").trim();
    if (!rawQuery || DesktopFileIndex.hasUnsafePathTokens(rawQuery)) {
      return [];
    }

    const lowerQuery = rawQuery.toLowerCase();
    const tokens = lowerQuery
      .replace(/[^\w.\-\s]/g, " ")
      .split(/\s+/)
      .filter((t) => t.length >= 2);

    const extHints = [];
    if (tokens.includes("pdf") || lowerQuery.endsWith(".pdf")) extHints.push(".pdf");
    if (tokens.includes("photo") || tokens.includes("image")) extHints.push(".jpg", ".jpeg", ".png");
    const nameTokens = tokens.filter((t) => !["pdf", "photo", "image", "file"].includes(t));

    const candidates = [];

    const scanDir = (dirPath, depth) => {
      if (!fs.existsSync(dirPath)) return;
      let entries;
      try {
        entries = fs.readdirSync(dirPath, { withFileTypes: true });
      } catch (_) {
        return;
      }

      for (const entry of entries) {
        const entryName = entry.name;
        if (entryName.startsWith(".") || SKIP_DIRS.has(entryName)) continue;
        const fullPath = path.join(dirPath, entryName);

        if (entry.isDirectory()) {
          if (depth < maxDepth) {
            scanDir(fullPath, depth + 1);
          }
          continue;
        }
        if (!entry.isFile()) continue;

        const lowerName = entryName.toLowerCase();
        const extMatched = extHints.length > 0 && extHints.some((ext) => lowerName.endsWith(ext));
        const directMatch = lowerName.includes(lowerQuery);
        const tokenMatched =
          nameTokens.length > 0 && nameTokens.every((tok) => lowerName.includes(tok));

        if (!directMatch && !tokenMatched && !(extMatched && nameTokens.length === 0)) {
          continue;
        }

        let score = 0;
        if (lowerName === lowerQuery) score += 100;
        if (directMatch) score += 40;
        if (tokenMatched) score += 30;
        if (extMatched) score += 20;

        try {
          const stat = fs.statSync(fullPath);
          candidates.push({
            path: fullPath,
            name: entryName,
            size: stat.size,
            modified: stat.mtimeMs,
            type: this._deriveMime(entryName),
            _score: score
          });
        } catch (_) {}
      }
    };

    for (const folder of this.approvedFolders) {
      scanDir(folder, 1);
    }

    candidates.sort((a, b) => (b._score - a._score) || (b.modified - a.modified));
    return candidates.slice(0, 5).map(({ _score, ...rest }) => rest);
  }

  _deriveMime(filename) {
    const low = String(filename || "").toLowerCase();
    if (low.endsWith(".pdf")) return "application/pdf";
    if (low.endsWith(".jpg") || low.endsWith(".jpeg") || low.endsWith(".png")) return "image/jpeg";
    if (low.endsWith(".docx") || low.endsWith(".doc")) return "application/msword";
    if (low.endsWith(".txt")) return "text/plain";
    if (low.endsWith(".zip")) return "application/zip";
    return "application/octet-stream";
  }
}

module.exports = DesktopFileIndex;
