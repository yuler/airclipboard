// GitHub Releases, read at build time. The release workflows redeploy Pages, so this stays current.
import { GITHUB_URL } from "../config.ts";

type ApiRelease = {
  tag_name: string;
  html_url: string;
  published_at: string;
  draft: boolean;
  prerelease: boolean;
  body: string | null;
  assets: { name: string; browser_download_url: string }[];
};

export type Release = {
  line: string;
  version: string;
  url: string;
  date: string;
  changes: { text: string; url: string }[];
};

let cache: Promise<ApiRelease[]> | undefined;

function load() {
  return (cache ??= fetchReleases());
}

async function fetchReleases(): Promise<ApiRelease[]> {
  const token = process.env.GH_TOKEN;
  try {
    const res = await fetch("https://api.github.com/repos/yuler/airclipboard/releases?per_page=100", {
      headers: token ? { authorization: `Bearer ${token}` } : {},
    });
    if (!res.ok) throw new Error(`GitHub Releases: HTTP ${res.status}`);
    const all = (await res.json()) as ApiRelease[];
    return all
      .filter((r) => !r.draft && !r.prerelease)
      .sort((a, b) => b.published_at.localeCompare(a.published_at));
  } catch (error) {
    // Never deploy an empty changelog; offline local builds may continue.
    if (process.env.CI) throw error;
    console.warn(`[releases] ${error}`);
    return [];
  }
}

// "* ✨ [macos,cli] Add history by @yuler in https://github.com/.../pull/77"
const CHANGE = /^\* (?:✨|🐛|⚡️?) \[([^\]]+)\] (.+?) by @\S+ in (https:\S+)/u;
const SCOPES: Record<string, string[]> = {
  desktop: ["macos", "cli", "all", "sync", "media", "batch"],
  cli: ["cli", "omarchy", "all", "sync", "media", "batch"],
  ios: ["ios", "all", "sync", "media", "batch"],
};

export async function getChangelog(): Promise<Release[]> {
  return (await load()).flatMap((r) => {
    const tag = r.tag_name.match(/^(desktop|cli|ios)-v(.+)$/);
    if (!tag) return [];
    const [, line, version] = tag;
    const changes = (r.body ?? "").split(/\r?\n/).flatMap((row) => {
      const m = row.match(CHANGE);
      if (!m || !m[1].split(",").some((s) => SCOPES[line].includes(s.trim()))) return [];
      return [{ text: m[2].replace(/\s*\[skip ci\]/, ""), url: m[3] }];
    });
    return [{ line, version, url: r.html_url, date: r.published_at.slice(0, 10), changes }];
  });
}

export async function getMacDownload(): Promise<string> {
  const latest = (await load()).find((r) => r.tag_name.startsWith("desktop-v"));
  const dmg = latest?.assets.find((a) => a.name.endsWith(".dmg"));
  return dmg?.browser_download_url ?? `${GITHUB_URL}/releases/latest`;
}
