# Arquitetura

O Supabase é o **primeiro provedor** do sistema, não uma dependência definitiva. O app está dividido em camadas. Para trocar de banco, de armazenamento de fotos ou de login, troca-se um **adaptador** e o **módulo de compatibilidade**. Telas, formulários, painéis e regras de negócio continuam os mesmos.

## 1. Visão geral

```mermaid
flowchart TB
  subgraph Navegador
    T["Telas<br/>auditar · gestão · relatórios · admin · público"]
    R["Regras de negócio puras<br/>web/js/regras"]
    S["Serviços<br/>dados · arquivos · autenticação"]
    C["Contrato neutro<br/>infra/contrato.js"]
    A["Adaptador do provedor ativo<br/>infra/supabase/"]
    T --> S
    T --> R
    S --> C
    S --> A
  end
  subgraph Provedor["Provedor atual: Supabase"]
    API["API de dados"]
    DB[("PostgreSQL<br/>tabelas · regras no servidor · RLS")]
    MC["Módulo de compatibilidade<br/>usuario_atual · arquivo_existe · ..."]
    ST["Armazenamento de fotos"]
    AU["Autenticação"]
    API --> DB --> MC
    MC -.-> ST
    MC -.-> AU
  end
  A --> API
  A --> ST
  A --> AU
```

**Onde fica cada responsabilidade:**

| Camada | Pasta | Responsável por | Conhece o fornecedor? |
| --- | --- | --- | --- |
| Apresentação | `web/*.html`, `web/js/{auditar,painel,relatorio,admin,publico,comum}.js`, `web/css` | Telas, formulários, dashboards, navegação, responsividade | Não |
| Regras de negócio (referência) | `web/js/regras/` | Nota, penalização coletiva, validação, situação do cronograma, faixas de desempenho | Não (funções puras, sem `import`) |
| Serviços | `web/js/servicos/` | Porta única das telas para dados, fotos e login | Não |
| Contrato | `web/js/infra/contrato.js` | Formato neutro de consultas, erros padronizados e lista de funções obrigatórias | Não |
| Acesso aos dados (adaptador) | `web/js/infra/<provedor>/` | Tradução para o provedor, transações, paginação, erros | **Sim, e só aqui** |
| Regras no servidor | `supabase/migrations/` (funções SQL) | Garantia das regras: ninguém grava nota ou penalização pelo navegador | Não: SQL padrão PostgreSQL |
| Módulo de compatibilidade | migration `…08_isolar_provedor.sql` | Usuário logado, e-mail, foto enviada, tamanho, último acesso | **Sim, e só aqui** (6 funções) |
| Armazenamento | `web/js/servicos/arquivos.js` + adaptador | Envio, links temporários, exclusão, padrão de endereço | Só no adaptador |

Essa separação é **verificada automaticamente**:

- `scripts/verificar_camadas.mjs` roda em todo build e falha se uma tela, serviço ou regra usar a biblioteca ou a sintaxe de um fornecedor.
- O teste 20 do banco e o `verificar_estrutura.sql` falham se alguma função ou política fora do módulo de compatibilidade usar `auth.*` ou `storage.*`.

### Por que as regras existem em dois lugares

As regras são **executadas no servidor**, nas funções do banco. É isso que garante a segurança: o navegador não consegue gravar uma nota ou uma penalização diferente.

A **mesma regra** também existe em JavaScript puro, em `web/js/regras/`. Ela serve para:

1. a tela mostrar a prévia da nota e validar antes de enviar;
2. documentar a regra de forma executável;
3. o **teste de equivalência** provar, com centenas de auditorias aleatórias, que o banco calcula exatamente o mesmo;
4. um provedor futuro sem funções no banco aplicar a regra num serviço de servidor, com a mesma prova de equivalência (ver MIGRACAO.md).

## 2. Estrutura de diretórios

