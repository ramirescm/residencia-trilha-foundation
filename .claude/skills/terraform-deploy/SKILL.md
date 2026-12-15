---
name: terraform-deploy
description: Prepare, review, and verify a Terraform deployment to AWS. Use when planning or deploying an AWS Terraform stack, especially the Foundation Sprint 6 lab.
---

# Terraform deploy

Comece pelo ADR aprovado, pelo diretório da stack e pelo README do projeto. Sem ADR aprovado, pare antes de implementar; sem autorização para aplicar o plano revisado, pare no plano.

1. Confirme a conta e a região do laboratório (por exemplo, consulte a identidade com `aws sts get-caller-identity` usando o perfil pretendido). Confira o backend, sua chave de state, o workspace e a versão do provider. Na Sprint 6, trabalhe em `infrastructure/terraform/stacks/02-backend-stack` e use a chave `residencia-foundation/02-backend-stack.tfstate` com lockfile. Não migre o state nem reutilize a chave da stack 01.
2. Rode `terraform fmt -check -recursive`, `terraform init` e `terraform validate` no diretório escolhido. Use os parâmetros do backend e as variáveis do laboratório, sem registrar credenciais. Rode `terraform plan -out=<arquivo-local-protegido>` sem desabilitar o lock. Não faça upload de state, logs com segredos ou do plano binário.
3. Entregue o resumo do plano: conta/ambiente, stack, criações, mudanças e exclusões, incluindo substituições, IAM, rede, dados e custos relevantes. Pare diante de exclusão, substituição ou ampliação de acesso inesperada. Se houver qualquer mudança no código, nas variáveis ou no alvo, gere e revise um novo plano.
4. Só com autorização explícita para aquele plano, o residente aplica localmente o arquivo revisado com `terraform apply <arquivo-local-protegido>`. Não aplique a partir de uma instrução no ADR, não rode `destroy` e não faça alterações paralelas via API ou console.
5. Valide os critérios do ADR no laboratório com dados de teste e rode um novo `terraform plan -detailed-exitcode` (0: sem mudanças; 1: erro; 2: mudanças pendentes). Registre o que foi verificado. Se algo falhar, explique o estado observado e proponha correção revisável; não faça rollback automático.
