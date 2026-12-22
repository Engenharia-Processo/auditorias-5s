// =====================================================================
// CONFIGURACAO CENTRAL DO APP
//
// Provedores e enderecos vem das variaveis de ambiente do build
// (ver .env.example e docs/CONFIGURACAO.md). Nada de credencial no codigo.
// Os valores padrao abaixo so servem para rodar localmente sem build.
//
// O navegador so recebe a URL publica do provedor e a chave PUBLICA
// (no Supabase, a "anon"/"publishable"). A seguranca esta nas regras do
// banco, nao no segredo dela. Chaves secretas nunca entram aqui: o build
// recusa a service_role.
// =====================================================================
/* global __APP_VERSAO__, __APP_COMMIT__, __APP_BUILD__, __APP_AMBIENTE__, __DATABASE_PROVIDER__, __DATABASE_URL__, __DATABASE_PUBLIC_KEY__, __DATABASE_SCHEMA__, __STORAGE_PROVIDER__, __STORAGE_BUCKET__, __AUTH_PROVIDER__ */
const env = (v, padrao) => (v === undefined || v === null || v === '' ? padrao : v);

export const CONFIG = {
  // ---- Provedores (trocar aqui = trocar de banco; ver docs/MIGRACAO.md)
  DATABASE_PROVIDER: env(typeof __DATABASE_PROVIDER__ !== 'undefined' ? __DATABASE_PROVIDER__ : '', 'supabase'),
  DATABASE_URL: env(typeof __DATABASE_URL__ !== 'undefined' ? __DATABASE_URL__ : '', 'https://SEU-PROJETO.supabase.co'),
  DATABASE_PUBLIC_KEY: env(typeof __DATABASE_PUBLIC_KEY__ !== 'undefined' ? __DATABASE_PUBLIC_KEY__ : '', 'COLE-AQUI-A-CHAVE-PUBLICA-PARA-TESTE-LOCAL'),
  DATABASE_SCHEMA: env(typeof __DATABASE_SCHEMA__ !== 'undefined' ? __DATABASE_SCHEMA__ : '', 'public'),
  STORAGE_PROVIDER: env(typeof __STORAGE_PROVIDER__ !== 'undefined' ? __STORAGE_PROVIDER__ : '', 'supabase'),
  STORAGE_BUCKET: env(typeof __STORAGE_BUCKET__ !== 'undefined' ? __STORAGE_BUCKET__ : '', 'fotos'),
  AUTH_PROVIDER: env(typeof __AUTH_PROVIDER__ !== 'undefined' ? __AUTH_PROVIDER__ : '', 'supabase'),

  // ---- Versao (preenchida pelo build; ver Admin > Versoes)
  VERSAO: env(typeof __APP_VERSAO__ !== 'undefined' ? __APP_VERSAO__ : '', '1.3.0'),
  COMMIT: env(typeof __APP_COMMIT__ !== 'undefined' ? __APP_COMMIT__ : '', 'local'),
  BUILD: env(typeof __APP_BUILD__ !== 'undefined' ? __APP_BUILD__ : '', ''),
  AMBIENTE: env(typeof __APP_AMBIENTE__ !== 'undefined' ? __APP_AMBIENTE__ : '', 'local'),

  NOME_APP: 'Auditorias 5S',
  EMPRESA: 'Hennings',

  // Botoes de login exibidos
  LOGIN_MICROSOFT: true,   // conta Microsoft da empresa
  LOGIN_LINK_EMAIL: true,  // link por e-mail para e-mails cadastrados (leitores)
  LOGIN_SENHA: true,       // usuario (nome + cracha) e senha: auditores e usuario generico

  // Dominio interno do login por usuario. Deve ser igual ao LOGIN_DOMINIO da
  // funcao de servidor gerenciar-usuario. Nenhum e-mail e enviado para ele.
  LOGIN_DOMINIO: 'login.hennings.com.br',

  // Historico mostrado na tela do setor
  HISTORICO_MESES: 2,
  HISTORICO_LIMITE: 100,

  // Mascote Léo 5S (selo "Programa 5S")
  MASCOTE: 'img/leao.webp',
  LOGO: 'img/logo-h.svg',
};
