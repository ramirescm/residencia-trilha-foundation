# ADR-006: Arquitetura do backend serverless da Sprint 6 e da stack Terraform `02-backend-stack`

- **Status:** Aceito
- **Data:** 2026-12-15
- **Aprovado por:** — Ramires
- **Substitui:** —
- **Unidade-alvo:** `infrastructure/terraform/stacks/02-backend-stack/`
- **Contexto de origem:** Sprint 6 (`docs/labs/sprint-06/sprint-06.md`), Opcional 2 (Arquiteto → Engenheiro); commit `eb116dd` ("chore: adicionado 02-backend-stack") na branch `sprint-06`

> **Dados fictícios.** Conta `123456789012`, bucket de state
> `acme-tfstate-bucket`, bucket de imagens `acme-f06-images-bucket`, origem
> `https://www.exemplo.com.br`. Os valores reais ficam somente em arquivos
> ignorados pelo Git (`terraform.tfvars`, `*.tfbackend`).

---

## 1. Contexto e problema

A Sprint 2 entregou o backend do marketplace (Cognito, API Gateway REST, três
Lambdas, DynamoDB, S3 de imagens privado, SQS com DLQ) por
CloudFormation/SAM (`infrastructure/catch-up/components/marketplace-backend.yaml`).
A Sprint 6 pede que esse backend seja recriado em Terraform numa root stack
independente, `02-backend-stack`, com state remoto próprio e lockfile,
provisionada pela role de escrita limitada `ResidenciaBackendTerraformProvisioner`.

A stack já existe, foi commitada (`eb116dd`) e, segundo
`docs/labs/sprint-06/plano-02-backend-stack.md` §9, foi aplicada com 72
recursos e convergiu (`No changes`). Restam três problemas:

1. **Registrar e validar a arquitetura escolhida** contra alternativas reais
   (segurança, persistência do estado, concorrência, custo, manutenção e
   compatibilidade com a infraestrutura existente).
2. **Corrigir lacunas** encontradas na revisão:
   - o `backend.tf` versionado contém literais de bucket e conta; a conta é um
     placeholder (`000000000000`), o que faz o código commitado não
     inicializar contra a conta real sem edição local (F5);
   - tabela e user pool não têm proteção contra deleção (F7);
   - o bucket de imagens declara `force_destroy = true`, que a role não
     consegue honrar (F7).
3. **Fechar o contrato** para que o engenheiro implemente sem decidir
   comportamento, custo ou segurança.

## 2. Requisitos, restrições e não objetivos

**Requisitos funcionais (contrato a preservar):**

- **RF1:** 7 operações, todas com authorizer Cognito e integração Lambda proxy.

  | Chave                | Método | Rota             | Lambda      |
  | -------------------- | ------ | ---------------- | ----------- |
  | `list_products`      | GET    | `/products`      | catalog-api |
  | `create_product`     | POST   | `/products`      | catalog-api |
  | `update_product`     | PUT    | `/products/{id}` | catalog-api |
  | `delete_product`     | DELETE | `/products/{id}` | catalog-api |
  | `create_order`       | POST   | `/orders`        | order-api   |
  | `list_buyer_orders`  | GET    | `/orders`        | order-api   |
  | `list_seller_orders` | GET    | `/seller/orders` | order-api   |

- **RF2:** a SPA envia o ID token em `Authorization: Bearer`; as Lambdas leem
  claims em `requestContext.authorizer.claims` (`backend/README.md`, "Rotas").
- **RF3:** cadastro (`email`, `name`), confirmação por código, login SRP,
  client público sem secret.
- **RF4:** CORS: `OPTIONS` sem autenticação; Lambdas devolvem
  `access-control-allow-origin` via `ALLOWED_ORIGIN`; erros do API Gateway
  (4XX/5XX) também levam headers CORS.
- **RF5:** DynamoDB com chave única `pk` (String): `PRODUCT#<id>`, `ORDER#<id>`.
- **RF6:** imagens em bucket privado com URL pré-assinada (900 s upload,
  3600 s download) e CORS `GET`/`PUT` para a origem do front.
- **RF7:** a order-api grava `pending` (`PutItem` com `attribute_not_exists(pk)`)
  e publica `OrderCreated` no SQS; o processor faz `GetItem` consistente e
  `TransactWriteItems` (baixa de estoque condicionada a `stock >= qty` +
  pedido `processed` condicionado a `pending` e `idempotencyKey`), devolve
  `batchItemFailures`; após 3 recebimentos a mensagem vai para a DLQ.
- **RF8:** outputs alimentam `VITE_API_URL`, `VITE_COGNITO_USER_POOL_ID`,
  `VITE_COGNITO_CLIENT_ID` e as Repository Variables da pipeline de backend
  (`CATALOG_FUNCTION`, `ORDER_API_FUNCTION`, `ORDER_PROCESSOR_FUNCTION`).

**Requisitos não funcionais:**

- **RNF1, isolamento e persistência do state:** chave
  `residencia-foundation/02-backend-stack.tfstate` no bucket da stack 00
  (versionado, SSE-S3), `encrypt = true`, `use_lockfile = true`. Sem leitura
  de outros states.
- **RNF2, concorrência:** nenhuma execução simultânea de Terraform na stack;
  nenhuma venda acima do estoque nem baixa dupla sob reentrega ou
  processamento concorrente.
- **RNF3, menor privilégio:** uma role por Lambda, path `/residencia/runtime/`,
  boundary `ResidenciaBackendRuntimeBoundary`, policy inline específica.
- **RNF4, observabilidade:** log groups com retenção; X-Ray nas funções e no stage.
- **RNF5, convergência:** `plan` em `No changes` após o apply; a pipeline de
  código não pode causar drift.
- **RNF6, higiene:** nenhum ID de conta, bucket ou domínio real em arquivo versionável.
- **RNF7, proteção de dados:** um `destroy` ou substituição acidental não pode
  apagar usuários nem pedidos.
- **RNF8, custo:** sem recursos com cobrança por hora quando ociosos.

**Restrições:**

- Um só perfil, `residencia-terraform-backend`, no provider, no backend e na
  CLI. Proibido usar administrador para contornar `AccessDenied`
  (`infrastructure/terraform/access/BACKEND.md`).
- Prefixo `residencia-f06-` em tabela, funções, filas e roles.
- A policy de provisionamento (`access/backend-permissions-policy.json`) **não**
  concede: RDS, EC2/VPC, `aws_api_gateway_account`, `cloudwatch:PutMetricAlarm`,
  `s3:PutBucketVersioning`, `s3:PutBucketPolicy`, `s3:DeleteObject`/
  `s3:ListBucketVersions` no bucket de imagens, `lambda:*` em ARNs
  `event-source-mapping:*`, `iam:ListInstanceProfilesForRole`, `lambda:CreateAlias`.

**Não objetivos:**

- alterar as stacks 00 e 01, `access/`, `catch-up/`, `sam/`, `backend/`,
  `site/`, `.github/`, `.gitignore`;
- `import`, `terraform_remote_state`, `-migrate-state`, `moved` entre stacks;
- mudar código das Lambdas, runtime, contrato HTTP ou `maxReceiveCount`;
- logs de acesso do API Gateway, WAF, domínio da API, alarmes, versionamento
  do bucket de imagens, múltiplos ambientes, pipeline de Terraform;
- `apply`, que é do humano.

## 3. Estado atual relevante

