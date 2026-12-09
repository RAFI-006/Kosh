// The JSON the app reads. Each type matches a DTO in ios/Packages/KoshData.

// PersonDTO: a payee, or the other side of a transaction or request.
export type Person = {
  id: string;
  name: string;
  handle: string | null; // only for people on Kosh
  accountLastFour: string | null;
  ifsc: string | null;
};

// TransactionDTO
export type Transaction = {
  id: string;
  reference: string;
  accountId: string;
  direction: 'sent' | 'received';
  amountPaise: number;
  counterparty: Person;
  note: string | null;
  createdAt: string; // ISO 8601
};

// PaymentRequestDTO
export type PaymentRequest = {
  id: string;
  direction: 'incoming' | 'outgoing';
  counterparty: Person;
  amountPaise: number;
  note: string | null;
  status: 'pending' | 'paid' | 'declined';
  createdAt: string;
};

// What's stored. Internal fields never go to the app.
export type PayeeItem = {
  id: string;
  name: string;
  accountNumber: string; // full number: needed to pay, never sent to the app
  ifsc: string;
  createdAt: string;
  // Set when the account belongs to someone on Kosh.
  userId?: string;
  accountId?: string;
  handle?: string;
  phone?: string;
};

export type TransactionItem = Transaction & { otherUserId?: string };
export type RequestItem = PaymentRequest & { otherUserId: string };

export function toTransaction(item: TransactionItem): Transaction {
  const { id, reference, accountId, direction, amountPaise, counterparty, note, createdAt } = item;
  return { id, reference, accountId, direction, amountPaise, counterparty, note, createdAt };
}

export function toRequest(item: RequestItem): PaymentRequest {
  const { id, direction, counterparty, amountPaise, note, status, createdAt } = item;
  return { id, direction, counterparty, amountPaise, note, status, createdAt };
}
