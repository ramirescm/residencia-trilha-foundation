# Role de provisionamento · Sprint 6

**Não é uma role de leitura.** `ResidenciaBackendTerraformProvisioner` cria,
consulta, altera e exclui os recursos autorizados do backend. Ela é diferente
das roles de execução das Lambdas e da role web da Sprint 5.

## Preparação administrativa

Preencha `trust-policy.json`, `backend-permissions-policy.json`,
`backend-runtime-boundary.json` e `backend-operator-policy.json`:

- `<YOUR_ACCOUNT>`: conta isolada do laboratório.
- `<YOUR_OPERATOR_ARN>`: ARN IAM do usuário ou role de origem na mesma conta.
  Não use o ARN STS da sessão. Consulte o guia da Sprint 5 para origem SSO.
- `<YOUR_STATE_BUCKET>`: bucket de state existente.
- `<YOUR_IMAGES_BUCKET>`: nome novo e globalmente único do bucket de imagens.

O código gerado deve usar o prefixo `residencia-f06-` em tabelas, funções e filas.
As roles das Lambdas usam nomes com esse prefixo e path `/residencia/runtime/`.
Logs das funções usam `/aws/lambda/residencia-f06-*`.
Use policies inline por função, limitadas ao seu trabalho.

Na raiz do clone, o administrador executa:

```bash
aws iam create-policy --policy-name ResidenciaBackendRuntimeBoundary --policy-document file://infrastructure/terraform/access/backend-runtime-boundary.json --profile "<YOUR_ADMIN_PROFILE>"
aws iam create-role --role-name ResidenciaBackendTerraformProvisioner --assume-role-policy-document file://infrastructure/terraform/access/trust-policy.json --max-session-duration 3600 --profile "<YOUR_ADMIN_PROFILE>"
aws iam put-role-policy --role-name ResidenciaBackendTerraformProvisioner --policy-name ResidenciaSprint06 --policy-document file://infrastructure/terraform/access/backend-permissions-policy.json --profile "<YOUR_ADMIN_PROFILE>"
```

Se já existirem, revise-os e atualize pelo administrador; não recrie nem remova
recursos compartilhados. O administrador atribui `backend-operator-policy.json`
à origem quando necessário. Não atribua à role de execução a policy web da
Sprint 5: ela contém um Deny de IAM que impediria criar as roles das Lambdas.

A permissions boundary é um teto, não uma concessão de acesso. Cada role Lambda
precisa de sua própria trust para `lambda.amazonaws.com` e de sua policy inline.
Ao criar `aws_iam_role`, configure `path = "/residencia/runtime/"` e
`permissions_boundary = "arn:aws:iam::<YOUR_ACCOUNT>:policy/ResidenciaBackendRuntimeBoundary"`.
O provisionador pode criar e editar somente essas roles; não pode remover ou
substituir a boundary, alterar sua própria role ou administrar a policy boundary.
`iam:PassRole` só está autorizado para essas roles e para o serviço Lambda.

## AssumeRole pelo perfil compartilhado

```bash
aws configure set role_arn "arn:aws:iam::<YOUR_ACCOUNT>:role/ResidenciaBackendTerraformProvisioner" --profile residencia-terraform-backend
aws configure set source_profile "<YOUR_SOURCE_PROFILE>" --profile residencia-terraform-backend
aws configure set role_session_name residencia-backend --profile residencia-terraform-backend
aws configure set region us-east-1 --profile residencia-terraform-backend
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
export AWS_PROFILE=residencia-terraform-backend
aws sts get-caller-identity --profile residencia-terraform-backend
```

A origem é o principal autorizado na trust, não necessariamente o administrador.
Faça o login SSO da origem antes, se aplicável. O ARN retornado precisa conter
`assumed-role/ResidenciaBackendTerraformProvisioner/` na conta correta.

Em `versions.tf` da stack 02:

```hcl
provider "aws" {
  region              = "us-east-1"
  profile             = "residencia-terraform-backend"
  allowed_account_ids = ["<YOUR_ACCOUNT>"]
}
```

A cadeia de credenciais do AWS SDK lê o profile, faz `sts:AssumeRole` e usa
credenciais temporárias. Não existe chave nova para copiar ao Terraform.
Em `backend.tf`, use o mesmo profile, o bucket de state existente, a chave
`residencia-foundation/02-backend-stack.tfstate`, `encrypt = true` e
`use_lockfile = true`. Configurar apenas o provider não autentica o backend S3.

Também foi testada a alternativa explícita no provider:

```hcl
provider "aws" {
  region              = "us-east-1"
  profile             = "<YOUR_SOURCE_PROFILE>"
  allowed_account_ids = ["<YOUR_ACCOUNT>"]
  assume_role {
    role_arn     = "arn:aws:iam::<YOUR_ACCOUNT>:role/ResidenciaBackendTerraformProvisioner"
    session_name = "residencia-backend"
  }
}
```

Escolha um mecanismo, não encadeie a role nela mesma. O roteiro usa o profile
compartilhado para que CLI, Terraform, backend e proxy MCP usem o mesmo acesso.

## Claude e AWS MCP

O Terraform Registry e o Knowledge MCP público são consultas de documentação,
não credenciais de provisionamento. Para o AWS MCP autenticado, use o proxy
SigV4 com `AWS_PROFILE=residencia-terraform-backend` explicitamente no ambiente
do servidor MCP. Entrar por OAuth no navegador não garante a mesma identidade.
Confirme a identidade também pela conexão MCP antes de utilizá-la na conta.
Não configure modo read-only como se fosse a role de provisionamento.

Os recursos gerenciados devem ser criados pelo Terraform após revisão do plano,
não por chamadas paralelas de criação no MCP. Essa regra evita drift e recursos
fora do state; não significa que a role seja de leitura.

## Revisão e limites

Antes de cada etapa, o agente confere identidade e compara ações/ARNs com a
policy. Se faltar permissão, propõe a menor mudança; só o administrador aplica
o ajuste. Nunca troque para administrador para contornar um AccessDenied.

A policy cobre provisionamento do laboratório, não concede RDS, EC2 ou
AdministratorAccess. State e lock são exclusivos da stack 02. DynamoDB, Lambda,
filas, roles runtime e logs usam o prefixo reservado. API Gateway REST e Cognito
têm escopo mais amplo em us-east-1 nesta base; use conta de laboratório isolada
e restrinja os IDs/ARNs após a primeira criação. Não use em produção compartilhada.

## Teste real com um recurso e limpeza

O script opt-in cria uma role temporária, assume-a na CLI e no Terraform,
cria UMA tabela DynamoDB on-demand, comprova IAM negado, troca a autenticação
para profile e comprova plano sem mudanças. Depois faz destroy e remove a role.
Ele não testa o backend completo, o backend S3, a conexão MCP ou o fluxo Lambda.
Não cria as roles runtime nem a boundary, que exigem validação própria.

```bash
node infrastructure/terraform/access/aws-provisioning-smoke.mjs --run --profile "<YOUR_ADMIN_PROFILE>" --account "<YOUR_ACCOUNT>"
```

Para origem SSO, acrescente `--operator-arn "<YOUR_OPERATOR_ARN>"`.
O teste exige conta explícita, confere-a antes de criar e usa nomes únicos.
As evidências ficam na pasta temporária exibida ao final, sem credenciais.
