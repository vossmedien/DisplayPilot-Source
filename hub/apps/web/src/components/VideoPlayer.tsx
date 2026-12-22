import { useEffect, useRef, useState } from "react";
import type { ChapterMarker, MediaDescriptor, TranscriptSegment } from "../lib/api";
import { formatDuration } from "../lib/api";

export function VideoPlayer({
  assets,
  transcript,
  chapters,
  initialSeconds = 0,
  language,
  title,
  chaptersLabel,
  transcriptLabel,
  captionsLabel,
  previousLabel,
  nextLabel,
  playbackInterruptedLabel,
  resumePlaybackLabel,
  deepLinkBase,
  copyLinkLabel,
  copiedLabel,
  compact = false
}: {
  assets: MediaDescriptor;
  transcript: TranscriptSegment[];
  chapters: ChapterMarker[];
  initialSeconds?: number;
  language: string;
  title: string;
  chaptersLabel: string;
  transcriptLabel: string;
  captionsLabel: string;
  previousLabel: string;
  nextLabel: string;
  playbackInterruptedLabel: string;
  resumePlaybackLabel: string;
  deepLinkBase: string;
  copyLinkLabel: string;
  copiedLabel: string;
  compact?: boolean;
}) {
  const video = useRef<HTMLVideoElement>(null);
  const pendingResumeSeconds = useRef<number | null>(null);
  const safeInitialSeconds = Number.isFinite(initialSeconds) ? Math.max(0, initialSeconds) : 0;
  const initialMilliseconds = safeInitialSeconds * 1_000;
  const [currentMs, setCurrentMs] = useState(initialMilliseconds);
  const [chapterOffset, setChapterOffset] = useState(() =>
    pageOffsetForTime(chapters, initialMilliseconds, maximumRenderedChapters)
  );
  const [transcriptOffset, setTranscriptOffset] = useState(() =>
    pageOffsetForTime(transcript, initialMilliseconds, maximumRenderedTranscriptSegments)
  );
  const [followChapters, setFollowChapters] = useState(true);
  const [followTranscript, setFollowTranscript] = useState(true);
  const [copyNotice, setCopyNotice] = useState("");
  const [playbackInterrupted, setPlaybackInterrupted] = useState(false);
  const defaultLanguage = selectDefaultCaptionLanguage(assets.captions, language);
  const [captionLanguage, setCaptionLanguage] = useState<string | null>(defaultLanguage);
  const selectedCaption = assets.captions.find((caption) => caption.language === captionLanguage) ?? null;
  const visibleChapters = boundedTimelinePage(chapters, chapterOffset, maximumRenderedChapters);
  const visibleTranscript = boundedTimelinePage(
    transcript,
    transcriptOffset,
    maximumRenderedTranscriptSegments
  );

  useEffect(() => {
    const element = video.current;
    if (!element) return;
    const seek = () => {
      element.currentTime = safeInitialSeconds;
      setCurrentMs(initialMilliseconds);
      setFollowChapters(true);
      setFollowTranscript(true);
    };
    element.addEventListener("loadedmetadata", seek, { once: true });
    if (element.readyState >= 1) seek();
    return () => element.removeEventListener("loadedmetadata", seek);
  }, [assets.videoURL, initialMilliseconds, safeInitialSeconds]);

  useEffect(() => {
    setChapterOffset(pageOffsetForTime(chapters, initialMilliseconds, maximumRenderedChapters));
  }, [assets.videoURL, chapters, initialMilliseconds]);

  useEffect(() => {
    setTranscriptOffset(pageOffsetForTime(
      transcript,
      initialMilliseconds,
      maximumRenderedTranscriptSegments
    ));
  }, [assets.videoURL, initialMilliseconds, transcript]);

  useEffect(() => {
    setCaptionLanguage(selectDefaultCaptionLanguage(assets.captions, language));
  }, [assets.captions, language]);

  useEffect(() => { setCopyNotice(""); }, [assets.videoURL, deepLinkBase]);
  useEffect(() => { setPlaybackInterrupted(false); }, [assets.videoURL]);

  useEffect(() => {
    if (followChapters) {
      setChapterOffset(pageOffsetForTime(chapters, currentMs, maximumRenderedChapters));
    }
    if (followTranscript) {
      setTranscriptOffset(pageOffsetForTime(
        transcript,
        currentMs,
        maximumRenderedTranscriptSegments
      ));
    }
  }, [chapters, currentMs, followChapters, followTranscript, transcript]);

  const jump = (milliseconds: number) => {
    if (!video.current) return;
    video.current.currentTime = milliseconds / 1_000;
    setCurrentMs(milliseconds);
    setFollowChapters(true);
    setFollowTranscript(true);
    void video.current.play().catch(() => undefined);
    video.current.focus();
  };

  const copyCurrentDeepLink = async () => {
    const deepLink = buildTimestampDeepLink(deepLinkBase, currentMs, window.location.origin);
    try {
      await navigator.clipboard.writeText(deepLink);
      setCopyNotice(copiedLabel);
    } catch {
      setCopyNotice(deepLink);
    }
  };

  const resumePlayback = () => {
    const element = video.current;
    if (!element) return;
    pendingResumeSeconds.current = Math.max(0, currentMs / 1_000);
    setPlaybackInterrupted(false);
    element.load();
  };

  const resumeAfterReload = (element: HTMLVideoElement) => {
    const resumeSeconds = pendingResumeSeconds.current;
    if (resumeSeconds === null) return;
    pendingResumeSeconds.current = null;
    element.currentTime = resumeSeconds;
    setCurrentMs(resumeSeconds * 1_000);
    void element.play().catch(() => undefined);
    element.focus();
  };

  return (
    <div className={compact ? "player-layout compact" : "player-layout"}>
      <div className="player-column">
        {assets.captions.length > 1 && (
          <label className="caption-selector">
            {captionsLabel}
            <select value={captionLanguage ?? ""} onChange={(event) => setCaptionLanguage(event.target.value || null)}>
              {assets.captions.slice(0, maximumCaptionChoices).map((caption) => (
                <option key={caption.language} value={caption.language}>{caption.language.toUpperCase()}</option>
              ))}
            </select>
          </label>
        )}
        <video
          ref={video}
          className="video-player"
          src={assets.videoURL}
          controls
          playsInline
          preload="metadata"
          poster={assets.posterURL ?? undefined}
          aria-label={title}
          onLoadedMetadata={(event) => resumeAfterReload(event.currentTarget)}
          onTimeUpdate={(event) => setCurrentMs(event.currentTarget.currentTime * 1_000)}
          onError={() => setPlaybackInterrupted(true)}
          onPlaying={() => setPlaybackInterrupted(false)}
        >
          {selectedCaption && (
            <track
              key={selectedCaption.url}
              kind="subtitles"
              src={selectedCaption.url}
              srcLang={selectedCaption.language}
              label={selectedCaption.language.toUpperCase()}
              default
            />
          )}
          {assets.chaptersVTTURL && <track key={assets.chaptersVTTURL} kind="chapters" src={assets.chaptersVTTURL} label={chaptersLabel} />}
        </video>
        {playbackInterrupted && (
          <div className="callout warning player-recovery" role="alert">
            <span>{playbackInterruptedLabel}</span>
            <button type="button" className="secondary small" onClick={resumePlayback}>
              {resumePlaybackLabel}
            </button>
          </div>
        )}
        <div className="player-link-bar">
          {copyNotice && <output aria-live="polite">{copyNotice}</output>}
          <button type="button" className="secondary small" onClick={() => void copyCurrentDeepLink()}>{copyLinkLabel}</button>
        </div>
        {chapters.length > 0 && (
          <section className="chapter-area" aria-label={chaptersLabel}>
            <TimelinePagination
              label={chaptersLabel}
              previousLabel={previousLabel}
              nextLabel={nextLabel}
              offset={chapterOffset}
              pageSize={maximumRenderedChapters}
              total={chapters.length}
              onChange={(offset) => { setFollowChapters(false); setChapterOffset(offset); }}
            />
            <div className="chapter-strip">
              {visibleChapters.map((chapter) => (
                <button
                  type="button"
                  className={currentMs >= chapter.startMs && currentMs < chapter.endMs ? "chapter-button active" : "chapter-button"}
                  key={chapter.id}
                  onClick={() => jump(chapter.startMs)}
                >
                  <span>{formatDuration(chapter.startMs)}</span>
                  {chapter.title}
                </button>
              ))}
            </div>
          </section>
        )}
      </div>
      {!compact && (
        <aside className="transcript-panel" aria-label={transcriptLabel}>
          <TimelinePagination
            label={transcriptLabel}
            previousLabel={previousLabel}
            nextLabel={nextLabel}
            offset={transcriptOffset}
            pageSize={maximumRenderedTranscriptSegments}
            total={transcript.length}
            onChange={(offset) => { setFollowTranscript(false); setTranscriptOffset(offset); }}
          />
          <div className="transcript-scroll">
            {visibleTranscript.map((segment) => (
              <button
                type="button"
                className={currentMs >= segment.startMs && currentMs < segment.endMs ? "transcript-line active" : "transcript-line"}
                key={segment.id}
                onClick={() => jump(segment.startMs)}
              >
                <time>{formatDuration(segment.startMs)}</time>
                <span>{segment.text}</span>
              </button>
            ))}
            {transcript.length === 0 && <p className="empty-copy">—</p>}
          </div>
        </aside>
      )}
    </div>
  );
}

