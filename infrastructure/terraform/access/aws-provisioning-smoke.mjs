// Teste real e opt-in: cria uma role temporária e UMA tabela; remove ambos.
// node aws-provisioning-smoke.mjs --run --profile <ADMIN_PROFILE> --account <ACCOUNT>
import assert from 'node:assert/strict';
import {execFileSync,spawnSync} from 'node:child_process';
import {existsSync,mkdtempSync,readFileSync,writeFileSync,readdirSync,unlinkSync} from 'node:fs';
import {homedir,tmpdir} from 'node:os';
import {join} from 'node:path';

assert.ok(process.argv.includes('--run'),'Teste real exige --run.');
const argument=name=>process.argv[process.argv.indexOf(name)+1];
assert.ok(process.argv.includes('--profile')&&process.argv.includes('--account'),'Informe --profile e --account explicitamente.');
const admin=argument('--profile');
const account=argument('--account');
assert.match(account,/^\d{12}$/);
const region='us-east-1';
const directory=mkdtempSync(join(tmpdir(),'residencia-role-smoke-'));
const suffix=Date.now().toString(36);
const roleName='ResidenciaBackendSmoke-'+suffix;
const tableName='residencia-f06-smoke-'+suffix;
const profile='residencia-smoke-'+suffix;
const roleArn=`arn:aws:iam::${account}:role/${roleName}`;
const env={...process.env,AWS_REGION:region,AWS_DEFAULT_REGION:region,AWS_PAGER:''};
for(const key of ['AWS_ACCESS_KEY_ID','AWS_SECRET_ACCESS_KEY','AWS_SESSION_TOKEN','AWS_ROLE_ARN','AWS_WEB_IDENTITY_TOKEN_FILE']) delete env[key];
const aws=(args,selected=admin)=>execFileSync('aws',[...args,'--profile',selected,'--region',region,'--output','json'],{env,encoding:'utf8',timeout:60000,stdio:['ignore','pipe','pipe']});
const caller=JSON.parse(aws(['sts','get-caller-identity']));
assert.equal(caller.Account,account,'Conta autenticada diferente da conta autorizada.');
const operator=process.argv.includes('--operator-arn')?argument('--operator-arn'):caller.Arn;
assert.match(operator,new RegExp(`^arn:aws:iam::${account}:(user|role)/`),'Informe --operator-arn IAM se a origem for uma sessão STS/SSO.');
const render=name=>readFileSync(new URL(name,import.meta.url),'utf8')
  .replaceAll('<YOUR_ACCOUNT>',account).replaceAll('<YOUR_OPERATOR_ARN>',operator)
  .replaceAll('<YOUR_STATE_BUCKET>','unused-state-'+suffix)
  .replaceAll('<YOUR_IMAGES_BUCKET>','unused-images-'+suffix);
