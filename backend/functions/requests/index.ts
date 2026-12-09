import { randomUUID } from 'node:crypto';
import { GetCommand, QueryCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import { z } from 'zod';
import { type AuthedEvent, userId } from '../shared/auth';
import { db, keys, queryAll, TABLE } from '../shared/db';
import { ApiError, handle, json, parseBody } from '../shared/http';
import { moveMoney } from '../shared/money';
import { getPayee, personAsSeenBy, toPerson } from '../shared/people';
import { type RequestItem, toRequest } from '../shared/types';

// One Lambda for the request routes:
//   GET  /requests                list yours, sent and received
//   POST /requests                ask a payee for money
//   POST /requests/{id}/pay       pay one sent to you
//   POST /requests/{id}/decline   decline one sent to you
// A request is stored twice, once in each person's partition, with the
// same id; both copies change together.
export const handler = handle(async (event) => {
  switch (event.routeKey) {
    case 'GET /requests':
      return list(event);
    case 'POST /requests':
      return create(event);
    case 'POST /requests/{id}/pay':
      return pay(event);
    case 'POST /requests/{id}/decline':
      return decline(event);
    default:
      throw new ApiError(404, 'not_found', `No route for ${event.routeKey}.`);
  }
});

// Newest first.
async function list(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const items = await queryAll<RequestItem>(keys.user(userId(event)), 'REQ#');
  items.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
  return json(200, items.map(toRequest));
}

const createSchema = z.object({
  personId: z.string().min(1),
  amountPaise: z.number(),
  note: z.string().trim().max(100).nullish(),
});

// Only payees on Kosh can get requests.
async function create(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const me = userId(event);
  const body = parseBody(event, createSchema, {
    code: 'invalid_body',
    message: 'The request body is missing or malformed.',
  });
  const payee = await getPayee(me, body.personId);
  if (!payee.userId) {
    throw new ApiError(
      422,
      'not_on_kosh',
      `${payee.name} isn't on Kosh, so they can't get requests. You can still pay them.`,
    );
  }
  if (payee.userId === me) {
    throw new ApiError(422, 'cannot_request_self', "You can't request money from yourself.");
  }
  if (!Number.isSafeInteger(body.amountPaise) || body.amountPaise <= 0) {
    throw new ApiError(422, 'invalid_amount', 'Amount must be more than zero.');
  }

  const shared = {
    id: randomUUID(),
    amountPaise: body.amountPaise,
    note: body.note || null,
    status: 'pending' as const,
    createdAt: new Date().toISOString(),
  };
  const mine: RequestItem = {
    ...shared,
    direction: 'outgoing',
    counterparty: toPerson(payee),
    otherUserId: payee.userId,
  };
  const theirs: RequestItem = {
    ...shared,
    direction: 'incoming',
    counterparty: await personAsSeenBy(payee.userId, me),
    otherUserId: me,
  };

  await db.send(
    new TransactWriteCommand({
      TransactItems: [
        { Put: { TableName: TABLE, Item: { PK: keys.user(me), SK: keys.request(shared.id), ...mine } } },
        { Put: { TableName: TABLE, Item: { PK: keys.user(payee.userId), SK: keys.request(shared.id), ...theirs } } },
      ],
    }),
  );
  return json(201, toRequest(mine));
}

// Pays a request sent to you, from your first account, into the
// requester's first account. Response matches the app's TransactionDTO.
async function pay(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const me = userId(event);
  const request = await pendingIncoming(me, event.pathParameters?.id ?? '');

  const [myAccount, theirAccount] = await Promise.all([firstAccountId(me), firstAccountId(request.otherUserId)]);
  if (!myAccount) throw new ApiError(422, 'no_account', 'You have no account to pay from.');
  if (!theirAccount) {
    throw new ApiError(422, 'payee_unavailable', `${request.counterparty.name}'s account can't receive money right now.`);
  }

  const transaction = await moveMoney({
    fromUserId: me,
    fromAccountId: myAccount,
    amountPaise: request.amountPaise,
    note: request.note,
    to: request.counterparty,
    toUserId: request.otherUserId,
    toAccountId: theirAccount,
    extra: setStatus(me, request, 'paid'),
    extraConflict: notPending(),
  });
  return json(200, transaction);
}

async function decline(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const me = userId(event);
  const request = await pendingIncoming(me, event.pathParameters?.id ?? '');
  try {
    await db.send(new TransactWriteCommand({ TransactItems: setStatus(me, request, 'declined') }));
  } catch (error) {
    if ((error as Error).name === 'TransactionCanceledException') throw notPending();
    throw error;
  }
  return json(200, toRequest({ ...request, status: 'declined' }));
}

// The request, if it was sent to you and is still pending.
async function pendingIncoming(me: string, requestId: string): Promise<RequestItem> {
  const { Item } = await db.send(
    new GetCommand({ TableName: TABLE, Key: { PK: keys.user(me), SK: keys.request(requestId) } }),
  );
  if (!Item) throw new ApiError(404, 'request_not_found', "That request doesn't exist.");
  const request = Item as RequestItem;
  if (request.direction !== 'incoming') {
    throw new ApiError(422, 'not_incoming', 'Only requests sent to you can be paid or declined.');
  }
  if (request.status !== 'pending') {
    throw new ApiError(409, 'request_not_pending', `That request was already ${request.status}.`);
  }
  return request;
}

// Updates both copies, only if both are still pending.
function setStatus(me: string, request: RequestItem, status: 'paid' | 'declined') {
  return [me, request.otherUserId].map((owner) => ({
    Update: {
      TableName: TABLE,
      Key: { PK: keys.user(owner), SK: keys.request(request.id) },
      UpdateExpression: 'SET #status = :status',
      ConditionExpression: '#status = :pending',
      ExpressionAttributeNames: { '#status': 'status' },
      ExpressionAttributeValues: { ':status': status, ':pending': 'pending' },
    },
  }));
}

function notPending() {
  return new ApiError(409, 'request_not_pending', 'That request was already paid or declined.');
}

async function firstAccountId(user: string): Promise<string | undefined> {
  const { Items } = await db.send(
    new QueryCommand({
      TableName: TABLE,
      KeyConditionExpression: 'PK = :pk AND begins_with(SK, :sk)',
      ExpressionAttributeValues: { ':pk': keys.user(user), ':sk': 'ACCOUNT#' },
      Limit: 1,
    }),
  );
  return Items?.[0]?.id;
}
