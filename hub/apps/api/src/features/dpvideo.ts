import { createHash } from "node:crypto";
import { createReadStream, createWriteStream } from "node:fs";
import { mkdir, open, readFile, rm, stat } from "node:fs/promises";
import { dirname, join } from "node:path";
import { Transform } from "node:stream";
import { pipeline } from "node:stream/promises";
import yauzl, { type Entry, type ZipFile } from "yauzl";
import { z } from "zod";
import { HubFeatureError } from "./errors.js";
import type {
  ChapterMarker,
  DpvideoManifest,
  TranscriptSegment,
  ValidatedDpvideoPackage
} from "./types.js";

const transcriptSegmentSchema = z.strictObject({
  id: z.string().uuid(),
  startMs: z.number().int().nonnegative(),
  endMs: z.number().int().positive(),
  text: z.string().trim().min(1).max(20_000),
  speaker: z.string().trim().min(1).max(200).optional(),
  confidence: z.number().min(0).max(1).optional()
});

const chapterSchema = z.strictObject({
  id: z.string().uuid(),
  startMs: z.number().int().nonnegative(),
  endMs: z.number().int().positive(),
  title: z.string().trim().min(1).max(300),
  summary: z.string().max(10_000).default(""),
  keywords: z.array(z.string().trim().min(1).max(100)).max(100).optional()
});

const manifestSchema = z.strictObject({
  schemaVersion: z.literal(1),
  videoID: z.string().uuid(),
  revision: z.number().int().positive(),
  title: z.string().trim().min(1).max(300),
  description: z.string().max(10_000),
  language: z.string().trim().min(2).max(35),
  durationMs: z.number().int().positive(),
  exportedAt: z.iso.datetime({ offset: true }),
  appVersion: z.string().trim().min(1).max(64),
  appBuild: z.string().trim().min(1).max(64),
  sourceCommit: z.string().trim().min(1).max(64),
  files: z.strictObject({
    video: z.string().min(1).max(255),
    transcript: z.string().min(1).max(255),
    chapters: z.string().min(1).max(255),
    captions: z.record(z.string().min(2).max(35), z.string().min(1).max(255)),
    chaptersVTT: z.string().min(1).max(255).optional(),
    poster: z.string().min(1).max(255).optional(),
    thumbnails: z.array(z.string().min(1).max(255)).max(5_000)
  })
});

const transcriptDocumentSchema = z.strictObject({
  schemaVersion: z.literal(1),
  segments: z.array(transcriptSegmentSchema).max(200_000)
});

const chapterDocumentSchema = z.strictObject({
  schemaVersion: z.literal(1),
  chapters: z.array(chapterSchema).max(10_000)
});

const checksumDocumentSchema = z.strictObject({
  algorithm: z.literal("sha256"),
  files: z.record(z.string().min(1).max(1024), z.string().regex(/^[a-f0-9]{64}$/))
});

export interface DpvideoValidationLimits {
  maximumEntries: number;
  maximumEntryBytes: number;
  maximumUncompressedBytes: number;
  maximumCompressionRatio: number;
  maximumMetadataBytes: number;
  maximumImageBytes?: number;
  maximumImagePixels?: number;
  maximumImageDimension?: number;
  maximumCaptionTracks?: number;
  maximumTranscriptSegments?: number;
  maximumChapterMarkers?: number;
}

export interface DpvideoCapacityReservation {
  /** Reserve the expanded bytes before the first archive entry is written. */
  reserve(bytes: number): Promise<() => void>;
}

export class DpvideoInspector {
  constructor(private readonly limits: DpvideoValidationLimits) {}

