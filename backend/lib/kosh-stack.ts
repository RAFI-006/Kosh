import * as cdk from 'aws-cdk-lib/core';
import { Construct } from 'constructs';

// Kosh backend: Cognito, API Gateway, Lambda and DynamoDB will be added here.
export class KoshStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props?: cdk.StackProps) {
    super(scope, id, props);
  }
}
