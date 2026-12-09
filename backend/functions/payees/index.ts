import { randomUUID } from 'node:crypto';
import { TransactionCanceledException } from '@aws-sdk/client-dynamodb';
import { GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import { z } from 'zod';
import { type AuthedEvent, userId } from '../shared/auth';
import { db, keys, TABLE } from '../shared/db';
import { ApiError, handle, json, parseBody } from '../shared/http';
import { listPayees, toPerson } from '../shared/people';
import type { PayeeItem } from '../shared/types';

// One Lambda for both payee routes:
//   GET  /payees  getPayees
//   POST /payees  addPayee
export const handler = handle(async (event) => {
  switch (event.routeKey) {
    case 'GET /payees':
      return getPayees(event);
    case 'POST /payees':
      return addPayee(event);
    default:
      throw new ApiError(404, 'not_found', `No route for ${event.routeKey}.`);
  }
});

// All your payees, oldest first.
async function getPayees(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const payees = await listPayees(userId(event));
  return json(200, payees.map(toPerson));
}

// Same rules as the app's PayeeRules; the app checks for the user, this decides.
const newPayeeSchema = z.object({
  name: z
    .string()
    .transform((s) => s.trim().split(/\s+/).join(' '))
    .pipe(z.string().min(2).max(50).regex(/^[\p{L} .'-]+$/u).regex(/\p{L}/u)),
  accountNumber: z
    .string()
    .transform((s) => s.replace(/\s/g, ''))
    .pipe(z.string().regex(/^\d{9,18}$/)),
  ifsc: z
    .string()
    .transform((s) => s.trim().toUpperCase())
    .pipe(z.string().regex(/^[A-Z]{4}0[A-Z0-9]{6}$/)),
});

// Adds a payee. If the account belongs to someone on Kosh, the payee is
// linked to them, so money sent arrives in their account and they can get
// requests. The same account number + IFSC can't be added twice: the payee
// and a guard item are written together, and the guard's condition fails
// the whole write if that account is already a payee.
async function addPayee(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const me = userId(event);
  const pk = keys.user(me);
  const body = parseBody(event, newPayeeSchema, {
    code: 'invalid_payee',
    message: 'Check the name, account number and IFSC.',
  });

  const payee: PayeeItem = {
    id: randomUUID(),
    name: body.name,
    accountNumber: body.accountNumber,
    ifsc: body.ifsc,
    createdAt: new Date().toISOString(),
  };

  const { Item: owner } = await db.send(
    new GetCommand({ TableName: TABLE, Key: keys.accountNumber(payee.ifsc, payee.accountNumber) }),
  );
  if (owner) {
    if (owner.userId === me) throw new ApiError(422, 'cannot_add_self', "That's your own account.");
    const { Item: profile } = await db.send(
      new GetCommand({ TableName: TABLE, Key: { PK: keys.user(owner.userId), SK: keys.profile } }),
    );
    payee.userId = owner.userId;
    payee.accountId = owner.accountId;
    payee.handle = profile?.handle;
    payee.phone = profile?.phone;
  }

  const guardKey = { PK: pk, SK: keys.payeeKey(payee.ifsc, payee.accountNumber) };
  try {
    await db.send(
      new TransactWriteCommand({
        TransactItems: [
          {
            Put: {
              TableName: TABLE,
              Item: { ...guardKey, payeeId: payee.id, name: payee.name },
              ConditionExpression: 'attribute_not_exists(PK)',
            },
          },
          {
            Put: {
              TableName: TABLE,
              Item: { PK: pk, SK: keys.payee(payee.id), ...payee },
              ConditionExpression: 'attribute_not_exists(PK)',
            },
          },
        ],
      }),
    );
  } catch (error) {
    if (error instanceof TransactionCanceledException) {
      const { Item } = await db.send(new GetCommand({ TableName: TABLE, Key: guardKey }));
      const who = Item?.name ?? 'This account';
      throw new ApiError(409, 'payee_exists', `${who} is already one of your payees.`);
    }
    throw error;
  }

  return json(201, toPerson(payee));
}
