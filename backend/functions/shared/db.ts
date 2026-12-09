import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, QueryCommand } from '@aws-sdk/lib-dynamodb';

// One client per Lambda container, reused across requests.
export const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), {
  marshallOptions: { removeUndefinedValues: true },
});

// The single table. The stack sets TABLE_NAME on every function.
export const TABLE = requireEnv('TABLE_NAME');

// Keys. Everything a user owns lives under their partition, PK = USER#<id>:
//   SK = PROFILE                       name, handle, phone
//        ACCOUNT#<id>                  an account and its balance
//        PAYEE#<id>                    a payee
//        PAYEEKEY#<ifsc>#<account>     guard: that account is already a payee
//        TXN#<createdAt>#<id>          a transaction; sorts by time
//        REQ#<id>                      a payment request (one copy per person)
//        IDEMP#<key>                   a transfer already made with that Idempotency-Key
// One record lives outside any user, to find whose account a number is:
//   PK = ACCTNUM#<ifsc>#<account>, SK = ACCTNUM    { userId, accountId }
export const keys = {
  user: (userId: string) => `USER#${userId}`,
  profile: 'PROFILE',
  account: (accountId: string) => `ACCOUNT#${accountId}`,
  payee: (payeeId: string) => `PAYEE#${payeeId}`,
  payeeKey: (ifsc: string, accountNumber: string) => `PAYEEKEY#${ifsc}#${accountNumber}`,
  transaction: (createdAt: string, id: string) => `TXN#${createdAt}#${id}`,
  request: (requestId: string) => `REQ#${requestId}`,
  idempotency: (key: string) => `IDEMP#${key}`,
  accountNumber: (ifsc: string, accountNumber: string) => ({
    PK: `ACCTNUM#${ifsc}#${accountNumber}`,
    SK: 'ACCTNUM',
  }),
};

// Every item in a user's partition whose SK starts with `prefix`, all pages.
export async function queryAll<T>(pk: string, prefix: string): Promise<T[]> {
  const items: T[] = [];
  let startKey: Record<string, unknown> | undefined;
  do {
    const page = await db.send(
      new QueryCommand({
        TableName: TABLE,
        KeyConditionExpression: 'PK = :pk AND begins_with(SK, :sk)',
        ExpressionAttributeValues: { ':pk': pk, ':sk': prefix },
        ExclusiveStartKey: startKey,
      }),
    );
    items.push(...((page.Items ?? []) as T[]));
    startKey = page.LastEvaluatedKey;
  } while (startKey);
  return items;
}

function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}
