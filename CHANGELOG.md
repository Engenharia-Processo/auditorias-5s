# Registro de alterações

## 1.1.0 - Arquitetura modular (branch `arquitetura-modular`)

Sem mudança visual nem funcional: telas, identidade, campos, regras, histórico e fluxos preservados.

- **Front em camadas:** telas → serviços (`dados`, `arquivos`, `autenticacao`) → contrato neutro → adaptador do provedor (`web/js/infra/supabase/`). Nenhuma tela usa mais a biblioteca do Supabase; a biblioteca é carregada só pelo adaptador.
- **Configuração central:** `DATABASE_PROVIDER`, `DATABASE_URL`, `DATABASE_PUBLIC_KEY`, `DATABASE_SCHEMA`, `STORAGE_PROVIDER`, `STORAGE_BUCKET`, `AUTH_PROVIDER` (nomes antigos `SUPABASE_URL`/`SUPABASE_ANON_KEY` continuam aceitos). `.env.example` documentado.
- **Regras de negócio puras** em `web/js/regras/` (nota, penalização coletiva, validação, cronograma, desempenho), usadas pela tela e pelos testes.
- **Banco:** migration 08 cria o módulo de compatibilidade (6 funções) e faz todas as funções e políticas usarem ele; nenhuma tabela ou dado alterado. Funções internas do módulo não ficam expostas.
- **Migração e backup:** `scripts/migracao/` (exportar, baixar fotos, importar com ids preservados e em transação, validar com checksums, órfãos, fotos e contadores).
- **Testes novos:** verificação de camadas no build; 9 testes de regras; 237 auditorias aleatórias com equivalência banco × regras; ida e volta de migração; teste 20 (portabilidade).
- **Documentação:** `docs/` (arquitetura, modelo de dados gerado do banco, regras, configuração, migração, backup, testes, versões).

## 1.0.0 - Versão estável de referência (tag `v1.0.0-estavel`)

- 17 tabelas, cronograma, penalização coletiva por unidade, fechamento do mês, administrador da unidade, gestão com 8 análises, relatórios mensal/semestral/anual, painel público sem login.
