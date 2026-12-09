import { randomBytes, randomUUID } from 'node:crypto';
import { TransactionCanceledException } from '@aws-sdk/client-dynamodb';
import { GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { db, keys, TABLE } from './db';
import { ApiError } from './http';
import { personAsSeenBy } from './people';
import { type Person, type Transaction, type TransactionItem, toTransaction } from './types';

type TransactItem = NonNullable<ConstructorParameters<typeof TransactWriteCommand>[0]['TransactItems']>[number];

// An Idempotency-Key record keeps the transfer it made for 7 days.
const IDEMPOTENCY_DAYS = 7;

export type MoveMoney = {
  fromUserId: string;
  fromAccountId: string;
  amountPaise: number;
  note: string | null;
  // The receiver as the sender sees them.
  to: Person;
  // Set when the receiver is on Kosh: their account is credited.
  toUserId?: string;
  toAccountId?: string;
  idempotencyKey?: string;
  // More writes that must happen with the transfer, or not at all.
  extra?: TransactItem[];
  // Thrown when one of `extra`'s conditions fails.
  extraConflict?: ApiError;
};

// The one place money moves. A single DynamoDB transaction debits the
// sender (only if the balance covers it), credits the receiver, and writes
// both transactions and the idempotency record: all of it, or none of it.
export async function moveMoney(m: MoveMoney): Promise<Transaction> {
  if (!Number.isSafeInteger(m.amountPaise) || m.amountPaise <= 0) {
    throw new ApiError(422, 'invalid_amount', 'Amount must be more than zero.');
  }
  if (m.toUserId === m.fromUserId) {
    throw new ApiError(422, 'cannot_pay_self', "You can't send money to yourself.");
  }

  const fromPK = keys.user(m.fromUserId);
  const { Item: account } = await db.send(
    new GetCommand({ TableName: TABLE, Key: { PK: fromPK, SK: keys.account(m.fromAccountId) } }),
  );
  if (!account) throw new ApiError(404, 'account_not_found', "That account doesn't exist.");
  const insufficient = new ApiError(422, 'insufficient_funds', `Not enough money in ${account.name}.`);
  if (account.balancePaise < m.amountPaise) throw insufficient;

  const createdAt = new Date().toISOString();
  const reference = `KSH-${randomBytes(3).toString('hex').toUpperCase()}`;
  const sent: TransactionItem = {
    id: randomUUID(),
    reference,
    accountId: m.fromAccountId,
    direction: 'sent',
    amountPaise: m.amountPaise,
    counterparty: m.to,
    note: m.note,
    createdAt,
    otherUserId: m.toUserId,
  };

  const items: TransactItem[] = [];
  const at = { debit: -1, idempotency: -1, credit: -1, extra: -1 };

  at.debit = items.length;
  items.push({
    Update: {
      TableName: TABLE,
      Key: { PK: fromPK, SK: keys.account(m.fromAccountId) },
      UpdateExpression: 'SET balancePaise = balancePaise - :amount',
      ConditionExpression: 'balancePaise >= :amount',
      ExpressionAttributeValues: { ':amount': m.amountPaise },
    },
  });
  items.push({ Put: { TableName: TABLE, Item: { PK: fromPK, SK: keys.transaction(createdAt, sent.id), ...sent } } });

  if (m.idempotencyKey) {
    at.idempotency = items.length;
    items.push({
      Put: {
        TableName: TABLE,
        Item: {
          PK: fromPK,
          SK: keys.idempotency(m.idempotencyKey),
          transaction: toTransaction(sent),
          expiresAt: Math.floor(Date.now() / 1000) + IDEMPOTENCY_DAYS * 86_400,
        },
        ConditionExpression: 'attribute_not_exists(PK)',
      },
    });
  }

  if (m.toUserId && m.toAccountId) {
    const toPK = keys.user(m.toUserId);
    const received: TransactionItem = {
      ...sent,
      id: randomUUID(),
      accountId: m.toAccountId,
      direction: 'received',
      counterparty: await personAsSeenBy(m.toUserId, m.fromUserId),
      otherUserId: m.fromUserId,
    };
    at.credit = items.length;
    items.push({
      Update: {
        TableName: TABLE,
        Key: { PK: toPK, SK: keys.account(m.toAccountId) },
        UpdateExpression: 'SET balancePaise = balancePaise + :amount',
        ConditionExpression: 'attribute_exists(PK)',
        ExpressionAttributeValues: { ':amount': m.amountPaise },
      },
    });
    items.push({ Put: { TableName: TABLE, Item: { PK: toPK, SK: keys.transaction(createdAt, received.id), ...received } } });
  }

  if (m.extra?.length) {
    at.extra = items.length;
    items.push(...m.extra);
  }

  try {
    await db.send(new TransactWriteCommand({ TransactItems: items }));
  } catch (error) {
    if (!(error instanceof TransactionCanceledException)) throw error;
    const failed = (i: number) => i >= 0 && error.CancellationReasons?.[i]?.Code === 'ConditionalCheckFailed';

    if (failed(at.idempotency)) {
      // The same key was used a moment ago: answer with that transfer.
      const earlier = await findIdempotent(m.fromUserId, m.idempotencyKey!);
      if (earlier) return earlier;
    }
    if (failed(at.debit)) throw insufficient;
    if (failed(at.credit)) {
      throw new ApiError(422, 'payee_unavailable', `${m.to.name}'s account can't receive money right now.`);
    }
    if (m.extra?.some((_, i) => failed(at.extra + i))) {
      throw m.extraConflict ?? new ApiError(409, 'conflict', 'Something changed. Try again.');
    }
    throw error;
  }
  return toTransaction(sent);
}

// The transfer already made with this Idempotency-Key, if any.
export async function findIdempotent(userId: string, key: string): Promise<Transaction | undefined> {
  const { Item } = await db.send(
    new GetCommand({ TableName: TABLE, Key: { PK: keys.user(userId), SK: keys.idempotency(key) } }),
  );
  return Item?.transaction as Transaction | undefined;
}
