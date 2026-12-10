/**
 * Stage 1C Desktop environment variable resolution with temporary BERU_* deprecation aliases.
 */

function resolveEnvAlias(primaryKey, legacyKey, defaultValue = "", env = process.env, warnFn = console.warn) {
  if (env && env[primaryKey]) {
    return env[primaryKey];
  }
  if (env && env[legacyKey]) {
    warnFn(`[Config] Deprecated env var ${legacyKey} is set; migrate to ${primaryKey} before v1.1.`);
    return env[legacyKey];
  }
  return defaultValue;
}

function resolveHubUrlEnv(env = process.env, warnFn = console.warn) {
  return resolveEnvAlias("ONEBRIDGE_HUB_URL", "BERU_HUB_URL", "", env, warnFn);
}

module.exports = {
  resolveEnvAlias,
  resolveHubUrlEnv
};
