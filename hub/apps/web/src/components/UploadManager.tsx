import { useEffect, useRef, useState } from "react";
import type { ChangeEvent } from "react";
import { APIError } from "../lib/api";
import type { Locale } from "../lib/i18n";
import { errorMessage } from "../lib/i18n";

const storageKey = "displaypilot-hub-upload-v1";
const chunkBytes = 4 * 1024 * 1024;

interface PersistedUpload {
  fingerprint: string;
  fileName: string;
  length: number;
  location: string | null;
  idempotencyKey: string;
  offset: number;
}

interface CreatedUpload extends PersistedUpload {
  location: string;
}

type UploadState = "idle" | "ready" | "uploading" | "paused" | "complete" | "error";
type ServerUploadState = "uploading" | "validating" | "completed" | "failed" | "terminated";

export type UploadStatus =
  | { offset: number; state: "completed"; videoID: string }
  | { offset: number; state: Exclude<ServerUploadState, "completed">; videoID: null };

const videoIDPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function UploadManager({
  csrfToken,
  locale,
  t,
  onComplete
}: {
  csrfToken: string;
  locale: Locale;
  t: (key: string) => string;
  onComplete: (videoID: string) => void;
}) {
  const [file, setFile] = useState<File | null>(null);
  const [persisted, setPersisted] = useState<PersistedUpload | null>(() => loadPersisted());
  const [state, setState] = useState<UploadState>(persisted ? "paused" : "idle");
  const [offset, setOffset] = useState(persisted?.offset ?? 0);
  const [notice, setNotice] = useState("");
  const [discarding, setDiscarding] = useState(false);
  const pauseRequested = useRef(false);
  const discardInFlight = useRef(false);
  const controller = useRef<AbortController | null>(null);
  const operationGeneration = useRef(0);
  const activeUpload = useRef<PersistedUpload | null>(persisted);

  useEffect(() => () => {
    operationGeneration.current += 1;
    controller.current?.abort();
  }, []);

  const remember = (upload: PersistedUpload) => {
    persist(upload);
    activeUpload.current = upload;
    setPersisted(upload);
  };

  const forget = () => {
    localStorage.removeItem(storageKey);
    activeUpload.current = null;
    setPersisted(null);
  };

  const choose = (event: ChangeEvent<HTMLInputElement>) => {
    const selected = event.target.files?.[0] ?? null;
    setNotice("");
    if (!selected) return;
    if (!selected.name.toLowerCase().endsWith(".dpvideo")) {
      setFile(null);
      setState("error");
      setNotice(locale === "de" ? "Bitte wähle ein .dpvideo-Paket." : "Please select a .dpvideo package.");
      return;
    }
    const fingerprint = fileFingerprint(selected);
    const resumable = activeUpload.current;
    if (resumable && resumable.fingerprint !== fingerprint) {
      setFile(null);
      setState("error");
      setNotice(locale === "de"
        ? `Für die Fortsetzung wird „${resumable.fileName}“ mit identischer Größe und Änderungszeit benötigt.`
        : `Resuming requires “${resumable.fileName}” with the same size and modification time.`);
      return;
    }
    setFile(selected);
    setState(resumable ? "paused" : "ready");
  };

  const complete = (videoID: string) => {
    forget();
    setState("complete");
    setNotice(t("uploadComplete"));
    onComplete(videoID);
  };

  const run = async () => {
    if (!file) return;
    const generation = ++operationGeneration.current;
    const isCurrent = () => operationGeneration.current === generation;
    pauseRequested.current = false;
    setNotice("");
    setState("uploading");
    try {
      let session = activeUpload.current ?? pendingUpload(file);
      if (!activeUpload.current) {
        remember(session);
      }
      if (session.location === null) {
        const abort = new AbortController();
        controller.current = abort;
        session = await createUpload(session, csrfToken, abort.signal);
        if (!isCurrent()) return;
        remember(session);
      }
      const location = session.location;
      if (!location) throw new APIError("tus_location_missing", 502);
      let status = await readUploadStatus(location);
      if (!isCurrent()) return;
      if (status.state === "completed") {
        complete(status.videoID);
        return;
      }
      let currentOffset = status.offset;
      if (currentOffset > file.size) throw new APIError("tus_offset_mismatch", 409);
      session = { ...session, offset: currentOffset };
      remember(session);
      setOffset(currentOffset);
      assertWritableStatus(status.state);
      let needsFinalization = currentOffset === file.size;
      let finalizationAttempts = 0;
      while (currentOffset < file.size || needsFinalization) {
        if (pauseRequested.current) {
          setState("paused");
          return;
        }
        const chunk = file.slice(currentOffset, Math.min(file.size, currentOffset + chunkBytes));
        if (chunk.size === 0 && ++finalizationAttempts > 1) {
          throw new APIError("tus_upload_completion_missing", 502);
        }
        const checksum = await sha256Base64(chunk);
        if (!isCurrent()) return;
        if (pauseRequested.current) {
          setState("paused");
          return;
        }
        const abort = new AbortController();
        controller.current = abort;
        let response: Response;
        try {
          response = await fetch(location, {
            method: "PATCH",
            credentials: "same-origin",
            signal: abort.signal,
            headers: {
              "Content-Type": "application/offset+octet-stream",
              "Tus-Resumable": "1.0.0",
              "Upload-Offset": String(currentOffset),
              "Upload-Checksum": `sha256 ${checksum}`,
              "X-CSRF-Token": csrfToken
            },
            body: chunk
          });
        } catch (error) {
          if (!isCurrent()) return;
          if (pauseRequested.current || error instanceof DOMException && error.name === "AbortError") {
            setState("paused");
            return;
          }
          throw error;
        }
        if (!isCurrent()) return;
        if (response.status === 409) {
          status = await readUploadStatus(location);
          if (!isCurrent()) return;
          if (status.state === "completed") {
            complete(status.videoID);
            return;
          }
          assertWritableStatus(status.state);
          currentOffset = status.offset;
          needsFinalization = currentOffset === file.size;
          continue;
        }
        if (!response.ok) throw await responseError(response);
        const expectedOffset = currentOffset + chunk.size;
        currentOffset = unsignedResponseHeader(response, "Upload-Offset");
        if (currentOffset !== expectedOffset || currentOffset > file.size) {
          throw new APIError("tus_upload_offset_invalid", 502);
        }
        session = { ...session, offset: currentOffset };
        remember(session);
        setOffset(currentOffset);
        if (response.headers.get("Upload-Complete") === "1") {
          if (currentOffset !== file.size) throw new APIError("tus_upload_completion_missing", 502);
          complete(publishedVideoID(response));
          return;
        }
        needsFinalization = currentOffset === file.size;
      }
    } catch (error) {
      if (!isCurrent()) return;
      setState("error");
      setNotice(error instanceof APIError ? errorMessage(error.code, locale) : errorMessage("unknown", locale));
    } finally {
      if (isCurrent()) controller.current = null;
    }
  };

  const pause = () => {
    pauseRequested.current = true;
    operationGeneration.current += 1;
    controller.current?.abort();
    controller.current = null;
    setState("paused");
  };

  const discard = async () => {
    if (discardInFlight.current) return;
    discardInFlight.current = true;
    setDiscarding(true);
    const resumable = activeUpload.current;
    pause();
    try {
      let location = resumable?.location ?? null;
      if (!location && resumable) {
        // A cancelled create request may already have committed server-side.
        // Resolve the same idempotent resource before terminating it so cancel
        // cannot strand an invisible reservation.
        location = (await createUpload(resumable, csrfToken)).location;
      }
      if (location) {
        const response = await fetch(location, {
          method: "DELETE",
          credentials: "same-origin",
          headers: { "Tus-Resumable": "1.0.0", "X-CSRF-Token": csrfToken }
        });
        if (response.status === 409) {
          const status = await readUploadStatus(location);
          if (status.state === "completed") {
            complete(status.videoID);
            return;
          }
        }
        if (!response.ok && response.status !== 404 && response.status !== 410) {
          throw await responseError(response);
        }
      }
    } catch (error) {
      setState("error");
      setNotice(error instanceof APIError ? errorMessage(error.code, locale) : errorMessage("unknown", locale));
      return;
    } finally {
      discardInFlight.current = false;
      setDiscarding(false);
    }
    forget();
    setFile(null);
    setOffset(0);
    setNotice("");
    setState("idle");
  };

  const progress = file?.size ? Math.min(100, offset / file.size * 100) : persisted?.length ? offset / persisted.length * 100 : 0;
  return (
    <section className="upload-panel" aria-labelledby="upload-title">
      <div className="section-heading">
        <div>
          <p className="eyebrow">TUS 1.0</p>
          <h2 id="upload-title">{t("import")}</h2>
        </div>
        {persisted && <span className="status-chip warning">{Math.round(progress)}%</span>}
      </div>
      {persisted && !file && <p className="callout warning" role="status">{t("uploadReselect")}</p>}
      <label className="file-picker">
        <span>{t("uploadSelect")}</span>
        <input type="file" accept=".dpvideo,application/zip,application/vnd.displaypilot.dpvideo+zip" disabled={state === "uploading" || discarding} onChange={choose} />
      </label>
      {(file || persisted) && (
        <div className="upload-progress">
          <div className="progress-label">
            <strong>{file?.name ?? persisted?.fileName}</strong>
            <span>{formatProgress(offset, file?.size ?? persisted?.length ?? 0, locale)}</span>
          </div>
          <progress max={100} value={progress} aria-label={`${Math.round(progress)}%`} />
        </div>
      )}
      {notice && <p className={state === "error" ? "form-notice" : "success-notice"} role={state === "error" ? "alert" : "status"}>{notice}</p>}
      <div className="button-row">
        {(state === "ready" || state === "idle") && <button type="button" disabled={!file || discarding} onClick={() => void run()}>{t("uploadStart")}</button>}
        {state === "uploading" && <button type="button" className="secondary" onClick={pause}>{t("uploadPause")}</button>}
        {(state === "paused" || state === "error") && <button type="button" disabled={!file || discarding} onClick={() => void run()}>{t("uploadResume")}</button>}
        {(persisted || file) && state !== "complete" && <button type="button" className="danger-quiet" disabled={discarding} onClick={() => void discard()}>{discarding ? t("working") : t("uploadCancel")}</button>}
      </div>
    </section>
  );
}