```
web/                         aplicação (o que vai para o navegador)
  *.html                     páginas: index (auditar), painel (gestão), relatorio, admin, publico
  css/app.css                identidade visual e responsividade
  img/                       logo e mascote
  vendor/                    bibliotecas de terceiros versionadas (carregadas só pelo adaptador)
  js/
    config.js                configuração central (provedores, URLs, opções)
    comum.js                 componentes de tela compartilhados (login, cabeçalho, modais, formatação)
    auditar.js painel.js relatorio.js admin.js publico.js   telas
    rascunho.js              rascunho local da auditoria (IndexedDB do aparelho)
    regras/index.js          regras de negócio puras
    servicos/                dados.js · arquivos.js · autenticacao.js
    infra/
      contrato.js            contrato neutro + validação de adaptadores
      provedores.js          escolhe o adaptador pela configuração
      supabase/index.js      adaptador Supabase (dados, arquivos, autenticação)
supabase/
  migrations/                estrutura, segurança, regras no servidor, módulo de compatibilidade (em ordem)
  seed.sql                   carga inicial (unidades, setores, checklists)
  functions/gerenciar-usuario/   serviço de servidor: criar usuário, redefinir senha
  verificar_estrutura.sql    conferência do banco (só leitura)
scripts/
  build.mjs                  build de produção (minifica, injeta configuração, confere camadas)
  verificar_camadas.mjs      verificação da separação em camadas
  gerar_seed.py              gera o seed a partir das planilhas de checklist
  gerar_modelo_dados.py      gera docs/MODELO_DE_DADOS.md do banco real
  migracao/                  exportar.sh · exportar_fotos.mjs · importar.sh · validar_migracao.mjs · tabelas.txt
testes/
  00_shim_supabase.sql       simula o mínimo do Supabase num PostgreSQL comum
  01_testes_seguranca.sql    regras e permissões (20 grupos)
  02_cenarios_aleatorios.sql cenários para o teste de equivalência
  03_teste_migracao.sh       ida e volta: exportar, banco novo, importar, validar
  regras/                    testes das regras puras e da equivalência banco × regras
  ui_playwright.py           teste visual de todas as telas (celular e desktop)
docs/                        esta documentação (+ referencia/ com o retrato da versão estável)
.env.example                 variáveis a preencher (sem valores reais)
```

## 3. Módulos

### `web/js/config.js`: configuração central

Lê os provedores e endereços das variáveis de ambiente injetadas no build:

- `DATABASE_PROVIDER`, `DATABASE_URL`, `DATABASE_PUBLIC_KEY`, `DATABASE_SCHEMA`;
- `STORAGE_PROVIDER`, `STORAGE_BUCKET`;
- `AUTH_PROVIDER`.

Ver CONFIGURACAO.md.

### `web/js/infra/contrato.js`: contrato da camada de dados

- `Consulta`: descrição neutra de uma leitura ou alteração.
  - Leitura e projeção: `campos`.
  - Filtros: `igual`, `diferente`, `maior`, `maiorIgual`, `menor`, `menorIgual`, `em`, `nulo`.
  - Ordem e paginação: `ordenar`, `limite`, `faixa`.
  - Cardinalidade: `um`, `talvezUm`.
  - Alterações: `inserir`, `atualizar`, `excluir`.
  - Alteração ou exclusão sem filtro é **bloqueada** na própria camada.
- `ErroDados`: erro padronizado. Os códigos são `sem_permissao`, `sessao_expirada`, `sem_conexao`, `nao_encontrado`, `conflito`, `regra` e `desconhecido`.
- `CONTRATO`: funções obrigatórias de cada adaptador.
  - Dados: `iniciar`, `executarConsulta`, `executarOperacao`, `chamarServico`.
  - Arquivos: `enviar`, `urlsTemporarias`, `excluir`.
  - Autenticação: `sessao`, `entrarComSenha`, `entrarComProvedor`, `enviarLinkAcesso`, `trocarSenha`, `sair`, `aoMudarSessao`.
- Projeção aninhada: `'id, setores(nome), respostas(resultado, perguntas(texto))'` segue as chaves estrangeiras documentadas em MODELO_DE_DADOS.md. Num banco SQL, vira join.

### `web/js/servicos/`: o que as telas usam

- **`dados`**
  - `de(recurso)`: consultas e alterações em tabelas e visões.
  - `executar(operacao, parametros)`: operações de negócio no servidor (tabela abaixo).
  - `servico(nome, corpo)`: serviços de servidor.
  - `todos(...)`: paginação automática.
  - `emLotes(...)`: consultas por listas grandes de ids.
- **`arquivos`**
  - `caminhoFoto(...)`: padrão de endereço `<unidade>/<auditoria>/<pergunta>/<foto>.jpg`.
  - `enviarFoto`, `urlsTemporarias`, `excluir`.
