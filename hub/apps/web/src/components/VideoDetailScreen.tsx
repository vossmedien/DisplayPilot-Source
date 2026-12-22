import { useCallback, useEffect, useRef, useState } from "react";
import type { SubmitEvent } from "react";
import type {
  ChapterMarker,
  HubAPI,
  ShareRecord,
  TranscriptSegment,
  VideoDetail,
  VideoRevision
} from "../lib/api";
import { APIError, formatDate, formatDuration } from "../lib/api";
import type { Locale } from "../lib/i18n";
import { errorMessage } from "../lib/i18n";
import { Modal } from "./Modal";
import { VideoPlayer } from "./VideoPlayer";

type Editor = "metadata" | "transcript" | "chapters" | null;

export function VideoDetailScreen({
  api,
  videoID,
  initialSeconds,
  locale,
  t,
  navigate
}: {
  api: HubAPI;
  videoID: string;
  initialSeconds: number;
  locale: Locale;
  t: (key: string) => string;
  navigate: (path: string) => void;
}) {
  const [video, setVideo] = useState<VideoDetail | null>(null);
  const [revisions, setRevisions] = useState<VideoRevision[]>([]);
  const [revisionTotal, setRevisionTotal] = useState(0);
  const [loadingRevisions, setLoadingRevisions] = useState(false);
  const [shares, setShares] = useState<ShareRecord[]>([]);
  const [editor, setEditor] = useState<Editor>(null);
  const [shareOpen, setShareOpen] = useState(false);
  const [error, setError] = useState("");
  const [conflict, setConflict] = useState(false);
  const [loading, setLoading] = useState(true);
  const [mutationWorking, setMutationWorking] = useState(false);
  const mutationInFlight = useRef(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const [detail, revisionResponse, shareResponse] = await Promise.all([
        api.get<VideoDetail>(`/api/v1/videos/${videoID}`),
        api.get<RevisionResponse>(`/api/v1/videos/${videoID}/revisions?offset=0&limit=${revisionPageSize}`),
        api.get<{ shares: ShareRecord[] }>(`/api/v1/videos/${videoID}/shares`)
      ]);
      setVideo(detail);
      setRevisions(revisionResponse.revisions);
      setRevisionTotal(revisionResponse.page.total);
      setShares(shareResponse.shares);
      setConflict(false);
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      setLoading(false);
    }
  }, [api, locale, videoID]);
  useEffect(() => { void load(); }, [load]);

  const loadMoreRevisions = async () => {
    if (loadingRevisions || revisions.length >= revisionTotal) return;
    setLoadingRevisions(true);
    setError("");
    try {
      const response = await api.get<RevisionResponse>(
        `/api/v1/videos/${videoID}/revisions?offset=${revisions.length}&limit=${revisionPageSize}`
      );
      setRevisions((current) => [...current, ...response.revisions]);
      setRevisionTotal(response.page.total);
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      setLoadingRevisions(false);
    }
  };

  const mutation = async (operation: () => Promise<unknown>) => {
    if (mutationInFlight.current) return;
    mutationInFlight.current = true;
    setMutationWorking(true);
    setError("");
    try {
      await operation();
      setEditor(null);
      await load();
    } catch (cause) {
      if (cause instanceof APIError && cause.status === 409) {
        setEditor(null);
        setConflict(true);
      }
      else setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      mutationInFlight.current = false;
      setMutationWorking(false);
    }
  };

  const openEditor = (next: Exclude<Editor, null>) => { setError(""); setEditor(next); };
  const closeEditor = () => { setError(""); setEditor(null); };

  if (loading && !video) return <p className="loading-row" role="status">{t("loading")}</p>;
  if (!video) return <div className="screen-stack"><p className="form-notice" role="alert">{error}</p><button type="button" onClick={() => void load()}>{t("retry")}</button></div>;

  return (
    <div className="screen-stack">
      <button type="button" className="back-link" onClick={() => navigate("/videos")}>← {t("back")}</button>
      <header className="detail-header">
        <div>
          <div className="meta-line">
            <span>{video.language.toUpperCase()}</span>
            <span>{formatDuration(video.durationMs)}</span>
            <span>R{video.currentMediaRevision}</span>
          </div>
          <h1>{video.title}</h1>
          {video.description && <p>{video.description}</p>}
        </div>
        <div className="button-row">
          <a className="button-link secondary" href={`/api/v1/videos/${videoID}/export/video.mp4`} download>{t("downloadVideo")}</a>
          <a className="button-link secondary" href={`/api/v1/videos/${videoID}/export/metadata.json`} download>{t("exportMetadata")}</a>
          <button type="button" className="secondary" onClick={() => openEditor("metadata")}>{t("edit")}</button>
          <button type="button" onClick={() => { setError(""); setShareOpen(true); }}>{t("shares")}</button>
        </div>
      </header>

      {error && !editor && !shareOpen && <p className="form-notice" role="alert">{error}</p>}
      {conflict && (
        <section className="conflict-banner" role="alert">
          <div><strong>{t("conflictTitle")}</strong><p>{t("conflictText")}</p></div>
          <button type="button" onClick={() => void load()}>{t("reload")}</button>
        </section>
      )}

      {video.assets ? (
        <VideoPlayer
          assets={video.assets}
          transcript={video.transcript}
          chapters={video.chapters}
          initialSeconds={initialSeconds}
          language={video.language}
          title={video.title}
          chaptersLabel={t("chapters")}
          transcriptLabel={t("transcript")}
          captionsLabel={t("captions")}
          previousLabel={t("previous")}
          nextLabel={t("next")}
          playbackInterruptedLabel={t("playbackInterrupted")}
          resumePlaybackLabel={t("resumePlayback")}
          deepLinkBase={`/#/videos/${videoID}?t=`}
          copyLinkLabel={t("copyAtCurrentTime")}
          copiedLabel={t("copied")}
        />
      ) : <p className="form-notice">{t("mediaUnavailable")}</p>}

      <div className="content-grid">
        <section className="content-card">
          <div className="section-heading"><h2>{t("transcript")}</h2><button type="button" className="secondary small" onClick={() => openEditor("transcript")}>{t("edit")}</button></div>
          <p>{video.transcript.length} {t("segments")}</p>
        </section>
        <section className="content-card">
          <div className="section-heading"><h2>{t("chapters")}</h2><button type="button" className="secondary small" onClick={() => openEditor("chapters")}>{t("edit")}</button></div>
          <p>{video.chapters.length} {t("chapters")}</p>
        </section>
        <section className="content-card">
          <h2>{t("revisions")}</h2>
          <ol className="revision-list">
            {revisions.map((revision) => (
              <li key={revision.id}>
                <span><strong>R{revision.revisionNumber}</strong> · {t("source")} {revision.sourceRevision}</span>
                <small>{formatDate(revision.createdAt, locale)}{revision.current ? ` · ${t("currentRevision")}` : ""}</small>
              </li>
            ))}
          </ol>
          {revisions.length < revisionTotal && (
            <button type="button" className="secondary small" disabled={loadingRevisions} onClick={() => void loadMoreRevisions()}>
              {loadingRevisions ? t("loading") : t("loadMore")}
            </button>
          )}
        </section>
        <section className="content-card danger-zone">
          <h2>{t("trash")}</h2>
          <p>{t("trashRecoverable")}</p>
          <button type="button" className="danger" onClick={() => void mutation(async () => {
            await api.mutate(`/api/v1/videos/${videoID}`, "DELETE", undefined, video.etag);
            navigate("/trash");
          })}>{t("moveTrash")}</button>
        </section>
      </div>

      {editor === "metadata" && <MetadataDialog video={video} t={t} error={error} working={mutationWorking} onClose={closeEditor} onSave={(body) => mutation(() => api.mutate(`/api/v1/videos/${videoID}/metadata`, "PATCH", body, video.etag))} />}
      {editor === "transcript" && <TranscriptDialog segments={video.transcript} t={t} error={error} working={mutationWorking} onClose={closeEditor} onSave={(segments) => mutation(() => api.mutate(`/api/v1/videos/${videoID}/transcript`, "PUT", { segments }, video.etag))} />}
      {editor === "chapters" && <ChaptersDialog chapters={video.chapters} t={t} error={error} working={mutationWorking} onClose={closeEditor} onSave={(chapters) => mutation(() => api.mutate(`/api/v1/videos/${videoID}/chapters`, "PUT", { chapters }, video.etag))} />}
      {shareOpen && <ShareDialog api={api} videoID={videoID} shares={shares} locale={locale} t={t} externalError={error} onClose={() => { setError(""); setShareOpen(false); }} onChanged={load} />}
    </div>
  );
}