async function createUpload(
  checkpoint: PersistedUpload,
  csrfToken: string,
  signal?: AbortSignal
): Promise<CreatedUpload> {
  const response = await fetch("/api/v1/uploads", {
    method: "POST",
    credentials: "same-origin",
    signal,
    headers: {
      "Tus-Resumable": "1.0.0",
      "Upload-Length": String(checkpoint.length),
      "Upload-Metadata": `filename ${base64UTF8(checkpoint.fileName)},filetype ${base64UTF8("application/vnd.displaypilot.dpvideo+zip")}`,
      "Idempotency-Key": checkpoint.idempotencyKey,
      "X-CSRF-Token": csrfToken
    }
  });
  if (!response.ok) throw await responseError(response);
  const location = normalizeUploadLocation(response.headers.get("Location"));
  if (!location) throw new APIError("tus_location_missing", 502);
  return {
    ...checkpoint,
    location,
    offset: validCreatedOffset(response, checkpoint.length)
  };
}

export async function readUploadStatus(location: string): Promise<UploadStatus> {
  const response = await fetch(location, {
    method: "HEAD",
    credentials: "same-origin",
    headers: { "Tus-Resumable": "1.0.0" }
  });
  if (!response.ok) throw await responseError(response);
  const offset = unsignedResponseHeader(response, "Upload-Offset");
  const length = unsignedResponseHeader(response, "Upload-Length");
  if (offset > length) throw new APIError("tus_upload_offset_invalid", 502);
  const state = response.headers.get("Upload-State");
  if (!isServerUploadState(state)) throw new APIError("tus_upload_state_invalid", 502);
  if (state === "completed") {
    if (offset !== length) throw new APIError("tus_upload_completion_missing", 502);
    return { offset, state, videoID: publishedVideoID(response) };
  }
  if (response.headers.get("Upload-Complete") !== null || response.headers.get("Video-ID") !== null) {
    throw new APIError("tus_upload_completion_missing", 502);
  }
  return { offset, state, videoID: null };
}

