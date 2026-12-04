var FRECENCY_HALF_LIFE_MS = 7 * 24 * 60 * 60 * 1000;
var STATE_VERSION = 1;

/**
 * Compute a non-negative frecency boost combining logarithmic frequency and exponential recency decay.
 */
function score(entry, nowMs) {
  if (!entry || typeof entry !== "object") {
    return 0;
  }
  var count = (typeof entry.count === "number" && isFinite(entry.count) && entry.count > 0)
    ? entry.count
    : 0;
  if (count <= 0) {
    return 0;
  }
  var now = (typeof nowMs === "number" && isFinite(nowMs)) ? nowMs : Date.now();
  var lastUsed = (typeof entry.lastUsed === "number" && isFinite(entry.lastUsed) && entry.lastUsed > 0)
    ? entry.lastUsed
    : 0;
  var ageMs = Math.max(0, now - lastUsed);
  var decay = Math.pow(0.5, ageMs / FRECENCY_HALF_LIFE_MS);
  var value = 100 * (1 + Math.log(count)) * decay;
  return isFinite(value) && value > 0 ? value : 0;
}

/**
 * Return a new state object with the launch count and timestamp updated for url.
 */
function recordLaunch(state, url, nowMs) {
  var nextFrecency = {};
  if (state && typeof state === "object" && !Array.isArray(state) &&
      state.frecency && typeof state.frecency === "object" && !Array.isArray(state.frecency)) {
    var keys = Object.keys(state.frecency);
    for (var i = 0; i < keys.length; i++) {
      var key = keys[i];
      var item = state.frecency[key];
      if (typeof key === "string" && key.trim() !== "" && item && typeof item === "object") {
        var c = (typeof item.count === "number" && isFinite(item.count) && item.count >= 0)
          ? Math.floor(item.count)
          : 0;
        var lu = (typeof item.lastUsed === "number" && isFinite(item.lastUsed) && item.lastUsed >= 0)
          ? item.lastUsed
          : 0;
        nextFrecency[key] = { count: c, lastUsed: lu };
      }
    }
  }

  if (typeof url === "string" && url.trim() !== "") {
    var targetUrl = url.trim();
    var prev = nextFrecency[targetUrl];
    var prevCount = prev ? prev.count : 0;
    var now = (typeof nowMs === "number" && isFinite(nowMs) && nowMs >= 0) ? nowMs : Date.now();
    nextFrecency[targetUrl] = {
      count: prevCount + 1,
      lastUsed: now
    };
  }

  return {
    version: STATE_VERSION,
    frecency: nextFrecency
  };
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    score: score,
    recordLaunch: recordLaunch
  };
}
