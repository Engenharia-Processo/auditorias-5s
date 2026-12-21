// =====================================================================
// REGISTRO DE PROVEDORES
// Escolhe o adaptador de dados, de arquivos e de autenticacao pelo que
// esta em config.js (DATABASE_PROVIDER, STORAGE_PROVIDER, AUTH_PROVIDER).
//
// Para incluir um provedor novo:
//   1. crie web/js/infra/<nome>/index.js exportando { dados, arquivos, autenticacao }
//      (as funcoes listadas em CONTRATO, em contrato.js);
//   2. importe e registre abaixo;
//   3. troque as variaveis de ambiente do build.
// Nenhuma tela, servico ou regra precisa mudar.
// =====================================================================
import { CONFIG } from '../config.js';
import { validarAdaptador } from './contrato.js';
import * as supabase from './supabase/index.js';

const REGISTRADOS = { supabase };

function escolher(tipo, nome) {
  const prov = REGISTRADOS[nome];
  if (!prov) throw new Error(`Provedor "${nome}" não registrado para ${tipo}. Disponíveis: ${Object.keys(REGISTRADOS).join(', ')}.`);
  return validarAdaptador(tipo, nome, prov[tipo]);
}

export const adaptadorDados = escolher('dados', CONFIG.DATABASE_PROVIDER);
export const adaptadorArquivos = escolher('arquivos', CONFIG.STORAGE_PROVIDER);
export const adaptadorAutenticacao = escolher('autenticacao', CONFIG.AUTH_PROVIDER);

// Inicializa uma vez (carrega a biblioteca do provedor, cria o cliente).
export const pronto = adaptadorDados.iniciar(CONFIG);
