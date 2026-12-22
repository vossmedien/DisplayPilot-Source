import { describe, expect, it } from "vitest";
import {
  clampPageOffset,
  editorPage,
  materializeEditorItems
} from "../src/components/VideoDetailScreen";

describe("bounded transcript and chapter editors", () => {
  it("materializes only the requested editor page while preserving sparse changes", () => {
    const initial = Array.from({ length: 10_000 }, (_, index) => ({
      id: `segment-${index}`,
      startMs: index * 1_000,
      endMs: index * 1_000 + 900,
      text: `Segment ${index}`
    }));
    const changes = new Map([["segment-5", { ...initial[5]!, text: "Geändert" }]]);
    const removed = new Set(["segment-6"]);
    const added = [{ id: "segment-new", startMs: 10_000_000, endMs: 10_001_000, text: "Neu" }];

    const page = editorPage(initial, added, changes, removed, 0, 100);
    expect(page).toHaveLength(100);
    expect(page[5]?.text).toBe("Geändert");
    expect(page.some((item) => item.id === "segment-6")).toBe(false);

    const saved = materializeEditorItems(initial, added, changes, removed);
    expect(saved).toHaveLength(10_000);
    expect(saved[5]?.text).toBe("Geändert");
    expect(saved.at(-1)?.id).toBe("segment-new");
    expect(clampPageOffset(99_999, saved.length, 100)).toBe(9_900);
  });
});