- **`autenticacao`**
  - `sessao`, `entrarComSenha` (converte usuário em identificador interno), `entrarComMicrosoft`, `enviarLinkAcesso`, `trocarSenha`, `sair`, `aoSair`.

### Operações de negócio no servidor (contrato com o banco)

| Operação | Parâmetros | O que faz |
| --- | --- | --- |
| `registrar_auditoria` | `dados` (json: unidade, setor, tipo, responsável, respostas, imagens, cronograma) | Valida tudo, confere as fotos enviadas, calcula a nota, vincula ao cronograma, recalcula a penalização do mês e devolve o resumo |
| `cancelar_auditoria` | `p_id`, `p_motivo` | Cancela (sem apagar) e recalcula o mês |
| `iniciar_agendamento` | `p_cronograma` | Marca o agendamento como "em andamento" |
| `fechar_competencia` | `p_unidade`, `p_competencia`, `p_publicar` | Fecha o mês (congela notas) e, se quiser, libera ao público |
| `reabrir_competencia` | `p_unidade`, `p_competencia`, `p_motivo` | Reabre o mês (permissão "Reabrir mês fechado") e recalcula |
| `publicar_resultados` | `p_unidade`, `p_competencia`, `p_publicar` | Libera ou recolhe as notas do painel público |
| `meu_perfil` | — | Tipo, situação, unidades, permissões e auditor do usuário logado |
| `registrar_acesso` | — | Grava o acesso no registro de ações |
| `confirmar_troca_senha` | — | Encerra a obrigação de trocar a senha temporária |
| `admin_listar_usuarios` | — | Usuários que quem chamou pode gerenciar (exige permissão de usuários) |
| `admin_salvar_usuario` | `p_id`, `p_nome`, `p_perfil`, `p_ativo`, `p_bloqueado`, `p_unidades`, `p_auditor_id`, `p_unidade_trabalho`, `p_setor_trabalho`, `p_permissoes` (json: funcionalidade, tipo, status) | Altera tipo, situação, trabalho, unidades, permissões e auditor; cada parte exige o seu tipo de acesso em Usuários e acessos |
| `pode_gerenciar_usuario` | `p_acao`, `p_alvo`, `p_unidades` | Usada pela função `gerenciar-usuario` com o token de quem chamou |
| `tipos_auditoria`, `classificacoes_area` | — | Listas fixas do sistema |

**Serviço de servidor `gerenciar-usuario`:**

- `acao: 'criar'`, com nome, login ou e-mail, tipo, unidades, auditor e senha inicial opcional (exige "Criar usuários");
- `acao: 'redefinir_senha'`, com o `usuario_id` (exige Usuários e acessos › Editar; nunca a do Administrador Mestre).

Ele usa a chave secreta do provedor **só no servidor**.

### Recursos lidos pelas telas

- **Tabelas:** `unidades`, `setores`, `areas_comuns`, `parametros_penalizacao`, `auditores`, `auditores_unidades`, `perguntas`, `competencias`, `cronograma`, `auditorias`, `respostas`, `imagens` e `registro_acoes`.
- **Visões:** `vw_auditorias`, `vw_conformidade_perguntas`, `vw_cronograma`, `vw_penalizacoes`, `vw_penalizacao_ocorrencias`, `vw_publico_unidades` e `vw_publico_setores`.

## Como criar um adaptador (novo provedor)

1. Crie `web/js/infra/<nome>/index.js` exportando `dados`, `arquivos` e `autenticacao`, com as funções do `CONTRATO`.
2. Em `executarConsulta(descricao)`, traduza a `descricao`. Ela traz:
   - `recurso`, `operacao`, `campos`;
   - `filtros[] { campo, op, valor }`;
   - `ordem[] { campo, desc }`;
   - `limite`, `faixa { de, ate }`;
   - `cardinalidade`, `valores`, `retornar`.

   Devolva `{ data, error }`, com `error` em `ErroDados`.
3. Em `executarOperacao(nome, parametros)`, chame a operação de negócio de mesmo nome no seu backend (tabela acima).
4. Registre o adaptador em `web/js/infra/provedores.js` e troque `DATABASE_PROVIDER`, `STORAGE_PROVIDER` e `AUTH_PROVIDER` no ambiente.
5. Rode `node scripts/verificar_camadas.mjs` e o teste visual.

O passo a passo completo da troca está em MIGRACAO.md.