  async inspect(
    uploadPath: string,
    stagedDirectory: string,
    capacity?: DpvideoCapacityReservation
  ): Promise<ValidatedDpvideoPackage> {
    await rm(stagedDirectory, { recursive: true, force: true });
    await mkdir(stagedDirectory, { recursive: true, mode: 0o750 });
    try {
      const packageChecksum = await sha256File(uploadPath);
      const extracted = await this.extract(uploadPath, stagedDirectory, capacity);
      const manifest = manifestSchema.parse(await readJSON(
        join(stagedDirectory, "manifest.json"),
        this.limits.maximumMetadataBytes
      )) as DpvideoManifest;
      validateManifestReferences(manifest);
      if (Object.keys(manifest.files.captions).length > (this.limits.maximumCaptionTracks ?? 32)) {
        throw invalidPackage("dpvideo_caption_track_limit_exceeded");
      }

      const allowedFiles = referencedFiles(manifest);
      const actualFiles = new Set(extracted.keys());
      if (actualFiles.size !== allowedFiles.size || [...actualFiles].some((name) => !allowedFiles.has(name))) {
        throw invalidPackage("dpvideo_unreferenced_entry");
      }
      for (const required of allowedFiles) {
        if (!actualFiles.has(required)) throw invalidPackage("dpvideo_manifest_reference_missing");
      }

      const checksums = checksumDocumentSchema.parse(await readJSON(
        join(stagedDirectory, "checksums.json"),
        this.limits.maximumMetadataBytes
      ));
      const checksumTargets = new Set([...allowedFiles].filter((name) => name !== "checksums.json"));
      if (Object.keys(checksums.files).length !== checksumTargets.size) {
        throw invalidPackage("dpvideo_checksum_coverage_invalid");
      }
      for (const name of checksumTargets) {
        if (checksums.files[name] !== extracted.get(name)) {
          throw invalidPackage("dpvideo_checksum_mismatch");
        }
      }
      if (Object.keys(checksums.files).some((name) => !checksumTargets.has(name))) {
        throw invalidPackage("dpvideo_checksum_coverage_invalid");
      }

      await validateMagic(join(stagedDirectory, manifest.files.video), "video");
      const maximumImageBytes = this.limits.maximumImageBytes
        ?? Math.min(this.limits.maximumEntryBytes, 32 * 1024 * 1024);
      const maximumImagePixels = this.limits.maximumImagePixels ?? 40_000_000;
      const maximumImageDimension = this.limits.maximumImageDimension ?? 16_384;
      if (manifest.files.poster) {
        await validateImage(
          join(stagedDirectory, manifest.files.poster),
          maximumImageBytes,
          maximumImagePixels,
          maximumImageDimension
        );
      }
      for (const thumbnail of manifest.files.thumbnails) {
        await validateImage(
          join(stagedDirectory, thumbnail),
          maximumImageBytes,
          maximumImagePixels,
          maximumImageDimension
        );
      }
      for (const caption of Object.values(manifest.files.captions)) {
        await validateTextTrack(join(stagedDirectory, caption), this.limits.maximumMetadataBytes);
      }
      if (manifest.files.chaptersVTT) {
        await validateTextTrack(
          join(stagedDirectory, manifest.files.chaptersVTT),
          this.limits.maximumMetadataBytes
        );
      }

      const transcriptDocument = transcriptDocumentSchema.parse(await readJSON(
        join(stagedDirectory, manifest.files.transcript),
        this.limits.maximumMetadataBytes
      ));
      const chapterDocument = chapterDocumentSchema.parse(await readJSON(
        join(stagedDirectory, manifest.files.chapters),
        this.limits.maximumMetadataBytes
      ));
      if (transcriptDocument.segments.length > (this.limits.maximumTranscriptSegments ?? 50_000)) {
        throw invalidPackage("dpvideo_transcript_segment_limit_exceeded");
      }
      if (chapterDocument.chapters.length > (this.limits.maximumChapterMarkers ?? 2_000)) {
        throw invalidPackage("dpvideo_chapter_marker_limit_exceeded");
      }
      validateTimeline(transcriptDocument.segments, chapterDocument.chapters, manifest.durationMs);

      return {
        manifest,
        transcript: transcriptDocument.segments,
        chapters: chapterDocument.chapters,
        packageChecksum,
        stagedDirectory
      };
    } catch (error) {
      await rm(stagedDirectory, { recursive: true, force: true });
      if (error instanceof HubFeatureError) throw error;
      throw invalidPackage("dpvideo_invalid");
    }
  }

