const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const ROOT_DIR = path.resolve(__dirname, "..");
const UI_DIR = path.join(ROOT_DIR, "ui");

const REQUIRED_UI_FILES = [
  "PlainText.qml",
  "ResultRow.qml",
  "ConfirmBar.qml",
  "ActionPanel.qml",
  "QuicklinkForm.qml",
  "OnboardingView.qml",
  "SettingsView.qml",
];

function stripComments(source) {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .split("\n")
    .map((line) => line.replace(/(^|\s)\/\/.*$/, ""))
    .join("\n");
}

function collectQmlFiles(dir) {
  if (!fs.existsSync(dir)) {
    return [];
  }
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      files.push(...collectQmlFiles(full));
    } else if (entry.isFile() && entry.name.endsWith(".qml")) {
      files.push(full);
    }
  }
  return files.sort();
}

function extractBraceBlocks(source, startRegex) {
  const blocks = [];
  const flags = startRegex.flags.includes("g") ? startRegex.flags : `${startRegex.flags}g`;
  const re = new RegExp(startRegex.source, flags);
  let match;
  // biome-ignore lint/suspicious/noAssignInExpressions: RegExp.exec advances the global match cursor.
  while ((match = re.exec(source)) !== null) {
    const braceStart = source.indexOf("{", match.index);
    if (braceStart === -1) {
      continue;
    }
    let depth = 0;
    let inString = false;
    let quoteChar = "";
    let escaped = false;
    let endIdx = -1;
    for (let i = braceStart; i < source.length; i++) {
      const ch = source[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch === "\\") {
          escaped = true;
        } else if (ch === quoteChar) {
          inString = false;
        }
        continue;
      }
      if (ch === '"' || ch === "'") {
        inString = true;
        quoteChar = ch;
      } else if (ch === "{") {
        depth += 1;
      } else if (ch === "}") {
        depth -= 1;
        if (depth === 0) {
          endIdx = i;
          break;
        }
      }
    }
    if (endIdx !== -1) {
      blocks.push(source.slice(match.index, endIdx + 1));
    }
  }
  return blocks;
}

test("ui/ directory and Task 7 core UI components exist", () => {
  assert.ok(fs.existsSync(UI_DIR), "ui/ directory must exist");
  for (const name of REQUIRED_UI_FILES) {
    const full = path.join(UI_DIR, name);
    assert.ok(fs.existsSync(full), `ui/${name} must exist`);
    assert.ok(fs.readFileSync(full, "utf8").trim().length > 0, `ui/${name} must not be empty`);
  }
});