| #   | Fato                                                                                                                                                                                             | Fonte                                                                                                                                           |
| --- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| F1  | Stacks 00 e 01 usam `hashicorp/aws ~> 6.0`, provider com `var.aws_region`, `var.aws_profile`, `allowed_account_ids = [var.aws_account]`.                                                         | `stacks/00-remote-backend-stack/versions.tf`, `stacks/01-frontend-stack/versions.tf`                                                            |
| F2  | O bucket de state da 00 tem `prevent_destroy`, public access block, `BucketOwnerEnforced`, SSE-S3 e **versionamento `Enabled`**.                                                                 | `stacks/00-remote-backend-stack/s3.bucket.tf`                                                                                                   |
| F3  | Padrão de arquivos `serviço.responsabilidade.tf`; o README do Terraform afirma que o backend "não aceita `var.*`" e usa literais.                                                                | `infrastructure/terraform/README.md`; stack 01                                                                                                  |
| F4  | A 02 tem 19 `.tf` + `terraform.tfvars.example` + `.terraform.lock.hcl`; `required_version >= 1.10.0`; provider `~> 6.0` (lock 6.75.0); `default_tags` `Project`, `Sprint`, `Stack`, `ManagedBy`. | `02-backend-stack/versions.tf`, `.terraform.lock.hcl`                                                                                           |
| F5  | O `backend.tf` da 02 (versionado) declara `bucket` e `allowed_account_ids` como literais; a conta é o placeholder `000000000000`. A stack 01 repete o padrão (com 11 dígitos).                   | `02-backend-stack/backend.tf`; `01-frontend-stack/backend.tf`                                                                                   |
| F6  | `variables.tf` da 02 não tem default para `aws_account`, `allowed_origin` e `images_bucket_name`, com validações.                                                                                | `02-backend-stack/variables.tf`                                                                                                                 |
| F7  | Bucket de imagens com `force_destroy = true` (o comentário admite exigir ações que a role não tem); tabela e user pool sem proteção contra deleção.                                              | `02-backend-stack/s3.images.tf`, `dynamodb.table.tf`, `cognito.user_pool.tf`; `access/backend-permissions-policy.json`                          |
| F8  | Contrato da API em `local.api_operations` (7 chaves), `local.cors_allowed_methods` (4 chaves) e `for_each`; deployment com `triggers` + `create_before_destroy`; stage `prod` com X-Ray.         | `02-backend-stack/locals.tf`, `apigateway.*.tf`                                                                                                 |
| F9  | order-api `dotnet8` em `x86_64` (o `package.sh` publica `--runtime linux-x64`); catch-up usa `arm64`. Node em `arm64`.                                                                           | `locals.tf`; `backend/package.sh` linha 22; `marketplace-backend.yaml` linha 156                                                                |
| F10 | SQS: visibility 90 s, `maxReceiveCount = 3`, DLQ 1209600 s, `redrive_allow_policy byQueue`; ESM `batch_size = 10`, `ReportBatchItemFailures`, **sem** `scaling_config`.                          | `sqs.queues.tf`, `lambda.event_source.tf`                                                                                                       |
| F11 | Processor é idempotente (leitura consistente + condições) e impede estoque negativo (`stock >= :quantity`). A order-api usa `attribute_not_exists(pk)` no `PutItem`.                             | `03-order-processor-lambda/src/processors/dynamodb-order-processor.ts`; `02-order-backend-api-lambda/Data/DynamoCommerceRepository.cs` linha 73 |
| F12 | Roles runtime: trust `lambda.amazonaws.com` sem condições, boundary, inline por função; `xray:Put*` em `*`; ESM com `depends_on` nas roles/policies.                                             | `iam.lambda_roles.tf`, `lambda.event_source.tf`                                                                                                 |
| F13 | Lambdas com `ignore_changes = [filename, source_code_hash]`; a pipeline faz `update-function-code` nas funções indicadas por Repository Variables.                                               | `lambda.functions.tf`; `.github/workflows/backend.yml` linhas 81–151                                                                            |
| F14 | `.gitignore` ignora `*.tfstate*`, `*.tfplan`, `*.tfvars`, `*.tfbackend`, `.terraform/`, `docs/*` (exceto `docs/adr/`).                                                                           | `.gitignore`                                                                                                                                    |
| F15 | Relato de apply com 72 recursos e plan final `No changes`. **Não verificado por este ADR** (sem acesso ao ambiente).                                                                             | `docs/labs/sprint-06/plano-02-backend-stack.md` §9                                                                                              |
| F16 | A alternativa RDS (Sprint 3) exige VPC, 2 subnets, 4 security groups, 4 VPC endpoints, `db.t4g.micro` com 20 GB e RDS Proxy. A policy da Sprint 6 não concede RDS nem EC2.                       | `catch-up/components/marketplace-backend-rds.yaml`; `access/BACKEND.md` linha 112                                                               |
| F17 | Boundary limita runtime a DynamoDB `residencia-f06-*`, S3 `<bucket>/*`, SQS `residencia-f06-*`, logs `/aws/lambda/residencia-f06-*`, X-Ray.                                                      | `access/backend-runtime-boundary.json`                                                                                                          |

**Contratos a preservar:** RF1–RF8; nomes físicos `residencia-f06-*`; os
**endereços Terraform** e as chaves de `for_each` existentes (o state remoto,
se existir, está indexado por eles; D1).

## 4. Alternativas

