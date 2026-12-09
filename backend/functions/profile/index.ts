import { GetCommand } from '@aws-sdk/lib-dynamodb';
import { userId } from '../shared/auth';
import { db, keys, TABLE } from '../shared/db';
import { ApiError, handle, json } from '../shared/http';

// GET /me: the signed-in user's profile.
export const handler = handle(async (event) => {
  const id = userId(event);
  const { Item } = await db.send(
    new GetCommand({ TableName: TABLE, Key: { PK: keys.user(id), SK: keys.profile } }),
  );
  if (!Item) throw new ApiError(404, 'profile_not_found', 'No profile for this user.');

  return json(200, {
    id,
    name: Item.name,
    handle: Item.handle ?? null,
    phone: Item.phone ?? null,
  });
});