const revisionPageSize = 50;

interface RevisionResponse {
  revisions: VideoRevision[];
  page: { offset: number; limit: number; total: number; hasMore: boolean };
}

function MetadataDialog({ video, t, error, working, onClose, onSave }: { video: VideoDetail; t: (key: string) => string; error: string; working: boolean; onClose: () => void; onSave: (body: Record<string, string>) => Promise<void> }) {
  const submit = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    void onSave({ title: String(form.get("title")), description: String(form.get("description")), language: String(form.get("language")) });
  };
  return <Modal title={t("edit")} closeLabel={t("close")} closeDisabled={working} onClose={onClose}>
    {error && <p className="form-notice" role="alert">{error}</p>}
    <form className="form-stack" aria-busy={working} onSubmit={submit}><fieldset className="form-fields" disabled={working}>
      <label>{t("title")}<input name="title" defaultValue={video.title} maxLength={300} required autoFocus /></label>
      <label>{t("description")}<textarea name="description" defaultValue={video.description} maxLength={10_000} rows={5} /></label>
      <label>{t("language")}<input name="language" defaultValue={video.language} minLength={2} maxLength={35} required /></label>
      <div className="button-row"><button type="submit">{working ? t("working") : t("save")}</button><button type="button" className="secondary" onClick={onClose}>{t("cancel")}</button></div>
    </fieldset></form>
  </Modal>;
}

