#!/usr/bin/env node
import * as cdk from 'aws-cdk-lib/core';
import { KoshStack } from '../lib/kosh-stack';

const app = new cdk.App();

// Pinned to Mumbai so user and transaction data stay in India.
new KoshStack(app, 'KoshStack', {
  env: { account: process.env.CDK_DEFAULT_ACCOUNT, region: 'ap-south-1' },
});
