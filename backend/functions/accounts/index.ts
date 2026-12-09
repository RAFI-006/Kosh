import { QueryCommand } from '@aws-sdk/lib-dynamodb';
import { userId } from '../shared/auth';
import { db, keys, TABLE } from '../shared/db';
import { handle, json } from '../shared/http';

// GET /accounts: the signed-in user's accounts and balances.
// Shape matches the app's AccountDTO. Only the last four digits leave the backend.
export const handler = handle(async (event) => {
  const id = userId(event);
  const { Items = [] } = await db.send(
    new QueryCommand({
      TableName: TABLE,
      KeyConditionExpression: 'PK = :pk AND begins_with(SK, :sk)',
      ExpressionAttributeValues: { ':pk': keys.user(id), ':sk': 'ACCOUNT#' },
    }),
  );

  return json(
    200,
    Items.map((item) => ({
      id: item.id,
      name: item.name,
      kind: item.kind, // "savings" | "current"
      lastFour: item.lastFour,
      balancePaise: item.balancePaise,
    })),
  );
});
