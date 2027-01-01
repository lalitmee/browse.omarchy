var cachedFrecency = null;

function resolveFrecency(deps) {
  if (deps && deps.Frecency) {
    return deps.Frecency;
  }
  if (!cachedFrecency && typeof require === "function") {
    cachedFrecency = require("./Frecency.js");
  }
  return cachedFrecency;
}

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isWordBoundaryChar(ch) {
  return (
    ch === " " ||
    ch === ":" ||
    ch === "/" ||
    ch === "-" ||
    ch === "_" ||
    ch === "." ||
    ch === "?" ||
    ch === "&" ||
    ch === "#"
  );
}

/**
 * Compute subsequence fuzzy match score (> 0 when all needle chars appear in haystack in order).
 */
function fuzzyScore(needle, haystack) {
  if (!needle || !haystack || needle.length > haystack.length) {
    return 0;
  }

  var ni = 0;
  var consecutive = 0;
  var score = 0;
  var firstMatch = -1;
  var prevMatch = -1;

  for (var hi = 0; hi < haystack.length && ni < needle.length; hi++) {
    if (haystack.charAt(hi) === needle.charAt(ni)) {
      if (firstMatch === -1) {
        firstMatch = hi;
      }
      score += 10;
      if (prevMatch === hi - 1) {
        consecutive += 1;
        score += 15 * consecutive;
      } else {
        consecutive = 0;
      }
      if (hi === 0 || isWordBoundaryChar(haystack.charAt(hi - 1))) {
        score += 20;
      }
      prevMatch = hi;
      ni += 1;
    }
  }

  if (ni < needle.length) {
    return 0;
  }

  var span = prevMatch - firstMatch + 1;
  var gapPenalty = Math.min(span - needle.length, 60);
  var startPenalty = Math.min(firstMatch, 30);
  return Math.max(10, score - gapPenalty - startPenalty);
}

function hasWordBoundarySubstring(haystack, needle) {
  var idx = haystack.indexOf(needle);
  while (idx !== -1) {
    if (idx === 0 || isWordBoundaryChar(haystack.charAt(idx - 1))) {
      return true;
    }
    idx = haystack.indexOf(needle, idx + 1);
  }
  return false;
}

function scoreFieldSubstringOrFuzzy(term, text, weights) {
  if (!text) {
    return 0;
  }
  if (text === term) {
    return weights.exact;
  }
  if (text.indexOf(term) === 0) {
    return weights.prefix;
  }
  var subIdx = text.indexOf(term);
  if (subIdx !== -1) {
    if (weights.wordBoundary && hasWordBoundarySubstring(text, term)) {
      return weights.wordBoundary;
    }
    return weights.substring + Math.max(0, 80 - subIdx);
  }
  var fScore = fuzzyScore(term, text);
  if (fScore > 0) {
    return weights.fuzzyBase + Math.min(fScore, weights.fuzzyCap);
  }
  return 0;
}

var ALIAS_WEIGHTS = {
  exact: 10000,
  prefix: 5000,
  wordBoundary: 0,
  substring: 2200,
  fuzzyBase: 1400,
  fuzzyCap: 400,
};

var TITLE_WEIGHTS = {
  exact: 4000,
  prefix: 2500,
  wordBoundary: 1800,
  substring: 1200,
  fuzzyBase: 400,
  fuzzyCap: 400,
};

var TAG_WEIGHTS = {
  exact: 1500,
  prefix: 1000,
  wordBoundary: 0,
  substring: 600,
  fuzzyBase: 250,
  fuzzyCap: 250,
};

var FOLDER_WEIGHTS = {
  exact: 1100,
  prefix: 900,
  wordBoundary: 750,
  substring: 500,
  fuzzyBase: 200,
  fuzzyCap: 200,
};

function scoreUrl(term, url) {
  if (!url) {
    return 0;
  }
  var idx = url.indexOf(term);
  if (idx !== -1) {
    if (idx === 0 || isWordBoundaryChar(url.charAt(idx - 1))) {
      return 900;
    }
    return 700;
  }
  var fScore = fuzzyScore(term, url);
  if (fScore > 0) {
    return 150 + Math.min(fScore, 150);
  }
  return 0;
}

