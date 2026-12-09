import * as path from 'node:path';
import * as cdk from 'aws-cdk-lib/core';
import * as apigw from 'aws-cdk-lib/aws-apigatewayv2';
import { HttpUserPoolAuthorizer } from 'aws-cdk-lib/aws-apigatewayv2-authorizers';
import { HttpLambdaIntegration } from 'aws-cdk-lib/aws-apigatewayv2-integrations';
import * as cognito from 'aws-cdk-lib/aws-cognito';
import * as dynamodb from 'aws-cdk-lib/aws-dynamodb';
import * as lambda from 'aws-cdk-lib/aws-lambda';
import { NodejsFunction } from 'aws-cdk-lib/aws-lambda-nodejs';
import * as logs from 'aws-cdk-lib/aws-logs';
import { Construct } from 'constructs';

// Kosh backend. Built up one piece at a time:
//   1. DynamoDB table   (data)
//   2. Cognito          (who the users are, sign-in)
//   3. Lambdas + HTTP API
export class KoshStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props?: cdk.StackProps) {
    super(scope, id, props);

    // The one table for everything. The key layout (USER#<id> / ACCOUNT#…,
    // TXN#…, PAYEE#…) is described in functions/shared/db.ts.
    const table = new dynamodb.TableV2(this, 'Table', {
      partitionKey: { name: 'PK', type: dynamodb.AttributeType.STRING },
      sortKey: { name: 'SK', type: dynamodb.AttributeType.STRING },
      // Pay per request (the TableV2 default): no cost while idle.
      billing: dynamodb.Billing.onDemand(),
      // DynamoDB deletes items whose `expiresAt` (epoch seconds) has passed.
      // Used by Idempotency-Key records, kept for 7 days (functions/shared/money.ts).
      timeToLiveAttribute: 'expiresAt',
      // Demo data only: `cdk destroy` deletes the table too, so nothing is
      // left behind costing money. A real bank would use RETAIN.
      removalPolicy: cdk.RemovalPolicy.DESTROY,
    });

    // Who the users are. Like a bank, nobody signs themselves up: the seed
    // script creates the demo users (Rafi, Amit, Priya, Rahul) and sets their
    // passwords. Each user gets a fixed id, `sub`, which is the <id> in
    // USER#<id> in the table: that's how a login finds its data.
    const userPool = new cognito.UserPool(this, 'UserPool', {
      selfSignUpEnabled: false,
      // Sign in with the handle, e.g. "rafi".
      signInAliases: { username: true },
      signInCaseSensitive: false,
      passwordPolicy: {
        minLength: 8,
        requireLowercase: true,
        requireUppercase: true,
        requireDigits: true,
        requireSymbols: false,
      },
      // No emails or SMS: a forgotten password is reset by the admin (the seed script).
      accountRecovery: cognito.AccountRecovery.NONE,
      // Lite: the cheapest plan; free for the first 10,000 monthly users.
      featurePlan: cognito.FeaturePlan.LITE,
      removalPolicy: cdk.RemovalPolicy.DESTROY,
    });

    // The iOS app's entry into the user pool. The app shows its own
    // username/password screen and sends them to Cognito (USER_PASSWORD_AUTH,
    // over HTTPS). A phone app can't keep a secret, so there is none.
    const appClient = userPool.addClient('IosClient', {
      generateSecret: false,
      authFlows: { userPassword: true },
      // No hosted web login page: the app has its own screen.
      disableOAuth: true,
      // Short-lived pass for API calls; the long-lived refresh token gets a new
      // one silently. After 30 days the user types the password again.
      accessTokenValidity: cdk.Duration.minutes(15),
      idTokenValidity: cdk.Duration.minutes(15),
      refreshTokenValidity: cdk.Duration.days(30),
      // Sign out can kill the refresh token on the server, not just on the phone.
      enableTokenRevocation: true,
      // "Wrong username or password" either way: don't reveal which usernames exist.
      preventUserExistenceErrors: true,
    });

    // The code that answers API calls: one Lambda per area, built from
    // functions/<name>/index.ts.
    const profileFn = this.lambda('Profile', 'profile', table);
    const accountsFn = this.lambda('Accounts', 'accounts', table);
    const transactionsFn = this.lambda('Transactions', 'transactions', table);
    const peopleFn = this.lambda('People', 'people', table);
    const payeesFn = this.lambda('Payees', 'payees', table);
    const transfersFn = this.lambda('Transfers', 'transfers', table);
    const requestsFn = this.lambda('Requests', 'requests', table);

