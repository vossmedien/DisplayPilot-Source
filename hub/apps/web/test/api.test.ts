import { afterEach, describe, expect, it, vi } from "vitest";
import { readUploadStatus } from "../src/components/UploadManager";
import {
  buildTimestampDeepLink,
  boundedTimelinePage,
  pageOffsetForTime,
  selectDefaultCaptionLanguage
} from "../src/components/VideoPlayer";
import { APIError, HubAPI, request } from "../src/lib/api";

afterEach(() => vi.unstubAllGlobals());

describe("Hub browser API client", () => {
  it("sends same-origin credentials, CSRF, and If-Match on browser writes", async () => {
    const fetchMock = vi.fn(async () => new Response(JSON.stringify({ etag: "next" }), {
      status: 200,
      headers: { "Content-Type": "application/json" }
    }));
    vi.stubGlobal("fetch", fetchMock);
    await new HubAPI("synthetic-csrf").mutate("/api/v1/videos/id/metadata", "PATCH", { title: "Neu" }, '"etag:1"');
    expect(fetchMock).toHaveBeenCalledWith("/api/v1/videos/id/metadata", expect.objectContaining({
      method: "PATCH",
      credentials: "same-origin",
      headers: expect.objectContaining({ "X-CSRF-Token": "synthetic-csrf", "If-Match": '"etag:1"' })
    }));
  });

  it("does not advertise JSON for bodyless browser writes", async () => {
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, _init?: RequestInit) =>
      new Response(null, { status: 204 })
    );
    vi.stubGlobal("fetch", fetchMock);

    await new HubAPI("synthetic-csrf").mutate("/api/v1/pairing-codes", "POST");

    const init = fetchMock.mock.calls[0]?.[1] as RequestInit;
    expect(init.body).toBeUndefined();
    expect(new Headers(init.headers).has("Content-Type")).toBe(false);
    expect(new Headers(init.headers).get("X-CSRF-Token")).toBe("synthetic-csrf");
  });

  it("preserves stable API error code, status, and current ETag", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(JSON.stringify({ error: "video_revision_conflict" }), {
      status: 409,
      headers: { "Content-Type": "application/json", ETag: '"etag:2"' }
    })));
    await expect(request("/api/v1/video")).rejects.toEqual(
      expect.objectContaining<Partial<APIError>>({ code: "video_revision_conflict", status: 409, currentETag: '"etag:2"' })
    );
  });

  it("recovers completed TUS status and the promoted video after a lost final PATCH response", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(null, {
      status: 200,
      headers: {
        "Upload-Offset": "8192",
        "Upload-Length": "8192",
        "Upload-State": "completed",
        "Upload-Complete": "1",
        "Video-ID": "8d2ee610-3716-478c-bf8f-10ec76f0e2d4"
      }
    })));

    await expect(readUploadStatus("/api/v1/uploads/synthetic")).resolves.toEqual({
      offset: 8192,
      state: "completed",
      videoID: "8d2ee610-3716-478c-bf8f-10ec76f0e2d4"
    });
  });

  it("rejects a completed TUS status without a promoted video identity", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(null, {
      status: 200,
      headers: {
        "Upload-Offset": "8192",
        "Upload-Length": "8192",
        "Upload-State": "completed",
        "Upload-Complete": "1"
      }
    })));

    await expect(readUploadStatus("/api/v1/uploads/synthetic")).rejects.toEqual(
      expect.objectContaining<Partial<APIError>>({ code: "tus_upload_completion_missing", status: 502 })
    );
  });

  it("keeps a full-offset uploading TUS resource resumable for finalization", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(null, {
      status: 200,
      headers: {
        "Upload-Offset": "8192",
        "Upload-Length": "8192",
        "Upload-State": "uploading"
      }
    })));

    await expect(readUploadStatus("/api/v1/uploads/synthetic")).resolves.toEqual({
      offset: 8192,
      state: "uploading",
      videoID: null
    });
  });

  it("selects exactly one preferred caption fallback", () => {
    const captions = [
      { language: "de", url: "/captions/de" },
      { language: "en", url: "/captions/en" }
    ];
    expect(selectDefaultCaptionLanguage(captions, "en")).toBe("en");
    expect(selectDefaultCaptionLanguage(captions, "fr")).toBe("de");
    expect(selectDefaultCaptionLanguage([], "de")).toBeNull();
  });

  it("bounds timeline rendering and locates the active page without a linear DOM", () => {
    const timeline = Array.from({ length: 200_000 }, (_, index) => ({ startMs: index * 1_000 }));
    const offset = pageOffsetForTime(timeline, 125_432_000, 250);
    const page = boundedTimelinePage(timeline, offset, 250);

    expect(offset).toBe(125_250);
    expect(page).toHaveLength(250);
    expect(page[182]?.startMs).toBe(125_432_000);
  });

  it("builds a reload-stable deep link at the exact current millisecond", () => {
    expect(buildTimestampDeepLink(
      "/#/videos/12b37e3f-07fe-42a7-8955-464e35a0d775?t=",
      82_345.91,
      "https://hub.example"
    )).toBe("https://hub.example/#/videos/12b37e3f-07fe-42a7-8955-464e35a0d775?t=82.345");
    expect(buildTimestampDeepLink("/#/share/token?t=", Number.NaN, "https://hub.example"))
      .toBe("https://hub.example/#/share/token?t=0");
  });
});