function unsignedResponseHeader(response: Response, name: string): number {
  const raw = response.headers.get(name);
  if (raw === null || !/^(?:0|[1-9][0-9]*)$/.test(raw)) {
    throw new APIError("tus_upload_offset_invalid", 502);
  }
  const value = Number(raw);
  if (!Number.isSafeInteger(value)) throw new APIError("tus_upload_offset_invalid", 502);
  return value;
}

function validCreatedOffset(response: Response, fileSize: number): number {
  const offset = unsignedResponseHeader(response, "Upload-Offset");
  if (offset > fileSize) throw new APIError("tus_upload_offset_invalid", 502);
  return offset;
}

function publishedVideoID(response: Response): string {
  const videoID = response.headers.get("Video-ID");
  if (response.headers.get("Upload-Complete") !== "1" || !videoID || !videoIDPattern.test(videoID)) {
    throw new APIError("tus_upload_completion_missing", 502);
  }
  return videoID;
}

function isServerUploadState(value: string | null): value is ServerUploadState {
  return value === "uploading" || value === "validating" || value === "completed" ||
    value === "failed" || value === "terminated";
}

function assertWritableStatus(state: ServerUploadState): asserts state is "uploading" {
  if (state !== "uploading") throw new APIError(`tus_upload_${state}`, 409);
}