    // Each Lambda may touch only what it needs. These only read...
    for (const fn of [profileFn, accountsFn, transactionsFn, peopleFn]) table.grantReadData(fn);
    // ...and these write: new payees, money moving, requests changing status.
    for (const fn of [payeesFn, transfersFn, requestsFn]) table.grantReadWriteData(fn);

    // The front door. API Gateway checks the token on every call before any
    // Lambda runs: it must be signed by this user pool, issued to the iOS app
    // client, and not expired. No token or a bad one gets 401 right here.
    // The Lambda then trusts the token's `sub` as the user id (shared/auth.ts).
    const api = new apigw.HttpApi(this, 'Api', {
      defaultAuthorizer: new HttpUserPoolAuthorizer('CognitoAuthorizer', userPool, {
        userPoolClients: [appClient],
      }),
    });

    // Route → Lambda. Each Lambda gets permission for API Gateway to call it.
    const routes: [apigw.HttpMethod, string, NodejsFunction][] = [
      [apigw.HttpMethod.GET, '/me', profileFn],
      [apigw.HttpMethod.GET, '/accounts', accountsFn],
      [apigw.HttpMethod.GET, '/transactions', transactionsFn],
      [apigw.HttpMethod.GET, '/payees', payeesFn],
      [apigw.HttpMethod.POST, '/payees', payeesFn],
      [apigw.HttpMethod.GET, '/people', peopleFn],
      [apigw.HttpMethod.GET, '/people/{id}/activity', peopleFn],
      [apigw.HttpMethod.POST, '/transfers', transfersFn],
      [apigw.HttpMethod.GET, '/requests', requestsFn],
      [apigw.HttpMethod.POST, '/requests', requestsFn],
      [apigw.HttpMethod.POST, '/requests/{id}/pay', requestsFn],
      [apigw.HttpMethod.POST, '/requests/{id}/decline', requestsFn],
    ];
    // One integration per Lambda, shared by its routes.
    const integrations = new Map<NodejsFunction, HttpLambdaIntegration>();
    for (const [method, routePath, fn] of routes) {
      if (!integrations.has(fn)) {
        integrations.set(fn, new HttpLambdaIntegration(`${fn.node.id}Integration`, fn));
      }
      api.addRoutes({ methods: [method], path: routePath, integration: integrations.get(fn)! });
    }

    // Printed after `cdk deploy`. The seed script needs the table and pool;
    // the iOS app's Config.xcconfig needs the pool and client ids.
    new cdk.CfnOutput(this, 'TableName', { value: table.tableName });
    new cdk.CfnOutput(this, 'UserPoolId', { value: userPool.userPoolId });
    new cdk.CfnOutput(this, 'UserPoolClientId', { value: appClient.userPoolClientId });
    new cdk.CfnOutput(this, 'ApiUrl', { value: api.apiEndpoint });
    // The same without "https://", the way Config.xcconfig wants KOSH_API_HOST.
    new cdk.CfnOutput(this, 'ApiHost', { value: cdk.Fn.select(2, cdk.Fn.split('/', api.apiEndpoint)) });
  }

  // One Lambda from functions/<folder>/index.ts. At synth time esbuild bundles
  // the handler, functions/shared and the npm packages it imports (like zod)
  // into one small file. The AWS SDK is left out: Lambda's Node runtime has it.
  private lambda(id: string, folder: string, table: dynamodb.TableV2): NodejsFunction {
    return new NodejsFunction(this, id, {
      entry: path.join(__dirname, '..', 'functions', folder, 'index.ts'),
      handler: 'handler',
      runtime: lambda.Runtime.NODEJS_24_X,
      // ARM (Graviton) is about 20% cheaper than x86 for the same work.
      architecture: lambda.Architecture.ARM_64,
      memorySize: 256,
      timeout: cdk.Duration.seconds(10),
      // db.ts reads this to know which table to use.
      environment: { TABLE_NAME: table.tableName },
      bundling: { minify: true, sourceMap: true },
      // Errors and console.log go to CloudWatch; keep them a month.
      logGroup: new logs.LogGroup(this, `${id}Logs`, {
        retention: logs.RetentionDays.ONE_MONTH,
        removalPolicy: cdk.RemovalPolicy.DESTROY,
      }),
    });
  }
}