function TranscriptDialog({ segments: initial, t, error, working, onClose, onSave }: { segments: TranscriptSegment[]; t: (key: string) => string; error: string; working: boolean; onClose: () => void; onSave: (segments: TranscriptSegment[]) => Promise<void> }) {
  const [changes, setChanges] = useState(() => new Map<string, TranscriptSegment>());
  const [removed, setRemoved] = useState(() => new Set<string>());
  const [added, setAdded] = useState<TranscriptSegment[]>([]);
  const [offset, setOffset] = useState(0);
  const total = initial.length + added.length - removed.size;
  const page = editorPage(initial, added, changes, removed, offset, transcriptEditorPageSize);
  useEffect(() => setOffset((current) => clampPageOffset(current, total, transcriptEditorPageSize)), [total]);
  return <Modal title={t("transcript")} closeLabel={t("close")} closeDisabled={working} onClose={onClose}>
    {error && <p className="form-notice" role="alert">{error}</p>}
    <form className="editor-form" aria-busy={working} onSubmit={(event) => { event.preventDefault(); void onSave(materializeEditorItems(initial, added, changes, removed)); }}><fieldset className="editor-fields" disabled={working}>
    <EditorPager label={t("transcript")} previous={t("previous")} next={t("next")} offset={offset} pageSize={transcriptEditorPageSize} total={total} onChange={setOffset} />
    <div className="editor-rows">{page.map((segment) => <div className="editor-row" key={segment.id}>
      <label>Start ms<input type="number" min={0} required value={segment.startMs} onChange={(event) => updateEditorItem(setChanges, segment, { startMs: Number(event.target.value) })} /></label>
      <label>End ms<input type="number" min={1} required value={segment.endMs} onChange={(event) => updateEditorItem(setChanges, segment, { endMs: Number(event.target.value) })} /></label>
      <label className="grow">Text<textarea value={segment.text} required rows={2} onChange={(event) => updateEditorItem(setChanges, segment, { text: event.target.value })} /></label>
      <button type="button" className="icon-button danger-quiet" aria-label={t("remove")} onClick={() => markEditorItemRemoved(setRemoved, segment.id)}>×</button>
    </div>)}</div>
    <div className="button-row"><button type="button" className="secondary" onClick={() => {
      const endMs = lastEditorItem(initial, added, changes, removed)?.endMs ?? 0;
      const item = { id: crypto.randomUUID(), startMs: endMs, endMs: endMs + 1_000, text: "" };
      setAdded((items) => [...items, item]);
      setOffset(clampPageOffset(total, total + 1, transcriptEditorPageSize));
    }}>+ {t("addSegment")}</button><button type="submit">{working ? t("working") : t("save")}</button></div>
    </fieldset></form>
  </Modal>;
}

