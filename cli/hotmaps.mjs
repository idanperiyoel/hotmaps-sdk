#!/usr/bin/env node
// HotMaps CLI — sign up / sign in, create a project and install HotMaps without
// ever opening the dashboard (you still can, any time).
//
//   npx hotmaps init      sign in (or create a free account), create the project, install, verify
//   npx hotmaps login     sign in / sign up only and store a key locally
//   npx hotmaps status    is this project recording?
//   npx hotmaps mcp-key   a read-only key for your AI agent (MCP)
//   npx hotmaps whoami    which account the stored key belongs to
//   npx hotmaps logout    forget the stored key (revoke it in the dashboard → API keys)
//
// Zero dependencies, Node 18+. The key is stored in ~/.hotmaps/credentials.json
// (mode 600) or taken from HOTMAPS_API_KEY. Same 2FA as the dashboard:
// new account = email code + password; existing account = password + email code.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";

const API = (process.env.HOTMAPS_API || "https://api.hotmaps.doogree.co.il").replace(/\/$/, "");
const CDN = "https://cdn.hotmaps.doogree.co.il";
const DASH = "https://hotmaps.doogree.co.il";
const CRED_DIR = path.join(os.homedir(), ".hotmaps");
const CRED_FILE = path.join(CRED_DIR, "credentials.json");
const PROJECT_FILE = path.join(process.cwd(), ".hotmaps.json");

const c = {
  b: (s) => `\x1b[1m${s}\x1b[0m`, g: (s) => `\x1b[32m${s}\x1b[0m`, r: (s) => `\x1b[31m${s}\x1b[0m`,
  y: (s) => `\x1b[33m${s}\x1b[0m`, d: (s) => `\x1b[2m${s}\x1b[0m`, o: (s) => `\x1b[38;5;208m${s}\x1b[0m`,
};
const log = (...a) => console.log(...a);
const die = (msg) => { console.error(c.r("✗ " + msg)); process.exit(1); };

// ---------- prompts ----------
function ask(q, def) {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  return new Promise((res) => rl.question(`${q}${def ? c.d(` (${def})`) : ""}: `, (a) => { rl.close(); res((a || "").trim() || def || ""); }));
}
function askHidden(q) {
  return new Promise((res) => {
    const stdin = process.stdin;
    process.stdout.write(q + ": ");
    if (!stdin.isTTY) { // piped input — read a line normally
      const rl = readline.createInterface({ input: stdin });
      rl.once("line", (l) => { rl.close(); res(l.trim()); });
      return;
    }
    let buf = "";
    stdin.setRawMode(true); stdin.resume(); stdin.setEncoding("utf8");
    const onData = (ch) => {
      if (ch === "\r" || ch === "\n" || ch === "\u0004") { stdin.setRawMode(false); stdin.pause(); stdin.off("data", onData); process.stdout.write("\n"); res(buf); }
      else if (ch === "\u0003") { process.stdout.write("\n"); process.exit(130); }
      else if (ch === "\u007f" || ch === "\b") { buf = buf.slice(0, -1); }
      else buf += ch;
    };
    stdin.on("data", onData);
  });
}
async function choose(q, options) {
  log(c.b(q));
  options.forEach((o, i) => log(`  ${i + 1}) ${o.label}`));
  for (;;) {
    const a = await ask("Choose", "1");
    const n = parseInt(a, 10);
    if (n >= 1 && n <= options.length) return options[n - 1].value;
  }
}

// ---------- http ----------
async function http(method, p, body, key) {
  const headers = { "content-type": "application/json", "user-agent": "hotmaps-cli/0.1.0" };
  if (key) headers.authorization = `Bearer ${key}`;
  const res = await fetch(API + p, { method, headers, body: body ? JSON.stringify(body) : undefined });
  let json = null; try { json = await res.json(); } catch { /* empty */ }
  return { ok: res.ok, status: res.status, json: json ?? {} };
}

