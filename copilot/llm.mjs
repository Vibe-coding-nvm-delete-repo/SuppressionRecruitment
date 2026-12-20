// Suppression Recruitment Copilot — Cloudflare Workers AI & Local Muse Ember 1.1 High reply generator + instant fallback

import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import crypto from "node:crypto";
import { spawn } from "node:child_process";
import { sanitizeWhisperReply, shortName } from "./parser.mjs";

const MUSE_VERSION_RE = /^[0-9]+\.[0-9]+\.[0-9]+-R[0-9]+(?:\.[0-9]+)?$/;
const ZERO_TOOL_DIRECTIVE =
  "You are running in zero-tool headless mode. Return your complete response directly in text; do not ask to inspect or edit workspace files.";

export const MODEL_PRESETS = {
  "cf-llama-fast": {
    label: "Cloudflare: Llama 3.1 8B Fast (~5,900 free/day)",
    provider: "cloudflare",
    model: "@cf/meta/llama-3.1-8b-instruct-fp8-fast",
  },
  "cf-gemma4": {
    label: "Cloudflare: Gemma 4 26B (~4,000 free/day)",
    provider: "cloudflare",
    model: "@cf/google/gemma-4-26b-a4b-it",
  },
  "cf-granite-micro": {
    label: "Cloudflare: Granite 4 Micro (~17,700 free/day)",
    provider: "cloudflare",
    model: "@cf/ibm-granite/granite-4.0-h-micro",
  },
  "muse-ember": {
    label: "Muse Ember 1.1 High (Local $0)",
    provider: "muse",
    model: "muse-ember-1.1",
  },
};

