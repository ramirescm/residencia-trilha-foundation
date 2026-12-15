import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";

const region = process.env.AWS_REGION || process.env.AWS_DEFAULT_REGION || "us-east-1";
const profile = process.env.AWS_PROFILE;
const account = process.env.CATCH_UP_EXPECTED_ACCOUNT_ID;
const prefix = process.env.CATCH_UP_STACK_PREFIX || "residencia-foundation-catch-up";
const key = "residencia-foundation/02-backend-stack.tfstate";
assert.match(account ?? "", /^\d{12}$/, "Informe CATCH_UP_EXPECTED_ACCOUNT_ID.");

const aws = (...args) => JSON.parse(execFileSync("aws", [
  ...args, "--region", region, ...(profile ? ["--profile", profile] : []), "--output", "json",
], { encoding: "utf8", env: { ...process.env, AWS_PAGER: "" } }));

assert.equal(aws("sts", "get-caller-identity").Account, account);
function component(name, types = null) {
  const stack = prefix + "-s06-" + name;
  const { Stacks: [info] } = aws("cloudformation", "describe-stacks", "--stack-name", stack);
  assert.match(info.StackStatus, /^(CREATE|UPDATE)_COMPLETE$/);
  assert.ok(info.Tags.some(({ Key, Value }) => Key === "Baseline" && Value === "ready-for-sprint-06"));
  const resources = aws("cloudformation", "list-stack-resources", "--stack-name", stack);
  if (types) assert.deepEqual(resources.StackResourceSummaries.map(({ ResourceType }) => ResourceType).sort(), types.sort());
  return { outputs: Object.fromEntries(info.Outputs.map(({ OutputKey, OutputValue }) => [OutputKey, OutputValue])), resources: resources.StackResourceSummaries };
}

const { outputs: state } = component("remote-state", ["AWS::S3::Bucket", "AWS::S3::BucketPolicy"]);
const { outputs: web } = component("web-edge", [
  "AWS::S3::Bucket", "AWS::S3::BucketPolicy", "AWS::CloudFront::Distribution", "AWS::CloudFront::OriginAccessControl",
]);
const { outputs: backend, resources: backendResources } = component("marketplace-backend");
const { outputs: identity } = component("pipeline-identity");
for (const type of ["AWS::ApiGateway::RestApi", "AWS::Cognito::UserPool", "AWS::Lambda::Function", "AWS::SQS::Queue"]) {
  assert.ok(backendResources.some(({ ResourceType }) => ResourceType === type), type);
}
const rds = process.env.CATCH_UP_DATA_SOURCE === "rds";
assert.equal(backendResources.some(({ ResourceType }) => ResourceType === "AWS::RDS::DBInstance"), rds);
assert.equal(backend.DataSource, rds ? "rds" : "dynamodb");
assert.ok(backendResources.some(({ ResourceType }) => ResourceType === "AWS::DynamoDB::Table"));
for (const name of [backend.CatalogFunctionName, backend.OrderApiFunctionName, backend.OrderProcessorFunctionName]) {
  assert.ok(backendResources.some(({ PhysicalResourceId, ResourceType }) => PhysicalResourceId === name && ResourceType === "AWS::Lambda::Function"));
}
assert.match(identity.FrontendDeployRoleArn, /^arn:[^:]+:iam::\d{12}:role\//);
assert.match(identity.BackendDeployRoleArn, /^arn:[^:]+:iam::\d{12}:role\//);
assert.equal(state.StateBucketRegion, region);
assert.equal(state.StateKey, key);
assert.notEqual(state.StateBucketName, web.FrontendBucketName);
assert.equal(aws("s3api", "get-bucket-versioning", "--bucket", state.StateBucketName).Status, "Enabled");
assert.equal(aws("s3api", "get-bucket-encryption", "--bucket", state.StateBucketName)
  .ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm, "AES256");
for (const bucket of [state.StateBucketName, web.FrontendBucketName]) {
  assert.deepEqual(aws("s3api", "get-public-access-block", "--bucket", bucket).PublicAccessBlockConfiguration, {
    BlockPublicAcls: true, IgnorePublicAcls: true, BlockPublicPolicy: true, RestrictPublicBuckets: true,
  });
}
const statePolicy = JSON.parse(aws("s3api", "get-bucket-policy", "--bucket", state.StateBucketName).Policy);
assert.ok(statePolicy.Statement.some(({ Effect, Condition }) => Effect === "Deny" &&
  String(Condition?.Bool?.["aws:SecureTransport"]) === "false"));
const { Distribution: distribution } = aws("cloudfront", "get-distribution", "--id", web.CloudFrontDistributionId);
assert.equal(distribution.Status, "Deployed");
assert.equal(distribution.DistributionConfig.DefaultCacheBehavior.ViewerProtocolPolicy, "redirect-to-https");
assert.ok(distribution.DistributionConfig.Origins.Items.every(({ OriginAccessControlId }) => OriginAccessControlId));
assert.equal(web.FrontendUrl, "https://" + distribution.DomainName);

const page = await fetch(web.FrontendUrl, { signal: AbortSignal.timeout(15000) });
assert.equal(page.status, 200);
const html = await page.text();
const jsPath = html.match(/src="([^"]+\.js)"/)?.[1];
assert.ok(jsPath, "O frontend publicado precisa referenciar o bundle JS.");
const bundle = await fetch(new URL(jsPath, web.FrontendUrl), { signal: AbortSignal.timeout(15000) });
assert.equal(bundle.status, 200);
const js = await bundle.text();
assert.ok(js.includes(backend.ApiUrl), "Bundle deve apontar para a API criada pelo catch-up.");
const api = await fetch(backend.ApiUrl.replace(/\/$/, "") + "/products", { signal: AbortSignal.timeout(15000) });
assert.equal(api.status, 401);
const direct = await fetch("https://" + web.FrontendBucketName + ".s3." + region + ".amazonaws.com/index.html", {
  signal: AbortSignal.timeout(15000),
});
assert.equal(direct.status, 403);
console.log("Sprint 6 validada: state S3, frontend HTTPS apontando para o backend, API protegida, Lambdas e roles IAM.");