| Decisão                                         | Alternativa                                                                                                      | Prós                                                                                                       | Contras                                                                                                             | Custo                                              | Segurança                                          | Escolhida         |
| ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------- | -------------------------------------------------- | ----------------- |
| **A. Base do código**                           | **Manter a stack commitada, congelar endereços e aplicar só deltas**                                             | Preserva o state existente (F15); menor raio de impacto; plan previsível                                   | Herda escolhas anteriores (revisadas uma a uma neste ADR)                                                           | Nenhum recurso novo                                | Sem destruição                                     | **Sim (D1)**      |
|                                                 | Reescrever do zero, mesma chave de state                                                                         | Atende ao "crie seus próprios arquivos"                                                                    | Endereços novos → destroy/create de pool, tabela e bucket; perda de usuários                                        | Recriação total                                    | Alto risco                                         | Não               |
|                                                 | Reescrever com outra chave                                                                                       | Começa limpo                                                                                               | Colide com nomes `residencia-f06-*`; policy só libera a chave da 02                                                 | —                                                  | Viola a policy                                     | Não               |
| **B. Ferramenta de IaC**                        | **Terraform na stack 02**                                                                                        | Objetivo da sprint; state isolado                                                                          | Duplica temporariamente o catch-up `residencia-fdn-*`                                                               | Baixo (on-demand)                                  | Igual                                              | **Sim**           |
|                                                 | Manter CloudFormation/SAM (estado atual do catch-up)                                                             | Nenhum trabalho                                                                                            | Não atende à sprint; IaC mista                                                                                      | —                                                  | —                                                  | Não               |
|                                                 | `terraform import` do catch-up                                                                                   | Sem duplicação                                                                                             | Dois donos (CFN e TF); policy só cobre `residencia-f06-*`                                                           | —                                                  | Deleção cruzada                                    | Não               |
| **C. Compute**                                  | **Lambda (3 funções, zip)**                                                                                      | Código pronto; escala a zero; sem rede para gerenciar                                                      | Cold start (.NET); runtime `dotnet8` depreciado (R9)                                                                | Por requisição                                     | Role por função + boundary                         | **Sim (D10)**     |
|                                                 | ECS Fargate / contêineres                                                                                        | Sem limite de runtime gerenciado                                                                           | Exige VPC, ALB, imagens, ECR; fora da policy; reescrita do handler                                                  | Por hora, mesmo ocioso                             | Superfície de rede maior                           | Não               |
| **D. Persistência dos dados**                   | **DynamoDB on-demand + PITR (estado atual)**                                                                     | Contrato da Sprint 2; transações e escritas condicionais nativas; sem VPC                                  | `Scan` nas listagens (aceito no laboratório, `backend/README.md`)                                                   | Por requisição; zero ocioso                        | IAM por ação e tabela                              | **Sim (D7)**      |
|                                                 | RDS PostgreSQL + RDS Proxy (adapter da Sprint 3)                                                                 | SQL, `SELECT ... FOR UPDATE`, consultas ricas                                                              | VPC, endpoints, Proxy, secret; policy não concede RDS/EC2 (F16); Lambdas em VPC                                     | Hora de instância + Proxy + endpoints de interface | Segredo de banco e rede a gerenciar                | Não               |
| **E. State do Terraform**                       | **S3 (bucket da 00) + `use_lockfile` (lock nativo `.tflock`)**                                                   | Reusa bucket versionado e criptografado (F2); lock sem tabela extra; a policy já concede chave e `.tflock` | Exige Terraform >= 1.10                                                                                             | Centavos                                           | Escopo IAM por chave                               | **Sim (D2)**      |
|                                                 | S3 + tabela DynamoDB de lock                                                                                     | Padrão antigo, amplamente documentado                                                                      | Recurso extra; a policy não concede a tabela; Hipótese H3: argumento `dynamodb_table` depreciado no Terraform atual | Baixo                                              | Mais uma permissão                                 | Não               |
|                                                 | State local                                                                                                      | Simples                                                                                                    | Sem lock compartilhado, sem versionamento, risco de perda; viola a sprint                                           | —                                                  | State em disco do operador                         | Não               |
|                                                 | HCP Terraform                                                                                                    | Lock, histórico e UI                                                                                       | Nova plataforma, credenciais e conta; fora do escopo                                                                | Plano gratuito/pago                                | Credenciais externas                               | Não               |
| **F. Configuração do backend S3**               | Literais em `backend.tf` (estado atual)                                                                          | `init` sem argumentos; padrão da 01                                                                        | Versiona bucket/conta reais ou, como hoje, um placeholder que não inicializa (F5)                                   | —                                                  | Expõe identificadores                              | Não               |
|                                                 | **Configuração parcial: `bucket` e `allowed_account_ids` em `backend.s3.tfbackend` (ignorado); o resto literal** | Nada real no Git; o exemplo versionado documenta o formato                                                 | `init` exige `-backend-config`; diverge do README da Sprint 5                                                       | —                                                  | Atende RNF6                                        | **Sim (D2)**      |
| **G. Concorrência no processamento de pedidos** | **Fila Standard + escritas condicionais + idempotência (estado atual), sem `maximum_concurrency`**               | Zero mudança; venda acima do estoque e baixa dupla já impedidas (F11)                                      | Conflito de transação no mesmo produto pode consumir recebimentos e levar à DLQ (R8)                                | —                                                  | —                                                  | **Sim (D9, D11)** |
|                                                 | Limitar o ESM com `scaling_config.maximum_concurrency`                                                           | Reduz contenção e protege a cota da conta                                                                  | Não elimina conflitos (mínimo 2); muda comportamento; update no ESM                                                 | —                                                  | —                                                  | Não (Q5)          |
|                                                 | Fila FIFO com `MessageGroupId = productId`                                                                       | Serializa por produto                                                                                      | Exige `MessageGroupId` no `SendMessage` (mudança em `backend/`, protegido); recriação da fila                       | —                                                  | —                                                  | Não               |
| **H. Tipo de API**                              | **REST v1 + `COGNITO_USER_POOLS`**                                                                               | Claims no caminho que o código lê; gateway responses                                                       | Muitos recursos no plan                                                                                             | Igual à Sprint 2                                   | Igual                                              | **Sim (D5)**      |
|                                                 | HTTP API v2 + JWT                                                                                                | Mais barata; CORS nativo                                                                                   | Payload 2.0 muda o caminho dos claims (quebra RF2)                                                                  | Menor                                              | Igual                                              | Não               |
| **I. Proteção de dados**                        | Sem proteção (estado atual)                                                                                      | Limpeza trivial                                                                                            | `destroy`/substituição apaga usuários (irrecuperáveis) e pedidos                                                    | —                                                  | Fraca                                              | Não               |
|                                                 | **Proteção no serviço + `prevent_destroy` (pool e tabela) + `force_destroy = false` (bucket)**                   | Protege no console e no Terraform; plan falha antes de destruir                                            | Limpeza exige passo explícito (§10)                                                                                 | Nenhum                                             | Forte                                              | **Sim (D6–D8)**   |
| **J. `maxReceiveCount`**                        | **3 (Sprint 2)**                                                                                                 | Preserva comportamento observável                                                                          | AWS recomenda >= 5                                                                                                  | —                                                  | —                                                  | **Sim (D9)**      |
|                                                 | 5                                                                                                                | Segue a AWS                                                                                                | Muda o contrato                                                                                                     | —                                                  | —                                                  | Não (Q4)          |
| **K. Arquitetura da order-api**                 | **x86_64**                                                                                                       | Casa com o artefato `linux-x64` (F9)                                                                       | Diverge do catch-up (arm64)                                                                                         | Levemente maior                                    | Igual                                              | **Sim (D10)**     |
|                                                 | arm64                                                                                                            | Igual ao catch-up, mais barato                                                                             | ZIP `linux-x64` não roda em arm64 sem mudar `backend/`                                                              | —                                                  | —                                                  | Não               |
| **L. Trust da role runtime**                    | **`lambda.amazonaws.com` sem condições**                                                                         | Funciona com o ESM                                                                                         | Sem `SourceArn`                                                                                                     | —                                                  | Compensado por PassRole restrito, boundary, inline | **Sim (D12)**     |
|                                                 | Com `aws:SourceArn`/`SourceAccount`                                                                              | Anti confused deputy                                                                                       | `CreateEventSourceMapping` falhou ("Please add Lambda as a Trusted Entity", plano §10)                              | —                                                  | —                                                  | Não               |
| **M. Dono do código das Lambdas**               | **Terraform cria; pipeline atualiza (`ignore_changes`)**                                                         | Sem disputa com a pipeline da Sprint 4                                                                     | Terraform não descreve o release atual                                                                              | —                                                  | —                                                  | **Sim (D10)**     |
|                                                 | Terraform dono do código                                                                                         | Estado completo                                                                                            | Cada apply reverte o release                                                                                        | —                                                  | —                                                  | Não               |
| **N. Origem do CORS**                           | **Variável `allowed_origin`**                                                                                    | Sem acoplamento de states                                                                                  | Atualização manual                                                                                                  | —                                                  | —                                                  | **Sim (D4)**      |
|                                                 | `terraform_remote_state` da 01                                                                                   | Sincronizado                                                                                               | `AccessDenied` (só a chave da 02); acopla states                                                                    | —                                                  | —                                                  | Não               |

## 5. Decisão