const trust=render('trust-policy.json');
const policy=render('backend-permissions-policy.json');
writeFileSync(join(directory,'trust.json'),trust);
writeFileSync(join(directory,'permissions.json'),policy);
const originalConfig=env.AWS_CONFIG_FILE||join(homedir(),'.aws/config');
writeFileSync(join(directory,'config'),(existsSync(originalConfig)?readFileSync(originalConfig,'utf8'):'')+`\n[profile ${profile}]\nrole_arn = ${roleArn}\nsource_profile = ${admin}\nrole_session_name = terraform-smoke\nregion = ${region}\n`);
env.AWS_CONFIG_FILE=join(directory,'config');
const hcl=mode=>`terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
provider "aws" {
  region = "${region}"
  profile = "${mode==='profile'?profile:admin}"
  allowed_account_ids = ["${account}"]
${mode==='profile'?'':`  assume_role {
    role_arn = "${roleArn}"
    session_name = "terraform-smoke"
  }`}
}
data "aws_caller_identity" "current" {}
resource "aws_dynamodb_table" "smoke" {
  name = "${tableName}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key = "pk"
  attribute {
    name = "pk"
    type = "S"
  }
  lifecycle {
    precondition {
      condition = can(regex("assumed-role/${roleName}/", data.aws_caller_identity.current.arn))
      error_message = "Terraform precisa usar a role limitada, nunca o administrador."
    }
  }
}
output "terraform_identity" { value = data.aws_caller_identity.current.arn }
`;
const terraform=(args,options={})=>execFileSync('terraform',args,{cwd:directory,env,encoding:'utf8',timeout:180000,stdio:['ignore','pipe','pipe'],...options});
const proof={account,roleArn,tableName,directory,sourceIdentity:caller.Arn,checks:[],cleaned:false};
let roleCreated=false;
let policyAttached=false;
let failure;
try {
  console.log('Criando role temporária:',roleName);
  aws(['iam','create-role','--role-name',roleName,'--assume-role-policy-document',trust,'--max-session-duration','3600']);
  roleCreated=true;
  aws(['iam','put-role-policy','--role-name',roleName,'--policy-name','SmokeProvisioning','--policy-document',policy]);
  policyAttached=true;
  let assumed;
  for(let attempt=0;attempt<12;attempt++) {
    try { assumed=JSON.parse(aws(['sts','get-caller-identity'],profile)); break; }
    catch(error) { if(attempt===11) throw error; await new Promise(resolve=>setTimeout(resolve,2000)); }
  }
  assert.ok(assumed.Arn.includes(`assumed-role/${roleName}/`));
  proof.assumedIdentity=assumed.Arn;
  proof.checks.push('CLI assume a role via profile');
  console.log('Identidade limitada confirmada:',assumed.Arn);
  const denied=spawnSync('aws',['iam','list-roles','--max-items','1','--profile',profile],{env,encoding:'utf8',timeout:60000});
  assert.notEqual(denied.status,0);
  assert.match(denied.stderr,/AccessDenied/);
  proof.checks.push('IAM fora do escopo retorna AccessDenied real');
  writeFileSync(join(directory,'main.tf'),hcl('native'));
  terraform(['fmt']);
  console.log('Inicializando Terraform e revisando plano de UMA tabela.');
  terraform(['init','-input=false','-no-color']);
  terraform(['validate','-no-color']);
  terraform(['plan','-input=false','-out=smoke.tfplan','-no-color']);
  const plan=JSON.parse(terraform(['show','-json','smoke.tfplan']));
  const changes=plan.resource_changes.filter(r=>r.mode==='managed');
  assert.equal(changes.length,1);
  assert.equal(changes[0].address,'aws_dynamodb_table.smoke');
  assert.deepEqual(changes[0].change.actions,['create']);
  console.log(terraform(['apply','-input=false','-no-color','smoke.tfplan']));
  proof.checks.push('Terraform assume_role cria uma tabela real');
  proof.terraformIdentity=JSON.parse(terraform(['output','-json'])).terraform_identity.value;
  assert.ok(proof.terraformIdentity.includes(`assumed-role/${roleName}/`));
  const table=JSON.parse(aws(['dynamodb','describe-table','--table-name',tableName],profile)).Table;
  assert.equal(table.TableStatus,'ACTIVE');
  proof.tableArn=table.TableArn;
  writeFileSync(join(directory,'main.tf'),hcl('profile'));
  terraform(['fmt']);
  terraform(['plan','-input=false','-detailed-exitcode','-no-color']);
  proof.checks.push('Mesmo recurso via profile com role: plan sem mudanças');
} catch(error) {
  failure=error;
  console.error(error.stderr?.toString()||error.message);
} finally {
  console.log('Removendo exclusivamente os recursos temporários deste teste.');
  if(existsSync(join(directory,'terraform.tfstate'))) {
    try { console.log(terraform(['destroy','-auto-approve','-input=false','-no-color'])); }
    catch(error) { failure??=error; console.error('Destroy falhou; mantendo evidências para recuperação:',directory); }
  }
  // Verificação administrativa de ausência; nunca apaga tabelas fora do nome único.
  const absent=spawnSync('aws',['dynamodb','describe-table','--table-name',tableName,'--profile',admin,'--region',region],{env,encoding:'utf8',timeout:60000});
  const tableGone=absent.status!==0&&/ResourceNotFoundException/.test(absent.stderr);
  if(!tableGone) failure??=new Error('Tabela não foi confirmada como removida: '+tableName);
  if(roleCreated&&tableGone) {
    try {
      if(policyAttached) aws(['iam','delete-role-policy','--role-name',roleName,'--policy-name','SmokeProvisioning']);
      aws(['iam','delete-role','--role-name',roleName]);
      const gone=spawnSync('aws',['iam','get-role','--role-name',roleName,'--profile',admin],{env,encoding:'utf8',timeout:60000});
      assert.ok(gone.status!==0&&/NoSuchEntity/.test(gone.stderr));
      proof.cleaned=true;
      proof.checks.push('Tabela e role removidas, ausência confirmada na AWS');
    } catch(error) { failure??=error; }
  }
  // Remova só o cache STS desta role e a cópia temporária da configuração.
  const cacheDirectory=join(homedir(),'.aws/cli/cache');
  if(existsSync(cacheDirectory)) for(const name of readdirSync(cacheDirectory).filter(name=>name.endsWith('.json'))) {
    const path=join(cacheDirectory,name);
    try {
      const cached=JSON.parse(readFileSync(path,'utf8'));
      if(cached.AssumedRoleUser?.Arn?.includes(`assumed-role/${roleName}/`)) unlinkSync(path);
    } catch { /* Não altere caches de outras identidades ou arquivos ilegíveis. */ }
  }
  unlinkSync(join(directory,'config'));
  writeFileSync(join(directory,'result.json'),JSON.stringify(proof,null,2)+'\n');
  console.log('Evidências:',join(directory,'result.json'));
}
if(failure) throw failure;
assert.ok(proof.cleaned);
console.log('Teste real concluído e ambiente limpo.');
