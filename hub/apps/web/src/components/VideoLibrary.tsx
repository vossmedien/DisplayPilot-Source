import { useCallback, useEffect, useRef, useState } from "react";
import type { HubAPI, SearchResult, VideoSummary } from "../lib/api";
import { APIError, formatDate, formatDuration } from "../lib/api";
import type { Locale } from "../lib/i18n";
import { errorMessage } from "../lib/i18n";
import { UploadManager } from "./UploadManager";

const pageSize = 18;

export function VideoLibrary({
  api,
  locale,
  t,
  importInitially,
  navigate
}: {
  api: HubAPI;
  locale: Locale;
  t: (key: string) => string;
  importInitially: boolean;
  navigate: (path: string) => void;
}) {
  const [videos, setVideos] = useState<VideoSummary[]>([]);
  const [offset, setOffset] = useState(0);
  const [total, setTotal] = useState(0);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [showImport, setShowImport] = useState(importInitially);
  const [query, setQuery] = useState("");
  const [searching, setSearching] = useState(false);
  const [results, setResults] = useState<SearchResult[]>([]);
  const sentinel = useRef<HTMLDivElement>(null);
  const inFlight = useRef(false);
  const searchGeneration = useRef(0);

  useEffect(() => { setShowImport(importInitially); }, [importInitially]);

  const loadPage = useCallback(async (nextOffset: number, replace = false) => {
    if (inFlight.current) return;
    inFlight.current = true;
    setLoading(true);
    setError("");
    try {
      const response = await api.get<{
        videos: VideoSummary[];
        page: { offset: number; total: number; hasMore: boolean };
      }>(`/api/v1/videos?offset=${nextOffset}&limit=${pageSize}`);
      setVideos((current) => replace ? response.videos : [...current, ...response.videos]);
      setOffset(nextOffset + response.videos.length);
      setTotal(response.page.total);
      setHasMore(response.page.hasMore);
    } catch (cause) {
      setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      inFlight.current = false;
      setLoading(false);
    }
  }, [api, locale]);

  useEffect(() => { void loadPage(0, true); }, [loadPage]);
  useEffect(() => {
    const node = sentinel.current;
    if (!node || !hasMore || loading || query) return;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) void loadPage(offset);
    }, { rootMargin: "240px" });
    observer.observe(node);
    return () => observer.disconnect();
  }, [hasMore, loading, loadPage, offset, query]);

  useEffect(() => {
    const generation = ++searchGeneration.current;
    const normalized = query.trim();
    if (normalized.length < 2) {
      setResults([]);
      setSearching(false);
      return;
    }
    setResults([]);
    setSearching(true);
    setError("");
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      api.get<{ results: SearchResult[] }>(`/api/v1/search?q=${encodeURIComponent(normalized)}&limit=100`, {
        signal: controller.signal
      }).then((value) => {
        if (searchGeneration.current === generation) setResults(value.results);
      }).catch((cause: unknown) => {
        if (searchGeneration.current === generation && !(cause instanceof DOMException && cause.name === "AbortError")) {
          setError(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
        }
      }).finally(() => {
        if (searchGeneration.current === generation) setSearching(false);
      });
    }, 250);
    return () => {
      if (searchGeneration.current === generation) searchGeneration.current += 1;
      controller.abort();
      clearTimeout(timer);
    };
  }, [api, locale, query]);

  const uploaded = (videoID: string) => {
    void loadPage(0, true);
    navigate(`/videos/${videoID}`);
  };

  return (
    <div className="screen-stack">
      <header className="screen-header">
        <div>
          <p className="eyebrow">{total} {t("videos").toLocaleLowerCase(locale)}</p>
          <h1>{t("videos")}</h1>
        </div>
        <button type="button" onClick={() => setShowImport((value) => !value)}>{t("import")}</button>
      </header>

      {showImport && (
        <UploadManager csrfToken={api.csrfToken} locale={locale} t={t} onComplete={uploaded} />
      )}

      <div className="search-box">
        <label htmlFor="video-search">{t("search")}</label>
        <input
          id="video-search"
          type="search"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder={t("searchHint")}
          autoComplete="off"
        />
        {searching && <span className="search-status" role="status">{t("loading")}</span>}
      </div>

      {error && <p className="form-notice" role="alert">{error}</p>}
      {query.trim().length >= 2 ? (
        searching && results.length === 0 ? <p className="loading-row" role="status">{t("loading")}</p> : <SearchResults results={results} t={t} />
      ) : (
        <>
          <div className="video-grid">
            {videos.map((video) => <VideoCard key={video.videoID} video={video} locale={locale} navigate={navigate} />)}
          </div>
          {!loading && videos.length === 0 && <EmptyState title={t("noVideos")} action={t("import")} onAction={() => setShowImport(true)} />}
          {loading && <p className="loading-row" role="status">{t("loading")}</p>}
          <div ref={sentinel} aria-hidden="true" />
          {hasMore && !loading && <button type="button" className="secondary load-more" onClick={() => void loadPage(offset)}>{t("loadMore")}</button>}
        </>
      )}
    </div>
  );
}

export function VideoCard({ video, locale, navigate }: { video: VideoSummary; locale: Locale; navigate: (path: string) => void }) {
  return (
    <article className="video-card">
      <button type="button" className="video-card-link" onClick={() => navigate(`/videos/${video.videoID}`)}>
        <span className="poster-frame">
          <img src={video.posterURL} alt="" loading="lazy" />
          <span className="duration-badge">{formatDuration(video.durationMs)}</span>
        </span>
        <span className="video-card-body">
          <strong>{video.title}</strong>
          <span>{video.description || " "}</span>
          <small>{formatDate(video.updatedAt, locale)} · R{video.currentMediaRevision}</small>
        </span>
      </button>
    </article>
  );
}

function SearchResults({ results, t }: { results: SearchResult[]; t: (key: string) => string }) {
  if (results.length === 0) return <EmptyState title={t("noVideos")} />;
  return (
    <div className="result-list" aria-live="polite">
      {results.map((result, index) => (
        <a className="result-row" key={`${result.videoID}-${result.startMs}-${index}`} href={result.deepLink}>
          <span className="result-type">{t(result.matchType === "metadata" ? "resultMetadata" : result.matchType === "transcript" ? "resultTranscript" : "resultChapter")}</span>
          <span><strong>{result.title}</strong><small>{result.excerpt}</small></span>
          <time>{formatDuration(result.startMs)}</time>
        </a>
      ))}
    </div>
  );
}

export function EmptyState({ title, action, onAction }: { title: string; action?: string; onAction?: () => void }) {
  return (
    <section className="empty-state">
      <div className="empty-symbol">□</div>
      <h2>{title}</h2>
      {action && onAction && <button type="button" onClick={onAction}>{action}</button>}
    </section>
  );
}
