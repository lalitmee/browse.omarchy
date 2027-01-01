var FRECENCY_HALF_LIFE_MS = 7 * 24 * 60 * 60 * 1000;
var STATE_VERSION = 1;

/**
 * Compute a non-negative frecency boost combining logarithmic frequency and exponential recency decay.
 */
function score(entry, nowMs) {
  if (!entry || typeof entry !== "object") {
    return 0;
  }
  var count =
    typeof entry.count === "number" && isFinite(entry.count) && entry.count > 0 ? entry.count : 0;
  if (count <= 0) {
    return 0;
  }
  var now = typeof nowMs === "number" && isFinite(nowMs) ? nowMs : Date.now();
  var lastUsed =
    typeof entry.lastUsed === "number" && isFinite(entry.lastUsed) && entry.lastUsed > 0
      ? entry.lastUsed
      : 0;
  var ageMs = Math.max(0, now - lastUsed);
  var decay = 0.5 ** (ageMs / FRECENCY_HALF_LIFE_MS);
  var value = 100 * (1 + Math.log(count)) * decay;
  return isFinite(value) && value > 0 ? value : 0;
}

/**
 * Return a new state object with the launch count, timestamp, and optional promptHistory updated.
 */
function recordLaunch(state, url, nowMs, queryInput) {
  var nextFrecency = {};
  var nextHistory = {};
  if (state && typeof state === "object" && !Array.isArray(state)) {
    if (state.frecency && typeof state.frecency === "object" && !Array.isArray(state.frecency)) {
      var keys = Object.keys(state.frecency);
      for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        var item = state.frecency[key];
        if (typeof key === "string" && key.trim() !== "" && item && typeof item === "object") {
          var c =
            typeof item.count === "number" && isFinite(item.count) && item.count >= 0
              ? Math.floor(item.count)
              : 0;
          var lu =
            typeof item.lastUsed === "number" && isFinite(item.lastUsed) && item.lastUsed >= 0
              ? item.lastUsed
              : 0;
          nextFrecency[key] = { count: c, lastUsed: lu };
        }
      }
    }
    if (
      state.promptHistory &&
      typeof state.promptHistory === "object" &&
      !Array.isArray(state.promptHistory)
    ) {
      var hKeys = Object.keys(state.promptHistory);
      for (var h = 0; h < hKeys.length; h++) {
        var hKey = hKeys[h];
        var hList = state.promptHistory[hKey];
        if (
          typeof hKey === "string" &&
          hKey.trim() !== "" &&
          hKey !== "__proto__" &&
          Array.isArray(hList)
        ) {
          var copy = [];
          for (var idx = 0; idx < hList.length && copy.length < 15; idx++) {
            if (
              typeof hList[idx] === "string" &&
              hList[idx].trim() !== "" &&
              copy.indexOf(hList[idx].trim()) === -1
            ) {
              copy.push(hList[idx].trim());
            }
          }
          if (copy.length > 0) {
            nextHistory[hKey] = copy;
          }
        }
      }
    }
  }

  if (typeof url === "string" && url.trim() !== "") {
    var targetUrl = url.trim();
    var prev = nextFrecency[targetUrl];
    var prevCount = prev ? prev.count : 0;
    var now = typeof nowMs === "number" && isFinite(nowMs) && nowMs >= 0 ? nowMs : Date.now();
    nextFrecency[targetUrl] = {
      count: prevCount + 1,
      lastUsed: now,
    };

    if (typeof queryInput === "string" && queryInput.trim() !== "") {
      var cleanQuery = queryInput.trim();
      var existing = Array.isArray(nextHistory[targetUrl]) ? nextHistory[targetUrl] : [];
      var updated = [cleanQuery];
      for (var k = 0; k < existing.length && updated.length < 15; k++) {
        if (existing[k] !== cleanQuery) {
          updated.push(existing[k]);
        }
      }
      nextHistory[targetUrl] = updated;
    }
  }

  return {
    version: STATE_VERSION,
    frecency: nextFrecency,
    promptHistory: nextHistory,
  };
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    score: score,
    recordLaunch: recordLaunch,
  };
}