- **D1 — Base e endereços congelados.** A implementação commitada em
  `02-backend-stack/` é a base. O engenheiro **não renomeia, não remove e não
  divide** endereços. Congelados:
  `aws_cognito_user_pool.marketplace`, `aws_cognito_user_pool_client.web`,
  `aws_dynamodb_table.marketplace`, `aws_s3_bucket.images`,
  `aws_s3_bucket_public_access_block.images`,
  `aws_s3_bucket_ownership_controls.images`,
  `aws_s3_bucket_server_side_encryption_configuration.images`,
  `aws_s3_bucket_cors_configuration.images`, `aws_sqs_queue.order_events`,
  `aws_sqs_queue.order_events_dlq`,
  `aws_sqs_queue_redrive_allow_policy.order_events_dlq`,
  `aws_cloudwatch_log_group.lambda[*]`, `aws_iam_role.lambda[*]`,
  `aws_iam_role_policy.lambda[*]`, `aws_lambda_function.backend[*]`,
  `aws_lambda_event_source_mapping.order_processor`,
  `aws_lambda_permission.api_gateway[*]`,
  `aws_api_gateway_rest_api.marketplace`,
  `aws_api_gateway_resource.{products,product,orders,seller,seller_orders}`,
  `aws_api_gateway_authorizer.cognito`, `aws_api_gateway_method.operation[*]`,
  `aws_api_gateway_integration.operation[*]`, `aws_api_gateway_method.cors[*]`,
  `aws_api_gateway_integration.cors[*]`, `aws_api_gateway_method_response.cors[*]`,
  `aws_api_gateway_integration_response.cors[*]`,
  `aws_api_gateway_gateway_response.cors[*]`,
  `aws_api_gateway_deployment.marketplace`, `aws_api_gateway_stage.prod`.
  Chaves de `for_each` congeladas: `catalog_api`, `order_api`,
  `order_processor`; as 7 de RF1; `products`, `product`, `orders`,
  `seller_orders`; `DEFAULT_4XX`, `DEFAULT_5XX`.
  _Por quê:_ mudar endereço gera destroy/create.

- **D2 — State em S3 com lockfile nativo e configuração parcial.** Em
  `backend.tf` permanecem literais `key = "residencia-foundation/02-backend-stack.tfstate"`,
  `region = "us-east-1"`, `profile = "residencia-terraform-backend"`,
  `encrypt = true`, `use_lockfile = true`. **Remover** `bucket` e
  `allowed_account_ids` e atualizar o comentário do arquivo (o comentário
  atual diz que os valores "são literais"; passa a explicar a configuração
  parcial e o comando de `init`). Criar `backend.s3.tfbackend.example`
  (versionado) com `bucket = "acme-tfstate-bucket"`,
  `allowed_account_ids = ["123456789012"]` e um comentário de uso. O humano
  cria `backend.s3.tfbackend` real (ignorado por `*.tfbackend`, F14). O
  `init` passa a ser `terraform init -reconfigure -backend-config=backend.s3.tfbackend`.
  Sem tabela DynamoDB de lock.
  _Por quê:_ resolve RNF6 e o placeholder que impede o `init` (F5), mantendo
  bucket e chave (mesmo state); o lock `.tflock` já está autorizado na
  policy; `-reconfigure` não migra state.

- **D3 — Versões e provider.** Manter `required_version >= 1.10.0`,
  `hashicorp/aws ~> 6.0` com lock em 6.75.0 (a versão mais recente no
  Registry em 2026-12-15), provider com `var.aws_region`, `var.aws_profile`,
  `allowed_account_ids = [var.aws_account]` e os `default_tags` atuais. Sem
  `-upgrade`.

- **D4 — Variáveis.** Manter `aws_account`, `aws_profile`, `aws_region`,
  `allowed_origin`, `images_bucket_name`, `log_retention_days` exatamente como
  em F6 (defaults e validações). `terraform.tfvars.example` só com valores fictícios.

- **D5 — API REST.** Manter o contrato de F8 sem mudança: API
  `residencia-f06-rest-api`; authorizer `COGNITO_USER_POOLS` com
  `identity_source = method.request.header.Authorization`; 7 métodos
  `COGNITO_USER_POOLS` + `AWS_PROXY` (`POST`); `OPTIONS` `NONE` + `MOCK` nos 4
  recursos (`products = GET,POST,OPTIONS`, `product = PUT,DELETE,OPTIONS`,
  `orders = GET,POST,OPTIONS`, `seller_orders = GET,OPTIONS`;
  `Allow-Headers = Content-Type,Authorization`); gateway responses
  `DEFAULT_4XX`/`DEFAULT_5XX` com CORS e template
  `{"message":$context.error.messageString}`; deployment com `triggers` e
  `create_before_destroy`; stage `prod` com X-Ray; `aws_lambda_permission` por
  operação com `source_arn = <execution_arn>/*/<MÉTODO>/<rota>`.

- **D6 — Cognito.** Manter pool `residencia-f06-users` e client
  `residencia-f06-web` como estão. **Acrescentar** no pool
  `deletion_protection = "ACTIVE"` e `lifecycle.prevent_destroy = true`.
  _Por quê:_ usuários não são recuperáveis (RNF7); `cognito-idp:UpdateUserPool`
  está na policy.

- **D7 — DynamoDB.** Manter `residencia-f06-marketplace` (`PAY_PER_REQUEST`,
  `hash_key = pk` S, PITR). **Acrescentar** `deletion_protection_enabled = true`
  e `lifecycle.prevent_destroy = true`.
  _Por quê:_ `hash_key` força nova tabela (Registry); PITR restaura só para
  tabela nova; `dynamodb:UpdateTable` está na policy.

- **D8 — S3 de imagens.** Manter bucket, public access block (4 × `true`),
  `BucketOwnerEnforced`, SSE-S3 `AES256` e CORS. **Trocar** `force_destroy`
  de `true` para `false` e substituir o comentário por um que diga que o
  bucket precisa ser esvaziado por identidade autorizada antes do destroy.
  Sem `prevent_destroy` no bucket.
  _Por quê:_ a role não pode apagar objetos (F7); `false` faz o destroy falhar
  de forma explícita.

- **D9 — SQS.** Manter sem mudança: fila `residencia-f06-order-events`
  (visibility 90 s, redrive para a DLQ com `maxReceiveCount = 3`), DLQ
  `residencia-f06-order-events-dlq` (1209600 s), `redrive_allow_policy byQueue`.
  Fila **Standard**.
  _Por quê:_ preserva a Sprint 2; 90 s = 6 × 15 s, conforme a AWS.

- **D10 — Lambdas.** Manter as três funções (256 MB, 15 s, X-Ray `Active`,
  `ignore_changes = [filename, source_code_hash]`, variáveis de `locals.tf`):

  | Função                           | Runtime      | Arquitetura | Handler                                                                                |
  | -------------------------------- | ------------ | ----------- | -------------------------------------------------------------------------------------- |
  | `residencia-f06-catalog-api`     | `nodejs24.x` | `arm64`     | `index.handler`                                                                        |
  | `residencia-f06-order-api`       | `dotnet8`    | `x86_64`    | `Residencia.Foundation.Orders::Residencia.Foundation.Orders.Function::FunctionHandler` |
  | `residencia-f06-order-processor` | `nodejs24.x` | `arm64`     | `index.handler`                                                                        |

  Sem `reserved_concurrent_executions`.

