import { createReadStream } from "node:fs";
import { readFile, stat } from "node:fs/promises";
import { extname, relative, resolve } from "node:path";
import type { FastifyReply, FastifyRequest } from "fastify";
import { z } from "zod";
import type { LocalMediaStorage } from "../storage.js";
import { HubFeatureError, notFound } from "./errors.js";
import type {
  ChapterMarker,
  HubFeatureStore,
  TranscriptSegment,
  VideoDetail,
  VideoRecord
} from "./types.js";

const publishedManifestSchema = z.strictObject({
  files: z.strictObject({
    video: z.string().min(1),
    transcript: z.string().min(1),
    chapters: z.string().min(1),
    captions: z.record(z.string(), z.string().min(1)),
    chaptersVTT: z.string().min(1).optional(),
    poster: z.string().min(1).optional(),
    thumbnails: z.array(z.string())
  })
}).passthrough();

export interface MediaDescriptor {
  videoURL: string;
  posterURL: string | null;
  chaptersVTTURL: string | null;
  captions: Array<{ language: string; url: string }>;
}

interface PublishedMediaAssetBase {
  contentType: string;
  etag: string;
  size: number;
}

export type PublishedMediaAsset = PublishedMediaAssetBase & (
  | { source: "file"; path: string }
  | { source: "memory"; data: Buffer }
);

type AssetSelector =
  | { kind: "video" }
  | { kind: "poster" }
  | { kind: "chapters" }
  | { kind: "caption"; language: string };

export class MediaService {
  constructor(
    private readonly store: Pick<HubFeatureStore, "getVideoRecord" | "getVideo">,
    private readonly storage: LocalMediaStorage
  ) {}

  async describe(videoID: string, baseURL: string): Promise<MediaDescriptor> {
    const video = await this.requireVideo(videoID, false);
    return this.describeAuthorized(video, baseURL);
  }

  async describeAuthorized(video: VideoRecord, baseURL: string): Promise<MediaDescriptor> {
    const { manifest } = await this.readPublished(video);
    const captionLanguages = [
      video.language,
      ...Object.keys(manifest.files.captions)
        .sort()
        .filter((language) => language !== video.language)
    ].slice(0, 32);
    return {
      videoURL: `${baseURL}/media?mediaRevision=${video.currentMediaRevision}`,
      posterURL: manifest.files.poster
        ? `${baseURL}/poster?mediaRevision=${video.currentMediaRevision}`
        : null,
      chaptersVTTURL: `${baseURL}/chapters.vtt?contentRevision=${video.contentRevision}`,
      captions: captionLanguages.map((language) => ({
        language,
        url: `${baseURL}/captions/${encodeURIComponent(language)}?contentRevision=${video.contentRevision}`
      }))
    };
  }

  async open(videoID: string, selector: AssetSelector, includeDeleted = false): Promise<PublishedMediaAsset> {
    const video = await this.requireVideo(videoID, includeDeleted);
    return this.openAuthorized(video, selector);
  }

  async openAuthorized(video: VideoRecord, selector: AssetSelector): Promise<PublishedMediaAsset> {
    if (selector.kind === "chapters") {
      const current = await this.requireVideoDetail(video.videoID);
      return timedTextAsset(
        current,
        "chapters",
        renderChaptersVTT(current.chapters)
      );
    }
    if (selector.kind === "caption") {
      const current = await this.requireVideoDetail(video.videoID);
      if (selector.language === current.language) {
        return timedTextAsset(
          current,
          "caption",
          renderTranscriptVTT(current.transcript)
        );
      }
      video = current;
    }
    const { manifest, revisionRoot } = await this.readPublished(video);
    const reference = selector.kind === "video"
      ? manifest.files.video
      : selector.kind === "poster"
        ? manifest.files.poster
        : manifest.files.captions[selector.language];
    if (!reference) throw notFound("media_asset_not_found");
    const path = safeRevisionPath(revisionRoot, reference);
    const file = await stat(path).catch(() => null);
    if (!file?.isFile()) throw notFound("media_asset_not_found");
    return {
      source: "file",
      path,
      contentType: mediaType(selector.kind, reference),
      etag: `"media:${video.currentRevisionID}:${selector.kind}:${file.size}"`,
      size: file.size
    };
  }

  private async requireVideo(videoID: string, includeDeleted: boolean): Promise<VideoRecord> {
    const video = await this.store.getVideoRecord(videoID, includeDeleted);
    if (!video) throw notFound("video_not_found");
    return video;
  }

  private async requireVideoDetail(videoID: string): Promise<VideoDetail> {
    const video = await this.store.getVideo(videoID, false);
    if (!video) throw notFound("video_not_found");
    return video;
  }

  private async readPublished(video: VideoRecord): Promise<{
    video: VideoRecord;
    manifest: z.infer<typeof publishedManifestSchema>;
    revisionRoot: string;
  }> {
    const revisionRoot = this.storage.resolveObjectPath(video.storageKey);
    const manifestPath = safeRevisionPath(revisionRoot, "manifest.json");
    let manifest: z.infer<typeof publishedManifestSchema>;
    try {
      const file = await stat(manifestPath);
      if (!file.isFile() || file.size > 1024 * 1024) throw new Error("manifest size");
      manifest = publishedManifestSchema.parse(JSON.parse(await readFile(manifestPath, "utf8")));
    } catch {
      throw new HubFeatureError(503, "media_manifest_unavailable");
    }
    return { video, manifest, revisionRoot };
  }
}

