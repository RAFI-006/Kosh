import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import type { z } from 'zod';
import type { AuthedEvent } from './auth';

// A refusal the app should see. Matches the app's APIErrorBodyDTO: { code, message }.
export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export function json(status: number, body: unknown): APIGatewayProxyResultV2 {
  return {
    statusCode: status,
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  };
}

// Reads and checks a JSON body; a bad one becomes a 4xx, never a crash.
export function parseBody<T extends z.ZodType>(
  event: AuthedEvent,
  schema: T,
  invalid: { code: string; message: string },
): z.infer<T> {
  let raw: unknown;
  try {
    const text = event.isBase64Encoded
      ? Buffer.from(event.body ?? '', 'base64').toString('utf8')
      : (event.body ?? '');
    raw = JSON.parse(text);
  } catch {
    throw new ApiError(400, 'invalid_json', 'The request body is not valid JSON.');
  }
  const result = schema.safeParse(raw);
  if (!result.success) throw new ApiError(422, invalid.code, invalid.message);
  return result.data;
}

type Handler = (event: AuthedEvent) => Promise<APIGatewayProxyResultV2>;

// Wraps a handler: ApiError becomes its status and { code, message };
// anything else is logged and becomes a plain 500, so internals never leak.
export function handle(fn: Handler): Handler {
  return async (event) => {
    try {
      return await fn(event);
    } catch (error) {
      if (error instanceof ApiError) {
        return json(error.status, { code: error.code, message: error.message });
      }
      console.error(JSON.stringify({ route: event.routeKey, error: String(error), stack: (error as Error)?.stack }));
      return json(500, { code: 'internal', message: 'Something went wrong. Try again.' });
    }
  };
}