- **D11 — ESM e concorrência.** Manter
  `aws_lambda_event_source_mapping.order_processor` (fila principal,
  `batch_size = 10`, `ReportBatchItemFailures`, `depends_on` nas roles e
  policies), **sem** `scaling_config`. A correção sob concorrência continua
  garantida pela aplicação (F11). _Por quê:_ nenhuma mudança de
  comportamento nesta sprint; o limite de concorrência fica para Q5.

- **D12 — IAM runtime.** Manter uma role por função (`<função>-role`,
  path `/residencia/runtime/`, boundary
  `arn:aws:iam::<conta>:policy/ResidenciaBackendRuntimeBoundary`, trust
  `lambda.amazonaws.com` sem condições) e uma inline `<função>-inline`:

  | Função          | DynamoDB (ARN da tabela)                   | Outros                                                                                                   | Comum                                                                                                            |
  | --------------- | ------------------------------------------ | -------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
  | catalog-api     | `GetItem`, `PutItem`, `DeleteItem`, `Scan` | `s3:GetObject`, `PutObject`, `DeleteObject` em `<bucket>/*`                                              | `logs:CreateLogStream`, `PutLogEvents` em `<log group>:*`; `xray:PutTraceSegments`, `PutTelemetryRecords` em `*` |
  | order-api       | `GetItem`, `PutItem`, `Scan`               | `sqs:SendMessage` na fila principal                                                                      | idem                                                                                                             |
  | order-processor | `GetItem`, `PutItem`, `UpdateItem`         | `sqs:ReceiveMessage`, `DeleteMessage`, `GetQueueAttributes`, `ChangeMessageVisibility` na fila principal | idem                                                                                                             |

  Nenhuma managed policy. O `*` do X-Ray é justificado: essas ações não
  aceitam restrição por recurso.

- **D13 — Observabilidade.** Manter log groups `/aws/lambda/<função>` com
  `retention_in_days = var.log_retention_days` (14), criados antes das
  funções. Sem access logs da API e sem alarmes (Q3).

- **D14 — Outputs.** Manter os 8 outputs atuais com `description`.

- **D15 — Higiene.** Nenhum arquivo ignorado vai para o Git. O
  `.terraform.lock.hcl` continua versionado. O engenheiro **não apaga**
  `terraform.tfvars`, `*.tfplan`, `.terraform/` nem o futuro
  `backend.s3.tfbackend`.

## 6. Desenho da solução

```mermaid
flowchart LR
  SPA[SPA https://www.exemplo.com.br] -- SRP / SignUp --> COG[Cognito residencia-f06-users<br/>deletion_protection ACTIVE]
  SPA -- OPTIONS sem token --> APIGW
  SPA -- Bearer ID token --> APIGW[API REST residencia-f06-rest-api<br/>stage prod + X-Ray]
  APIGW -- COGNITO_USER_POOLS --> COG
  APIGW -- AWS_PROXY --> CAT[catalog-api nodejs24 arm64]
  APIGW -- AWS_PROXY --> ORD[order-api dotnet8 x86_64]
  CAT --> DDB[(DynamoDB residencia-f06-marketplace<br/>PITR + deletion protection)]
  CAT -- URL pré-assinada --> S3[(S3 imagens privado)]
  SPA -- PUT/GET pré-assinado --> S3
  ORD -- Put pending, cond. --> DDB
  ORD -- OrderCreated --> Q[SQS Standard order-events, vis 90 s]
  Q -- ESM batch 10, ReportBatchItemFailures --> PROC[order-processor nodejs24 arm64]
  PROC -- TransactWriteItems cond. --> DDB
  Q -- 3 recebimentos --> DLQ[SQS order-events-dlq 14 d]
```

**State e concorrência do Terraform:**

```text
operador ──(perfil residencia-terraform-backend → AssumeRole)──► S3 acme-tfstate-bucket (versionado, SSE-S3)
                                                                   ├─ residencia-foundation/02-backend-stack.tfstate
                                                                   └─ residencia-foundation/02-backend-stack.tfstate.tflock  (lock nativo)
```

Duas execuções simultâneas: a segunda falha ao adquirir o `.tflock`.

**Layout:** sem mudança de arquivos `.tf` (F4). Entra um arquivo versionado
novo, `backend.s3.tfbackend.example`, e um ignorado, `backend.s3.tfbackend`,
criado pelo humano.

## 7. Segurança, identidade e permissões

| Camada                     | Principal                                                               | Limites                                                                                                                                                                                     |
| -------------------------- | ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Operador → provisionamento | Perfil `residencia-terraform-backend` (`role_arn` + `source_profile`)   | Trust só aceita a origem autorizada; sessão de no máximo 1 h                                                                                                                                |
| Provisionamento → AWS      | `assumed-role/ResidenciaBackendTerraformProvisioner/residencia-backend` | Inline `ResidenciaSprint06`; recursos `residencia-f06-*`; state e lock só da 02; `CreateRole` só com boundary; `PassRole` só para roles runtime e Lambda; `Deny` em remover/trocar boundary |
| Lambda → AWS               | 3 roles runtime                                                         | Interseção da inline (D12) com a boundary (F17)                                                                                                                                             |
| API Gateway → Lambda       | `apigateway.amazonaws.com`                                              | 7 permissões por método e rota                                                                                                                                                              |
| Navegador → S3             | URL pré-assinada pela role do catálogo                                  | Bucket sem acesso público; CORS só para a origem                                                                                                                                            |

**Compatibilidade das decisões com a policy de `access/`:**

| Decisão                          | Ações exigidas                                                                                            | Situação                                                                                           |
| -------------------------------- | --------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| D2                               | `s3:GetObject`/`PutObject` na chave; `Get/Put/DeleteObject` no `.tflock`; `ListBucket`                    | Concedido                                                                                          |
| D6                               | `cognito-idp:UpdateUserPool`, `DescribeUserPool`                                                          | Concedido                                                                                          |
| D7                               | `dynamodb:UpdateTable`, `DescribeTable`, `DescribeContinuousBackups`                                      | Concedido                                                                                          |
| D8                               | Nenhuma chamada de API (`force_destroy` é só state)                                                       | —                                                                                                  |
| D11 leitura                      | `lambda:ListTags` no ARN `event-source-mapping:*` para `tags_all`                                         | **Não concedido** no arquivo; H2: a policy real pode ter o ajuste, porque F15 relata plan sem erro |
| D11 criação (cenário B)          | `CreateEventSourceMapping` com `Tags` exige permissão de tag (AWS, "Using tags on event source mappings") | **Não concedido** → PR1                                                                            |
| Destroy de role (fora de escopo) | `iam:ListInstanceProfilesForRole`                                                                         | Não concedido (R6)                                                                                 |

Nenhuma decisão amplia acesso, exceto PR1 (condicional). Nenhum `*` novo é proposto.

**Segredos:** nenhum. Client Cognito público; sem banco relacional (alternativa
D rejeitada), portanto sem secret de banco. O state contém IDs e ARNs: fica
fora do Git, criptografado (`encrypt = true` + SSE-S3 do bucket).

**Isolamento de ambiente:** conta de laboratório isolada (H4); a policy de
API Gateway e Cognito tem escopo de conta (R12).

## 8. Operação e observabilidade

- **Logs:** um log group por função, retenção de 14 dias. O processor registra
  `order-processed` e `order-processing-failed` com `messageId`.