function ChaptersDialog({ chapters: initial, t, error, working, onClose, onSave }: { chapters: ChapterMarker[]; t: (key: string) => string; error: string; working: boolean; onClose: () => void; onSave: (chapters: ChapterMarker[]) => Promise<void> }) {
  const [changes, setChanges] = useState(() => new Map<string, ChapterMarker>());
  const [removed, setRemoved] = useState(() => new Set<string>());
  const [added, setAdded] = useState<ChapterMarker[]>([]);
  const [offset, setOffset] = useState(0);
  const total = initial.length + added.length - removed.size;
  const page = editorPage(initial, added, changes, removed, offset, chapterEditorPageSize);
  useEffect(() => setOffset((current) => clampPageOffset(current, total, chapterEditorPageSize)), [total]);
  return <Modal title={t("chapters")} closeLabel={t("close")} closeDisabled={working} onClose={onClose}>
    {error && <p className="form-notice" role="alert">{error}</p>}
    <form className="editor-form" aria-busy={working} onSubmit={(event) => { event.preventDefault(); void onSave(materializeEditorItems(initial, added, changes, removed)); }}><fieldset className="editor-fields" disabled={working}>
    <EditorPager label={t("chapters")} previous={t("previous")} next={t("next")} offset={offset} pageSize={chapterEditorPageSize} total={total} onChange={setOffset} />
    <div className="editor-rows">{page.map((chapter) => <div className="editor-row chapter-edit" key={chapter.id}>
      <label>Start ms<input type="number" min={0} required value={chapter.startMs} onChange={(event) => updateEditorItem(setChanges, chapter, { startMs: Number(event.target.value) })} /></label>
      <label>End ms<input type="number" min={1} required value={chapter.endMs} onChange={(event) => updateEditorItem(setChanges, chapter, { endMs: Number(event.target.value) })} /></label>
      <label className="grow">{t("title")}<input value={chapter.title} required maxLength={300} onChange={(event) => updateEditorItem(setChanges, chapter, { title: event.target.value })} /></label>
      <label className="grow">{t("summary")}<textarea value={chapter.summary} rows={2} onChange={(event) => updateEditorItem(setChanges, chapter, { summary: event.target.value })} /></label>
      <button type="button" className="icon-button danger-quiet" aria-label={t("remove")} onClick={() => markEditorItemRemoved(setRemoved, chapter.id)}>×</button>
    </div>)}</div>
    <div className="button-row"><button type="button" className="secondary" onClick={() => {
      const endMs = lastEditorItem(initial, added, changes, removed)?.endMs ?? 0;
      const item = { id: crypto.randomUUID(), startMs: endMs, endMs: endMs + 1_000, title: "", summary: "", keywords: [] };
      setAdded((items) => [...items, item]);
      setOffset(clampPageOffset(total, total + 1, chapterEditorPageSize));
    }}>+ {t("addChapter")}</button><button type="submit">{working ? t("working") : t("save")}</button></div>
    </fieldset></form>
  </Modal>;
}

function ShareDialog({ api, videoID, shares, locale, t, externalError, onClose, onChanged }: { api: HubAPI; videoID: string; shares: ShareRecord[]; locale: Locale; t: (key: string) => string; externalError: string; onClose: () => void; onChanged: () => Promise<void> }) {
  const [createdURL, setCreatedURL] = useState("");
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  const [workingAction, setWorkingAction] = useState<string | null>(null);
  const actionInFlight = useRef(false);
  const submit = async (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (actionInFlight.current) return;
    actionInFlight.current = true;
    setWorkingAction("create");
    setNotice(""); setError("");
    const form = event.currentTarget;
    const data = new FormData(form);
    const password = String(data.get("password") ?? "");
    const expiry = String(data.get("expiresAt") ?? "");
    try {
      const result = await api.mutate<{ url: string }>(`/api/v1/videos/${videoID}/shares`, "POST", {
        ...(password ? { password } : {}),
        ...(expiry ? { expiresAt: new Date(expiry).toISOString() } : {})
      });
      const absolute = new URL(result.url, window.location.origin).toString();
      form.reset();
      setCreatedURL(absolute);
      await onChanged();
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      actionInFlight.current = false;
      setWorkingAction(null);
    }
  };
  const revoke = async (share: ShareRecord) => {
    if (actionInFlight.current) return;
    actionInFlight.current = true;
    setWorkingAction(`revoke:${share.id}`);
    setNotice(""); setError("");
    try {
      await api.mutate(`/api/v1/shares/${share.id}`, "DELETE");
      await onChanged();
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      actionInFlight.current = false;
      setWorkingAction(null);
    }
  };
  const copy = async () => {
    try { await navigator.clipboard.writeText(createdURL); setNotice(t("copied")); }
    catch { setNotice(createdURL); }
  };
  const working = workingAction !== null;
  return <Modal title={t("shares")} closeLabel={t("close")} closeDisabled={working} onClose={onClose}>
    {(error || externalError) && <p className="form-notice" role="alert">{error || externalError}</p>}
    <form className="form-stack" aria-busy={workingAction === "create"} onSubmit={(event) => void submit(event)}><fieldset className="form-fields" disabled={working}>
      <label>{t("sharePassword")}<input name="password" type="password" minLength={12} maxLength={256} autoComplete="new-password" /></label>
      <label>{t("shareExpiry")}<input name="expiresAt" type="datetime-local" /></label>
      <button type="submit">{workingAction === "create" ? t("working") : t("shareCreate")}</button>
    </fieldset></form>
    {createdURL && <div className="share-created"><input value={createdURL} readOnly aria-label={t("shareURL")} /><button type="button" disabled={working} onClick={() => void copy()}>{t("copy")}</button></div>}
    {notice && <p className="form-notice" role="status">{notice}</p>}
    <ul className="share-list">{shares.map((share) => <li key={share.id}>
      <span><strong>{share.passwordProtected ? "🔒" : t("link")}</strong><small>{formatDate(share.createdAt, locale)} · {share.expiresAt ? formatDate(share.expiresAt, locale) : "∞"}</small></span>
      <button type="button" className="danger-quiet" disabled={Boolean(share.revokedAt) || working} onClick={() => void revoke(share)}>{share.revokedAt ? t("revoked") : workingAction === `revoke:${share.id}` ? t("working") : t("revoke")}</button>
    </li>)}</ul>
  </Modal>;
}

