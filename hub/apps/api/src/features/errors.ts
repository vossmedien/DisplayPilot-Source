export class HubFeatureError extends Error {
  constructor(
    readonly statusCode: number,
    readonly code: string,
    readonly responseHeaders: Readonly<Record<string, string>> = {}
  ) {
    super(code);
    this.name = "HubFeatureError";
  }
}

export function conflict(code: string, responseHeaders: Readonly<Record<string, string>> = {}): HubFeatureError {
  return new HubFeatureError(409, code, responseHeaders);
}

export function notFound(code: string): HubFeatureError {
  return new HubFeatureError(404, code);
}

export function unauthorized(code = "unauthorized"): HubFeatureError {
  return new HubFeatureError(401, code);
}
