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
/* global __DATABASE_PROVIDER__, __DATABASE_URL__, __DATABASE_PUBLIC_KEY__, __DATABASE_SCHEMA__, __STORAGE_PROVIDER__, __STORAGE_BUCKET__, __AUTH_PROVIDER__ */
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

  // Mascote: coloque a imagem oficial do leao em web/img/leao.png
  MASCOTE: 'img/leao.png',
  LOGO: 'img/logo-h.svg',
};