  private async extract(
    uploadPath: string,
    stagedDirectory: string,
    capacity?: DpvideoCapacityReservation
  ): Promise<Map<string, string>> {
    const zip = await openZip(uploadPath);
    const entries: Array<{ entry: Entry; name: string }> = [];
    const names = new Set<string>();
    let entryCount = 0;
    let declaredTotal = 0;

    try {
      await iterateEntries(zip, async (entry) => {
        entryCount += 1;
        if (entryCount > this.limits.maximumEntries) throw invalidPackage("dpvideo_entry_limit_exceeded");
        const name = validateZipPath(entry.fileName);
        if ((entry.generalPurposeBitFlag & 0x1) !== 0) throw invalidPackage("dpvideo_encrypted_entry");
        const unixMode = (entry.externalFileAttributes >>> 16) & 0xffff;
        const fileType = unixMode & 0o170000;
        const directory = name.endsWith("/");
        if (fileType === 0o120000 || (fileType !== 0 && fileType !== 0o100000 && fileType !== 0o040000)) {
          throw invalidPackage("dpvideo_special_entry");
        }
        if (directory) return;
        if (names.has(name)) throw invalidPackage("dpvideo_duplicate_entry");
        names.add(name);
        if (!Number.isSafeInteger(entry.uncompressedSize) || entry.uncompressedSize < 0 ||
            entry.uncompressedSize > this.limits.maximumEntryBytes) {
          throw invalidPackage("dpvideo_entry_size_exceeded");
        }
        declaredTotal += entry.uncompressedSize;
        if (!Number.isSafeInteger(declaredTotal) || declaredTotal > this.limits.maximumUncompressedBytes) {
          throw invalidPackage("dpvideo_uncompressed_size_exceeded");
        }
        if (
          entry.uncompressedSize > 0 &&
          entry.uncompressedSize / Math.max(1, entry.compressedSize) > this.limits.maximumCompressionRatio
        ) {
          throw invalidPackage("dpvideo_compression_ratio_exceeded");
        }

        entries.push({ entry, name });
      });

      // Reserve declared contents plus bounded filesystem block/directory
      // overhead after the complete structural preflight and before writing
      // the first extracted byte. The actual-byte counter below prevents a
      // forged entry header from exceeding this reservation.
      const filesystemOverhead = entries.reduce(
        (total, candidate) => total + (candidate.name.split("/").length + 2) * 4_096,
        0
      );
      const reservationBytes = declaredTotal + filesystemOverhead;
      if (!Number.isSafeInteger(reservationBytes)) {
        throw invalidPackage("dpvideo_uncompressed_size_exceeded");
      }
      const releaseCapacity = capacity ? await capacity.reserve(reservationBytes) : () => {};
      const checksums = new Map<string, string>();
      let actualTotal = 0;
      try {
        for (const candidate of entries) {
          const { entry, name } = candidate;

          const target = join(stagedDirectory, name);
          await mkdir(dirname(target), { recursive: true, mode: 0o750 });
          const hash = createHash("sha256");
          let entryBytes = 0;
          const counter = new Transform({
            transform: (chunk: Buffer, _encoding, callback) => {
              entryBytes += chunk.length;
              actualTotal += chunk.length;
              if (
                entryBytes > entry.uncompressedSize ||
                entryBytes > this.limits.maximumEntryBytes ||
                actualTotal > this.limits.maximumUncompressedBytes
              ) {
                callback(invalidPackage("dpvideo_uncompressed_size_exceeded"));
                return;
              }
              hash.update(chunk);
              callback(null, chunk);
            }
          });
          const source = await openEntry(zip, entry);
          await pipeline(source, counter, createWriteStream(target, { flags: "wx", mode: 0o600 }));
          if (entryBytes !== entry.uncompressedSize) throw invalidPackage("dpvideo_entry_size_mismatch");
          checksums.set(name, hash.digest("hex"));
        }
        return checksums;
      } finally {
        releaseCapacity();
      }
    } finally {
      zip.close();
    }
  }
}

