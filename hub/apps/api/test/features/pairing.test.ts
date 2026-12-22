import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { PairingService } from "../../src/features/pairing.js";
import { MemoryHubFeatureStore } from "./memory-store.js";

describe("device pairing", () => {
  it("uses expiring one-time pairing codes and hashed revocable device tokens", async () => {
    const store = new MemoryHubFeatureStore();
    const pairing = new PairingService(store, 60);
    const start = new Date("2026-08-20T10:00:00Z");
    const issued = await pairing.createCode(start);
    const deviceIdentifier = randomUUID();

    expect([...store.pairingCodes.keys()]).not.toContain(issued.code.replace("-", ""));
    const paired = await pairing.exchange({
      code: issued.code,
      deviceIdentifier,
      displayName: "Mac Studio",
      appBuild: "500"
    }, new Date(start.getTime() + 1_000));
    expect([...store.tokenHashes.keys()]).not.toContain(paired.deviceToken);
    expect((await pairing.authenticateAuthorization(`Bearer ${paired.deviceToken}`)).device.id)
      .toBe(paired.device.id);
    await expect(pairing.exchange({
      code: issued.code,
      deviceIdentifier: randomUUID(),
      displayName: "Replay",
      appBuild: "500"
    }, new Date(start.getTime() + 2_000))).rejects.toMatchObject({ code: "pairing_code_invalid" });

    const replacementCode = await pairing.createCode(new Date(start.getTime() + 3_000));
    await expect(pairing.exchange({
      code: replacementCode.code,
      deviceIdentifier,
      displayName: "Übernahmeversuch",
      appBuild: "501"
    }, new Date(start.getTime() + 4_000))).rejects.toMatchObject({ code: "pairing_code_invalid" });
    await expect(pairing.authenticateAuthorization(`Bearer ${paired.deviceToken}`)).resolves.toBeTruthy();
    const replacement = await pairing.exchange({
      code: replacementCode.code,
      deviceIdentifier,
      displayName: "Mac Studio neu",
      appBuild: "501",
      existingDeviceToken: paired.deviceToken
    }, new Date(start.getTime() + 4_500));
    await expect(pairing.authenticateAuthorization(`Bearer ${paired.deviceToken}`))
      .rejects.toMatchObject({ code: "device_token_invalid" });
    await expect(pairing.authenticateAuthorization(`Bearer ${replacement.deviceToken}`)).resolves.toBeTruthy();

    await pairing.revoke(replacement.device.id, new Date(start.getTime() + 5_000));
    await expect(pairing.authenticateAuthorization(`Bearer ${replacement.deviceToken}`))
      .rejects.toMatchObject({ code: "device_token_invalid" });

    const expired = await pairing.createCode(new Date(start.getTime() + 6_000));
    await expect(pairing.exchange({
      code: expired.code,
      deviceIdentifier: randomUUID(),
      displayName: "Zu spät",
      appBuild: "501"
    }, new Date(start.getTime() + 67_000))).rejects.toMatchObject({ code: "pairing_code_invalid" });
  });
});
