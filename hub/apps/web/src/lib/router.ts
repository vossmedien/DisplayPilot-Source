export type HubRoute =
  | { kind: "dashboard" }
  | { kind: "videos"; import: boolean }
  | { kind: "video"; videoID: string; seconds: number }
  | { kind: "trash" }
  | { kind: "settings" }
  | { kind: "share"; token: string; seconds: number };

export function parseHubRoute(hash: string, origin = "http://hub.invalid"): HubRoute {
  const raw = hash.startsWith("#") ? hash.slice(1) : hash;
  let url: URL;
  try {
    url = new URL(raw || "/dashboard", origin);
  } catch {
    return { kind: "dashboard" };
  }
  const parts = url.pathname.split("/").filter(Boolean);
  const requestedSeconds = Number(url.searchParams.get("t") ?? 0);
  const seconds = Number.isFinite(requestedSeconds) ? Math.max(0, requestedSeconds) : 0;
  if (parts[0] === "share" && parts[1]) return { kind: "share", token: parts[1], seconds };
  if (parts[0] === "videos" && parts[1]) return { kind: "video", videoID: parts[1], seconds };
  if (parts[0] === "videos") return { kind: "videos", import: url.searchParams.get("import") === "1" };
  if (parts[0] === "trash") return { kind: "trash" };
  if (parts[0] === "settings") return { kind: "settings" };
  return { kind: "dashboard" };
}
