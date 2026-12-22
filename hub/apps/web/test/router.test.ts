import { describe, expect, it } from "vitest";
import { parseHubRoute } from "../src/lib/router";

describe("Hub hash routing", () => {
  it("keeps private video deep-link time and import state stable", () => {
    expect(parseHubRoute("#/videos/12b37e3f-07fe-42a7-8955-464e35a0d775?t=82.345")).toEqual({
      kind: "video",
      videoID: "12b37e3f-07fe-42a7-8955-464e35a0d775",
      seconds: 82.345
    });
    expect(parseHubRoute("#/videos?import=1")).toEqual({ kind: "videos", import: true });
  });

  it("keeps the raw share token in the fragment route and out of the server path", () => {
    expect(parseHubRoute("#/share/dps_synthetic_token_value_12345678901234567890?t=7")).toEqual({
      kind: "share",
      token: "dps_synthetic_token_value_12345678901234567890",
      seconds: 7
    });
  });

  it("falls back to the dashboard for unknown or empty routes", () => {
    expect(parseHubRoute("")).toEqual({ kind: "dashboard" });
    expect(parseHubRoute("#/unknown")).toEqual({ kind: "dashboard" });
    expect(parseHubRoute("#http://%")).toEqual({ kind: "dashboard" });
  });

  it("normalizes invalid or negative deep-link times to the video start", () => {
    expect(parseHubRoute("#/videos/video-id?t=-9")).toEqual({
      kind: "video",
      videoID: "video-id",
      seconds: 0
    });
    expect(parseHubRoute("#/videos/video-id?t=Infinity")).toEqual({
      kind: "video",
      videoID: "video-id",
      seconds: 0
    });
  });
});