const maximumRenderedChapters = 100;
const maximumRenderedTranscriptSegments = 250;
const maximumCaptionChoices = 32;

interface TimelineItem {
  startMs: number;
}

function TimelinePagination({
  label,
  previousLabel,
  nextLabel,
  offset,
  pageSize,
  total,
  onChange
}: {
  label: string;
  previousLabel: string;
  nextLabel: string;
  offset: number;
  pageSize: number;
  total: number;
  onChange: (offset: number) => void;
}) {
  if (total <= pageSize) return null;
  const end = Math.min(total, offset + pageSize);
  return <nav className="timeline-pagination" aria-label={label}>
    <button
      type="button"
      className="secondary small"
      disabled={offset === 0}
      aria-label={`${previousLabel}: ${label}`}
      onClick={() => onChange(Math.max(0, offset - pageSize))}
    >←</button>
    <span>{offset + 1}–{end} / {total}</span>
    <button
      type="button"
      className="secondary small"
      disabled={end >= total}
      aria-label={`${nextLabel}: ${label}`}
      onClick={() => onChange(Math.min(Math.max(0, total - 1), offset + pageSize))}
    >→</button>
  </nav>;
}

export function boundedTimelinePage<T>(items: readonly T[], requestedOffset: number, pageSize: number): T[] {
  const safeSize = Math.max(1, Math.floor(pageSize));
  const maximumOffset = Math.max(0, items.length - 1);
  const offset = Math.min(maximumOffset, Math.max(0, Math.floor(requestedOffset)));
  return items.slice(offset, offset + safeSize);
}

export function pageOffsetForTime(
  items: readonly TimelineItem[],
  milliseconds: number,
  pageSize: number
): number {
  if (items.length === 0) return 0;
  let low = 0;
  let high = items.length - 1;
  let result = 0;
  while (low <= high) {
    const middle = Math.floor((low + high) / 2);
    if (items[middle]!.startMs <= milliseconds) {
      result = middle;
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  const safeSize = Math.max(1, Math.floor(pageSize));
  return Math.floor(result / safeSize) * safeSize;
}

export function selectDefaultCaptionLanguage(
  captions: MediaDescriptor["captions"],
  preferredLanguage: string
): string | null {
  return captions.find((caption) => caption.language === preferredLanguage)?.language
    ?? captions[0]?.language
    ?? null;
}

export function buildTimestampDeepLink(base: string, milliseconds: number, origin: string): string {
  const safeMilliseconds = Number.isFinite(milliseconds)
    ? Math.max(0, Math.floor(milliseconds))
    : 0;
  return new URL(`${base}${safeMilliseconds / 1_000}`, origin).toString();
}
