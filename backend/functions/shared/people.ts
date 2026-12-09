import { GetCommand } from '@aws-sdk/lib-dynamodb';
import { db, keys, queryAll, TABLE } from './db';
import { ApiError } from './http';
import type { PayeeItem, Person } from './types';

// The full account number never leaves the backend.
export function toPerson(p: PayeeItem): Person {
  return {
    id: p.id,
    name: p.name,
    handle: p.handle ?? null,
    accountLastFour: p.accountNumber.slice(-4),
    ifsc: p.ifsc,
  };
}

// All of a user's payees, oldest first.
export async function listPayees(userId: string): Promise<PayeeItem[]> {
  const payees = await queryAll<PayeeItem>(keys.user(userId), 'PAYEE#');
  return payees.sort((a, b) => a.createdAt.localeCompare(b.createdAt));
}

export async function getPayee(userId: string, payeeId: string): Promise<PayeeItem> {
  const { Item } = await db.send(
    new GetCommand({ TableName: TABLE, Key: { PK: keys.user(userId), SK: keys.payee(payeeId) } }),
  );
  if (!Item) throw new ApiError(404, 'person_not_found', "That person doesn't exist.");
  return Item as PayeeItem;
}

// How `viewerId` sees `otherId`: as their payee if they have one,
// otherwise by name and handle only.
export async function personAsSeenBy(viewerId: string, otherId: string): Promise<Person> {
  const payee = (await listPayees(viewerId)).find((p) => p.userId === otherId);
  if (payee) return toPerson(payee);

  const { Item } = await db.send(
    new GetCommand({ TableName: TABLE, Key: { PK: keys.user(otherId), SK: keys.profile } }),
  );
  return {
    id: `u-${otherId}`,
    name: Item?.name ?? 'Kosh user',
    handle: Item?.handle ?? null,
    accountLastFour: null,
    ifsc: null,
  };
}
