// The table's key layout, in one place. No AWS imports, so the seed script
// can use it too.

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
