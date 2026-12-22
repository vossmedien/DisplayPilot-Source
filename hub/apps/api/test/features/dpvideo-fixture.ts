import { createHash, randomBytes, randomUUID } from "node:crypto";
import { ZipFile } from "yazl";
import type { DpvideoManifest } from "../../src/features/types.js";

export interface DpvideoFixture {
  buffer: Buffer;
  manifest: DpvideoManifest;
}

export async function createDpvideoFixture(options: {
  videoID?: string;
  revision?: number;
  corruptChecksumFor?: string;
  extraEntry?: { name: string; contents: Buffer };
  thumbnailBytes?: number;
  posterBytes?: number;
  posterDimensions?: { width: number; height: number };
  missingVideoReference?: boolean;
  captionLanguages?: string[];
} = {}): Promise<DpvideoFixture> {
  const transcriptID = randomUUID();
  const chapterID = randomUUID();
  const thumbnail = options.thumbnailBytes
    ? Buffer.concat([jpegPrefix(), Buffer.alloc(options.thumbnailBytes, 0x41)])
    : Buffer.concat([jpegPrefix(), Buffer.from("thumbnail")]);
  const captionLanguages = options.captionLanguages ?? ["de"];
  const files: Record<string, Buffer> = {
    "video.mp4": Buffer.concat([
      Buffer.from([0, 0, 0, 24]),
      Buffer.from("ftypisom", "ascii"),
      Buffer.from("displaypilot-video", "utf8")
    ]),
    "transcript.json": Buffer.from(JSON.stringify({
      schemaVersion: 1,
      segments: [{ id: transcriptID, startMs: 1_000, endMs: 2_000, text: "Willkommen bei DisplayPilot" }]
    })),
    "chapters.json": Buffer.from(JSON.stringify({
      schemaVersion: 1,
      chapters: [{ id: chapterID, startMs: 0, endMs: 5_000, title: "Einführung", summary: "Start" }]
    })),
    "chapters.vtt": Buffer.from("WEBVTT\n\n00:00:00.000 --> 00:00:05.000\nEinführung\n"),
    "poster.jpg": Buffer.concat([
      jpegPrefix(options.posterDimensions?.width, options.posterDimensions?.height),
      options.posterBytes ? randomBytes(options.posterBytes) : Buffer.from("poster")
    ]),
    "thumbnails/0001.jpg": thumbnail
  };
  for (const language of captionLanguages) {
    files[`captions.${language}.vtt`] = Buffer.from(
      `WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nDisplayPilot ${language}\n`
    );
  }
  const manifest: DpvideoManifest = {
    schemaVersion: 1,
    videoID: options.videoID ?? randomUUID(),
    revision: options.revision ?? 1,
    title: "DisplayPilot Einführung",
    description: "Eine lokale Schulungsaufnahme",
    language: "de",
    durationMs: 5_000,
    exportedAt: "2026-08-20T10:00:00.000Z",
    appVersion: "1.0.0",
    appBuild: "500",
    sourceCommit: "a".repeat(40),
    files: {
      video: options.missingVideoReference ? "missing.mp4" : "video.mp4",
      transcript: "transcript.json",
      chapters: "chapters.json",
      captions: Object.fromEntries(captionLanguages.map((language) => [language, `captions.${language}.vtt`])),
      chaptersVTT: "chapters.vtt",
      poster: "poster.jpg",
      thumbnails: ["thumbnails/0001.jpg"]
    }
  };
  files["manifest.json"] = Buffer.from(JSON.stringify(manifest));
  const checksumFiles = Object.fromEntries(
    Object.entries(files).map(([name, value]) => [name, sha256(value)])
  );
  if (options.corruptChecksumFor) checksumFiles[options.corruptChecksumFor] = "0".repeat(64);
  files["checksums.json"] = Buffer.from(JSON.stringify({ algorithm: "sha256", files: checksumFiles }));

  const zip = new ZipFile();
  const archiveTimestamp = new Date("2026-08-20T10:00:00.000Z");
  for (const [name, value] of Object.entries(files)) {
    zip.addBuffer(value, name, { mtime: archiveTimestamp, mode: 0o100600 });
  }
  if (options.extraEntry) {
    zip.addBuffer(options.extraEntry.contents, options.extraEntry.name, {
      mtime: archiveTimestamp,
      mode: 0o100600
    });
  }
  zip.end();
  return { buffer: await streamBuffer(zip.outputStream), manifest };
}

export function replaceZipEntryName(archive: Buffer, original: string, replacement: string): Buffer {
  if (Buffer.byteLength(original) !== Buffer.byteLength(replacement)) {
    throw new Error("Replacement ZIP entry names must have identical byte lengths");
  }
  const result = Buffer.from(archive);
  const from = Buffer.from(original);
  const to = Buffer.from(replacement);
  let offset = 0;
  let replacements = 0;
  while ((offset = result.indexOf(from, offset)) !== -1) {
    to.copy(result, offset);
    replacements += 1;
    offset += to.length;
  }
  if (replacements < 2) throw new Error("ZIP entry was not found in local and central headers");
  return result;
}

function jpegPrefix(width = 1, height = 1): Buffer {
  if (!Number.isInteger(width) || !Number.isInteger(height) ||
      width <= 0 || height <= 0 || width > 0xffff || height > 0xffff) {
    throw new Error("JPEG fixture dimensions are invalid");
  }
  return Buffer.from([
    0xff, 0xd8,
    0xff, 0xe0, 0x00, 0x10,
    0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
    0xff, 0xc0, 0x00, 0x11, 0x08,
    height >>> 8, height & 0xff,
    width >>> 8, width & 0xff,
    0x03, 0x01, 0x11, 0x00, 0x02, 0x11, 0x00, 0x03, 0x11, 0x00
  ]);
}

function sha256(value: Buffer): string {
  return createHash("sha256").update(value).digest("hex");
}

async function streamBuffer(stream: NodeJS.ReadableStream): Promise<Buffer> {
  const chunks: Buffer[] = [];
  for await (const chunk of stream) chunks.push(Buffer.from(chunk));
  return Buffer.concat(chunks);
}
