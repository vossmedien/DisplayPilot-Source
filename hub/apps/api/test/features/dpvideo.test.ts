import { access, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { DpvideoInspector } from "../../src/features/dpvideo.js";
import { HubFeatureError } from "../../src/features/errors.js";
import { createDpvideoFixture, replaceZipEntryName } from "./dpvideo-fixture.js";

const temporaryDirectories: string[] = [];

afterEach(async () => {
  await Promise.all(temporaryDirectories.splice(0).map((directory) =>
    rm(directory, { recursive: true, force: true })
  ));
});

describe("streaming .dpvideo validation", () => {
  it("validates references, magic bytes, timelines, and complete SHA-256 coverage", async () => {
    const root = await temporaryRoot();
    const fixture = await createDpvideoFixture();
    const upload = join(root, "package.dpvideo");
    const stage = join(root, "stage");
    await writeFile(upload, fixture.buffer);

    const validated = await inspector().inspect(upload, stage);

    expect(validated.manifest.videoID).toBe(fixture.manifest.videoID);
    expect(validated.transcript[0]?.text).toContain("DisplayPilot");
    expect(validated.chapters[0]?.title).toBe("Einführung");
    expect(validated.packageChecksum).toMatch(/^[a-f0-9]{64}$/);
    await expect(access(join(stage, "video.mp4"))).resolves.toBeUndefined();
  });

  it("rejects Zip-Slip before writing outside staging", async () => {
    const root = await temporaryRoot();
    const fixture = await createDpvideoFixture({
      extraEntry: { name: "aa/evil.txt", contents: Buffer.from("escape") }
    });
    const malicious = replaceZipEntryName(fixture.buffer, "aa/evil.txt", "../evil.txt");
    const upload = join(root, "slip.dpvideo");
    const stage = join(root, "stage-slip");
    await writeFile(upload, malicious);

    await expect(inspector().inspect(upload, stage)).rejects.toBeInstanceOf(HubFeatureError);
    await expect(access(join(root, "evil.txt"))).rejects.toThrow();
    await expect(access(stage)).rejects.toThrow();
  });

  it("rejects excessive expansion without retaining staging data", async () => {
    const root = await temporaryRoot();
    const fixture = await createDpvideoFixture({ thumbnailBytes: 128 * 1024 });
    const upload = join(root, "bomb.dpvideo");
    const stage = join(root, "stage-bomb");
    await writeFile(upload, fixture.buffer);

    await expect(inspector({ maximumUncompressedBytes: 32 * 1024 }).inspect(upload, stage))
      .rejects.toMatchObject({ code: "dpvideo_uncompressed_size_exceeded" });
    await expect(access(stage)).rejects.toThrow();
  });

  it("reserves the complete declared expansion before writing the first entry", async () => {
    const root = await temporaryRoot();
    const fixture = await createDpvideoFixture();
    const upload = join(root, "reserved.dpvideo");
    const stage = join(root, "stage-reserved");
    await writeFile(upload, fixture.buffer);
    const release = vi.fn();
    const reserve = vi.fn(async (bytes: number) => {
      expect(bytes).toBeGreaterThan(0);
      await expect(access(join(stage, "video.mp4"))).rejects.toThrow();
      return release;
    });

    await inspector().inspect(upload, stage, { reserve });

    expect(reserve).toHaveBeenCalledTimes(1);
    expect(release).toHaveBeenCalledTimes(1);
    await expect(access(join(stage, "video.mp4"))).resolves.toBeUndefined();
  });

  it("applies the compression ratio limit to sub-megabyte entries", async () => {
    const root = await temporaryRoot();
    const fixture = await createDpvideoFixture({ thumbnailBytes: 128 * 1024 });
    const upload = join(root, "small-entry-bomb.dpvideo");
    const stage = join(root, "stage-small-entry-bomb");
    await writeFile(upload, fixture.buffer);

    await expect(inspector({ maximumCompressionRatio: 2 }).inspect(upload, stage))
      .rejects.toMatchObject({ code: "dpvideo_compression_ratio_exceeded" });
    await expect(access(stage)).rejects.toThrow();
  });

  it("rejects oversized or excessive-dimension images before promotion", async () => {
    const root = await temporaryRoot();
    const oversized = await createDpvideoFixture({ posterBytes: 128 * 1024 });
    const oversizedUpload = join(root, "oversized-poster.dpvideo");
    const oversizedStage = join(root, "stage-oversized-poster");
    await writeFile(oversizedUpload, oversized.buffer);
    await expect(inspector({ maximumImageBytes: 64 * 1024 }).inspect(
      oversizedUpload,
      oversizedStage
    )).rejects.toMatchObject({ code: "dpvideo_image_size_exceeded" });
    await expect(access(oversizedStage)).rejects.toThrow();

    const dimensions = await createDpvideoFixture({
      posterDimensions: { width: 20_000, height: 20_000 }
    });
    const dimensionsUpload = join(root, "dimensions-poster.dpvideo");
    const dimensionsStage = join(root, "stage-dimensions-poster");
    await writeFile(dimensionsUpload, dimensions.buffer);
    await expect(inspector({
      maximumImageDimension: 16_384,
      maximumImagePixels: 40_000_000
    }).inspect(dimensionsUpload, dimensionsStage))
      .rejects.toMatchObject({ code: "dpvideo_image_dimensions_exceeded" });
    await expect(access(dimensionsStage)).rejects.toThrow();
  });

  it("bounds caption, transcript, and chapter fanout before publication", async () => {
    const root = await temporaryRoot();
    const fixture = await createDpvideoFixture({ captionLanguages: ["de", "en"] });
    const upload = join(root, "fanout.dpvideo");
    await writeFile(upload, fixture.buffer);

    await expect(inspector({ maximumCaptionTracks: 1 }).inspect(upload, join(root, "stage-captions")))
      .rejects.toMatchObject({ code: "dpvideo_caption_track_limit_exceeded" });
    await expect(inspector({ maximumTranscriptSegments: 0 }).inspect(upload, join(root, "stage-transcript")))
      .rejects.toMatchObject({ code: "dpvideo_transcript_segment_limit_exceeded" });
    await expect(inspector({ maximumChapterMarkers: 0 }).inspect(upload, join(root, "stage-chapters")))
      .rejects.toMatchObject({ code: "dpvideo_chapter_marker_limit_exceeded" });
  });

  it("rolls staging back on checksum or manifest-reference failure", async () => {
    const root = await temporaryRoot();
    const checksumFixture = await createDpvideoFixture({ corruptChecksumFor: "video.mp4" });
    const checksumUpload = join(root, "checksum.dpvideo");
    const checksumStage = join(root, "stage-checksum");
    await writeFile(checksumUpload, checksumFixture.buffer);

    await expect(inspector().inspect(checksumUpload, checksumStage))
      .rejects.toMatchObject({ code: "dpvideo_checksum_mismatch" });
    await expect(access(checksumStage)).rejects.toThrow();

    const referenceFixture = await createDpvideoFixture({ missingVideoReference: true });
    const referenceUpload = join(root, "reference.dpvideo");
    const referenceStage = join(root, "stage-reference");
    await writeFile(referenceUpload, referenceFixture.buffer);
    await expect(inspector().inspect(referenceUpload, referenceStage))
      .rejects.toMatchObject({ code: "dpvideo_video_reference_invalid" });
    await expect(access(referenceStage)).rejects.toThrow();
  });
});

function inspector(overrides: Partial<ConstructorParameters<typeof DpvideoInspector>[0]> = {}): DpvideoInspector {
  return new DpvideoInspector({
    maximumEntries: 100,
    maximumEntryBytes: 2 * 1024 * 1024,
    maximumUncompressedBytes: 4 * 1024 * 1024,
    maximumCompressionRatio: 200,
    maximumMetadataBytes: 512 * 1024,
    ...overrides
  });
}

async function temporaryRoot(): Promise<string> {
  const directory = await mkdtemp(join(tmpdir(), "displaypilot-dpvideo-test-"));
  temporaryDirectories.push(directory);
  return directory;
}