export function sendMediaAsset(
  request: FastifyRequest,
  reply: FastifyReply,
  asset: PublishedMediaAsset,
  disposition: "inline" | { attachmentFileName: string } = "inline"
): FastifyReply {
  const contentDisposition = disposition === "inline"
    ? "inline"
    : `attachment; filename="${disposition.attachmentFileName}"`;
  reply
    .header("Accept-Ranges", "bytes")
    .header("Content-Type", asset.contentType)
    .header("Content-Disposition", contentDisposition)
    .header("ETag", asset.etag);
  if (request.headers["if-none-match"] === asset.etag && !request.headers.range) {
    return reply.code(304).send();
  }
  const requestedRange = request.headers["if-range"] && request.headers["if-range"] !== asset.etag
    ? undefined
    : request.headers.range;
  if (!requestedRange) {
    return reply
      .header("Content-Length", String(asset.size))
      .send(asset.source === "file" ? createReadStream(asset.path) : asset.data);
  }
  const range = parseByteRange(requestedRange, asset.size);
  if (!range) {
    throw new HubFeatureError(416, "media_range_invalid", { "Content-Range": `bytes */${asset.size}` });
  }
  return reply
    .code(206)
    .header("Content-Range", `bytes ${range.start}-${range.end}/${asset.size}`)
    .header("Content-Length", String(range.end - range.start + 1))
    .send(asset.source === "file"
      ? createReadStream(asset.path, range)
      : asset.data.subarray(range.start, range.end + 1));
}

export function renderTranscriptVTT(segments: readonly TranscriptSegment[]): string {
  return renderVTT(segments.map((segment) => ({
    startMs: segment.startMs,
    endMs: segment.endMs,
    text: segment.text
  })));
}

export function renderChaptersVTT(chapters: readonly ChapterMarker[]): string {
  return renderVTT(chapters.map((chapter) => ({
    startMs: chapter.startMs,
    endMs: chapter.endMs,
    text: chapter.title
  })));
}

export function parseByteRange(value: string, size: number): { start: number; end: number } | null {
  if (!Number.isSafeInteger(size) || size <= 0 || value.includes(",")) return null;
  const match = /^bytes=(\d*)-(\d*)$/.exec(value);
  if (!match || (!match[1] && !match[2])) return null;
  if (!match[1]) {
    const suffix = Number(match[2]);
    if (!Number.isSafeInteger(suffix) || suffix <= 0) return null;
    return { start: Math.max(0, size - suffix), end: size - 1 };
  }
  const start = Number(match[1]);
  const requestedEnd = match[2] ? Number(match[2]) : size - 1;
  if (!Number.isSafeInteger(start) || !Number.isSafeInteger(requestedEnd) || start < 0 || start >= size || requestedEnd < start) {
    return null;
  }
  return { start, end: Math.min(requestedEnd, size - 1) };
}

function safeRevisionPath(root: string, reference: string): string {
  const target = resolve(root, reference);
  const child = relative(root, target);
  if (!child || child.startsWith("..") || child.startsWith("/") || child.includes("\0")) {
    throw new HubFeatureError(503, "media_manifest_unavailable");
  }
  return target;
}

function mediaType(kind: AssetSelector["kind"], reference: string): string {
  if (kind === "video") return "video/mp4";
  if (kind === "caption" || kind === "chapters") return "text/vtt; charset=utf-8";
  return extname(reference).toLowerCase() === ".png" ? "image/png" : "image/jpeg";
}

function timedTextAsset(
  video: VideoDetail,
  kind: "caption" | "chapters",
  payload: string
): PublishedMediaAsset {
  const data = Buffer.from(payload, "utf8");
  return {
    source: "memory",
    data,
    contentType: "text/vtt; charset=utf-8",
    etag: `"timed-text:${video.videoID}:${video.contentRevision}:${kind}"`,
    size: data.length
  };
}

function renderVTT(cues: readonly { startMs: number; endMs: number; text: string }[]): string {
  if (cues.length === 0) return "WEBVTT\n\n";
  const body = cues.map((cue) => [
    `${formatVTTTimestamp(cue.startMs)} --> ${formatVTTTimestamp(cue.endMs)}`,
    escapeVTTCueText(cue.text)
  ].join("\n")).join("\n\n");
  return `WEBVTT\n\n${body}\n`;
}

function formatVTTTimestamp(milliseconds: number): string {
  const total = Math.max(0, Math.floor(milliseconds));
  const hours = Math.floor(total / 3_600_000);
  const minutes = Math.floor(total % 3_600_000 / 60_000);
  const seconds = Math.floor(total % 60_000 / 1_000);
  const remainder = total % 1_000;
  return `${String(hours).padStart(2, "0")}:${String(minutes).padStart(2, "0")}:${String(seconds).padStart(2, "0")}.${String(remainder).padStart(3, "0")}`;
}

function escapeVTTCueText(value: string): string {
  return value
    .replaceAll("\0", "\uFFFD")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll("\r\n", "\n")
    .replaceAll("\r", "\n");
}