const DECLINE_RE = /\b(no\b|nope|nah|fuck|fck|stfu|scam|beggar|get a job|grind|earn it|blocked|ignored|reported|broke|poor myself|cant|can't|sorry no)\b/i;
const WHERE_RE   = /\b(where|location|wher|u at|you at|meet|come to|at ah|at bank|stormwind|ironforge|orgrimmar|sw|if|org)\b/i;
const INVITE_RE  = /\b(inv|invite|party|group)\b/i;
const AMOUNT_RE  = /\b(how much|how many|what do u need|what u need|need\?|silver|gold|bags?|wand)\b/i;
const TRADE_RE   = /\b(trade|here|omw|on my way|coming|mail|sent|mailed)\b/i;

export function detectIntent(text) {
  const t = String(text || "");
  if (DECLINE_RE.test(t)) return "decline";
  if (INVITE_RE.test(t)) return "invite";
  if (WHERE_RE.test(t)) return "location";
  if (TRADE_RE.test(t)) return "trade";
  if (AMOUNT_RE.test(t)) return "amount";
  return "general";
}

export function fallbackReply(sender, text, config) {
  const loc = (config.location || "right outside the Stormwind AH steps").trim();
  const intent = detectIntent(text);
  if (intent === "decline") {
    return { reply: "all good no worries, gl out there!", intent, skip: true, source: "fallback" };
  }
  if (intent === "invite") {
    return { reply: `awesome! guild inv sent, im ${loc}`, intent, skip: false, source: "fallback" };
  }
  if (intent === "location") {
    return { reply: `hey! im ${loc}, happy to answer any guild questions or send an inv!`, intent, skip: false, source: "fallback" };
  }
  if (intent === "trade") {
    return { reply: "awesome, thanks for joining us! welcome aboard!", intent, skip: false, source: "fallback" };
  }
  if (intent === "amount") {
    return { reply: "all classes welcome! chill group running dungeons and raids, happy to inv u!", intent, skip: false, source: "fallback" };
  }
  return { reply: `hey ${shortName(sender)}! im ${loc} if u want an inv or have questions`, intent, skip: false, source: "fallback" };
}

export function buildMessages(sender, history, config) {
  const loc = (config.location || "right outside the Stormwind AH steps").trim();
  const persona = (config.persona || "Friendly WoW Classic guild recruiter looking for chill leveling and raid teammates. Casual lowercase gamer style (like 'hey', 'im', 'u', 'haha'). Warm, welcoming, never pushy.").trim();

  const system = [
    "You are drafting a single WoW in-game whisper reply for a human guild recruiter to copy-paste.",
    `Persona: ${persona}`,
    `Current character location: ${loc}.`,
    "Strict rules:",
    "- Output ONLY the exact whisper text to send. No quotes, no explanations, no prefixes.",
    "- Keep it 1 short sentence (6 to 22 words, strictly under 200 characters).",
    "- Sound 100% like a real casual WoW player, never robotic or formal, never say you are an AI.",
    "- If they ask where you are, give your exact current location and offer a guild invite.",
    "- If they say no / hostile / not interested, reply politely in 3-5 words like 'all good gl out there!'.",
    "- If they say yes or want an invite, welcome them warmly.",
  ].join("\n");

  const msgs = [{ role: "system", content: system }];
  const recent = (history || []).slice(-10);
  for (const h of recent) {
    msgs.push({
      role: h.dir === "out" ? "assistant" : "user",
      content: h.dir === "out" ? h.text : `${shortName(sender)} whispers: ${h.text}`,
    });
  }
  return msgs;
}

export async function resolveCloudflareAccountId(apiKey, fetchImpl = fetch) {
  const res = await fetchImpl("https://api.cloudflare.com/client/v4/accounts?per_page=5", {
    method: "GET",
    headers: { "Authorization": `Bearer ${apiKey}`, "Content-Type": "application/json" },
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !Array.isArray(data?.result) || !data.result[0]?.id) {
    return null;
  }
  return String(data.result[0].id);
}

function resolveMuseBinary(env = process.env) {
  const explicit = String(env?.MUSE_BIN || "").trim();
  if (explicit) return explicit;
  const localAppData = String(env?.LOCALAPPDATA || "").trim();
  if (localAppData) {
    const museDir = path.join(localAppData, "Programs", "muse");
    const verFile = path.join(museDir, ".muse-version");
    try {
      if (fs.existsSync(verFile)) {
        const ver = fs.readFileSync(verFile, "utf8").trim();
        if (MUSE_VERSION_RE.test(ver)) {
          const verBin = path.join(museDir, `muse-bin-${ver}.exe`);
          if (fs.existsSync(verBin)) return verBin;
        }
      }
    } catch {
      // fall through
    }
  }
  return "muse";
}

function resolveMuseSpawn(env = process.env) {
  const museBin = resolveMuseBinary(env);
  if (/\.ps1$/i.test(museBin)) {
    return {
      command: "powershell.exe",
      prefixArgs: ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", museBin],
    };
  }
  if (museBin === "muse" && process.platform === "win32") {
    const localAppData = String(env?.LOCALAPPDATA || "").trim();
    if (localAppData) {
      const launcherPs1 = path.join(localAppData, "Programs", "muse", ".muse-launcher.ps1");
      if (fs.existsSync(launcherPs1)) {
        return {
          command: "powershell.exe",
          prefixArgs: ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", launcherPs1],
        };
      }
    }
  }
  return { command: museBin, prefixArgs: [] };
}

function parseMuseJsonOutput(stdout) {
  let completedText = null;
  const deltas = [];
  let terminalError = null;
  let terminalType = "";
  let malformedLines = 0;

  for (const line of String(stdout || "").split(/\r?\n/)) {
    const t = line.trim();
    if (!t || /^muse:/i.test(t)) continue;
    let obj;
    try {
      obj = JSON.parse(t);
    } catch {
      malformedLines += 1;
      continue;
    }
    const pType = String(obj?.payload_type || "");
    const p = obj?.payload;
    if (pType === "run.terminal.completed") {
      terminalType = pType;
      if (typeof p?.text === "string") completedText = p.text;
    } else if (pType.startsWith("run.terminal.")) {
      terminalType = pType;
      const msg =
        typeof p?.error === "string"
          ? p.error
          : p?.error?.message || p?.message || p?.reason || p?.terminal || pType;
      terminalError = String(msg);
    } else if (pType === "run.output.delta") {
      const chunk =
        typeof p?.text === "string" ? p.text : typeof p?.delta === "string" ? p.delta : "";
      if (chunk) deltas.push(chunk);
    }
  }

  const rawText = completedText && completedText.trim() ? completedText : deltas.join("");
  return {
    text: String(rawText).trim(),
    terminalError,
    terminalType,
    completed: terminalType === "run.terminal.completed",
    malformedLines,
  };
}

async function runMuseReply(messages, { timeoutMs = 120000 } = {}) {
  const prompt = [
    ...messages.map((m) => `${String(m.role || "user").toUpperCase()}:\n${m.content}`),
    ZERO_TOOL_DIRECTIVE,
  ].join("\n\n");

  const emptyWs = path.join(os.tmpdir(), "muse-empty-ws");
  fs.mkdirSync(emptyWs, { recursive: true });
  const promptFile = path.join(os.tmpdir(), `muse-prompt-${process.pid}-${crypto.randomUUID()}.txt`);
  fs.writeFileSync(promptFile, prompt, { encoding: "utf8", mode: 0o600 });

  try {
    const { command, prefixArgs } = resolveMuseSpawn();
    const args = [
      ...prefixArgs,
      "exec",
      "--provider",
      "meta",
      "--model",
      "muse-ember-1.1",
      "--reasoning-effort",
      "high",
      "--preset",
      "empty",
      "--workspace",
      emptyWs,
      "--no-session-log",
      "--disable-write",
      "--disable-shell",
      "--disable-web-tools",
      "--disable-reminders",
      "--disable-request-user-input",
      "--no-foreign-personal-context",
      "--json",
      "--prompt-file",
      promptFile,
    ];

    const { code, stdout, stderr } = await new Promise((resolve, reject) => {
      const child = spawn(command, args, {
        shell: false,
        windowsHide: true,
        stdio: ["ignore", "pipe", "pipe"],
      });
      let out = "";
      let err = "";
      let settled = false;
      const timer = setTimeout(() => {
        if (settled) return;
        settled = true;
        try {
          child.kill("SIGKILL");
        } catch {}
        reject(new Error(`Muse CLI timed out after ${timeoutMs}ms`));
      }, timeoutMs);
      child.stdout.on("data", (d) => (out += d.toString("utf8")));
      child.stderr.on("data", (d) => (err += d.toString("utf8")));
      child.on("error", (e) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        reject(e);
      });
      child.on("close", (exitCode) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        resolve({ code: exitCode ?? 1, stdout: out, stderr: err });
      });
    });

    const parsed = parseMuseJsonOutput(stdout);
    if (parsed.malformedLines > 0) {
      throw new Error(`Muse JSONL malformed lines=${parsed.malformedLines}: ${stderr.slice(0, 200)}`);
    }
    if (!parsed.completed || parsed.terminalError) {
      const reason =
        parsed.terminalError || stderr.trim() || `exit=${code}, terminal=${parsed.terminalType || "none"}`;
      throw new Error(`Muse CLI failed: ${reason.slice(0, 300)}`);
    }
    if (code !== 0) {
      throw new Error(`Muse CLI exited with code ${code}: ${stderr.slice(0, 200)}`);
    }
    return parsed.text;
  } finally {
    try {
      fs.unlinkSync(promptFile);
    } catch {}
  }
}