- **Tracing:** X-Ray `Active` nas funções; `tracingEnabled` no stage `prod`.
- **DLQ sem alarme (Q3):** após cada teste de pedido,
  `aws sqs get-queue-attributes --queue-url <dlq-url> --attribute-names ApproximateNumberOfMessages` → `0`.
- **Releases de código:** pipeline da Sprint 4 (`update-function-code`); o
  Terraform não reverte (D10). As Repository Variables devem apontar para
  `lambda_function_names` da 02 (H5).
- **Pré-requisito de build:** `./backend/package.sh` antes de cada `plan`
  (`filebase64sha256` lê os ZIPs).
- **Lock do state:** em `Error acquiring the state lock`, confirmar que não há
  outro processo e só então o humano executa `terraform force-unlock <ID>`.

## 9. Riscos e mitigação

| Risco                                                                                                                               | Prob.                | Impacto              | Mitigação                                                    | Decisão    |
| ----------------------------------------------------------------------------------------------------------------------------------- | -------------------- | -------------------- | ------------------------------------------------------------ | ---------- |
| R1. Endereço alterado → destroy/create de pool, tabela ou bucket                                                                    | Baixa                | Alto                 | Endereços congelados; `prevent_destroy`; CA4 exige 0 destroy | D1, D6, D7 |
| R2. State remoto ausente ou com contagem diferente de 72                                                                            | Média                | Alto                 | Classificação de cenário (§11); parar em qualquer outro caso | D1, Q1     |
| R3. Conta/bucket real commitado ao "consertar" o `init`                                                                             | Alta sem D2          | Médio                | Configuração parcial; CA3, CA6                               | D2         |
| R4. `ListTags`/`TagResource` no ESM dá `AccessDenied` (`default_tags` propagam ao ESM)                                              | Média                | Médio                | PR1; parar e pedir o ajuste mínimo                           | D3, D11    |
| R5. Proteções dificultam a limpeza do laboratório                                                                                   | Certa                | Baixo                | Procedimento em §10                                          | D6–D8      |
| R6. Destroy das roles falha sem `iam:ListInstanceProfilesForRole`                                                                   | Média (só limpeza)   | Baixo                | Administrador concede na limpeza                             | —          |
| R7. Mensagens na DLQ passam despercebidas; pedido preso em `pending`                                                                | Média                | Médio                | Verificação manual (§8); Q3                                  | D9         |
| R8. Conflito de `TransactWriteItems` no mesmo produto sob concorrência consome os 3 recebimentos e leva pedido válido à DLQ         | Baixa no laboratório | Médio                | Idempotência permite reprocessar a DLQ (§10); Q4/Q5          | D9, D11    |
| R9. `dotnet8` depreciado em 10/11/2026; criação bloqueada em 29/07/2027, atualização em 31/08/2027. Cenário B após 29/07/2027 falha | Certa no prazo       | Alto após 31/08/2027 | Migração fora de escopo (Q6)                                 | D10        |
| R10. Domínio do front muda e o CORS quebra                                                                                          | Baixa                | Médio                | Atualizar `allowed_origin`; o trigger redeploya              | D4, D5     |
| R11. `-backend-config` mal preenchido aponta para outro bucket/chave e o plan mostra 72 criações                                    | Baixa                | Alto                 | Cenário A exige `state list` = 72 **antes** do plan; CA4     | D2         |
| R12. Policy de API Gateway e Cognito com escopo de conta                                                                            | Média                | Médio                | Conta isolada; restringir depois (administrador)             | —          |
| R13. Alterações locais fora da 02 (`.gitignore` modificado, arquivos removidos em `backend/` e `access/`) entram no PR              | Média                | Médio                | CA5; Q2                                                      | Contrato   |
| R14. Lock órfão após interrupção                                                                                                    | Média                | Baixo                | `force-unlock` só pelo humano                                | D2         |

## 10. Recuperação e reversão

- **Reversão do código:** o diff fica restrito a `02-backend-stack/`; reverter
  é descartar o diff ou o commit. Sem apply no contrato, nada muda na AWS.
- **Após o apply humano (cenário A):** D6, D7 e D8 são `update in-place`
  reversíveis por novo commit + plan + apply. Dados não são afetados.
- **`AccessDenied` no plan ou apply:** parar; propor ao administrador só a ação
  citada; nunca usar administrador; não editar o state.
- **State corrompido ou sobrescrito:** restaurar versão anterior do objeto
  `residencia-foundation/02-backend-stack.tfstate` (bucket versionado, F2) e
  rodar `plan`. Restaurar o state não desfaz infraestrutura.
- **`init` apontado para o lugar errado (R11):** não aplicar; corrigir
  `backend.s3.tfbackend` e repetir `init -reconfigure`.
- **Tabela:** `restore-table-to-point-in-time` gera tabela nova; reapontar exige novo ADR.
- **User pool apagado:** irrecuperável; recriar e pedir novo cadastro. Prevenção: D6.
- **DLQ:** corrigir a causa e `aws sqs start-message-move-task --source-arn <dlq-arn> --destination-arn <fila-arn>`; a idempotência evita baixa dupla.
- **Limpeza controlada pelo humano:** (1) commit próprio retirando
  `prevent_destroy`, `deletion_protection = "INACTIVE"` e
  `deletion_protection_enabled = false`; (2) apply; (3) esvaziar o bucket de
  imagens com identidade autorizada pelo administrador; (4) `terraform plan -destroy`
  revisado e destroy.

## 11. Contrato de implementação

- **Caminhos autorizados:** `infrastructure/terraform/stacks/02-backend-stack/**`,
  somente arquivos versionáveis (`*.tf`, `*.example`, `.terraform.lock.hcl`).
- **Caminhos protegidos:**
  `infrastructure/terraform/stacks/00-remote-backend-stack/**`,
  `infrastructure/terraform/stacks/01-frontend-stack/**`,
  `infrastructure/terraform/access/**`, `infrastructure/catch-up/**`,
  `infrastructure/sam/**`, `infrastructure/ci-cd/**`, `backend/**`, `site/**`,
  `.github/**`, `.gitignore`, `docs/**` (inclui `docs/adr/`), `.claude/**`.
  Dentro da unidade, também protegidos: `terraform.tfvars`, `*.tfplan`,
  `.terraform/`, `backend.s3.tfbackend`.
- **Alvo de execução:** perfil `residencia-terraform-backend`; conta
  (fictícia) `123456789012`; região `us-east-1`; backend S3 bucket
  `acme-tfstate-bucket` (real em `backend.s3.tfbackend`); chave
  `residencia-foundation/02-backend-stack.tfstate`; `use_lockfile = true`;
  workspace `default`.
- **Ferramenta e versão:** Terraform `>= 1.10.0`; `hashicorp/aws ~> 6.0`,
  lock em `6.75.0` (sem `-upgrade`).
- **Mudanças de arquivo esperadas (exaustivas):**
  1. `backend.tf`: remover `bucket` e `allowed_account_ids`; atualizar o
     comentário (D2).
  2. `backend.s3.tfbackend.example` novo, com os valores fictícios de D2.
  3. `cognito.user_pool.tf`: `deletion_protection = "ACTIVE"` e
     `prevent_destroy` no pool (D6).
  4. `dynamodb.table.tf`: `deletion_protection_enabled = true` e `prevent_destroy` (D7).
  5. `s3.images.tf`: `force_destroy = false` e comentário ajustado (D8).
  6. Nenhuma outra mudança de comportamento; ajustes de `terraform fmt` permitidos.
