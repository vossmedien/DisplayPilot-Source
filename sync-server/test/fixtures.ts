import type { Database } from "../src/database.js";

export const testToken = "synthetic-relay-access-token-0001";

export function testEnvironment(
  overrides: Record<string, string | undefined> = {}
): Record<string, string | undefined> {
  return {
    DATABASE_URL: "postgres://unused",
    RELAY_ACCESS_TOKEN: testToken,
    RELAY_ALLOW_OPEN: "0",
    PUBLIC_URL: "https://sync.example.test",
    ALLOWED_HOSTS: "",
    TRUSTED_PROXIES: "127.0.0.1/8",
    ...overrides
  };
}

export function fakeDatabase(onQuery: (statement: string) => void = () => undefined): Database {
  return {
    query: async (statement: string) => {
      onQuery(statement);
      return { rows: [], rowCount: 0 };
    },
    end: async () => undefined
  } as unknown as Database;
}
