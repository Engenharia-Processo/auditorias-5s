# Controle de versões

## Situação atual do repositório

| Referência | O que é |
| --- | --- |
| tag `v1.0.0-estavel` | Versão aprovada antes da arquitetura modular: cronograma, penalização coletiva, painel público, 17 tabelas. Ponto seguro de retorno. |
| branch `main` | Aponta para a versão estável |
| branch `arquitetura-modular` | Versão 1.1.0: camadas, adaptador, módulo de compatibilidade, migração. Um commit por etapa. |
| `docs/referencia/` | Retrato da v1.0.0: estrutura completa do banco (`estrutura_v1.0.0.sql`) e as 34 chaves estrangeiras (`relacionamentos_v1.0.0.txt`) |

O zip entregue já contém a pasta `.git` com esse histórico.

## Subir para o GitHub pela primeira vez

```bash
cd Auditorias-5S-Hennings
git remote add origin https://github.com/<conta>/<repositorio>.git
git push -u origin main
git push origin arquitetura-modular
git push origin --tags
```

Depois, no GitHub:

1. Abra um pull request de `arquitetura-modular` para `main`.
2. Confira os testes automáticos (aba Actions).
3. Revise e faça o merge só depois da validação.

## Regras do dia a dia

1. **A `main` só recebe código por pull request**, com os testes passando. Configure em Settings > Branches > Branch protection.
2. **Cada mudança vai numa branch própria:** `feature/<assunto>`, `correcao/<assunto>`.
3. **O banco muda por migration nova**, numerada em sequência. Uma migration já aplicada nunca é editada: corrige-se com outra.
4. **Cada entrega estável recebe uma tag** (`v1.1.0`, `v1.2.0`...) e uma linha no `CHANGELOG.md`.
5. **Antes de mudar a estrutura do banco**, faça o backup completo (BACKUP.md) e regenere o modelo de dados (`python3 scripts/gerar_modelo_dados.py`).

## Reverter

| Situação | Como reverter |
| --- | --- |
| Código (front) | Na Vercel, Deployments > escolha o deploy anterior > Promote to Production. Ou `git revert <commit>` e um novo push. |
| Voltar tudo para a versão estável | `git checkout v1.0.0-estavel` (só leitura) ou `git switch -c volta v1.0.0-estavel` |
| Banco | Migrations não se desfazem sozinhas. Restaure o backup feito antes da mudança (BACKUP.md). A migration 08 não altera tabelas nem dados, só como as funções chamam o provedor. |
