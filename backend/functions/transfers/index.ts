import { z } from 'zod';
import { userId } from '../shared/auth';
import { ApiError, handle, json, parseBody } from '../shared/http';
import { findIdempotent, moveMoney } from '../shared/money';
import { getPayee, toPerson } from '../shared/people';

const bodySchema = z.object({
  fromAccountId: z.string().min(1),
  payeeId: z.string().min(1),
  amountPaise: z.number(),
  note: z.string().trim().max(100).nullish(),
});

// POST /transfers: send money to one of your payees.
// Needs an Idempotency-Key header (the app sends the draft's id): the same
// key never pays twice, and a retry gets back the first transfer.
// Response matches the app's TransactionDTO.
// Device signatures (docs/PROJECT.md, M4) are not checked yet.
export const handler = handle(async (event) => {
  const me = userId(event);
  const key = event.headers['idempotency-key'];
  if (!key || key.length > 100) {
    throw new ApiError(400, 'missing_idempotency_key', 'Idempotency-Key header is required.');
  }

  const earlier = await findIdempotent(me, key);
  if (earlier) return json(201, earlier);

  const body = parseBody(event, bodySchema, {
    code: 'invalid_body',
    message: 'The request body is missing or malformed.',
  });
  const payee = await getPayee(me, body.payeeId);

  const transaction = await moveMoney({
    fromUserId: me,
    fromAccountId: body.fromAccountId,
    amountPaise: body.amountPaise,
    note: body.note || null,
    to: toPerson(payee),
    toUserId: payee.userId,
    toAccountId: payee.accountId,
    idempotencyKey: key,
  });
  return json(201, transaction);
});
