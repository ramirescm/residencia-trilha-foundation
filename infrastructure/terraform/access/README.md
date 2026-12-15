# Acesso do Terraform · Sprint 5

Esta é uma preparação administrativa, não uma terceira stack Terraform.
As duas stacks continuam sendo preenchidas pelo mentorado. Não use credenciais
administrativas no provider, no backend S3 ou nas ferramentas do agente.

## 1. Definir o escopo antes de provisionar

Preencha os três JSONs desta pasta, substituindo os placeholders completos:

- `<YOUR_ACCOUNT>`: conta AWS do laboratório.
- `<YOUR_OPERATOR_ARN>`: ARN IAM do usuário ou da role de origem na MESMA conta.
  Para IAM Identity Center, use o ARN IAM da role, incluindo seu path;
  não use o ARN STS `assumed-role/...` retornado por `get-caller-identity`.
- `<YOUR_STATE_BUCKET>` e `<YOUR_FRONTEND_BUCKET>`: nomes novos e distintos.
- `<YOUR_HOSTED_ZONE_ID>`: ID da zona pública existente, sem `/hostedzone/`.
- `<YOUR_DOMAIN>`: subdomínio novo, em minúsculas, sem ponto final.

Use esses mesmos valores nos trechos do App. Os JSONs não contêm senhas.
A trust policy confia somente no principal informado, na mesma conta; não
identifica o Claude ou o Terraform pelo nome do programa. Não há External ID.

## 2. Criar a role pelo acesso administrativo

Na raiz do repositório, com os JSONs já preenchidos:

```bash
aws sts get-caller-identity --profile "<YOUR_ADMIN_PROFILE>"
aws iam create-role \
  --role-name ResidenciaTerraformProvisioner \
  --assume-role-policy-document file://infrastructure/terraform/access/trust-policy.json \
  --max-session-duration 3600 \
  --profile "<YOUR_ADMIN_PROFILE>"
aws iam put-role-policy \
  --role-name ResidenciaTerraformProvisioner \
  --policy-name ResidenciaSprint05 \
  --policy-document file://infrastructure/terraform/access/permissions-policy.json \
  --profile "<YOUR_ADMIN_PROFILE>"
```

O `operator-policy.json` concede somente `sts:AssumeRole` na role de execução.
O administrador o atribui à identidade de origem, ou ao permission set se usar
IAM Identity Center. Não substitua o permission set inteiro. Na mesma conta,
a trust que nomeia diretamente o principal pode conceder esse acesso sem outra
policy de Allow, respeitando denies, boundaries e SCPs aplicáveis.

Mantenha o perfil de origem com acesso mínimo e separado do administrativo.
Se ele continuar administrador, o operador ainda poderá contornar a role usando
esse outro perfil; assumir a role não remove permissões da identidade original.

## 3. Configurar o perfil de execução

`<YOUR_SOURCE_PROFILE>` é o perfil do principal autorizado na trust policy.
Não é automaticamente o perfil administrativo usado para criar a role.

```bash
aws configure set role_arn "arn:aws:iam::<YOUR_ACCOUNT>:role/ResidenciaTerraformProvisioner" --profile residencia-terraform
aws configure set source_profile "<YOUR_SOURCE_PROFILE>" --profile residencia-terraform
aws configure set role_session_name residencia-terraform --profile residencia-terraform
aws configure set duration_seconds 3600 --profile residencia-terraform
aws configure set region us-east-1 --profile residencia-terraform
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
export AWS_PROFILE=residencia-terraform
aws sts get-caller-identity --profile residencia-terraform
```

Se a origem for SSO, faça antes `aws sso login --profile <YOUR_SOURCE_PROFILE>`.
A resposta deve mostrar a conta do laboratório e
`assumed-role/ResidenciaTerraformProvisioner/residencia-terraform`.
A CLI renova as credenciais temporárias enquanto a origem estiver autenticada.
O App usa `profile = "residencia-terraform"` tanto no provider quanto no backend.
O backend autentica separadamente: configurar só o provider não basta.

## 4. Conferir permissões antes do apply

O administrador revisa os recursos do próximo passo e a policy; pode usar
`iam simulate-principal-policy` na role para as ações e ARNs envolvidos.
Simulação é apoio, não garantia: bucket policies, SCPs, contexto de condições
e chamadas adicionais do provider também podem afetar a execução.

O agente confirma a identidade, confere o escopo, executa `validate` e `plan`
e apresenta o plano antes do `apply`. Um plan bem-sucedido não prova que todas
as operações de criação, alteração ou exclusão serão autorizadas.

Se houver `AccessDenied`, registre ação, recurso e motivo. O agente propõe a
menor alteração necessária; o administrador revisa o JSON e reaplica somente
`put-role-policy` com seu perfil administrativo. Depois volte ao perfil limitado.
Nunca dê `AdministratorAccess`, `iam:*` ou permissão de autoedição à role.
Não troque silenciosamente para o perfil administrativo para concluir o apply.

## Escopo e limites reais

- S3: somente os dois buckets definidos; state na chave da stack 01 e lock
  `.tflock`. A role não pode excluir o objeto de state nem suas versões.
- Route 53: leitura da zona escolhida, mudanças no subdomínio e nos CNAMEs
  de validação. Não cria nem exclui hosted zones.
- ACM: emissão DNS apenas para o domínio escolhido, em us-east-1;
  gerenciamento de certificados com a tag `Project=residencia-foundation-sprint-05`.
- CloudFront: criação com a mesma tag e gerenciamento das distribuições marcadas.
- IAM e assumir outras roles: explicitamente negados. RDS, EC2, Lambda e demais
  serviços fora desta sprint não são concedidos.

**Isto é uma policy de laboratório em conta isolada, não uma fronteira forte
entre workloads de produção.** Algumas consultas/criações exigem `Resource: "*"`.
OAC não suporta a mesma proteção por tag: sua gestão abrange os OACs da conta.
As permissões de tagging necessárias à criação também permitem marcar recursos
existentes sem a tag Project; não as trate como isolamento contra um operador
malicioso. Após o primeiro apply, o administrador pode restringir os ARNs de
certificado, distribuição e OAC aos IDs criados e retirar o tagging inicial.
Não use esta policy em uma conta compartilhada com recursos de produção.

As tags de ACM e CloudFront fazem parte dos snippets obrigatórios do App.
A role não pode remover essas tags. Mudanças de escopo e novas sprints exigem
revisão administrativa explícita; esta policy não provisiona o backend da Sprint 6.

## Limpeza

O `prevent_destroy` do roteiro precisa ser retirado conscientemente para limpar
os recursos criados no laboratório. Remova o frontend antes do bucket de state.
A limpeza de todas as versões do bucket de state é administrativa: preserve-as
até comprovar que não há mais stacks dependentes. Ao encerrar o laboratório,
o administrador pode remover a policy inline e a role, depois retirar a
autorização `AssumeRole` da origem. Nunca exclua uma role usada por outro aluno.

Referências oficiais: [profiles que assumem roles](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-role.html),
[trust policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_update-role-trust-policy.html),
[simulação IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html),
[backend S3](https://developer.hashicorp.com/terraform/language/backend/s3).
