// =====================================================================
// Configuracao do app.
// Em producao, URL e chave vem das variaveis de ambiente do build
// (SUPABASE_URL e SUPABASE_ANON_KEY na Vercel) e nao ficam no repositorio.
// Os valores abaixo so servem para rodar localmente sem build.
//
// A chave "anon"/"publishable" e publica por natureza (todo app web que
// fala com o Supabase a entrega ao navegador). A seguranca esta nas regras
// do banco (RLS e funcoes), nao no segredo dela.
// NUNCA use aqui a chave "service_role"/"secret".
// =====================================================================
/* global __SUPABASE_URL__, __SUPABASE_ANON_KEY__ */
export const CONFIG = {
  SUPABASE_URL: typeof __SUPABASE_URL__ !== 'undefined' ? __SUPABASE_URL__ : 'https://SEU-PROJETO.supabase.co',
  SUPABASE_ANON_KEY: typeof __SUPABASE_ANON_KEY__ !== 'undefined' ? __SUPABASE_ANON_KEY__ : 'COLE-AQUI-A-CHAVE-PARA-TESTE-LOCAL',

  NOME_APP: 'Auditorias 5S',
  EMPRESA: 'Hennings',

  // Botoes de login exibidos
  LOGIN_MICROSOFT: true,   // conta Microsoft da empresa (provedor Azure no Supabase)
  LOGIN_LINK_EMAIL: true,  // link por e-mail para e-mails cadastrados (leitores)
  LOGIN_SENHA: true,       // usuario (nome + cracha) e senha: auditores e usuario generico

  // Dominio interno do login por usuario. Deve ser igual ao LOGIN_DOMINIO da
  // Edge Function gerenciar-usuario. Nenhum e-mail e enviado para ele.
  LOGIN_DOMINIO: 'login.hennings.com.br',

  // Historico mostrado na tela do setor (igual ao app atual)
  HISTORICO_MESES: 2,
  HISTORICO_LIMITE: 100,

  // Mascote: coloque a imagem oficial do leao em web/img/leao.png
  MASCOTE: 'img/leao.png',
  LOGO: 'img/logo-h.svg',
};
