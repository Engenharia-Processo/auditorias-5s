# Configuração e integrações

## 8. Variáveis de ambiente

Todas as configurações externas vêm de variáveis de ambiente. O arquivo `.env.example` lista todas, sem valores reais. **Não existe credencial no código-fonte.**

### Do front

São injetadas no build e vão para o navegador, por isso **só levam valores públicos**.

| Variável | Exemplo | Para que serve |
| --- | --- | --- |
| `DATABASE_PROVIDER` | `supabase` | Qual adaptador de dados usar (`web/js/infra/<provedor>/`) |
| `DATABASE_URL` | `https://abcd.supabase.co` | URL **pública** da API do provedor. O build recusa `postgres://`. |
| `DATABASE_PUBLIC_KEY` | `sb_publishable_...` | Chave **pública** do provedor. O build recusa a service_role/secret. |
| `DATABASE_SCHEMA` | `public` | Esquema do banco |
| `STORAGE_PROVIDER` | `supabase` | Qual adaptador de arquivos usar. Padrão: o mesmo do banco. |
| `STORAGE_BUCKET` | `fotos` | Repositório das fotos. Deve ser igual a `public.bucket_fotos()` no banco. |
| `AUTH_PROVIDER` | `supabase` | Qual adaptador de login usar. Padrão: o mesmo do banco. |

**Política de segurança (CSP):** o endereço de `DATABASE_URL` precisa estar liberado em `connect-src` e `img-src` no `vercel.json`. O build confere isso e para com erro se faltar. Nas páginas geradas, o build troca o curinga `*.supabase.co` pelo endereço exato configurado. Ao trocar de provedor, atualize esses dois itens do `vercel.json`. É o único ponto da hospedagem que cita o provedor.

Os nomes antigos `SUPABASE_URL` e `SUPABASE_ANON_KEY` continuam aceitos. Quem já configurou a Vercel não precisa mudar nada.

### Do servidor

Nunca vão para o front nem para o GitHub.

| Variável | Onde | Para que serve |
| --- | --- | --- |
| `SITE_URL` | segredo da função `gerenciar-usuario` | Endereço do app (links de convite) |
| `LOGIN_DOMINIO` | segredo da função e `web/js/config.js` | Domínio interno do login por usuário (os dois iguais) |
| `ORIGEM` / `DESTINO` | computador da equipe | Conexão direta dos bancos, para backup e migração |
| `SUPABASE_SERVICE_ROLE_KEY` | computador da equipe | Só para baixar as fotos (`exportar_fotos.mjs`) |

## 9. GitHub

O passo a passo de branches está em VERSOES.md.

- **Repositório:** suba a pasta do projeto. O `.gitignore` já exclui `node_modules`, `dist` e `.env`.
- **Versão estável:** a tag `v1.0.0-estavel` marca a versão aprovada antes da arquitetura modular.
- **Branches:**
  - `main` é sempre a versão estável;
  - o trabalho novo vai em branch própria (`arquitetura-modular`, `feature/...`) e entra por pull request.
- **Testes automáticos:** o GitHub Actions (`.github/workflows/`) roda a cada push e pull request:
  - separação de camadas;
  - regras puras;
  - migrations, seed e permissões;
  - equivalência;
  - teste de migração.
- **Proteção de branch (recomendado):** em Settings > Branches, exija pull request e testes passando para a `main`.

## 10. Supabase (provedor atual)

1. Crie o projeto (região São Paulo).
2. Rode `supabase/migrations/` **em ordem**:
   - 01–05: estrutura e segurança;
   - 06–07: cadastros, cronograma e penalização;
   - 08: módulo de compatibilidade.
3. Rode `supabase/seed.sql`.
4. Rode `supabase/verificar_estrutura.sql`: tudo precisa estar OK, inclusive as 2 linhas de "Portabilidade".
5. Configure a autenticação. Os detalhes estão no README, passo 2:
   - sem cadastro aberto;
   - provedor Email ligado;
   - senha mínima de 8 caracteres;
   - opcional: Azure (Microsoft).
6. Publique a função: `supabase functions deploy gerenciar-usuario` e `supabase secrets set SITE_URL=... LOGIN_DOMINIO=...`.
7. Copie a URL e a chave **publishable/anon** do projeto para `DATABASE_URL` e `DATABASE_PUBLIC_KEY` na Vercel.

**O que é específico do Supabase:**

| Onde | O quê | Substituição |
| --- | --- | --- |
| `web/js/infra/supabase/` | Biblioteca supabase-js | Novo adaptador |
| Migration 08 (6 funções) | `auth.uid()`, `auth.jwt()`, `auth.users`, `storage.objects` | Reescrever as 6 funções |
| Migration 05 | Bucket e políticas de `storage.objects` | Regras de acesso do novo armazenamento |
| `supabase/functions/` | Edge Function (Deno) | Mesmo serviço em outro servidor (Node, Azure Functions...) |
| GRANTs | Papéis `anon` e `authenticated` | Criar papéis com o mesmo nome, ou mapear no backend |

## 11. Armazenamento de imagens

- **Endereço:** cada foto fica em `<unidade_id>/<auditoria_id>/<pergunta_id>/<id_da_foto>.jpg`. O padrão é definido em `servicos/arquivos.js` e é o mesmo em qualquer armazenamento.
- **Registro no banco:** a tabela `imagens` guarda caminho, auditoria, pergunta, setor, quem enviou, tamanho, legenda e data. O banco é a fonte da verdade sobre quais fotos existem.
- **Envio:** o app envia as fotos **antes** de gravar a auditoria. `registrar_auditoria` só aceita fotos que existem no armazenamento (`arquivo_existe`), e reenviar o mesmo caminho não duplica.
- **Visualização:** por links temporários de 5 minutos, só para quem pode ver a unidade. O perfil Consulta e o painel público não veem fotos.
- **Tamanho:** o app reduz para no máximo 1280 px (cerca de 150–300 KB por foto).
- **Troca do armazenamento:** é preciso fazer três coisas:
  - novo adaptador `arquivos`;
  - reescrever `arquivo_existe` e `tamanho_arquivo`;
  - copiar a pasta `fotos/` exportada mantendo os caminhos.

  O formulário e os relatórios não mudam.
