import { useCallback, useEffect, useRef, useState } from "react";
import type { HubAPI, VideoSummary } from "../lib/api";
import { APIError, formatDate } from "../lib/api";
import type { Locale } from "../lib/i18n";
import { errorMessage } from "../lib/i18n";
import { Modal } from "./Modal";
import { EmptyState } from "./VideoLibrary";

export function TrashScreen({ api, locale, t }: { api: HubAPI; locale: Locale; t: (key: string) => string }) {
  const [videos, setVideos] = useState<VideoSummary[]>([]);
  const [offset, setOffset] = useState(0);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [deleting, setDeleting] = useState<VideoSummary | null>(null);
  const [deleteError, setDeleteError] = useState("");
  const [workingVideoID, setWorkingVideoID] = useState<string | null>(null);
  const mutationInFlight = useRef(false);
  const load = useCallback(async (nextOffset = 0, replace = true) => {
    setLoading(true);
    setError("");
    try {
      const response = await api.get<{
        videos: VideoSummary[];
        page: { hasMore: boolean };
      }>(`/api/v1/videos?trash=true&offset=${nextOffset}&limit=50`);
      setVideos((current) => replace ? response.videos : [...current, ...response.videos]);
      setOffset(nextOffset + response.videos.length);
      setHasMore(response.page.hasMore);
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      setLoading(false);
    }
  }, [api, locale]);
  useEffect(() => { void load(); }, [load]);

  const restore = async (video: VideoSummary) => {
    if (mutationInFlight.current) return;
    mutationInFlight.current = true;
    setWorkingVideoID(video.videoID);
    setError("");
    try {
      await api.mutate(`/api/v1/trash/${video.videoID}/restore`, "POST", undefined, video.etag);
      await load(0, true);
    } catch (cause) {
      const message = cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale);
      if (cause instanceof APIError && (cause.status === 409 || cause.code === "trashed_video_not_found")) {
        await load(0, true);
      }
      setError(message);
    } finally {
      mutationInFlight.current = false;
      setWorkingVideoID(null);
    }
  };

  const permanentlyDelete = async (video: VideoSummary) => {
    if (mutationInFlight.current) return;
    mutationInFlight.current = true;
    setWorkingVideoID(video.videoID);
    setDeleteError("");
    try {
      await api.mutate(
        `/api/v1/trash/${video.videoID}`,
        "DELETE",
        { confirmVideoID: video.videoID },
        video.etag
      );
      setDeleting(null);
      await load(0, true);
    } catch (cause) {
      const message = cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale);
      if (cause instanceof APIError && (cause.status === 409 || cause.code === "trashed_video_not_found")) {
        setDeleting(null);
        await load(0, true);
        setError(message);
      } else {
        setDeleteError(message);
      }
    } finally {
      mutationInFlight.current = false;
      setWorkingVideoID(null);
    }
  };

  return <div className="screen-stack">
    <header className="screen-header"><div><p className="eyebrow">{t("retention")}</p><h1>{t("trash")}</h1></div></header>
    {error && <p className="form-notice" role="alert">{error}</p>}
    {!loading && videos.length === 0 ? <EmptyState title={t("noTrash")} /> : <div className="trash-list">
      {videos.map((video) => <article key={video.videoID} className="trash-row">
        <img src={video.posterURL} alt="" />
        <div><h2>{video.title}</h2><p>{t("permanentDeletion")}: {formatDate(video.purgeAfter, locale)}</p><code>{video.videoID}</code></div>
        <div className="button-row"><a className="button-link secondary" href={`/api/v1/videos/${video.videoID}/export/video.mp4`} download>{t("downloadVideo")}</a><a className="button-link secondary" href={`/api/v1/videos/${video.videoID}/export/metadata.json`} download>{t("exportMetadata")}</a><button type="button" disabled={workingVideoID !== null} onClick={() => void restore(video)}>{workingVideoID === video.videoID ? t("working") : t("restore")}</button><button type="button" className="danger" disabled={workingVideoID !== null} onClick={() => { setError(""); setDeleteError(""); setDeleting(video); }}>{t("deleteForever")}</button></div>
      </article>)}
    </div>}
    {loading && <p className="loading-row" role="status">{t("loading")}</p>}
    {hasMore && !loading && <button type="button" className="secondary load-more" onClick={() => void load(offset, false)}>{t("loadMore")}</button>}
    {deleting && <DeleteDialog video={deleting} t={t} error={deleteError} working={workingVideoID === deleting.videoID} onClose={() => { setDeleteError(""); setDeleting(null); }} onDelete={() => permanentlyDelete(deleting)} />}
  </div>;
}

function DeleteDialog({ video, t, error, working, onClose, onDelete }: { video: VideoSummary; t: (key: string) => string; error: string; working: boolean; onClose: () => void; onDelete: () => Promise<void> }) {
  const [confirmation, setConfirmation] = useState("");
  return <Modal title={t("deleteForever")} closeLabel={t("close")} closeDisabled={working} onClose={onClose}>
    <p className="callout danger">{t("confirmDelete")}</p>
    {error && <p className="form-notice" role="alert">{error}</p>}
    <fieldset className="form-fields" disabled={working}>
      <label className="confirm-label"><span>{video.videoID}</span><input autoFocus value={confirmation} onChange={(event) => setConfirmation(event.target.value)} autoComplete="off" /></label>
      <div className="button-row"><button type="button" className="danger" disabled={confirmation !== video.videoID} onClick={() => void onDelete()}>{working ? t("working") : t("deleteForever")}</button><button type="button" className="secondary" onClick={onClose}>{t("cancel")}</button></div>
    </fieldset>
  </Modal>;
}
