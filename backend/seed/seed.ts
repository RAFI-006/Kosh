// Seeds the deployed stack with the demo bank: Rafi, Amit, Priya and Rahul.
//
//   npm run seed
//
// Plays the bank branch: opens each customer in Cognito (username + password)
// and their accounts, payees and history in DynamoDB under USER#<sub>, where
// <sub> is the id Cognito gave them. That `sub` is what links a sign-in to
// its data: the Lambdas read it from the token.
//
// Safe to run again: it resets the demo. Users are kept (same sub), passwords
// are set again, and everything under each user's USER#<sub> is replaced, so
// payees, transfers and requests made while playing are wiped.
//
// Uses your AWS CLI credentials, which must be allowed to manage the user
// pool and write the table. The app can never do this.

import { randomBytes, randomUUID } from 'node:crypto';
import { CloudFormationClient, DescribeStacksCommand } from '@aws-sdk/client-cloudformation';
import {
  AdminCreateUserCommand,
  AdminGetUserCommand,
  AdminSetUserPasswordCommand,
  CognitoIdentityProviderClient,
  UserNotFoundException,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { BatchWriteCommand, DynamoDBDocumentClient, QueryCommand } from '@aws-sdk/lib-dynamodb';
import { keys } from '../functions/shared/keys';
import type { PayeeItem, Person, RequestItem, TransactionItem } from '../functions/shared/types';

const REGION = 'ap-south-1';
const STACK = 'KoshStack';
// One password for all four demo users. Must meet the pool's policy:
// 8+ characters, upper case, lower case and a digit.
const PASSWORD = process.env.KOSH_DEMO_PASSWORD ?? 'Kosh1234';
// Every demo account is at Kosh's one (made-up) branch.
const KOSH_IFSC = 'KOSH0000001';

// MARK: - The demo bank

type DemoAccount = { id: string; name: string; kind: 'savings' | 'current'; number: string; balancePaise: number };
type DemoUser = { handle: string; name: string; phone: string; accounts: DemoAccount[] };

const users: DemoUser[] = [
  {
    handle: 'rafi',
    name: 'Rafi Uddin',
    phone: '+919800000001',
    accounts: [
      { id: 'a1', name: 'Savings', kind: 'savings', number: '10010000004821', balancePaise: 12_550_000 },
      { id: 'a2', name: 'Current', kind: 'current', number: '10010000007390', balancePaise: 4_200_000 },
    ],
  },
  {
    handle: 'amit',
    name: 'Amit Shah',
    phone: '+919800000002',
    accounts: [{ id: 'a1', name: 'Savings', kind: 'savings', number: '10020000007890', balancePaise: 3_450_000 }],
  },
  {
    handle: 'priya',
    name: 'Priya Nair',
    phone: '+919800000003',
    accounts: [{ id: 'a1', name: 'Savings', kind: 'savings', number: '10030000006789', balancePaise: 8_900_000 }],
  },
  {
    handle: 'rahul',
    name: 'Rahul Verma',
    phone: '+919800000004',
    accounts: [{ id: 'a1', name: 'Savings', kind: 'savings', number: '10040000008901', balancePaise: 1_275_000 }],
  },
];

// Rafi's history, the same as the app's MockServer, newest first:
// [hours ago, Rafi's account, direction for Rafi, paise, the other person, note].
// Each one is also written to the other person's history, the other way round.
const history: [number, string, 'sent' | 'received', number, string, string | null][] = [
  [2, 'a1', 'sent', 50_000, 'amit', 'Dinner'],
  [5, 'a1', 'received', 120_000, 'priya', 'Concert tickets'],
  [20, 'a1', 'sent', 35_000, 'rahul', 'Chai and samosa'],
  [26, 'a2', 'received', 1_500_000, 'amit', 'Laptop share'],
  [30, 'a1', 'sent', 80_000, 'priya', null],
  [48, 'a1', 'sent', 220_000, 'rahul', 'Weekend trip fuel'],
  [52, 'a1', 'received', 45_000, 'amit', 'Movie'],
  [70, 'a2', 'sent', 600_000, 'priya', 'Rent split'],
  [75, 'a1', 'sent', 18_000, 'amit', 'Coffee'],
  [96, 'a1', 'received', 250_000, 'rahul', 'Paid back'],
  [100, 'a1', 'sent', 95_000, 'priya', 'Groceries'],
  [120, 'a1', 'sent', 40_000, 'amit', null],
  [144, 'a2', 'received', 300_000, 'priya', 'Freelance work'],
  [150, 'a1', 'sent', 65_000, 'rahul', 'Birthday gift'],
  [170, 'a1', 'received', 20_000, 'amit', 'Auto fare'],
  [200, 'a1', 'sent', 150_000, 'priya', 'Electricity bill'],
  [230, 'a1', 'sent', 30_000, 'rahul', 'Lunch'],
  [260, 'a2', 'sent', 450_000, 'amit', 'Phone EMI'],
  [300, 'a1', 'received', 75_000, 'priya', 'Dinner split'],
  [340, 'a1', 'sent', 12_000, 'amit', 'Snacks'],
  [400, 'a1', 'sent', 500_000, 'rahul', 'Goa booking'],
  [460, 'a1', 'received', 100_000, 'amit', 'Cricket kit'],
  [520, 'a2', 'sent', 85_000, 'priya', 'Books'],
  [600, 'a1', 'received', 2_000_000, 'rahul', 'Bike sale'],
];

// Requests as Rafi sees them: [hours ago, direction for Rafi, the other person, paise, note, status].
const requests: [number, 'incoming' | 'outgoing', string, number, string | null, 'pending' | 'paid' | 'declined'][] = [
  [3, 'incoming', 'priya', 80_000, 'Movie tickets', 'pending'],
  [10, 'outgoing', 'rahul', 120_000, 'Cab share', 'pending'],
  [60, 'incoming', 'amit', 25_000, 'Pizza', 'paid'],
  [200, 'incoming', 'rahul', 300_000, null, 'declined'],
];

// MARK: - Run

async function main() {
  const outputs = await stackOutputs();
  const table = outputs.TableName;
  const userPoolId = outputs.UserPoolId;
  console.log(`Table:     ${table}\nUser pool: ${userPoolId}\n`);

  const cognito = new CognitoIdentityProviderClient({ region: REGION });
  const db = DynamoDBDocumentClient.from(new DynamoDBClient({ region: REGION }), {
    marshallOptions: { removeUndefinedValues: true },
  });

  // 1. Cognito: each user exists, with the demo password. Collect their subs.
  const sub = new Map<string, string>();
  for (const user of users) {
    const id = await ensureUser(cognito, userPoolId, user.handle);
    sub.set(user.handle, id);
    console.log(`✓ ${user.handle.padEnd(6)} sub ${id}`);
  }
  const userId = (handle: string) => sub.get(handle)!;
  const userOf = (handle: string) => users.find((u) => u.handle === handle)!;

  // 2. Clear each user's partition, so a re-run doesn't duplicate anything.
  for (const user of users) {
    const removed = await clearPartition(db, table, keys.user(userId(user.handle)));
    if (removed > 0) console.log(`  cleared ${removed} old items for ${user.handle}`);
  }

  // 3. Build every item.
  const items: Record<string, unknown>[] = [];
  const now = Date.now();
  const ago = (hours: number) => new Date(now - hours * 3_600_000).toISOString();

  // How `viewer` sees `other`: as their payee. Every demo user has the
  // other three as payees, with id payee-<handle>.
  const personFor = (other: string): Person => {
    const o = userOf(other);
    const account = o.accounts[0];
    return {
      id: `payee-${o.handle}`,
      name: o.name,
      handle: o.handle,
      accountLastFour: account.number.slice(-4),
      ifsc: KOSH_IFSC,
    };
  };

  for (const user of users) {
    const pk = keys.user(userId(user.handle));

    items.push({ PK: pk, SK: keys.profile, name: user.name, handle: user.handle, phone: user.phone });

    for (const account of user.accounts) {
      items.push({
        PK: pk,
        SK: keys.account(account.id),
        id: account.id,
        name: account.name,
        kind: account.kind,
        lastFour: account.number.slice(-4),
        balancePaise: account.balancePaise,
      });
      // Outside any user: lets "add payee by account number + IFSC" find them.
      items.push({
        ...keys.accountNumber(KOSH_IFSC, account.number),
        userId: userId(user.handle),
        accountId: account.id,
      });
    }

    // The other three, as payees, added 30 days ago (a minute apart, to keep their order).
    users
      .filter((o) => o.handle !== user.handle)
      .forEach((o, index) => {
        const payee: PayeeItem = {
          id: `payee-${o.handle}`,
          name: o.name,
          accountNumber: o.accounts[0].number,
          ifsc: KOSH_IFSC,
          createdAt: ago(30 * 24 - index / 60),
          userId: userId(o.handle),
          accountId: o.accounts[0].id,
          handle: o.handle,
          phone: o.phone,
        };
        items.push({ PK: pk, SK: keys.payee(payee.id), ...payee });
        // The guard that stops the same account being added twice.
        items.push({ PK: pk, SK: keys.payeeKey(KOSH_IFSC, payee.accountNumber), payeeId: payee.id, name: payee.name });
      });
  }

  // History: one item for Rafi, and the mirror image for the other person.
  const rafi = 'rafi';
  for (const [hours, rafiAccount, direction, amountPaise, other, note] of history) {
    const createdAt = ago(hours);
    const reference = `KSH-${randomBytes(3).toString('hex').toUpperCase()}`;
    const mine: TransactionItem = {
      id: randomUUID(),
      reference,
      accountId: rafiAccount,
      direction,
      amountPaise,
      counterparty: personFor(other),
      note,
      createdAt,
      otherUserId: userId(other),
    };
    const theirs: TransactionItem = {
      ...mine,
      id: randomUUID(),
      accountId: userOf(other).accounts[0].id,
      direction: direction === 'sent' ? 'received' : 'sent',
      counterparty: personFor(rafi),
      otherUserId: userId(rafi),
    };
    items.push({ PK: keys.user(userId(rafi)), SK: keys.transaction(createdAt, mine.id), ...mine });
    items.push({ PK: keys.user(userId(other)), SK: keys.transaction(createdAt, theirs.id), ...theirs });
  }

  // Requests: one copy each, same id (like functions/requests does).
  for (const [hours, direction, other, amountPaise, note, status] of requests) {
    const shared = { id: randomUUID(), amountPaise, note, status, createdAt: ago(hours) };
    const mine: RequestItem = { ...shared, direction, counterparty: personFor(other), otherUserId: userId(other) };
    const theirs: RequestItem = {
      ...shared,
      direction: direction === 'incoming' ? 'outgoing' : 'incoming',
      counterparty: personFor(rafi),
      otherUserId: userId(rafi),
    };
    items.push({ PK: keys.user(userId(rafi)), SK: keys.request(shared.id), ...mine });
    items.push({ PK: keys.user(userId(other)), SK: keys.request(shared.id), ...theirs });
  }

  // 4. Write them all.
  await writeAll(db, table, items);
  console.log(`\n✓ wrote ${items.length} items`);
  console.log(`\nSign in as rafi, amit, priya or rahul with password ${PASSWORD}`);
}

// MARK: - Helpers

// The stack's outputs (TableName, UserPoolId, …) by name.
async function stackOutputs(): Promise<Record<string, string>> {
  const cf = new CloudFormationClient({ region: REGION });
  const { Stacks } = await cf.send(new DescribeStacksCommand({ StackName: STACK }));
  const outputs: Record<string, string> = {};
  for (const o of Stacks?.[0]?.Outputs ?? []) {
    if (o.OutputKey && o.OutputValue) outputs[o.OutputKey] = o.OutputValue;
  }
  for (const name of ['TableName', 'UserPoolId']) {
    if (!outputs[name]) throw new Error(`Stack ${STACK} has no ${name} output. Deploy it first.`);
  }
  return outputs;
}

// Creates the user if they don't exist (no welcome email), sets the demo
// password as permanent (no "change your password" on first sign-in),
// and returns their sub.
async function ensureUser(cognito: CognitoIdentityProviderClient, userPoolId: string, username: string) {
  let attributes;
  try {
    ({ UserAttributes: attributes } = await cognito.send(
      new AdminGetUserCommand({ UserPoolId: userPoolId, Username: username }),
    ));
  } catch (error) {
    if (!(error instanceof UserNotFoundException)) throw error;
    const { User } = await cognito.send(
      new AdminCreateUserCommand({ UserPoolId: userPoolId, Username: username, MessageAction: 'SUPPRESS' }),
    );
    attributes = User?.Attributes;
  }
  await cognito.send(
    new AdminSetUserPasswordCommand({ UserPoolId: userPoolId, Username: username, Password: PASSWORD, Permanent: true }),
  );
  const sub = attributes?.find((a) => a.Name === 'sub')?.Value;
  if (!sub) throw new Error(`Cognito returned no sub for ${username}`);
  return sub;
}

// Deletes every item in one partition. Returns how many.
async function clearPartition(db: DynamoDBDocumentClient, table: string, pk: string): Promise<number> {
  const found: Record<string, unknown>[] = [];
  let startKey: Record<string, unknown> | undefined;
  do {
    const page = await db.send(
      new QueryCommand({
        TableName: table,
        KeyConditionExpression: 'PK = :pk',
        ExpressionAttributeValues: { ':pk': pk },
        ProjectionExpression: 'PK, SK',
        ExclusiveStartKey: startKey,
      }),
    );
    found.push(...(page.Items ?? []));
    startKey = page.LastEvaluatedKey;
  } while (startKey);
  await batch(db, table, found.map((Key) => ({ DeleteRequest: { Key } })));
  return found.length;
}

async function writeAll(db: DynamoDBDocumentClient, table: string, items: Record<string, unknown>[]) {
  await batch(db, table, items.map((Item) => ({ PutRequest: { Item } })));
}

// DynamoDB takes at most 25 writes per batch, and may hand some back
// ("unprocessed") when busy: send those again.
type WriteRequest = { PutRequest?: { Item: Record<string, unknown> }; DeleteRequest?: { Key: Record<string, unknown> } };
async function batch(db: DynamoDBDocumentClient, table: string, requests: WriteRequest[]) {
  for (let i = 0; i < requests.length; i += 25) {
    let pending = requests.slice(i, i + 25);
    while (pending.length > 0) {
      const { UnprocessedItems } = await db.send(new BatchWriteCommand({ RequestItems: { [table]: pending } }));
      pending = (UnprocessedItems?.[table] ?? []) as WriteRequest[];
      if (pending.length > 0) await new Promise((r) => setTimeout(r, 200));
    }
  }
}

main().catch((error) => {
  console.error(`\n✗ ${error.name ?? 'Error'}: ${error.message}`);
  process.exit(1);
});
