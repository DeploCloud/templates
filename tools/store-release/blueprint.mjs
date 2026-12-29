// Reads template.toml the way the panel does (lib/templates/blueprint.ts in DeploCloud/deplo).
import { randomBytes, randomUUID } from "node:crypto";

const secret = (length = 32) => randomBytes(length).toString("base64url").slice(0, length);
const hex = (length = 64) => randomBytes(Math.ceil(length / 2)).toString("hex").slice(0, length);

const HELPERS = {
  password: secret,
  secret,
  jwt: secret,
  base64: secret,
  hash: hex,
  uuid: () => randomUUID(),
  username: () => "admin",
  email: () => "admin@example.com",
  timezone: () => "UTC",
  tz: () => "UTC",
};
const TOKEN = /\$\{([a-zA-Z0-9_]+)(?::([0-9_]+))?\}/g;

function helper(name, length) {
  return Object.hasOwn(HELPERS, name)
    ? HELPERS[name](length ? Number(length.replaceAll("_", "")) : undefined)
    : null;
}

function unquote(text) {
  const value = text.trim();
  return /^(".*"|'.*')$/s.test(value) && value.length > 1 ? value.slice(1, -1) : value;
}

function withoutComment(text) {
  let quote = null;
  for (let i = 0; i < text.length; i++) {
    if (quote) {
      if (text[i] === quote) quote = null;
    } else if (text[i] === '"' || text[i] === "'") quote = text[i];
    else if (text[i] === "#") return text.slice(0, i).trim();
  }
  return text.trim();
}

const pairs = (list) =>
  [...list.matchAll(/"([^"]*)"|'([^']*)'/g)]
    .map((match) => match[1] ?? match[2])
    .filter((entry) => entry.includes("=") && !entry.startsWith("#"))
    .map((entry) => [entry.slice(0, entry.indexOf("=")).trim(), entry.slice(entry.indexOf("=") + 1).trim()]);

export function parseConfig(toml) {
  const config = { variables: [], env: [], domains: [], mounts: [] };
  const lines = toml.split(/\r?\n/);
  let section = "";
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line || line.startsWith("#")) continue;
    if (line.startsWith("[")) {
      section = line.replace(/\s+#.*$/, "");
      if (section === "[[config.domains]]") config.domains.push({ service: "", port: 0, path: "", primary: false });
      if (section === "[[config.mounts]]") config.mounts.push({ path: "", content: "" });
      continue;
    }
    const equals = line.indexOf("=");
    if (equals === -1) continue;
    const key = line.slice(0, equals).trim();
    const raw = line.slice(equals + 1).trim();
    if (section === "[config]" && key === "env" && raw.startsWith("[")) {
      let list = raw;
      while (!list.includes("]") && i + 1 < lines.length) list += `\n${lines[++i]}`;
      config.env.push(...pairs(list));
      continue;
    }
    if (section === "[[config.mounts]]" && key === "content" && raw.startsWith('"""')) {
      let text = raw.slice(3);
      if (!text.includes('"""')) {
        const rest = [];
        while (++i < lines.length && !lines[i].includes('"""')) rest.push(lines[i]);
        text = [...(text ? [text] : []), ...rest, lines[i] ?? ""].join("\n");
      }
      config.mounts.at(-1).content = text.split('"""')[0];
      continue;
    }
    const value = unquote(withoutComment(raw));
    if (section === "[variables]") config.variables.push([key, value]);
    if (section === "[config.env]") config.env.push([key, value]);
    if (section === "[[config.mounts]]" && key === "filePath") config.mounts.at(-1).path = value;
    if (section === "[[config.domains]]") {
      const domain = config.domains.at(-1);
      if (key === "serviceName") domain.service = value;
      if (key === "port") domain.port = Number(value.replaceAll("_", ""));
      if (key === "path") domain.path = value;
      if (key === "primary") domain.primary = value.toLowerCase() === "true";
    }
  }
  config.domains = config.domains.filter((domain) => domain.service && domain.port);
  config.domains.sort((a, b) => b.primary - a.primary);
  config.mounts = config.mounts.filter((mount) => mount.path);
  return config;
}

// The values a fresh install gets: { env: {KEY: value}, mounts: [{path, content, source}] }.
export function generate(config, domain) {
  const variables = {};
  const fill = (text) =>
    text.replace(TOKEN, (token, name, length) => {
      if (name === "domain") return domain;
      return Object.hasOwn(variables, name) ? variables[name] : (helper(name, length) ?? token);
    });
  const whole = new RegExp(`^${TOKEN.source}$`);
  for (const [key, value] of config.variables) {
    const [, name, length] = value.match(whole) ?? [];
    variables[key] = name === "domain" ? domain : ((name && helper(name, length)) ?? value);
  }
  for (let pass = 0; pass < 2; pass++)
    for (const key of Object.keys(variables)) variables[key] = fill(variables[key]);
  const source = config.env.length ? config.env : config.variables;
  return {
    env: Object.fromEntries(source.map(([key, value]) => [key, fill(value)])),
    mounts: config.mounts.map(({ path, content }) => ({ path, content: fill(content), source: content })),
  };
}
