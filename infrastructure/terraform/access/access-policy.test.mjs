import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {test} from 'node:test';

const load=name=>JSON.parse(readFileSync(new URL(name,import.meta.url),'utf8'));
const policy=load('permissions-policy.json');
const statement=id=>policy.Statement.find(s=>s.Sid===id);
const values={
  '<YOUR_ACCOUNT>':'111122223333',
  '<YOUR_STATE_BUCKET>':'residencia-test-state',
  '<YOUR_FRONTEND_BUCKET>':'residencia-test-web',
  '<YOUR_HOSTED_ZONE_ID>':'ZTEST',
  '<YOUR_DOMAIN>':'lab.example.com',
};
const rendered=Object.entries(values).reduce((text,[key,value])=>text.replaceAll(key,value),JSON.stringify(policy));

test('trust e origem identificam principal e role específicos',()=>{
  const trust=load('trust-policy.json').Statement[0];
  assert.equal(trust.Principal.AWS,'<YOUR_OPERATOR_ARN>');
  assert.equal(trust.Condition.StringEquals['aws:PrincipalAccount'],'<YOUR_ACCOUNT>');
  assert.equal(trust.Action,'sts:AssumeRole');
  assert.equal(load('operator-policy.json').Statement[0].Resource,'arn:aws:iam::<YOUR_ACCOUNT>:role/ResidenciaTerraformProvisioner');
});

test('sem IAM, outros serviços ou autoampliação; state separado de lock',()=>{
  assert.deepEqual(statement('NoIamAdministrationOrRoleChaining').Action,['iam:*','sts:AssumeRole']);
  for(const s of policy.Statement.filter(s=>s.Effect==='Allow')) {
    for(const action of [s.Action].flat()) {
      assert.match(action,/^(s3|route53|acm|cloudfront):[A-Za-z]+$/);
    }
  }
  assert.ok(!statement('ReadWriteFrontendStateWithoutDeletingIt').Action.includes('s3:DeleteObject'));
  assert.match(statement('TerraformManagesItsOwnLock').Resource,/\.tflock$/);
  assert.deepEqual(statement('ManageOnlyTheTwoLabBuckets').Resource,['arn:aws:s3:::<YOUR_STATE_BUCKET>','arn:aws:s3:::<YOUR_FRONTEND_BUCKET>']);
  assert.equal(statement('ChangeOnlyLabDnsAndCertificateValidation').Resource,'arn:aws:route53:::hostedzone/<YOUR_HOSTED_ZONE_ID>');
  assert.ok(!rendered.includes('<YOUR_'));
});

// Opcional: validação e simulação reais, sem criar role ou infraestrutura.
test('AWS Access Analyzer e IAM: operações permitidas e negadas',{
  skip:!process.env.AWS_VALIDATION_PROFILE,
},()=>{
  const aws=args=>JSON.parse(execFileSync('aws',[...args,'--profile',process.env.AWS_VALIDATION_PROFILE,'--region','us-east-1','--output','json'],{encoding:'utf8',timeout:60000}));
  const validation=aws(['accessanalyzer','validate-policy','--policy-type','IDENTITY_POLICY','--policy-document',rendered]);
  assert.deepEqual(validation.findings.filter(f=>f.findingType==='ERROR'),[],JSON.stringify(validation.findings));
  const context=(key,value)=>({ContextKeyName:key,ContextKeyType:'string',ContextKeyValues:[value]});
  const simulate=(action,resource,contexts=[])=>aws(['iam','simulate-custom-policy','--policy-input-list',rendered,'--action-names',action,'--resource-arns',resource,...(contexts.length?['--context-entries',JSON.stringify(contexts)]:[])]).EvaluationResults[0].EvalDecision;
  const state='arn:aws:s3:::residencia-test-state/residencia-foundation/01-frontend-stack.tfstate';
  assert.equal(simulate('s3:PutObject',state),'allowed');
  assert.equal(simulate('s3:DeleteObject',state),'implicitDeny');
  assert.equal(simulate('s3:DeleteObject',state+'.tflock'),'allowed');
  assert.equal(simulate('s3:PutObject','arn:aws:s3:::another-bucket/index.html'),'implicitDeny');
  assert.equal(simulate('iam:PutRolePolicy','arn:aws:iam::111122223333:role/ResidenciaTerraformProvisioner'),'explicitDeny');
  assert.equal(simulate('sts:AssumeRole','arn:aws:iam::111122223333:role/Admin'),'explicitDeny');
  assert.equal(simulate('rds:CreateDBInstance','arn:aws:rds:us-east-1:111122223333:db:test'),'implicitDeny');
  const dns=[context('route53:ChangeResourceRecordSetsNormalizedRecordNames','lab.example.com'),context('route53:ChangeResourceRecordSetsRecordTypes','A'),context('route53:ChangeResourceRecordSetsActions','UPSERT')];
  assert.equal(simulate('route53:ChangeResourceRecordSets','arn:aws:route53:::hostedzone/ZTEST',dns),'allowed');
  assert.equal(simulate('route53:ChangeResourceRecordSets','arn:aws:route53:::hostedzone/ZOTHER',dns),'implicitDeny');
  dns[0]=context('route53:ChangeResourceRecordSetsNormalizedRecordNames','production.example.com');
  assert.equal(simulate('route53:ChangeResourceRecordSets','arn:aws:route53:::hostedzone/ZTEST',dns),'implicitDeny');
  const project=context('aws:ResourceTag/Project','residencia-foundation-sprint-05');
  const distribution='arn:aws:cloudfront::111122223333:distribution/ETEST';
  assert.equal(simulate('cloudfront:UpdateDistribution',distribution,[project]),'allowed');
  assert.equal(simulate('cloudfront:UpdateDistribution',distribution,[]),'implicitDeny');
  const request=[context('aws:RequestedRegion','us-east-1'),context('aws:RequestTag/Project','residencia-foundation-sprint-05'),context('acm:ValidationMethod','DNS'),context('acm:DomainNames','lab.example.com')];
  assert.equal(simulate('acm:RequestCertificate','*',request),'allowed');
  request[3]=context('acm:DomainNames','production.example.com');
  assert.equal(simulate('acm:RequestCertificate','*',request),'implicitDeny');
  assert.equal(simulate('cloudfront:CreateDistribution','*',[context('aws:RequestTag/Project','residencia-foundation-sprint-05')]),'allowed');
  assert.equal(simulate('cloudfront:CreateDistribution','*',[]),'implicitDeny');
});
