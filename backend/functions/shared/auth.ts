import type { APIGatewayProxyEventV2WithJWTAuthorizer } from 'aws-lambda';
import { ApiError } from './http';

export type AuthedEvent = APIGatewayProxyEventV2WithJWTAuthorizer;

// The signed-in user's id: the `sub` claim of the Cognito token.
// API Gateway has already checked the token, so the claim can be trusted.
// Never take a user id from the path, query or body.
export function userId(event: AuthedEvent): string {
  const sub = event.requestContext.authorizer?.jwt?.claims?.sub;
  if (typeof sub !== 'string' || sub === '') {
    throw new ApiError(401, 'unauthorized', 'Sign in again.');
  }
  return sub;
}