function scoreSingleTerm(term, prepared) {
  var best = 0;

  var aliasScore = scoreFieldSubstringOrFuzzy(term, prepared.alias, ALIAS_WEIGHTS);
  if (aliasScore > best) {
    best = aliasScore;
  }

  var titleScore = scoreFieldSubstringOrFuzzy(term, prepared.title, TITLE_WEIGHTS);
  if (titleScore > best) {
    best = titleScore;
  }

  for (var i = 0; i < prepared.tags.length; i++) {
    var tagScore = scoreFieldSubstringOrFuzzy(term, prepared.tags[i], TAG_WEIGHTS);
    if (tagScore > best) {
      best = tagScore;
    }
  }

  var folderScore = scoreFieldSubstringOrFuzzy(term, prepared.folder, FOLDER_WEIGHTS);
  if (folderScore > best) {
    best = folderScore;
  }

  var urlScore = scoreUrl(term, prepared.url);
  if (urlScore > best) {
    best = urlScore;
  }

  return best;
}

function prepareEntry(entry) {
  var tags = [];
  if (Array.isArray(entry.tags)) {
    for (var i = 0; i < entry.tags.length; i++) {
      if (typeof entry.tags[i] === "string" && entry.tags[i].trim() !== "") {
        tags.push(entry.tags[i].trim().toLowerCase());
      }
    }
  }
  return {
    alias: typeof entry.alias === "string" ? entry.alias.trim().toLowerCase() : "",
    title: typeof entry.title === "string" ? entry.title.trim().toLowerCase() : "",
    url: typeof entry.url === "string" ? entry.url.trim().toLowerCase() : "",
    folder: typeof entry.folder === "string" ? entry.folder.trim().toLowerCase() : "",
    tags: tags,
  };
}

function scoreQuery(query, entry) {
  var prepared = prepareEntry(entry);
  var fullScore = scoreSingleTerm(query, prepared);

  if (/\s/.test(query)) {
    var tokens = query.split(/\s+/);
    var sum = 0;
    var allMatched = true;
    for (var i = 0; i < tokens.length; i++) {
      if (!tokens[i]) {
        continue;
      }
      var tokenScore = scoreSingleTerm(tokens[i], prepared);
      if (tokenScore <= 0) {
        allMatched = false;
        break;
      }
      sum += tokenScore;
    }
    if (allMatched && sum > 0) {
      var tokenScoreTotal = Math.round(sum * 0.85);
      if (tokenScoreTotal > fullScore) {
        return tokenScoreTotal;
      }
    }
  }

  return fullScore;
}

function sourceKindPriority(kind) {
  if (kind === "global") {
    return 0;
  }
  if (kind === "external") {
    return 1;
  }
  return 2;
}

/**
 * Filter, match, and rank UnifiedEntry bookmarks by query, alias boost, and frecency.
 */
function rankBookmarks(options, maybeDeps) {
  var opts = isPlainObject(options) ? options : {};
  var entries = Array.isArray(opts.entries) ? opts.entries : [];
  var query = typeof opts.query === "string" ? opts.query.trim().toLowerCase() : "";
  var sourceFilter =
    typeof opts.sourceFilter === "string" && opts.sourceFilter.trim() !== ""
      ? opts.sourceFilter.trim()
      : "all";
  var frecencyMap = isPlainObject(opts.frecencyMap) ? opts.frecencyMap : {};
  var nowMs = typeof opts.nowMs === "number" && isFinite(opts.nowMs) ? opts.nowMs : Date.now();
  var maxResults =
    typeof opts.maxResults === "number" && isFinite(opts.maxResults) && opts.maxResults >= 0
      ? Math.floor(opts.maxResults)
      : 100;

  var frecency = resolveFrecency(maybeDeps || opts.deps);
  var scored = [];

  for (var i = 0; i < entries.length; i++) {
    var entry = entries[i];
    if (!isPlainObject(entry)) {
      continue;
    }

    if (sourceFilter !== "all" && entry.sourceId !== sourceFilter) {
      continue;
    }

    var matchScore = 0;
    if (query !== "") {
      matchScore = scoreQuery(query, entry);
      if (matchScore <= 0) {
        continue;
      }
    }

    var frecencyEntry = typeof entry.url === "string" ? frecencyMap[entry.url] : null;
    var frecencyBoost = frecency && frecencyEntry ? frecency.score(frecencyEntry, nowMs) : 0;

    scored.push({
      entry: entry,
      totalScore: matchScore + frecencyBoost,
      kindOrder: sourceKindPriority(entry.sourceKind),
      index: i,
    });
  }

  scored.sort(function (a, b) {
    if (b.totalScore !== a.totalScore) {
      return b.totalScore - a.totalScore;
    }
    if (a.kindOrder !== b.kindOrder) {
      return a.kindOrder - b.kindOrder;
    }
    return a.index - b.index;
  });

  var totalMatched = scored.length;
  var limit = Math.min(maxResults, totalMatched);
  var items = [];
  for (var j = 0; j < limit; j++) {
    items.push(scored[j].entry);
  }

  return {
    items: items,
    totalMatched: totalMatched,
  };
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    rankBookmarks: rankBookmarks,
  };
}
