import { useCallback, useEffect, useState } from "react";
import type { HubAPI, Readiness, VideoSummary } from "../lib/api";
import { APIError, formatBytes } from "../lib/api";
import type { Locale } from "../lib/i18n";
import { errorMessage } from "../lib/i18n";
import { VideoCard } from "./VideoLibrary";

export function DashboardScreen({ api, locale, t, navigate }: { api: HubAPI; locale: Locale; t: (key: string) => string; navigate: (path: string) => void }) {
  const [data, setData] = useState<{
    readiness: Readiness;
    recent: VideoSummary[];
    total: number;
    trash: number;
  } | null>(null);
  const [error, setError] = useState("");
  const load = useCallback(async () => {
    try {
      const [readiness, videos, trash] = await Promise.all([
        api.readiness(),
        api.get<{ videos: VideoSummary[]; page: { total: number } }>("/api/v1/videos?offset=0&limit=6"),
        api.get<{ page: { total: number } }>("/api/v1/videos?trash=true&offset=0&limit=1")
      ]);
      setData({ readiness, recent: videos.videos, total: videos.page.total, trash: trash.page.total });
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    }
  }, [api, locale]);
  useEffect(() => { void load(); }, [load]);
  if (!data) return <div className="screen-stack">{error ? <><p className="form-notice" role="alert">{error}</p><button type="button" className="secondary load-more" onClick={() => void load()}>{t("retry")}</button></> : <p className="loading-row">{t("loading")}</p>}</div>;
  const storagePercent = data.readiness.mediaStorage.totalBytes > 0
    ? Math.max(0, Math.min(100, (1 - data.readiness.mediaStorage.freeBytes / data.readiness.mediaStorage.totalBytes) * 100))
    : 0;
  return <div className="screen-stack">
    <header className="screen-header dashboard-welcome">
      <div><p className="eyebrow">{data.readiness.ready ? t("ready") : t("attention")}</p><h1>{t("dashboard")}</h1><p>{locale === "de" ? "Deine private Video-Bibliothek auf eigener Infrastruktur." : "Your private video library on your own infrastructure."}</p></div>
      <button type="button" onClick={() => navigate("/videos?import=1")}>{t("import")}</button>
    </header>
    <section className="stat-grid" aria-label={t("health")}>
      <button type="button" className="stat-card" onClick={() => navigate("/videos")}><span>{t("totalVideos")}</span><strong>{data.total}</strong><small>{t("openVideo")} →</small></button>
      <button type="button" className="stat-card" onClick={() => navigate("/trash")}><span>{t("trashedVideos")}</span><strong>{data.trash}</strong><small>{t("trash")} →</small></button>
      <div className="stat-card storage-card"><span>{t("storage")}</span><strong className="text-value">{formatBytes(data.readiness.mediaStorage.freeBytes, locale)} {t("free")}</strong><progress max={100} value={storagePercent} /><small>{formatBytes(data.readiness.mediaStorage.totalBytes, locale)}</small></div>
    </section>
    <section className="dashboard-section"><div className="section-heading"><h2>{t("recent")}</h2><button type="button" className="text-button" onClick={() => navigate("/videos")}>{t("videos")} →</button></div>
      {data.recent.length ? <div className="video-grid compact-grid">{data.recent.map((video) => <VideoCard key={video.videoID} video={video} locale={locale} navigate={navigate} />)}</div> : <p className="empty-copy">{t("noVideos")}</p>}
    </section>
  </div>;
}
