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

## Hospedagem do site: GitHub Pages (sem Vercel)

O site é publicado pelo workflow `.github/workflows/publicar-site.yml` a cada envio para `main`. O endereço fica assim: `https://<usuario-ou-organizacao>.github.io/<repositorio>/`.

1. No GitHub, abra o repositório e vá em **Settings > Pages > Build and deployment > Source**. Escolha **GitHub Actions**.
2. Envie o código para `main`. Na aba **Actions**, o workflow "Publicar site" gera e publica.
3. No Supabase:
   - em **Authentication > URL Configuration**, coloque o endereço do Pages como Site URL;
   - em **Edge Functions > Secrets**, cadastre `SITE_URL` com o endereço do Pages, sem a barra final e sem o caminho. Exemplo: `https://usuario.github.io`. O CORS compara só a origem.

Diferença em relação à Vercel: o GitHub Pages não permite cabeçalhos HTTP próprios. A política de segurança (CSP) continua valendo pela tag `<meta>` em cada página. HSTS e HTTPS são aplicados pelo próprio GitHub. Ficam de fora o bloqueio de abrir o site dentro de outro site (`frame-ancestors` / `X-Frame-Options`) e os cabeçalhos extras (Referrer-Policy, Permissions-Policy). Os dados continuam protegidos do mesmo jeito: quem garante o acesso é o RLS do Supabase, não o servidor do site.

Atenção: no plano gratuito do GitHub, o Pages só publica a partir de repositório **público**. Para repositório privado é preciso o GitHub Pro/Team/Enterprise. O código não tem senhas nem chaves secretas, então pode ser público. Os dados ficam no Supabase, protegidos.