async function responseError(response: Response): Promise<APIError> {
  const payload = await response.json().catch(() => ({})) as { error?: string };
  const error = new APIError(payload.error ?? `http_${response.status}`, response.status, response.headers.get("ETag"));
  if (error.code === "admin_session_required") window.dispatchEvent(new Event("displaypilot-session-expired"));
  return error;
}

async function sha256Base64(blob: Blob): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", await blob.arrayBuffer()));
  let binary = "";
  for (const byte of digest) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function base64UTF8(value: string): string {
  let binary = "";
  for (const byte of new TextEncoder().encode(value)) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function fileFingerprint(file: File): string {
  return `${file.name}:${file.size}:${file.lastModified}`;
}

function pendingUpload(file: File): PersistedUpload {
  return {
    fingerprint: fileFingerprint(file),
    fileName: file.name,
    length: file.size,
    location: null,
    idempotencyKey: `browser-${crypto.randomUUID()}`,
    offset: 0
  };
}

function persist(upload: PersistedUpload): void {
  localStorage.setItem(storageKey, JSON.stringify(upload));
}

function loadPersisted(): PersistedUpload | null {
  try {
    const value = JSON.parse(localStorage.getItem(storageKey) ?? "null") as Partial<PersistedUpload> | null;
    if (!value ||
        typeof value.fingerprint !== "string" ||
        typeof value.fileName !== "string" ||
        typeof value.length !== "number" || !Number.isSafeInteger(value.length) || value.length <= 0 ||
        typeof value.idempotencyKey !== "string" || !/^browser-[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value.idempotencyKey) ||
        typeof value.offset !== "number" || !Number.isSafeInteger(value.offset) || value.offset < 0 || value.offset > value.length ||
        value.fileName.length === 0 || value.fileName.length > 255 ||
        !value.fileName.toLowerCase().endsWith(".dpvideo") || /[\\/\0\r\n]/.test(value.fileName)) {
      return null;
    }
    const fingerprintPrefix = `${value.fileName}:${value.length}:`;
    const lastModified = value.fingerprint.startsWith(fingerprintPrefix)
      ? value.fingerprint.slice(fingerprintPrefix.length)
      : "";
    if (!/^(?:0|[1-9][0-9]*)$/.test(lastModified) || !Number.isSafeInteger(Number(lastModified))) return null;
    const location = value.location === null ? null : normalizeUploadLocation(value.location);
    if (value.location !== null && !location) return null;
    return {
      fingerprint: value.fingerprint,
      fileName: value.fileName,
      length: value.length,
      location,
      idempotencyKey: value.idempotencyKey,
      offset: value.offset
    };
  } catch {
    return null;
  }
}

function normalizeUploadLocation(value: unknown): string | null {
  if (typeof value !== "string") return null;
  try {
    const url = new URL(value, window.location.origin);
    if (url.origin !== window.location.origin || url.search || url.hash ||
        !/^\/api\/v1\/uploads\/[0-9a-f-]{36}$/i.test(url.pathname)) {
      return null;
    }
    return url.pathname;
  } catch {
    return null;
  }
}

function formatProgress(offset: number, total: number, locale: Locale): string {
  const format = new Intl.NumberFormat(locale, { style: "percent", maximumFractionDigits: 0 });
  return total > 0 ? format.format(offset / total) : "0%";
}
