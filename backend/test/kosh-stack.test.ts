import * as cdk from 'aws-cdk-lib/core';
import { Template } from 'aws-cdk-lib/assertions';
import { KoshStack } from '../lib/kosh-stack';

test('KoshStack synthesizes', () => {
  const app = new cdk.App();
  const stack = new KoshStack(app, 'TestStack');
  expect(() => Template.fromStack(stack)).not.toThrow();
});
