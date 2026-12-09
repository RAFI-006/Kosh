import * as cdk from 'aws-cdk-lib/core';
import { Match, Template } from 'aws-cdk-lib/assertions';
import { KoshStack } from '../lib/kosh-stack';

const template = Template.fromStack(new KoshStack(new cdk.App(), 'TestStack'));

test('has one table with PK/SK keys, on-demand billing and TTL on expiresAt', () => {
  template.resourceCountIs('AWS::DynamoDB::GlobalTable', 1);
  template.hasResourceProperties('AWS::DynamoDB::GlobalTable', {
    KeySchema: [
      { AttributeName: 'PK', KeyType: 'HASH' },
      { AttributeName: 'SK', KeyType: 'RANGE' },
    ],
    BillingMode: 'PAY_PER_REQUEST',
    TimeToLiveSpecification: { AttributeName: 'expiresAt', Enabled: true },
  });
});

test('user pool: no self sign-up, sign in with username', () => {
  template.resourceCountIs('AWS::Cognito::UserPool', 1);
  template.hasResourceProperties('AWS::Cognito::UserPool', {
    AdminCreateUserConfig: { AllowAdminCreateUserOnly: true },
    UsernameConfiguration: { CaseSensitive: false },
  });
});

test('app client: no secret, password sign-in only, short access tokens', () => {
  template.resourceCountIs('AWS::Cognito::UserPoolClient', 1);
  template.hasResourceProperties('AWS::Cognito::UserPoolClient', {
    GenerateSecret: false,
    ExplicitAuthFlows: ['ALLOW_USER_PASSWORD_AUTH', 'ALLOW_REFRESH_TOKEN_AUTH'],
    AllowedOAuthFlowsUserPoolClient: false,
    AccessTokenValidity: 15,
    RefreshTokenValidity: 43200, // 30 days, in minutes
    EnableTokenRevocation: true,
    PreventUserExistenceErrors: 'ENABLED',
  });
});

test('seven Lambdas, each told which table to use', () => {
  template.resourcePropertiesCountIs(
    'AWS::Lambda::Function',
    {
      Runtime: 'nodejs24.x',
      Architectures: ['arm64'],
      Environment: { Variables: { TABLE_NAME: Match.anyValue() } },
    },
    7,
  );
});

// Policies are named after the Lambda's role, e.g. ProfileServiceRoleDefaultPolicy….
function dynamoActions(lambdaId: string): string[] {
  const policies = template.findResources('AWS::IAM::Policy');
  return Object.entries(policies)
    .filter(([logicalId]) => logicalId.startsWith(`${lambdaId}ServiceRole`))
    .flatMap(([, p]: [string, any]) =>
      p.Properties.PolicyDocument.Statement.flatMap((s: any) => [s.Action].flat()),
    )
    .filter((a: string) => a.startsWith('dynamodb:'));
}

test('read-only Lambdas may only read the table', () => {
  for (const id of ['Profile', 'Accounts', 'Transactions', 'People']) {
    const actions = dynamoActions(id);
    expect(actions.length).toBeGreaterThan(0);
    for (const write of ['dynamodb:PutItem', 'dynamodb:UpdateItem', 'dynamodb:DeleteItem']) {
      expect(actions).not.toContain(write);
    }
  }
});

test('payees, transfers and requests may write', () => {
  for (const id of ['Payees', 'Transfers', 'Requests']) {
    expect(dynamoActions(id)).toContain('dynamodb:PutItem');
  }
});

test('every API route the app calls', () => {
  const all = [
    'GET /me', 'GET /accounts', 'GET /transactions',
    'GET /payees', 'POST /payees', 'GET /people', 'GET /people/{id}/activity',
    'POST /transfers',
    'GET /requests', 'POST /requests', 'POST /requests/{id}/pay', 'POST /requests/{id}/decline',
  ];
  template.resourceCountIs('AWS::ApiGatewayV2::Route', all.length);
  for (const route of all) {
    template.hasResourceProperties('AWS::ApiGatewayV2::Route', { RouteKey: route });
  }
});

test('every route needs a Cognito token', () => {
  template.hasResourceProperties('AWS::ApiGatewayV2::Authorizer', {
    AuthorizerType: 'JWT',
    IdentitySource: ['$request.header.Authorization'],
  });
  const routes = Object.values(template.findResources('AWS::ApiGatewayV2::Route'));
  expect(routes.length).toBeGreaterThan(0);
  for (const route of routes) {
    expect((route as any).Properties.AuthorizationType).toBe('JWT');
  }
});