// ---------- credentials ----------
function readCred() {
  if (process.env.HOTMAPS_API_KEY) return { apiKey: process.env.HOTMAPS_API_KEY, source: "env" };
  try { return { ...JSON.parse(fs.readFileSync(CRED_FILE, "utf8")), source: "file" }; } catch { return null; }
}
function writeCred(cred) {
  fs.mkdirSync(CRED_DIR, { recursive: true });
  fs.writeFileSync(CRED_FILE, JSON.stringify(cred, null, 2), { mode: 0o600 });
  try { fs.chmodSync(CRED_FILE, 0o600); } catch { /* windows */ }
}

const ERR = {
  invalid_email: "That email doesn't look valid.", weak_password: "Password must be at least 8 characters.",
  wrong_code: "Wrong code.", code_expired: "The code expired — run again for a new one.",
  too_many_attempts: "Too many attempts — wait 30 minutes and try again.", invalid_credentials: "Wrong email or password.",
  account_disabled: "This account is disabled.", no_code: "No code was requested — run again.",
};
const errText = (j, s) => ERR[j?.error] || j?.detail || j?.error || `HTTP ${s}`;

async function login() {
  log(c.o("\n● HotMaps") + c.d("  — free: 5 projects · 1 GB recordings / month · no card\n"));
  const email = (await ask("Email")).toLowerCase();
  const keyName = `${os.hostname()} (${os.userInfo().username})`;
  // Try signup first; 409 = existing account → sign in.
  const s = await http("POST", "/auth/signup/start", { email });
  if (s.status === 400) die(errText(s.json, s.status));
  if (s.ok) {
    log(c.d(`We emailed a 6-digit code to ${email}.`));
    const code = await ask("Code from the email");
    let password = "";
    while (password.length < 8) password = await askHidden("Choose a password (8+ chars, for the dashboard later)");
    const tenantName = await ask("Account / company name", email.split("@")[0]);
    const r = await http("POST", "/auth/cli/signup/complete", { email, code, password, tenantName, keyName });
    if (!r.ok) die(errText(r.json, r.status));
    writeCred({ apiKey: r.json.apiKey, email, tenantId: r.json.tenantId, tenantName: r.json.tenantName, createdAt: Date.now() });
    log(c.g(`✓ Account created and signed in as ${email}`));
    return r.json.apiKey;
  }
  if (s.status !== 409) die(errText(s.json, s.status));
  log(c.d("Welcome back — signing in."));
  const password = await askHidden("Password");
  const l = await http("POST", "/auth/login/start", { email, password });
  if (!l.ok) die(errText(l.json, l.status));
  log(c.d(`We emailed a 6-digit code to ${email}.`));
  const code = await ask("Code from the email");
  const r = await http("POST", "/auth/cli/login/complete", { email, code, keyName });
  if (!r.ok) die(errText(r.json, r.status));
  writeCred({ apiKey: r.json.apiKey, email, tenantId: r.json.tenantId, tenantName: r.json.tenantName, createdAt: Date.now() });
  log(c.g(`✓ Signed in as ${email}`));
  return r.json.apiKey;
}

async function ensureKey() {
  const cred = readCred();
  if (cred?.apiKey) {
    const w = await http("GET", "/me/whoami", null, cred.apiKey);
    if (w.ok) { log(c.d(`Using account ${w.json.tenantName || w.json.tenantId}${cred.source === "env" ? " (HOTMAPS_API_KEY)" : ""}`)); return cred.apiKey; }
    if (cred.source === "env") die("HOTMAPS_API_KEY is not valid.");
    log(c.y("Stored key is no longer valid — signing in again."));
  }
  return login();
}

