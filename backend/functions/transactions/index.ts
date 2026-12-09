import { QueryCommand } from '@aws-sdk/lib-dynamodb';
import { userId } from '../shared/auth';
import { db, keys, TABLE } from '../shared/db';
import { ApiError, handle, json } from '../shared/http';
import { type TransactionItem, toTransaction } from '../shared/types';

const PAGE_SIZE = 20;

// GET /transactions?cursor=: your history, newest first, one page at a time.
// Response matches the app's TransactionPageDTO: { items, nextCursor }.
// The cursor is DynamoDB's "where this page stopped", base64url-encoded.
export const handler = handle(async (event) => {
  const pk = keys.user(userId(event));
  const cursor = event.queryStringParameters?.cursor;

  const page = await db.send(
    new QueryCommand({
      TableName: TABLE,
      KeyConditionExpression: 'PK = :pk AND begins_with(SK, :sk)',
      ExpressionAttributeValues: { ':pk': pk, ':sk': 'TXN#' },
      ScanIndexForward: false, // newest first
      Limit: PAGE_SIZE,
      ExclusiveStartKey: cursor ? decodeCursor(cursor, pk) : undefined,
    }),
  );

  return json(200, {
    items: ((page.Items ?? []) as TransactionItem[]).map(toTransaction),
    nextCursor: page.LastEvaluatedKey ? encodeCursor(page.LastEvaluatedKey) : null,
  });
});

function encodeCursor(key: Record<string, unknown>): string {
  return Buffer.from(JSON.stringify({ PK: key.PK, SK: key.SK })).toString('base64url');
}

// The cursor comes from the app, so check it: it must point into your own
// history, or someone could page through another user's transactions.
function decodeCursor(cursor: string, pk: string): Record<string, unknown> {
  const invalid = new ApiError(400, 'invalid_cursor', "That page doesn't exist.");
  let key: unknown;
  try {
    key = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
  } catch {
    throw invalid;
  }
  const k = key as { PK?: unknown; SK?: unknown } | null;
  if (!k || k.PK !== pk || typeof k.SK !== 'string' || !k.SK.startsWith('TXN#')) throw invalid;
  return { PK: k.PK, SK: k.SK };
}
