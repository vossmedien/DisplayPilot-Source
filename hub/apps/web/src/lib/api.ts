export interface HubStatus {
  setupRequired: boolean;
  authenticated: boolean;
  adminEmail: string | null;
}

export interface Readiness {
  ready: boolean;
  database: "ready" | "unavailable";
  migrations: { status: string; appliedVersion: number; expectedVersion: number };
  mediaStorage: { writable: boolean; freeBytes: number; totalBytes: number; minimumFreeBytes: number };
}

export interface VideoSummary {
  videoID: string;
  title: string;
  description: string;
  language: string;
  durationMs: number;
  contentRevision: number;
  currentRevisionID: string;
  currentMediaRevision: number;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
  purgeAfter: string | null;
  etag: string;
  posterURL: string;
}

export interface TranscriptSegment {
  id: string;
  startMs: number;
  endMs: number;
  text: string;
  speaker?: string;
  confidence?: number;
}

export interface ChapterMarker {
  id: string;
  startMs: number;
  endMs: number;
  title: string;
  summary: string;
  keywords?: string[];
}

export interface MediaDescriptor {
  videoURL: string;
  posterURL: string | null;
  chaptersVTTURL: string | null;
  captions: Array<{ language: string; url: string }>;
}

export interface VideoDetail extends Omit<VideoSummary, "posterURL"> {
  transcript: TranscriptSegment[];
  chapters: ChapterMarker[];
  assets: MediaDescriptor | null;
}

export interface VideoRevision {
  id: string;
  revisionNumber: number;
  sourceRevision: number;
  packageChecksum: string;
  createdAt: string;
  current: boolean;
}

export interface ShareRecord {
  id: string;
  videoID: string;
  passwordProtected: boolean;
  createdAt: string;
  expiresAt: string | null;
  revokedAt: string | null;
}

export interface DeviceRecord {
  id: string;
  deviceIdentifier: string;
  displayName: string;
  appBuild: string;
  pairedAt: string;
  lastSeenAt: string;
  revokedAt: string | null;
}

export interface SearchResult {
  videoID: string;
  title: string;
  startMs: number;
  matchType: "metadata" | "transcript" | "chapter";
  excerpt: string;
  deepLink: string;
}

export interface PublicShare {
  shareID: string;
  videoID: string;
  title: string;
  description: string;
  language: string;
  durationMs: number;
  mediaRevision: number;
  transcript: TranscriptSegment[];
  chapters: ChapterMarker[];
  deepLinkBase: string;
  assets: MediaDescriptor;
}

export class APIError extends Error {
  constructor(
    readonly code: string,
    readonly status: number,
    readonly currentETag: string | null = null
  ) {
    super(code);
  }
}

export class HubAPI {
  constructor(readonly csrfToken: string) {}

  get<T>(path: string, init: RequestInit = {}): Promise<T> {
    return request<T>(path, init);
  }

  async readiness(): Promise<Readiness> {
    const response = await fetch("/api/v1/system/readiness", {
      credentials: "same-origin",
      headers: { Accept: "application/json" }
    });
    if (response.status === 200 || response.status === 503) return response.json() as Promise<Readiness>;
    throw await apiError(response);
  }

  mutate<T>(path: string, method: "POST" | "PATCH" | "PUT" | "DELETE", body?: unknown, ifMatch?: string): Promise<T> {
    const hasBody = body !== undefined;
    return request<T>(path, {
      method,
      headers: {
        ...(hasBody ? { "Content-Type": "application/json" } : {}),
        "X-CSRF-Token": this.csrfToken,
        ...(ifMatch ? { "If-Match": ifMatch } : {})
      },
      ...(hasBody ? { body: JSON.stringify(body) } : {})
    });
  }
}

export async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const response = await fetch(path, {
    ...init,
    credentials: "same-origin",
    headers: { Accept: "application/json", ...init.headers }
  });
  if (!response.ok) {
    const error = await apiError(response);
    if (error.code === "admin_session_required" && typeof window !== "undefined") {
      window.dispatchEvent(new Event("displaypilot-session-expired"));
    }
    throw error;
  }
  if (response.status === 204) return undefined as T;
  return response.json() as Promise<T>;
}

async function apiError(response: Response): Promise<APIError> {
  const payload = await response.json().catch(() => ({})) as { error?: string };
  return new APIError(payload.error ?? `http_${response.status}`, response.status, response.headers.get("ETag"));
}

export function formatBytes(value: number, locale: string): string {
  if (!Number.isFinite(value) || value <= 0) return "0 B";
  const units = ["B", "KB", "MB", "GB", "TB"];
  const exponent = Math.min(Math.floor(Math.log(value) / Math.log(1024)), units.length - 1);
  return `${new Intl.NumberFormat(locale, { maximumFractionDigits: exponent > 2 ? 1 : 0 }).format(value / 1024 ** exponent)} ${units[exponent]}`;
}

export function formatDuration(milliseconds: number): string {
  const seconds = Math.max(0, Math.floor(milliseconds / 1_000));
  const hours = Math.floor(seconds / 3_600);
  const minutes = Math.floor(seconds % 3_600 / 60);
  const remainder = seconds % 60;
  return hours > 0
    ? `${hours}:${String(minutes).padStart(2, "0")}:${String(remainder).padStart(2, "0")}`
    : `${minutes}:${String(remainder).padStart(2, "0")}`;
}

export function formatDate(value: string | null, locale: string): string {
  return value ? new Intl.DateTimeFormat(locale, { dateStyle: "medium", timeStyle: "short" }).format(new Date(value)) : "—";
}