function validateManifestReferences(manifest: DpvideoManifest): void {
  if (manifest.files.video !== "video.mp4") throw invalidPackage("dpvideo_video_reference_invalid");
  if (manifest.files.transcript !== "transcript.json") throw invalidPackage("dpvideo_transcript_reference_invalid");
  if (manifest.files.chapters !== "chapters.json") throw invalidPackage("dpvideo_chapters_reference_invalid");
  if (manifest.files.chaptersVTT && manifest.files.chaptersVTT !== "chapters.vtt") {
    throw invalidPackage("dpvideo_chapters_vtt_reference_invalid");
  }
  if (!manifest.files.chaptersVTT || !manifest.files.poster ||
      Object.keys(manifest.files.captions).length === 0 || manifest.files.thumbnails.length === 0) {
    throw invalidPackage("dpvideo_required_reference_missing");
  }
  if (manifest.files.poster && !/^poster\.(?:jpe?g|png)$/i.test(manifest.files.poster)) {
    throw invalidPackage("dpvideo_poster_reference_invalid");
  }
  for (const [language, caption] of Object.entries(manifest.files.captions)) {
    if (caption !== `captions.${language}.vtt`) throw invalidPackage("dpvideo_caption_reference_invalid");
  }
  for (const thumbnail of manifest.files.thumbnails) {
    if (!/^thumbnails\/[A-Za-z0-9._-]+\.(?:jpe?g|png)$/i.test(thumbnail)) {
      throw invalidPackage("dpvideo_thumbnail_reference_invalid");
    }
  }
  for (const reference of referencedFiles(manifest)) validateZipPath(reference);
}

function referencedFiles(manifest: DpvideoManifest): Set<string> {
  return new Set([
    "manifest.json",
    "checksums.json",
    manifest.files.video,
    manifest.files.transcript,
    manifest.files.chapters,
    ...Object.values(manifest.files.captions),
    ...(manifest.files.chaptersVTT ? [manifest.files.chaptersVTT] : []),
    ...(manifest.files.poster ? [manifest.files.poster] : []),
    ...manifest.files.thumbnails
  ]);
}

function validateTimeline(
  transcript: readonly TranscriptSegment[],
  chapters: readonly ChapterMarker[],
  durationMs: number
): void {
  let transcriptStart = -1;
  for (const segment of transcript) {
    if (segment.startMs < transcriptStart || segment.endMs > durationMs || segment.endMs <= segment.startMs) {
      throw invalidPackage("dpvideo_transcript_timeline_invalid");
    }
    transcriptStart = segment.startMs;
  }
  let chapterEnd = 0;
  for (const chapter of chapters) {
    if (chapter.startMs < chapterEnd || chapter.endMs > durationMs || chapter.endMs <= chapter.startMs) {
      throw invalidPackage("dpvideo_chapter_timeline_invalid");
    }
    chapterEnd = chapter.endMs;
  }
}

function validateZipPath(name: string): string {
  if (
    !name ||
    name.length > 1024 ||
    name.includes("\0") ||
    name.includes("\\") ||
    name.startsWith("/") ||
    /^[A-Za-z]:/.test(name)
  ) {
    throw invalidPackage("dpvideo_zip_path_invalid");
  }
  const segments = name.split("/");
  if (segments.some((segment, index) => !segment && index !== segments.length - 1 || segment === "." || segment === "..")) {
    throw invalidPackage("dpvideo_zip_path_invalid");
  }
  return name;
}

async function validateMagic(path: string, kind: "video"): Promise<void> {
  const handle = await open(path, "r");
  try {
    const buffer = Buffer.alloc(16);
    const { bytesRead } = await handle.read(buffer, 0, buffer.length, 0);
    const prefix = buffer.subarray(0, bytesRead);
    const valid = prefix.length >= 12 && prefix.subarray(4, 8).toString("ascii") === "ftyp";
    if (!valid) throw invalidPackage(`dpvideo_${kind}_mime_invalid`);
  } finally {
    await handle.close();
  }
}

async function validateTextTrack(path: string, maximumBytes: number): Promise<void> {
  const metadata = await stat(path);
  if (metadata.size > maximumBytes) throw invalidPackage("dpvideo_text_track_size_exceeded");
  const handle = await open(path, "r");
  try {
    const buffer = Buffer.alloc(Math.min(16, metadata.size));
    const { bytesRead } = await handle.read(buffer, 0, buffer.length, 0);
    if (!buffer.subarray(0, bytesRead).toString("utf8").startsWith("WEBVTT")) {
      throw invalidPackage("dpvideo_vtt_mime_invalid");
    }
  } finally {
    await handle.close();
  }
}

