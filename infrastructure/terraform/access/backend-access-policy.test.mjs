import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {test} from 'node:test';
const read=name=>readFileSync(new URL(name,import.meta.url),'utf8');
const render=text=>text.replaceAll('<YOUR_ACCOUNT>','111122223333').replaceAll('<YOUR_IMAGES_BUCKET>','residencia-test-images').replaceAll('<YOUR_STATE_BUCKET>','residencia-test-state');
const policy=JSON.parse(read('backend-permissions-policy.json'));

test('provisionador backend tem escrita limitada e não é a role de leitura',()=>{
  const actions=policy.Statement.filter(s=>s.Effect==='Allow').flatMap(s=>[s.Action].flat());
  assert.ok(actions.includes('dynamodb:CreateTable'));
  assert.ok(actions.includes('lambda:CreateFunction'));
  assert.ok(actions.includes('iam:CreateRole'));
  assert.ok(!actions.includes('iam:CreatePolicyVersion'));
  const creation=policy.Statement.find(s=>s.Sid==='CreateOnlyBoundedRuntimeRoles');
  assert.match(creation.Resource,/role\/residencia\/runtime\/residencia-f06-/);
  assert.ok(creation.Condition.ArnEquals['iam:PermissionsBoundary'].endsWith('/ResidenciaBackendRuntimeBoundary'));
  const boundary=JSON.parse(read('backend-runtime-boundary.json'));
  assert.ok(!boundary.Statement.some(s=>[s.Action].flat().some(a=>a.startsWith('iam:'))));
});

test('AWS valida as policies e simula os limites administrativos', {skip:!process.env.AWS_VALIDATION_PROFILE},()=>{
  const aws=args=>JSON.parse(execFileSync('aws',[...args,'--profile',process.env.AWS_VALIDATION_PROFILE,'--region','us-east-1','--output','json'],{encoding:'utf8',timeout:60000}));
  for(const file of ['backend-permissions-policy.json','backend-runtime-boundary.json']) {
    const result=aws(['accessanalyzer','validate-policy','--policy-type','IDENTITY_POLICY','--policy-document',render(read(file))]);
    assert.deepEqual(result.findings.filter(f=>f.findingType==='ERROR'),[],JSON.stringify(result.findings));
  }
  const context=(key,value)=>({ContextKeyName:key,ContextKeyType:'string',ContextKeyValues:[value]});
  const simulate=(action,resource,contexts=[])=>aws(['iam','simulate-custom-policy','--policy-input-list',render(JSON.stringify(policy)),'--action-names',action,'--resource-arns',resource,...(contexts.length?['--context-entries',JSON.stringify(contexts)]:[])]).EvaluationResults[0].EvalDecision;
  const runtime='arn:aws:iam::111122223333:role/residencia/runtime/residencia-f06-catalog';
  const boundary=context('iam:PermissionsBoundary','arn:aws:iam::111122223333:policy/ResidenciaBackendRuntimeBoundary');
  assert.equal(simulate('iam:CreateRole',runtime,[boundary]),'allowed');
  assert.equal(simulate('iam:CreateRole',runtime),'implicitDeny');
  assert.equal(simulate('iam:PutRolePolicy','arn:aws:iam::111122223333:role/ResidenciaBackendTerraformProvisioner'),'implicitDeny');
  assert.equal(simulate('iam:DeleteRolePermissionsBoundary',runtime),'explicitDeny');
  assert.equal(simulate('iam:PassRole',runtime,[context('iam:PassedToService','lambda.amazonaws.com')]),'allowed');
  assert.equal(simulate('iam:PassRole',runtime,[context('iam:PassedToService','ec2.amazonaws.com')]),'implicitDeny');
  assert.equal(simulate('dynamodb:CreateTable','arn:aws:dynamodb:us-east-1:111122223333:table/residencia-f06-test'),'allowed');
  assert.equal(simulate('dynamodb:CreateTable','arn:aws:dynamodb:us-east-1:111122223333:table/production'),'implicitDeny');
  assert.equal(simulate('s3:PutObject','arn:aws:s3:::residencia-test-state/residencia-foundation/02-backend-stack.tfstate'),'allowed');
  assert.equal(simulate('s3:PutObject','arn:aws:s3:::residencia-test-state/residencia-foundation/01-frontend-stack.tfstate'),'implicitDeny');
});
