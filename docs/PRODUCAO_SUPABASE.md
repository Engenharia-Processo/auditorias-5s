# Projeto Supabase de produção

- Projeto: **auditorias-5s-hennings** (ref `gonbdlgqgdxesjlqzevt`, região São Paulo, sa-east-1)
- URL da API: `https://gonbdlgqgdxesjlqzevt.supabase.co`
- Chave pública (publishable): `sb_publishable_EOzn8i92Vq1slmiSm_lioA_9BSiWTnC`. É pública e pode ir no navegador. Nunca use a service_role no front.

## Situação em 21/12/2026

| Item | Situação |
|---|---|
| Migrations 01 a 09 | Aplicadas |
| Carga inicial: 3 unidades, 126 setores, 6 checklists, 232 perguntas | Carregada e conferida por md5 com o `seed.sql` |
| 19 tabelas com RLS, 10 views, bucket `fotos` privado | Conferido |
| Dependências do provedor fora do módulo de compatibilidade | 0 |
| Acesso anônimo | Só `vw_publico_unidades` e `vw_publico_setores`. Tabelas, fotos, backups e RPC bloqueados (testado) |
| Função `gerenciar-usuario` | Publicada (v1, verify_jwt ligado) |
| Primeiro administrador | Pendente: o dono da conta cria a senha no painel |
| Segredos SITE_URL e LOGIN_DOMINIO | Pendente: SITE_URL só existe depois de publicar na Vercel |
| Desligar cadastro aberto (Allow new users to sign up) | Pendente: painel do Supabase |

Alertas do Supabase Advisor ("Security Definer View" e "SECURITY DEFINER function executable") são intencionais. As views filtram por `pode_consultar` ou `pode_ver_unidade`, e cada função confere a permissão por dentro. Os testes em `testes/01_testes_seguranca.sql` cobrem esses casos.

## Variáveis da Vercel

```
DATABASE_PROVIDER=supabase
DATABASE_URL=https://gonbdlgqgdxesjlqzevt.supabase.co
DATABASE_PUBLIC_KEY=sb_publishable_EOzn8i92Vq1slmiSm_lioA_9BSiWTnC
DATABASE_SCHEMA=public
STORAGE_PROVIDER=supabase
STORAGE_BUCKET=fotos
AUTH_PROVIDER=supabase
```