const transcriptEditorPageSize = 100;
const chapterEditorPageSize = 50;

function EditorPager({ label, previous, next, offset, pageSize, total, onChange }: {
  label: string; previous: string; next: string; offset: number; pageSize: number; total: number;
  onChange: (offset: number) => void;
}) {
  if (total <= pageSize) return null;
  const safeOffset = clampPageOffset(offset, total, pageSize);
  const end = Math.min(total, safeOffset + pageSize);
  return <nav className="timeline-pagination" aria-label={label}>
    <button type="button" className="secondary small" disabled={safeOffset === 0} aria-label={`${previous}: ${label}`} onClick={() => onChange(Math.max(0, safeOffset - pageSize))}>←</button>
    <span>{safeOffset + 1}–{end} / {total}</span>
    <button type="button" className="secondary small" disabled={end >= total} aria-label={`${next}: ${label}`} onClick={() => onChange(safeOffset + pageSize)}>→</button>
  </nav>;
}

export function clampPageOffset(offset: number, total: number, pageSize: number): number {
  if (total <= 0) return 0;
  const lastPage = Math.floor((total - 1) / pageSize) * pageSize;
  return Math.min(lastPage, Math.max(0, Math.floor(offset / pageSize) * pageSize));
}

export function editorPage<T extends { id: string }>(
  initial: readonly T[],
  added: readonly T[],
  changes: ReadonlyMap<string, T>,
  removed: ReadonlySet<string>,
  offset: number,
  pageSize: number
): T[] {
  const page: T[] = [];
  const start = clampPageOffset(offset, initial.length + added.length - removed.size, pageSize);
  let visibleIndex = 0;
  for (const collection of [initial, added]) {
    for (const item of collection) {
      if (removed.has(item.id)) continue;
      if (visibleIndex >= start && page.length < pageSize) page.push(changes.get(item.id) ?? item);
      visibleIndex += 1;
      if (page.length === pageSize) return page;
    }
  }
  return page;
}

export function materializeEditorItems<T extends { id: string }>(
  initial: readonly T[],
  added: readonly T[],
  changes: ReadonlyMap<string, T>,
  removed: ReadonlySet<string>
): T[] {
  const result: T[] = [];
  for (const item of initial) if (!removed.has(item.id)) result.push(changes.get(item.id) ?? item);
  for (const item of added) if (!removed.has(item.id)) result.push(changes.get(item.id) ?? item);
  return result;
}

function updateEditorItem<T extends { id: string }>(
  setter: (update: (current: Map<string, T>) => Map<string, T>) => void,
  item: T,
  patch: Partial<T>
): void {
  setter((current) => {
    const next = new Map(current);
    next.set(item.id, { ...item, ...patch });
    return next;
  });
}

function markEditorItemRemoved(
  setter: (update: (current: Set<string>) => Set<string>) => void,
  id: string
): void {
  setter((current) => new Set(current).add(id));
}

function lastEditorItem<T extends { id: string }>(
  initial: readonly T[],
  added: readonly T[],
  changes: ReadonlyMap<string, T>,
  removed: ReadonlySet<string>
): T | null {
  for (let index = added.length - 1; index >= 0; index -= 1) {
    const item = added[index]!;
    if (!removed.has(item.id)) return changes.get(item.id) ?? item;
  }
  for (let index = initial.length - 1; index >= 0; index -= 1) {
    const item = initial[index]!;
    if (!removed.has(item.id)) return changes.get(item.id) ?? item;
  }
  return null;
}