export async function generateReply({ sender, text, history, config, fetchImpl = fetch, museRunner = null, onAccountResolved = null }) {
  const intent = detectIntent(text);
  const preset = MODEL_PRESETS[config.preset] || MODEL_PRESETS["cf-llama-fast"];
  const provider = config.provider || preset.provider || "cloudflare";
  const model = config.model || preset.model;
  const messages = buildMessages(sender, history, config);
  const t0 = Date.now();

  if (provider === "muse") {
    try {
      const raw = museRunner ? await museRunner(messages) : await runMuseReply(messages);
      const reply = sanitizeWhisperReply(raw, 240, sender);
      if (!reply) {
        const fb = fallbackReply(sender, text, config);
        return { ...fb, latencyMs: Date.now() - t0, error: "muse returned empty text — using fallback." };
      }
      return {
        reply,
        intent,
        skip: intent === "decline",
        source: "muse-ember-1.1",
        latencyMs: Date.now() - t0,
        error: null,
      };
    } catch (err) {
      const fb = fallbackReply(sender, text, config);
      return { ...fb, latencyMs: Date.now() - t0, error: `Muse error: ${err.message}` };
    }
  }

  const providerKey = (config.apiKeys && typeof config.apiKeys === "object" ? config.apiKeys[provider] : "") || "";
  const legacyKey = (!config.apiKeys && config.apiKey) ? config.apiKey : "";
  const apiKey = (
    providerKey ||
    legacyKey ||
    (provider === "cloudflare" ? process.env.CLOUDFLARE_API_TOKEN : "") ||
    ""
  ).trim();

  if (!apiKey) {
    const fb = fallbackReply(sender, text, config);
    const hint = "No Cloudflare Workers AI token set — paste one in the HUD (free 10k neurons/day).";
    return { ...fb, error: hint };
  }

  let accountId = (config.cfAccountId || process.env.CLOUDFLARE_ACCOUNT_ID || "").trim();
  if (!accountId) {
    try {
      accountId = await resolveCloudflareAccountId(apiKey, fetchImpl);
      if (accountId && typeof onAccountResolved === "function") onAccountResolved(accountId);
    } catch { /* handled below */ }
  }
  if (!accountId) {
    const fb = fallbackReply(sender, text, config);
    return {
      ...fb,
      error: "Could not resolve Cloudflare Account ID. Create a 'Workers AI' token in Cloudflare Dashboard -> API Tokens (or set Account ID).",
    };
  }
  const endpoint = `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accountId)}/ai/v1/chat/completions`;

  try {
    const res = await fetchImpl(endpoint, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model,
        temperature: 0.75,
        max_tokens: 70,
        messages,
      }),
    });

    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const msg = data?.error?.message || data?.errors?.[0]?.message || `HTTP ${res.status}`;
      const fb = fallbackReply(sender, text, config);
      const extra = provider === "cloudflare" && (res.status === 401 || res.status === 403)
        ? " — create a 'Workers AI' token in Cloudflare Dashboard -> API Tokens"
        : "";
      return { ...fb, latencyMs: Date.now() - t0, error: `${provider} error (${res.status}): ${msg}${extra}` };
    }

    const raw = data?.choices?.[0]?.message?.content || data?.result?.response || "";
    const reply = sanitizeWhisperReply(raw, 240, sender);
    if (!reply) {
      const fb = fallbackReply(sender, text, config);
      return { ...fb, latencyMs: Date.now() - t0, error: `${provider} returned empty text — using fallback.` };
    }

    return {
      reply,
      intent,
      skip: intent === "decline",
      source: model.replace(/^@cf\/[^/]+\//, ""),
      latencyMs: Date.now() - t0,
      error: null,
    };
  } catch (err) {
    const fb = fallbackReply(sender, text, config);
    return { ...fb, latencyMs: Date.now() - t0, error: `Network error: ${err.message}` };
  }
}