async function validateImage(
  path: string,
  maximumBytes: number,
  maximumPixels: number,
  maximumDimension: number
): Promise<void> {
  const metadata = await stat(path);
  if (metadata.size > maximumBytes) throw invalidPackage("dpvideo_image_size_exceeded");
  const handle = await open(path, "r");
  try {
    const header = Buffer.alloc(Math.min(metadata.size, 1024 * 1024));
    const { bytesRead } = await handle.read(header, 0, header.length, 0);
    const dimensions = imageDimensions(header.subarray(0, bytesRead));
    const expectedType = path.toLowerCase().endsWith(".png") ? "png" : "jpeg";
    if (!dimensions || dimensions.type !== expectedType) {
      throw invalidPackage("dpvideo_image_mime_invalid");
    }
    if (
      dimensions.width > maximumDimension ||
      dimensions.height > maximumDimension ||
      BigInt(dimensions.width) * BigInt(dimensions.height) > BigInt(maximumPixels)
    ) {
      throw invalidPackage("dpvideo_image_dimensions_exceeded");
    }
  } finally {
    await handle.close();
  }
}

function imageDimensions(value: Buffer): { type: "jpeg" | "png"; width: number; height: number } | null {
  const pngSignature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  if (
    value.length >= 24 &&
    value.subarray(0, 8).equals(pngSignature) &&
    value.subarray(12, 16).toString("ascii") === "IHDR"
  ) {
    const width = value.readUInt32BE(16);
    const height = value.readUInt32BE(20);
    return width > 0 && height > 0 ? { type: "png", width, height } : null;
  }
  if (value.length < 4 || value[0] !== 0xff || value[1] !== 0xd8) return null;
  let offset = 2;
  while (offset + 3 < value.length) {
    if (value[offset] !== 0xff) return null;
    while (offset < value.length && value[offset] === 0xff) offset += 1;
    const marker = value[offset++];
    if (marker === undefined || marker === 0xd9 || marker === 0xda) break;
    if (marker === 0x01 || marker >= 0xd0 && marker <= 0xd7) continue;
    if (offset + 2 > value.length) break;
    const length = value.readUInt16BE(offset);
    if (length < 2 || offset + length > value.length) break;
    if (isJpegStartOfFrame(marker) && length >= 7) {
      const height = value.readUInt16BE(offset + 3);
      const width = value.readUInt16BE(offset + 5);
      return width > 0 && height > 0 ? { type: "jpeg", width, height } : null;
    }
    offset += length;
  }
  return null;
}

function isJpegStartOfFrame(marker: number): boolean {
  return [0xc0, 0xc1, 0xc2, 0xc3, 0xc5, 0xc6, 0xc7, 0xc9, 0xca, 0xcb, 0xcd, 0xce, 0xcf]
    .includes(marker);
}

async function readJSON(path: string, maximumBytes: number): Promise<unknown> {
  const file = await stat(path);
  if (file.size > maximumBytes) throw invalidPackage("dpvideo_metadata_size_exceeded");
  try {
    return JSON.parse(await readFile(path, "utf8"));
  } catch {
    throw invalidPackage("dpvideo_metadata_invalid");
  }
}

async function sha256File(path: string): Promise<string> {
  const hash = createHash("sha256");
  for await (const chunk of createReadStream(path)) hash.update(chunk as Buffer);
  return hash.digest("hex");
}

function openZip(path: string): Promise<ZipFile> {
  return new Promise((resolve, reject) => {
    yauzl.open(path, {
      lazyEntries: true,
      autoClose: false,
      decodeStrings: true,
      strictFileNames: true,
      validateEntrySizes: true
    }, (error, zip) => {
      if (error || !zip) reject(error ?? new Error("ZIP could not be opened"));
      else resolve(zip);
    });
  });
}

function openEntry(zip: ZipFile, entry: Entry): Promise<NodeJS.ReadableStream> {
  return new Promise((resolve, reject) => {
    zip.openReadStream(entry, (error, stream) => {
      if (error || !stream) reject(error ?? new Error("ZIP entry could not be opened"));
      else resolve(stream);
    });
  });
}

function iterateEntries(zip: ZipFile, visitor: (entry: Entry) => Promise<void>): Promise<void> {
  return new Promise((resolve, reject) => {
    let settled = false;
    const fail = (error: unknown) => {
      if (settled) return;
      settled = true;
      reject(error);
    };
    zip.once("error", fail);
    zip.once("end", () => {
      if (settled) return;
      settled = true;
      resolve();
    });
    zip.on("entry", (entry: Entry) => {
      void visitor(entry).then(() => zip.readEntry(), fail);
    });
    zip.readEntry();
  });
}

function invalidPackage(code: string): HubFeatureError {
  return new HubFeatureError(422, code);
}
