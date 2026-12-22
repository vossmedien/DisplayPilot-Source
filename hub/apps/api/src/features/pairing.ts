import { randomInt, randomUUID } from "node:crypto";
import { hashOpaqueToken, randomOpaqueToken } from "../security.js";
import { HubFeatureError, notFound, unauthorized } from "./errors.js";
import type { DeviceAuthentication, HubDevice, HubFeatureStore, PairingCodeRecord } from "./types.js";

const pairingAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

export class PairingService {
  constructor(
    private readonly store: Pick<HubFeatureStore,
      "insertPairingCode" | "exchangePairingCode" | "authenticateDeviceToken" | "listDevices" | "revokeDevice">,
    private readonly ttlSeconds: number
  ) {}

  async createCode(now = new Date()): Promise<{ code: string; expiresAt: string }> {
    for (let attempt = 0; attempt < 5; attempt += 1) {
      const compactCode = randomPairingCode();
      const record: PairingCodeRecord = {
        id: randomUUID(),
        codeHash: hashOpaqueToken(compactCode),
        createdAt: now,
        expiresAt: new Date(now.getTime() + this.ttlSeconds * 1_000)
      };
      if (await this.store.insertPairingCode(record)) {
        return {
          code: `${compactCode.slice(0, 4)}-${compactCode.slice(4)}`,
          expiresAt: record.expiresAt.toISOString()
        };
      }
    }
    throw new HubFeatureError(503, "pairing_code_generation_failed");
  }

  async exchange(input: {
    code: string;
    deviceIdentifier: string;
    displayName: string;
    appBuild: string;
    existingDeviceToken?: string | undefined;
  }, now = new Date()): Promise<{ device: HubDevice; deviceToken: string }> {
    const compactCode = normalizePairingCode(input.code);
    if (!compactCode) throw unauthorized("pairing_code_invalid");
    if (input.existingDeviceToken && !validDeviceToken(input.existingDeviceToken)) {
      throw unauthorized("device_continuity_invalid");
    }

    const token = `dph_${randomOpaqueToken()}`;
    const device: HubDevice = {
      id: randomUUID(),
      deviceIdentifier: input.deviceIdentifier,
      displayName: input.displayName,
      appBuild: input.appBuild,
      pairedAt: now,
      lastSeenAt: now,
      revokedAt: null
    };
    const result = await this.store.exchangePairingCode({
      codeHash: hashOpaqueToken(compactCode),
      consumedAt: now,
      device,
      continuityTokenHash: input.existingDeviceToken
        ? hashOpaqueToken(input.existingDeviceToken)
        : null,
      tokenID: randomUUID(),
      tokenHash: hashOpaqueToken(token)
    });
    if (result.kind !== "paired") throw unauthorized("pairing_code_invalid");
    return { device: result.device, deviceToken: token };
  }

  async authenticateAuthorization(header: string | undefined, now = new Date()): Promise<DeviceAuthentication> {
    if (!header?.startsWith("Bearer ")) throw unauthorized("device_token_invalid");
    const rawToken = header.slice("Bearer ".length);
    if (!rawToken.startsWith("dph_") || rawToken.length < 40 || rawToken.length > 128) {
      throw unauthorized("device_token_invalid");
    }
    const authentication = await this.store.authenticateDeviceToken(hashOpaqueToken(rawToken), now);
    if (!authentication) throw unauthorized("device_token_invalid");
    return authentication;
  }

  async list(): Promise<HubDevice[]> {
    return this.store.listDevices();
  }

  async revoke(deviceID: string, now = new Date()): Promise<void> {
    if (!await this.store.revokeDevice(deviceID, now)) throw notFound("device_not_found");
  }
}

function validDeviceToken(value: string): boolean {
  return value.startsWith("dph_") && value.length >= 40 && value.length <= 128;
}

function randomPairingCode(): string {
  let value = "";
  for (let index = 0; index < 8; index += 1) {
    value += pairingAlphabet[randomInt(pairingAlphabet.length)];
  }
  return value;
}

function normalizePairingCode(value: string): string | null {
  const normalized = value.trim().toUpperCase().replaceAll("-", "");
  return normalized.length === 8 && [...normalized].every((character) => pairingAlphabet.includes(character))
    ? normalized
    : null;
}