- **Pré-requisitos do humano:**
  - **PH1:** `backend.s3.tfbackend` real e `terraform.tfvars` real
    (`aws_account`, `allowed_origin`, `images_bucket_name`) na pasta da stack.
  - **PH2:** ZIPs gerados por `./backend/package.sh`.
  - **PH3:** `aws sts get-caller-identity --profile residencia-terraform-backend`
    contém `assumed-role/ResidenciaBackendTerraformProvisioner/`.
  - **PR1 (administrador, só se necessário):** `lambda:ListTags`,
    `lambda:TagResource`, `lambda:UntagResource` em
    `arn:aws:lambda:us-east-1:123456789012:event-source-mapping:*` na policy
    `ResidenciaSprint06`. Necessário se o plan falhar em tags do ESM ou no
    cenário B. A edição em `access/` é do humano, fora deste diff.
- **Classificação do cenário** (executada pelo engenheiro, sem decidir):
  após `init`, `terraform state list | grep -v '^data\.' | wc -l`:
  - `72` → **cenário A**;
  - `0` **e** confirmação do humano em Q1 de que não há recursos
    `residencia-f06-*` na conta → **cenário B**;
  - qualquer outro resultado → **parar** e enviar relatório de desvio.
- **Plano esperado:**

  |                           | Cenário A (state com 72)                                                                                                                                                                         | Cenário B (state vazio)                |
  | ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------- |
  | Criações                  | 0                                                                                                                                                                                                | 72, com os endereços de D1             |
  | Mudanças                  | **3** `update in-place`: `aws_cognito_user_pool.marketplace` (`deletion_protection`), `aws_dynamodb_table.marketplace` (`deletion_protection_enabled`), `aws_s3_bucket.images` (`force_destroy`) | 0                                      |
  | Exclusões e substituições | **0**                                                                                                                                                                                            | **0**                                  |
  | Resumo                    | `0 to add, 3 to change, 0 to destroy`                                                                                                                                                            | `72 to add, 0 to change, 0 to destroy` |

  Qualquer outro recurso ou atributo (inclusive `aws_api_gateway_deployment`,
  ESM ou tags) é desvio: parar e reportar.

- **Validação esperada:**
  1. `terraform fmt -check -recursive`
  2. `terraform init -reconfigure -backend-config=backend.s3.tfbackend`
  3. `terraform validate`
  4. `terraform plan -out=02-backend-stack.tfplan` e
     `terraform show -no-color 02-backend-stack.tfplan`, com o resumo no relatório.
- **Fora de escopo:** `apply`, `destroy`, `import`, `state mv/rm`,
  `-migrate-state`, `force-unlock`; criar recursos pelo AWS MCP; mudanças em
  caminhos protegidos; commit de arquivos ignorados; apagar artefatos locais do humano.

## 12. Critérios de aceite

Executar em `infrastructure/terraform/stacks/02-backend-stack` com
`AWS_PROFILE=residencia-terraform-backend`. Valores fictícios.

| CA   | Critério                                | Como verificar                                                                                                                                                                                                                                                                                                          | Quando    | Decisão     |
| ---- | --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------- | ----------- |
| CA1  | Identidade correta                      | `aws sts get-caller-identity` → `Arn` contém `assumed-role/ResidenciaBackendTerraformProvisioner/`; `Account` igual ao do tfbackend                                                                                                                                                                                     | pré-apply | D3          |
| CA2  | Formato e validação                     | `terraform fmt -check -recursive && terraform validate` → exit 0                                                                                                                                                                                                                                                        | pré-apply | D1–D14      |
| CA3  | Backend parcial                         | `grep -nE '^\s*(bucket\|allowed_account_ids)\s*=' backend.tf` → vazio; `grep -c 'residencia-foundation/02-backend-stack.tfstate' backend.tf` → 1; `grep -c 'use_lockfile *= *true' backend.tf` → 1; `git check-ignore backend.s3.tfbackend` → caminho impresso; `git check-ignore backend.s3.tfbackend.example` → vazio | pré-apply | D2          |
| CA4  | Plano igual ao esperado                 | `terraform show -no-color 02-backend-stack.tfplan \| grep -E '^Plan:\|must be replaced\|will be destroyed'` → A: `Plan: 0 to add, 3 to change, 0 to destroy`, sem `replaced`/`destroyed`; B: `Plan: 72 to add, 0 to change, 0 to destroy`                                                                               | pré-apply | D1, D6–D8   |
| CA5  | Caminhos protegidos intocados           | Antes e depois: `git status --porcelain -- <protegidos>` e `git diff -- <protegidos> \| shasum` → saídas idênticas                                                                                                                                                                                                      | pré-apply | Contrato    |
| CA6  | Sem identificadores reais versionáveis  | Nos arquivos de `git diff --name-only -- .` e `git ls-files --others --exclude-standard -- .`: `grep -nE '[0-9]{12}'` → só `123456789012`; busca pelo bucket e domínio reais → vazia                                                                                                                                    | pré-apply | D2, D4, D15 |
| CA7  | State isolado e lock nativo             | `grep -rn 'terraform_remote_state\|dynamodb_table' *.tf` → vazio; `terraform state list` funciona só com a chave da 02                                                                                                                                                                                                  | pré-apply | D2          |
| CA8  | Contrato da API intacto                 | `git diff -- locals.tf apigateway.*.tf lambda.*.tf sqs.queues.tf iam.lambda_roles.tf` → vazio (exceto `fmt`)                                                                                                                                                                                                            | pré-apply | D5, D9–D12  |
| CA9  | Proteções declaradas                    | `grep -c 'deletion_protection *= *"ACTIVE"' cognito.user_pool.tf` → 1; `grep -c 'deletion_protection_enabled *= *true' dynamodb.table.tf` → 1; `grep -c 'prevent_destroy *= *true'` em cada um → 1; `grep -c 'force_destroy *= *false' s3.images.tf` → 1                                                                | pré-apply | D6–D8       |
| CA10 | Lock bloqueia concorrência              | Dois terminais: `terraform plan -lock-timeout=0s` simultâneos → o segundo falha com `Error acquiring the state lock`                                                                                                                                                                                                    | pré-apply | D2          |
| CA11 | Convergência                            | `terraform plan -detailed-exitcode` → exit 0                                                                                                                                                                                                                                                                            | pós-apply | Todas       |
| CA12 | Rejeição sem token, com CORS            | `curl -s -o /dev/null -w '%{http_code}' -X <M> "$API_URL/<rota>"` nas 7 operações → `401`; `curl -si "$API_URL/products" \| grep -i access-control-allow-origin` → `https://www.exemplo.com.br`                                                                                                                         | pós-apply | D5          |
| CA13 | Preflight                               | `curl -si -X OPTIONS -H 'Origin: https://www.exemplo.com.br' "$API_URL/<rota>"` nos 4 recursos → `200` com `Allow-Methods` de D5                                                                                                                                                                                        | pós-apply | D5          |
| CA14 | Fluxo ponta a ponta                     | Front com os outputs: cadastro, código, login, produto com imagem, compra de 1 unidade → `GET /orders` mostra `processed`; estoque `N-1`; DLQ `ApproximateNumberOfMessages = 0`                                                                                                                                         | pós-apply | D6–D11      |
| CA15 | Concorrência sem venda acima do estoque | Produto com estoque 1; dois `POST /orders` autenticados de 1 unidade em paralelo → no máximo 1 `processed`; estoque final `0` (nunca negativo)                                                                                                                                                                          | pós-apply | D9, D11     |
| CA16 | Proteções ativas                        | `aws cognito-idp describe-user-pool --user-pool-id <id> --query UserPool.DeletionProtection` → `ACTIVE`; `aws dynamodb describe-table --table-name residencia-f06-marketplace --query Table.DeletionProtectionEnabled` → `true`                                                                                         | pós-apply | D6, D7      |
| CA17 | Roles runtime                           | `aws iam get-role --role-name residencia-f06-<f>-role` → path `/residencia/runtime/` e boundary correta; `list-attached-role-policies` → vazio; `list-role-policies` → 1                                                                                                                                                | pós-apply | D12         |
| CA18 | Fila e ESM                              | `aws sqs get-queue-attributes --attribute-names All` → `VisibilityTimeout=90`, `maxReceiveCount` 3, DLQ `MessageRetentionPeriod=1209600`; `aws lambda list-event-source-mappings --function-name residencia-f06-order-processor` → `BatchSize=10`, `FunctionResponseTypes=[ReportBatchItemFailures]`                    | pós-apply | D9, D11     |
| CA19 | Logs e tracing                          | `aws logs describe-log-groups --log-group-name-prefix /aws/lambda/residencia-f06-` → 3 grupos com `retentionInDays=14`; `get-function-configuration` → `TracingConfig.Mode=Active`; `apigateway get-stage --stage-name prod` → `tracingEnabled=true`                                                                    | pós-apply | D10, D13    |

