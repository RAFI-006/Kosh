import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import { type AuthedEvent, userId } from '../shared/auth';
import { keys, queryAll } from '../shared/db';
import { ApiError, handle, json } from '../shared/http';
import { getPayee, listPayees, toPerson } from '../shared/people';
import { type RequestItem, type TransactionItem, toRequest, toTransaction } from '../shared/types';

// One Lambda for both people routes:
//   GET /people?query=           search your payees
//   GET /people/{id}/activity    everything between you and one payee
export const handler = handle(async (event) => {
  switch (event.routeKey) {
    case 'GET /people':
      return search(event);
    case 'GET /people/{id}/activity':
      return activity(event);
    default:
      throw new ApiError(404, 'not_found', `No route for ${event.routeKey}.`);
  }
});

// Searches your payees by name, @handle or phone digits.
async function search(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  let query = (event.queryStringParameters?.query ?? '').trim().toLowerCase();
  if (query.startsWith('@')) query = query.slice(1);
  if (!query) return json(200, []);

  // "98000 00002" or "+91 98000-00002" is a phone search.
  const digits = query.replace(/[ +-]/g, '');
  const isPhone = /^\d+$/.test(digits);

  const payees = await listPayees(userId(event));
  const matches = payees.filter(
    (p) =>
      p.name.toLowerCase().includes(query) ||
      (p.handle?.toLowerCase().includes(query) ?? false) ||
      (isPhone && (p.phone?.includes(digits) ?? false)),
  );
  return json(200, matches.map(toPerson));
}

// Transactions and requests with one payee, newest first.
// Response matches the app's [PersonActivityDTO].
async function activity(event: AuthedEvent): Promise<APIGatewayProxyResultV2> {
  const me = userId(event);
  const personId = event.pathParameters?.id ?? '';
  const payee = await getPayee(me, personId);
  const pk = keys.user(me);

  // Theirs if it names this payee, or (for someone on Kosh) their user.
  const withThem = (item: { counterparty: { id: string }; otherUserId?: string }) =>
    item.counterparty.id === payee.id || (payee.userId !== undefined && item.otherUserId === payee.userId);

  const [transactions, requests] = await Promise.all([
    queryAll<TransactionItem>(pk, 'TXN#'),
    queryAll<RequestItem>(pk, 'REQ#'),
  ]);
  const items = [
    ...transactions.filter(withThem).map((t) => ({
      date: t.createdAt,
      dto: { type: 'transaction', transaction: toTransaction(t), request: null },
    })),
    ...requests.filter(withThem).map((r) => ({
      date: r.createdAt,
      dto: { type: 'request', transaction: null, request: toRequest(r) },
    })),
  ];
  items.sort((a, b) => b.date.localeCompare(a.date));
  return json(200, items.map((i) => i.dto));
}
