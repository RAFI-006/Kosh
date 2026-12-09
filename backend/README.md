# Kosh backend

AWS CDK app (TypeScript) for Kosh. It will hold Cognito (sign-in), API Gateway,
one Lambda per area (accounts, transfers, payees, …) and DynamoDB.
See [docs/PROJECT.md](../docs/PROJECT.md) for the design.

The stack is `KoshStack`, deployed to `ap-south-1` (Mumbai).

## Layout

| Path | What |
| --- | --- |
| `bin/kosh.ts` | App entry point; creates `KoshStack` |
| `lib/kosh-stack.ts` | The stack |
| `functions/` | Lambda handlers; `functions/shared/` holds auth, DB and HTTP helpers |
| `seed/` | Demo users and history |
| `test/` | Jest tests for the stack |

## Commands

| Command | Does |
| --- | --- |
| `npm run build` | Type-check |
| `npm test` | Run the Jest tests |
| `npx cdk synth` | Produce the CloudFormation template |
| `npx cdk diff` | Compare with what's deployed |
| `npx cdk deploy` | Deploy to your AWS account (real changes) |