## 13. Hipóteses e perguntas em aberto

**Hipóteses:**

- **H1:** o state remoto da 02 existe com 72 recursos (plano §9). Não verificado (Q1).
- **H2:** a policy real da role pode diferir do arquivo em `access/` (por
  exemplo, já ter tags no ESM). Só o plan confirma.
- **H3:** com bucket e chave iguais, `init -reconfigure` com configuração
  parcial reaponta para o mesmo state sem migração; o backend S3 aceita
  `allowed_account_ids`; `dynamodb_table` está depreciado em favor de
  `use_lockfile`. Fonte: documentação do backend S3 do Terraform
  (developer.hashicorp.com), **não consultada por MCP** nesta sessão. CA4,
  CA7 e CA10 confirmam na prática.
- **H4:** a conta é de laboratório e isolada (condição para R12).
- **H5:** as Repository Variables da pipeline de backend apontam (ou serão
  apontadas) para as funções `residencia-f06-*`.
- **H6:** o SDK JS v3 não reenvia automaticamente `TransactionCanceledException`
  por conflito; a mensagem volta à fila (base de R8). Não verificado por MCP.

**Perguntas:**

- **Q1 (respondida):** qual cenário vale? **A** (state com 72 recursos, plan
  atual `No changes`) ou **B** (sem state e sem recursos `residencia-f06-*` na conta)?
  **Resposta:** cenário **B** (Ramires, 2026-12-15). A stack foi aplicada para
  teste e depois destruída de propósito com `terraform destroy`, para não gerar
  custo. O `terraform state list` deu 0 recursos, e a tabela, as 3 Lambdas, a
  fila e o bucket de imagens `residencia-f06-*` não existem na conta. Plano
  esperado: `72 to add, 0 to change, 0 to destroy`. (Uma resposta anterior
  indicava o cenário A; foi corrigida após a classificação do §11.)
- **Q2 (não bloqueante para implementar; bloqueante para o PR):** as mudanças
  locais fora da 02 (`.gitignore` modificado; remoção de
  `backend/lambdas/02-order-backend-api-lambda/.idea/**` e de
  `infrastructure/terraform/access/trusty-policy.json`) vão para outro commit/PR?
- **Q3 (não bloqueante):** pedir `cloudwatch:PutMetricAlarm` (alarme na DLQ) e
  `s3:PutBucketVersioning` (imagens) para um ADR futuro, ou aceitar o risco no laboratório?
- **Q4 (não bloqueante):** subir `maxReceiveCount` para 5, como recomenda a AWS?
  Muda o contrato da Sprint 2; exige novo ADR.
- **Q5 (não bloqueante):** limitar o ESM com `scaling_config.maximum_concurrency`
  (mínimo 2) para reduzir contenção? Exige novo ADR.
- **Q6 (não bloqueante, com prazo):** quando migrar a order-api de `dotnet8`
  (para `dotnet10`)? Mexe em `backend/`, `package.sh` e runtime; precisa de
  ADR antes de 29/07/2027.
- **Q7 (não bloqueante):** a stack 01 tem o mesmo problema de literais no
  `backend.tf` (F5). Abrir um ADR próprio para ela?

## 14. Fontes

- **Repositório (somente leitura):**
  - `README.md`; `infrastructure/terraform/README.md`; `infrastructure/terraform/stacks/README.md`
  - `docs/labs/sprint-06/sprint-06.md`; `docs/labs/sprint-06/plano-02-backend-stack.md`
  - `infrastructure/terraform/stacks/00-remote-backend-stack/s3.bucket.tf`;
    `01-frontend-stack/backend.tf`, `versions.tf`
  - `infrastructure/terraform/stacks/02-backend-stack/*.tf`, `terraform.tfvars.example`
  - `infrastructure/terraform/access/BACKEND.md`, `backend-permissions-policy.json`, `backend-runtime-boundary.json`
  - `infrastructure/catch-up/components/marketplace-backend.yaml`, `marketplace-backend-rds.yaml`
  - `backend/README.md`, `backend/package.sh`,
    `backend/lambdas/03-order-processor-lambda/src/index.ts`,
    `.../processors/dynamodb-order-processor.ts`,
    `backend/lambdas/02-order-backend-api-lambda/Data/DynamoCommerceRepository.cs`
  - `.github/workflows/backend.yml`; `.gitignore`
- **Terraform Registry (MCP):**
  - `hashicorp/aws` mais recente: 6.75.0
  - `aws_dynamodb_table` 6.75.0: `deletion_protection_enabled`; `hash_key` força novo recurso
  - `aws_lambda_event_source_mapping` 6.75.0: `scaling_config.maximum_concurrency` (>= 2), `tags`/`tags_all` com `default_tags`, `function_response_types`
- **AWS (MCP de documentação):**
  - https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-configure.html (visibility >= 6 × timeout; `maxReceiveCount` >= 5)
  - https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-scaling.html (maximum concurrency)
  - https://docs.aws.amazon.com/lambda/latest/dg/runtime-support-policy.html (`dotnet8`: depreciado em 10/11/2026; bloqueio de criação 29/07/2027; de atualização 31/08/2027)
  - https://docs.aws.amazon.com/lambda/latest/dg/lambda-runtimes.html (`nodejs24.x` até 30/04/2028; `dotnet10` disponível)
  - https://docs.aws.amazon.com/lambda/latest/dg/tags-esm.html (`Tags` em `CreateEventSourceMapping` exige permissão de tag)
  - https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-settings-deletion-protection.html (`DeletionProtection` inativo por padrão via API; exige `UpdateUserPool` para desativar antes de apagar)
  - https://repost.aws/knowledge-center/lambda-retrying-valid-sqs-messages
- **Sem consulta por MCP (H3):** https://developer.hashicorp.com/terraform/language/backend/s3