test("ui/PlainText.qml hardcodes textFormat: Text.PlainText and elide: Text.ElideRight", () => {
  const plainPath = path.join(UI_DIR, "PlainText.qml");
  assert.ok(fs.existsSync(plainPath), "ui/PlainText.qml must exist");
  const code = stripComments(fs.readFileSync(plainPath, "utf8"));
  assert.match(code, /\bText\s*\{/, "PlainText.qml must wrap Text");
  assert.match(
    code,
    /\btextFormat:\s*Text\.PlainText\b/,
    "PlainText.qml must set textFormat: Text.PlainText",
  );
  assert.match(
    code,
    /\belide:\s*Text\.ElideRight\b/,
    "PlainText.qml must set elide: Text.ElideRight",
  );
});

test("all ui/*.qml files enforce PlainText / Text.PlainText, Style.duration(), and qualified qs.Commons as Commons", () => {
  const files = collectQmlFiles(UI_DIR);
  assert.ok(files.length >= REQUIRED_UI_FILES.length, "ui/ must contain QML component files");

  for (const filePath of files) {
    const rel = path.relative(ROOT_DIR, filePath);
    const raw = fs.readFileSync(filePath, "utf8");
    const code = stripComments(raw);

    // 1. Text safety guard: outside PlainText.qml, any <Text or Text { block must set textFormat: Text.PlainText
    if (path.basename(filePath) !== "PlainText.qml") {
      assert.equal(/<Text\b/.test(code), false, `${rel} must not use <Text> markup tags`);
      const textBlocks = extractBraceBlocks(code, /(?<![A-Za-z0-9_.])Text\s*\{/);
      for (const block of textBlocks) {
        assert.match(
          block,
          /\btextFormat:\s*Text\.PlainText\b/,
          `${rel} contains a Text { ... } block without textFormat: Text.PlainText`,
        );
      }
    }

    // 2. Animation guard: NumberAnimation / Behavior / ColorAnimation / PropertyAnimation must use Style.duration(...)
    const animBlocks = extractBraceBlocks(
      code,
      /(?<![A-Za-z0-9_.])(?:NumberAnimation|ColorAnimation|PropertyAnimation|Behavior)\b[^;{]*\{/,
    );
    for (const block of animBlocks) {
      const bareDurationMatches = [...block.matchAll(/\bduration\s*:\s*([^\s;}\n]+)/g)];
      for (const m of bareDurationMatches) {
        const expr = m[1];
        assert.equal(
          /^\d+(?:\.\d+)?$/.test(expr),
          false,
          `${rel} uses bare numeric duration: ${expr} instead of Style.duration(...)`,
        );
        assert.match(
          expr,
          /^Style\.duration\(/,
          `${rel} animation duration must use Style.duration(...), found: ${expr}`,
        );
      }
    }

    // 3. Commons.Color guard: referencing Color requires import qs.Commons as Commons and qualified Commons.Color
    if (/(?<![A-Za-z0-9_.])Color\./.test(code)) {
      assert.match(
        code,
        /^\s*import\s+qs\.Commons\s+as\s+Commons\b/m,
        `${rel} references Color and must import qs.Commons as Commons`,
      );
      const bareColorMatches = code.match(/(?<!Commons\.)(?<![A-Za-z0-9_.])Color\./g);
      assert.equal(
        bareColorMatches,
        null,
        `${rel} must qualify Color as Commons.Color (Qt 6.12 defines its own Color type)`,
      );
    }

    // Also verify if qs.Commons is imported without alias when Color appears anywhere
    if (/^\s*import\s+qs\.Commons\s*$/m.test(code) && /\bColor\b/.test(code)) {
      assert.match(
        code,
        /^\s*import\s+qs\.Commons\s+as\s+Commons\b/m,
        `${rel} imports qs.Commons and uses Color; must also import qs.Commons as Commons`,
      );
    }
  }
});

test("Task 7 components expose expected properties, signals, and PlainText usage", () => {
  const resultRow = stripComments(fs.readFileSync(path.join(UI_DIR, "ResultRow.qml"), "utf8"));
  for (const prop of ["title", "url", "alias", "sourceLabel", "parameterized", "selected"]) {
    assert.match(
      resultRow,
      new RegExp(`\\bproperty\\s+[^\\n]*\\b${prop}\\b`),
      `ResultRow.qml missing property: ${prop}`,
    );
  }
  assert.match(resultRow, /\bPlainText\s*\{/, "ResultRow.qml must use PlainText");
  assert.match(
    resultRow,
    /\bCommons\.Color\.menu\.selectedBackground\b/,
    "ResultRow.qml must use Commons.Color.menu.selectedBackground",
  );
  assert.match(
    resultRow,
    /\bCommons\.Color\.menu\.selectedText\b/,
    "ResultRow.qml must use Commons.Color.menu.selectedText",
  );

  const confirmBar = stripComments(fs.readFileSync(path.join(UI_DIR, "ConfirmBar.qml"), "utf8"));
  assert.match(
    confirmBar,
    /\bproperty\s+string\s+confirmText\b/,
    "ConfirmBar.qml missing property: confirmText",
  );
  assert.match(confirmBar, /\bsignal\s+accepted\s*\(/, "ConfirmBar.qml missing signal: accepted()");
  assert.match(
    confirmBar,
    /\bsignal\s+cancelled\s*\(/,
    "ConfirmBar.qml missing signal: cancelled()",
  );
  assert.match(confirmBar, /\bPlainText\s*\{/, "ConfirmBar.qml must use PlainText");

  const actionPanel = stripComments(fs.readFileSync(path.join(UI_DIR, "ActionPanel.qml"), "utf8"));
  assert.match(
    actionPanel,
    /\bproperty\s+var\s+actions\b/,
    "ActionPanel.qml missing property: actions",
  );
  assert.match(
    actionPanel,
    /\bsignal\s+actionTriggered\s*\(\s*string\s+actionId\s*\)/,
    "ActionPanel.qml missing signal: actionTriggered(actionId)",
  );
  assert.match(actionPanel, /\bsignal\s+closed\s*\(/, "ActionPanel.qml missing signal: closed()");
  assert.match(actionPanel, /\bPlainText\s*\{/, "ActionPanel.qml must use PlainText");
});

test("Task 8 pushed views expose expected properties, methods, signals, and PlainText usage", () => {
  const quicklinkForm = stripComments(
    fs.readFileSync(path.join(UI_DIR, "QuicklinkForm.qml"), "utf8"),
  );
  for (const fn of ["loadForCreate", "loadForEdit", "loadForPinCopy"]) {
    assert.match(
      quicklinkForm,
      new RegExp(`\\bfunction\\s+${fn}\\s*\\(`),
      `QuicklinkForm.qml missing method: ${fn}()`,
    );
  }
  assert.match(
    quicklinkForm,
    /\bsignal\s+saved\s*\(\s*int\s+index\s*,\s*var\s+entry\s*\)/,
    "QuicklinkForm.qml missing signal: saved(int index, var entry)",
  );
  assert.match(
    quicklinkForm,
    /\bsignal\s+editRawRequested\s*\(/,
    "QuicklinkForm.qml missing signal: editRawRequested()",
  );
  assert.match(
    quicklinkForm,
    /\bsignal\s+cancelled\s*\(/,
    "QuicklinkForm.qml missing signal: cancelled()",
  );
  assert.match(
    quicklinkForm,
    /\bSchema\.validateBookmarkInput\s*\(/,
    "QuicklinkForm.qml must use Schema.validateBookmarkInput()",
  );
  assert.match(
    quicklinkForm,
    /\bSchema\.hasInputPlaceholder\s*\(/,
    "QuicklinkForm.qml must use Schema.hasInputPlaceholder()",
  );
  assert.match(quicklinkForm, /\bPlainText\s*\{/, "QuicklinkForm.qml must use PlainText");
  assert.match(
    quicklinkForm,
    /\bCommons\.Translations\b/,
    "QuicklinkForm.qml must use Commons.Translations",
  );

  const onboardingView = stripComments(
    fs.readFileSync(path.join(UI_DIR, "OnboardingView.qml"), "utf8"),
  );
  assert.match(
    onboardingView,
    /\bfunction\s+open\s*\(/,
    "OnboardingView.qml missing method: open(openers, bookmarkSources)",
  );
  assert.match(
    onboardingView,
    /\bsignal\s+completed\s*\(\s*var\s+result\s*\)/,
    "OnboardingView.qml missing signal: completed(var result)",
  );
  assert.match(
    onboardingView,
    /\bsignal\s+skipped\s*\(/,
    "OnboardingView.qml missing signal: skipped()",
  );
  assert.match(onboardingView, /\bPlainText\s*\{/, "OnboardingView.qml must use PlainText");
  assert.match(
    onboardingView,
    /\bCommons\.Translations\b/,
    "OnboardingView.qml must use Commons.Translations",
  );

  const settingsView = stripComments(
    fs.readFileSync(path.join(UI_DIR, "SettingsView.qml"), "utf8"),
  );
  assert.match(
    settingsView,
    /\bproperty\s+var\s+store\b/,
    "SettingsView.qml missing property: store",
  );
  assert.match(
    settingsView,
    /\bproperty\s+var\s+sync\b/,
    "SettingsView.qml missing property: sync",
  );
  assert.match(
    settingsView,
    /\bsignal\s+backRequested\s*\(/,
    "SettingsView.qml missing signal: backRequested()",
  );
  assert.match(
    settingsView,
    /\bsignal\s+rerunOnboardingRequested\s*\(/,
    "SettingsView.qml missing signal: rerunOnboardingRequested()",
  );
  assert.match(
    settingsView,
    /\bsignal\s+refreshSyncRequested\s*\(/,
    "SettingsView.qml missing signal: refreshSyncRequested()",
  );
  assert.match(
    settingsView,
    /\bsignal\s+editRawConfigRequested\s*\(/,
    "SettingsView.qml missing signal: editRawConfigRequested()",
  );
  assert.match(settingsView, /\bPlainText\s*\{/, "SettingsView.qml must use PlainText");
  assert.match(
    settingsView,
    /\bCommons\.Translations\b/,
    "SettingsView.qml must use Commons.Translations",
  );
});

test("all ui/*.qml views scale typography via fontTokens and SettingsView exposes fontSize controls", () => {
  const launcher = stripComments(fs.readFileSync(path.join(UI_DIR, "LauncherWindow.qml"), "utf8"));
  assert.match(launcher, /\bfontSizeSetting\b/, "LauncherWindow.qml must expose fontSizeSetting");
  assert.match(launcher, /\bfontScale\b/, "LauncherWindow.qml must expose fontScale");
  assert.match(launcher, /\bfontTokens\b/, "LauncherWindow.qml must expose fontTokens");

  const settingsView = stripComments(
    fs.readFileSync(path.join(UI_DIR, "SettingsView.qml"), "utf8"),
  );
  assert.match(settingsView, /\bfontSizeOptions\b/, "SettingsView.qml must expose fontSizeOptions");
  assert.match(
    settingsView,
    /\bfunction\s+setFontSize\s*\(/,
    "SettingsView.qml must expose setFontSize()",
  );
  assert.match(
    settingsView,
    /\bfunction\s+stepFontSize\s*\(/,
    "SettingsView.qml must expose stepFontSize()",
  );
  assert.match(settingsView, /\bfontSizeGroup\b/, "SettingsView.qml must define fontSizeGroup");

  const files = collectQmlFiles(UI_DIR);
  for (const filePath of files) {
    const base = path.basename(filePath);
    if (base === "PlainText.qml") {
      continue;
    }
    const code = stripComments(fs.readFileSync(filePath, "utf8"));
    const directFontHits = code.match(/font\.pixelSize\s*:\s*Style\.font\./g) || [];
    assert.equal(
      directFontHits.length,
      0,
      `${base} should bind font.pixelSize to fontTokens.* instead of Style.font.*`,
    );
  }
});

test("Tab Bridge onboarding forwards only confirmed browser IDs to setup", () => {
  const qml = fs.readFileSync(path.join(UI_DIR, "OnboardingView.qml"), "utf8");
  const functions = extractBraceBlocks(qml, /function setupCommand\(\)/);
  assert.equal(functions.length, 1);
  assert.match(qml, /command:\s*view\.setupCommand\(\)/);
  const args = vm.runInNewContext(`${functions[0]}; setupCommand();`, {
    view: { confirmedOpeners: [{ id: "google-chrome" }, { id: "brave" }] },
    Qt: { resolvedUrl: () => "file:///tmp/browse" },
  });
  assert.deepEqual(Array.from(args), [
    "/tmp/browse",
    "tabs",
    "setup",
    "--browser",
    "chrome",
    "--browser",
    "brave",
  ]);
});