// ---------- stack detection ----------
function exists(p) { return fs.existsSync(path.join(process.cwd(), p)); }
function readJson(p) { try { return JSON.parse(fs.readFileSync(path.join(process.cwd(), p), "utf8")); } catch { return null; } }
function detect() {
  const pkg = readJson("package.json");
  const deps = { ...(pkg?.dependencies || {}), ...(pkg?.devDependencies || {}) };
  if (exists("pubspec.yaml") && /flutter:/.test(fs.readFileSync("pubspec.yaml", "utf8"))) return { kind: "app", platform: "flutter", label: "Flutter app" };
  if (["app/build.gradle.kts", "app/build.gradle"].some(exists)) return { kind: "app", platform: "android", label: "Android app" };
  if (fs.readdirSync(process.cwd()).some((f) => f.endsWith(".xcodeproj") || f.endsWith(".xcworkspace"))) return { kind: "app", platform: "ios", label: "iOS app" };
  if (deps.electron || deps["@tauri-apps/api"] || exists("src-tauri")) return { kind: "app", platform: "desktop", label: "Desktop app (Electron / Tauri)" };
  if (deps.next) return { kind: "web", flavor: "next", label: "Next.js site" };
  if (exists("index.html")) return { kind: "web", flavor: "html", file: "index.html", label: deps.vite ? "Vite site" : "Website (index.html)" };
  if (exists("public/index.html")) return { kind: "web", flavor: "html", file: "public/index.html", label: "Website (public/index.html)" };
  if (exists("wp-config.php") || exists("functions.php")) return { kind: "web", flavor: "wordpress", label: "WordPress" };
  if (exists("layout/theme.liquid")) return { kind: "web", flavor: "shopify", file: "layout/theme.liquid", label: "Shopify theme" };
  return null;
}
function guessAppId(platform) {
  try {
    if (platform === "android") {
      const g = ["app/build.gradle.kts", "app/build.gradle"].find(exists);
      const m = fs.readFileSync(g, "utf8").match(/applicationId\s*=?\s*["']([\w.]+)["']/);
      if (m) return m[1];
    }
    if (platform === "flutter") {
      const m = fs.readFileSync("pubspec.yaml", "utf8").match(/^name:\s*([\w_]+)/m);
      if (m) return `com.example.${m[1]}`;
    }
  } catch { /* ignore */ }
  return "";
}

// ---------- install ----------
const SITE_ID_RE = /^site_[A-Za-z0-9_-]{1,64}$/;
const tag = (siteId) => `<script async src="${CDN}/d.js" data-site="${siteId}"></script>`;
function insertTag(file, siteId) {
  const p = path.join(process.cwd(), file);
  const html = fs.readFileSync(p, "utf8");
  if (html.includes(`${CDN}/d.js`)) return "already";
  if (!/<\/head>/i.test(html)) return "nohead";
  fs.writeFileSync(p, html.replace(/<\/head>/i, `  ${tag(siteId)}\n</head>`));
  return "inserted";
}
function printSteps(stack, siteId, appId) {
  const pkg = appId || "com.example.app";
  const s = {
    next: `In app/layout.tsx (App Router):\n\n  import Script from "next/script";\n  // inside <body>:\n  <Script src="${CDN}/d.js" data-site="${siteId}" strategy="afterInteractive" />`,
    wordpress: `Install the free WPCode plugin → Code Snippets → Header & Footer → paste into Header:\n\n  ${tag(siteId)}`,
    shopify: `layout/theme.liquid — right before </head>:\n\n  ${tag(siteId)}`,
    html: `Paste in every page's <head>:\n\n  ${tag(siteId)}`,
    android: `settings.gradle.kts → repositories { maven("${DASH}/maven") }\napp/build.gradle.kts → implementation("co.il.doogree:hotmaps:1.3.0")\nApplication.onCreate → HotMaps.start(this, "${siteId}")`,
    ios: `Xcode → File → Add Package Dependencies… → https://github.com/idanperiyoel/hotmaps-sdk\nAt launch → HotMaps.start(siteId: "${siteId}")`,
    flutter: `pubspec.yaml:\n  hotmaps_flutter:\n    git: { url: https://github.com/idanperiyoel/hotmaps-sdk.git, path: flutter/hotmaps_flutter }\nmain():\n  await HotMaps.start('${siteId}', options: const HotMapsOptions(appName: '${pkg}'));\n  runApp(const HotMapsRecorder(child: MyApp()));`,
    desktop: `In your app's index.html <head>:\n\n  <script async src="${CDN}/d.js" data-site="${siteId}" data-site-domain="<your project domain>"></script>`,
  };
  log("\n" + c.b("Install:") + "\n" + (s[stack.flavor || stack.platform] || s.html) + "\n");
}

// ---------- commands ----------
async function cmdInit() {
  const key = await ensureKey();
  const existing = readJson(".hotmaps.json");
  let stack = detect();
  if (stack) log(c.b(`Detected: ${stack.label}`));
  else {
    stack = await choose("What are you connecting?", [
      { label: "Website", value: { kind: "web", flavor: "html", label: "Website" } },
      { label: "Android app", value: { kind: "app", platform: "android", label: "Android app" } },
      { label: "iOS app", value: { kind: "app", platform: "ios", label: "iOS app" } },
      { label: "Flutter app", value: { kind: "app", platform: "flutter", label: "Flutter app" } },
      { label: "Desktop (Electron / Tauri)", value: { kind: "app", platform: "desktop", label: "Desktop app" } },
    ]);
  }

  // .hotmaps.json may come from a cloned template / someone else's repo: only
  // trust a well-formed id that THIS account can actually read.
  let siteId = existing?.siteId;
  let linked = false;
  if (siteId !== undefined) {
    const own = typeof siteId === "string" && SITE_ID_RE.test(siteId)
      ? await http("GET", `/sites/${siteId}/install-status`, null, key) : { ok: false };
    if (own.ok) linked = true;
    else {
      log(c.y(`.hotmaps.json points to a project that is not in your account (${String(siteId).slice(0, 40)}) — creating a new one.`));
      siteId = undefined;
    }
  }
  let appId = "";
  if (linked) log(c.d(`Project already linked: ${siteId} (.hotmaps.json)`));
  else if (stack.kind === "web") {
    const domain = (await ask("Production domain (e.g. example.com)")).toLowerCase().replace(/^https?:\/\//, "").replace(/\/.*$/, "");
    if (!domain) die("A domain is required for a website project.");
    const r = await http("POST", "/sites", { domain, name: path.basename(process.cwd()) }, key);
    if (r.status === 403 && r.json.error === "project_limit") die(`Free plan allows ${r.json.limit} projects — delete one in the dashboard or upgrade.`);
    if (!r.ok && r.json.error === "domain_claimable") die(`That domain was registered by another account that never proved ownership.\nIf it is yours, take it over:  npx hotmaps claim ${domain}`);
    if (!r.ok) die(r.json.error === "domain_taken" ? "That domain is already registered (and proven) by another HotMaps account." : errText(r.json, r.status));
    siteId = r.json.site.id;
    await http("POST", `/sites/${siteId}/verify`, {}, key);
  } else {
    appId = await ask("Package / bundle id (locks the project to your app)", guessAppId(stack.platform));
    const r = await http("POST", "/sites", { kind: "app", platform: stack.platform, name: path.basename(process.cwd()), appId: appId || undefined }, key);
    if (r.status === 403 && r.json.error === "project_limit") die(`Free plan allows ${r.json.limit} projects — delete one in the dashboard or upgrade.`);
    if (!r.ok) die(errText(r.json, r.status));
    siteId = r.json.site.id;
  }
  if (!linked) fs.writeFileSync(PROJECT_FILE, JSON.stringify({ siteId, kind: stack.kind, platform: stack.platform || "web" }, null, 2) + "\n");
  log(c.g(`✓ Project ${siteId}`) + c.d("  (saved to .hotmaps.json — safe to commit)"));

  if (stack.kind === "web" && stack.file) {
    const res = insertTag(stack.file, siteId);
    if (res === "inserted") log(c.g(`✓ Added the HotMaps tag to ${stack.file}`));
    else if (res === "already") log(c.d(`The tag is already in ${stack.file}`));
    else printSteps(stack, siteId, appId);
  } else printSteps(stack, siteId, appId);

  log(`Dashboard (optional): ${DASH}/sites/${siteId}`);
  log(c.d("Now open your site / run your app and use it for a minute, then run: npx hotmaps status"));
  log(c.d("Connecting an AI agent (Claude Code, Cursor, Cline…)? Give it a read-only key: npx hotmaps mcp-key"));
}

// Take over a domain another account registered but never proved (meta tag or
// DNS TXT proves you control it).
async function cmdClaim() {
  const key = await ensureKey();
  const domain = (process.argv[3] || await ask("Domain to claim (e.g. example.com)")).toLowerCase().replace(/^https?:\/\//, "").replace(/\/.*$/, "");
  if (!domain) die("A domain is required.");
  const r = await http("POST", "/sites/claim-domain", { domain, name: path.basename(process.cwd()) }, key);
  if (r.status === 422 && r.json.howTo) {
    log(c.y("Prove you control the domain, then run this command again:"));
    log("  " + r.json.howTo.meta);
    log("  " + r.json.howTo.dns);
    return;
  }
  if (!r.ok) die(errText(r.json, r.status));
  const siteId = r.json.site.id;
  fs.writeFileSync(PROJECT_FILE, JSON.stringify({ siteId, kind: "web", platform: "web" }, null, 2) + "\n");
  log(c.g(`✓ ${domain} is now yours — project ${siteId}`) + c.d("  (saved to .hotmaps.json)"));
  log(c.d("Next: npx hotmaps init  (installs the tag)"));
}

// A READ-only key for MCP clients — the agent reads visitor-written text, so it
// should never hold the CLI's write key.
async function cmdMcpKey() {
  const key = await ensureKey();
  const r = await http("POST", "/me/read-key", { name: `${os.hostname()} agent`.slice(0, 60) }, key);
  if (!r.ok) die(errText(r.json, r.status));
  log(c.g("✓ Read-only key for your AI agent (shown once — store it now):"));
  log("\n  " + c.b(r.json.key) + "\n");
  log(`Claude Code:  claude mcp add --transport http hotmaps https://api.hotmaps.doogree.co.il/mcp --header "Authorization: Bearer ${r.json.key}"`);
  log(c.d("Other clients: URL https://api.hotmaps.doogree.co.il/mcp · header Authorization: Bearer <key>"));
  log(c.d("Revoke any time in the dashboard → API keys."));
}

async function cmdStatus() {
  const key = await ensureKey();
  const proj = readJson(".hotmaps.json");
  if (!proj?.siteId) die("No .hotmaps.json here — run: npx hotmaps init");
  const r = await http("GET", `/sites/${proj.siteId}/install-status`, null, key);
  if (!r.ok) die(errText(r.json, r.status));
  const s = r.json.status;
  const msg = { receiving: c.g("✓ Recording — sessions are arriving."), waiting: c.y("… Installed, waiting for the first session. Use the site/app for a minute."), not_verified: c.y("Project not verified yet."), module_disabled: c.y("Recording is switched off for this project (dashboard → settings).") }[s] || s;
  log(msg);
  if (r.json.sessions24h != null) log(c.d(`Sessions in the last 24h: ${r.json.sessions24h} · total: ${r.json.sessionsTotal}`));
  log(`${DASH}/sites/${proj.siteId}`);
}

async function cmdWhoami() {
  const cred = readCred();
  if (!cred?.apiKey) die("Not signed in — run: npx hotmaps login");
  const w = await http("GET", "/me/whoami", null, cred.apiKey);
  if (!w.ok) die("The stored key is not valid — run: npx hotmaps login");
  log(`${w.json.tenantName || w.json.tenantId} · key scope: ${w.json.scope}${cred.email ? " · " + cred.email : ""}`);
}

function help() {
  log(`${c.o("HotMaps CLI")} — session replay, heatmaps and fault analytics for web and apps

  npx hotmaps init      sign in or create a free account, create the project, install, verify
  npx hotmaps login     sign in / sign up only
  npx hotmaps status    is this project recording?
  npx hotmaps mcp-key   a read-only key for your AI agent (MCP)
  npx hotmaps claim     take over your domain if another account registered it unproven
  npx hotmaps whoami    which account the stored key belongs to
  npx hotmaps logout    forget the stored key

Docs: https://github.com/idanperiyoel/hotmaps-sdk`);
}

const cmd = process.argv[2] || "help";
const run = { init: cmdInit, "mcp-key": cmdMcpKey, claim: cmdClaim, login: () => login().then(() => {}), status: cmdStatus, whoami: cmdWhoami,
  logout: async () => { try { fs.unlinkSync(CRED_FILE); } catch { /* none */ } log("Signed out locally. Revoke the key in the dashboard → API keys if needed."); },
  help: async () => help(), "--help": async () => help(), "-h": async () => help() }[cmd];
if (!run) { help(); process.exit(1); }
run().catch((e) => die(e?.message || String(e)));
