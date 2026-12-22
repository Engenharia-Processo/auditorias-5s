# Modelo de dados

> Gerado automaticamente do banco por `scripts/gerar_modelo_dados.py`. Nao edite a mao: rode o script de novo apos mudar a estrutura.

29 tabelas, 60 chaves estrangeiras, 14 visoes.

## Padroes adotados

- **Identificadores:** inteiros gerados pelo banco (`generated always as identity`) nos cadastros; UUID nas auditorias, usuarios e imagens (gerados no app, permitem trabalhar offline e reenviar sem duplicar).
- **Chaves:** toda tabela tem chave primaria; todo relacionamento tem chave estrangeira.
- **Datas:** `date` para datas de negocio; `timestamptz` (UTC no banco) para registros de criacao e alteracao; mes de referencia (`competencia`) sempre no dia 1.
- **Status:** campos de texto com lista fechada (`check`), sem tipos exclusivos de um fornecedor.
- **Unidade:** toda informacao operacional carrega `unidade_id`.
- **Tipos:** `integer`, `smallint`, `numeric`, `text`, `boolean`, `date`, `timestamptz`, `uuid` e `jsonb` (apenas em `registro_acoes.detalhes`). Todos existem com equivalente direto em SQL Server, MySQL e Oracle (ver docs/MIGRACAO.md).

## Diagrama de relacionamentos

```mermaid
erDiagram
    setores ||--o{ areas_comuns : "setor_id"
    unidades ||--o{ areas_comuns : "unidade_id"
    setores ||--o{ areas_padrinho : "setor_id, unidade_id"
    unidades ||--o{ areas_padrinho : "unidade_id"
    usuarios ||--o{ auditores : "usuario_id"
    auditores ||--o{ auditores_unidades : "auditor_id"
    unidades ||--o{ auditores_unidades : "unidade_id"
    auditores ||--o{ auditorias : "auditor_id"
    cronograma ||--o{ auditorias : "cronograma_id"
    setores ||--o{ auditorias : "setor_id, unidade_id"
    unidades ||--o{ auditorias : "unidade_id"
    usuarios ||--o{ auditorias : "usuario_id"
    usuarios ||--o{ competencias : "fechada_por"
    unidades ||--o{ competencias : "unidade_id"
    usuarios ||--o{ configuracao_backup : "atualizado_por"
    usuarios ||--o{ configuracao_backup : "solicitado_por"
    usuarios ||--o{ configuracao_premiacoes : "criado_por"
    modalidades_premiacao ||--o{ configuracao_premiacoes : "modalidade"
    setores ||--o{ configuracao_premiacoes : "setor_id, unidade_id"
    unidades ||--o{ configuracao_premiacoes : "unidade_id"
    auditores ||--o{ cronograma : "auditor_id"
    auditorias ||--o{ cronograma : "auditoria_id"
    setores ||--o{ cronograma : "setor_id, unidade_id"
    unidades ||--o{ cronograma : "unidade_id"
    auditorias ||--o{ historico_premiacoes : "auditoria_id"
    configuracao_premiacoes ||--o{ historico_premiacoes : "configuracao_id"
    modalidades_premiacao ||--o{ historico_premiacoes : "modalidade"
    usuarios ||--o{ historico_premiacoes : "pagamento_registrado_por"
    setores ||--o{ historico_premiacoes : "setor_id"
    unidades ||--o{ historico_premiacoes : "unidade_id"
    usuarios ||--o{ historico_premiacoes : "validado_por"
    respostas ||--o{ imagens : "auditoria_id, pergunta_id"
    auditorias ||--o{ imagens : "auditoria_id, setor_id"
    usuarios ||--o{ imagens : "usuario_id"
    unidades ||--o{ parametros_penalizacao : "unidade_id"
    auditorias ||--o{ penalizacao_ocorrencias : "auditoria_id"
    parametros_penalizacao ||--o{ penalizacao_ocorrencias : "parametro_id"
    setores ||--o{ penalizacao_ocorrencias : "setor_id"
    unidades ||--o{ penalizacao_ocorrencias : "unidade_id"
    auditorias ||--o{ penalizacoes : "auditoria_id"
    parametros_penalizacao ||--o{ penalizacoes : "parametro_id"
    unidades ||--o{ penalizacoes : "unidade_id"
    usuarios ||--o{ registro_acoes : "usuario_id"
    auditorias ||--o{ respostas : "auditoria_id"
    perguntas ||--o{ respostas : "pergunta_id"
    unidades ||--o{ setores : "unidade_id"
    modalidades_premiacao ||--o{ sorteios_premiacao : "modalidade"
    usuarios ||--o{ sorteios_premiacao : "realizado_por"
    unidades ||--o{ sorteios_premiacao : "unidade_id"
    setores ||--o{ sorteios_premiacao : "vencedor_setor_id"
    usuarios ||--o{ trocas_senha_pendentes : "usuario_id"
    setores ||--o{ usuarios : "setor_trabalho_id, unidade_trabalho_id"
    unidades ||--o{ usuarios : "unidade_trabalho_id"
    usuarios ||--o{ usuarios_permissoes : "concedida_por"
    niveis_acesso ||--o{ usuarios_permissoes : "nivel"
    permissoes ||--o{ usuarios_permissoes : "permissao"
    usuarios ||--o{ usuarios_permissoes : "usuario_id"
    unidades ||--o{ usuarios_unidades : "unidade_id"
    usuarios ||--o{ usuarios_unidades : "usuario_id"
```

`usuarios.id` tambem referencia a identidade no provedor de autenticacao (Supabase: `auth.users`).

## Tabelas e campos

### `areas_comuns`

Setor marcado como area comum da unidade; nota minima propria opcional (senao vale a do parametro).

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `setor_id` | integer | sim |  | setores.id |
| `nota_minima` | numeric | nao |  |  |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `desativado_em` | timestamp with time zone | nao |  |  |

### `areas_padrinho`



Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | setores.unidade_id, unidades.id |
| `nome` | text | sim |  |  |
| `setor_id` | integer | nao |  | setores.id |
| `descricao` | text | nao |  |  |
| `responsavel` | text | nao |  |  |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `atualizado_em` | timestamp with time zone | sim | now() |  |
| `desativado_em` | timestamp with time zone | nao |  |  |

### `auditores`

Auditor, ligado ao usuario que faz login.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `nome` | text | sim |  |  |
| `usuario_id` | uuid | nao |  | usuarios.id |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `auditores_unidades`

Unidades em que cada auditor pode auditar.

Chave primaria: `auditor_id, unidade_id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `auditor_id` | integer | sim |  | auditores.id |
| `unidade_id` | smallint | sim |  | unidades.id |

### `auditorias`

Auditoria realizada (tabela mestra): contagens, nota, penalizacao, nota final, mes, vinculo com o cronograma.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | uuid | sim |  |  |
| `numero` | bigint | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | setores.unidade_id, unidades.id |
| `setor_id` | integer | sim |  | setores.id |
| `checklist` | text | sim |  |  |
| `tipo_auditoria` | text | sim |  |  |
| `usuario_id` | uuid | sim |  | usuarios.id |
| `responsavel` | text | sim |  |  |
| `data_auditoria` | date | sim |  |  |
| `qtd_conforme` | smallint | sim |  |  |
| `qtd_nao_conforme` | smallint | sim |  |  |
| `qtd_na` | smallint | sim |  |  |
| `nota` | numeric | nao |  |  |
| `observacoes` | text | nao |  |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `cancelada_em` | timestamp with time zone | nao |  |  |
| `cancelada_por` | text | nao |  |  |
| `motivo_cancelamento` | text | nao |  |  |
| `auditor_id` | integer | sim |  | auditores.id |
| `penalizacao` | numeric | sim | 0 |  |
| `nota_final` | numeric | nao |  |  |
| `competencia` | date | sim |  |  |
| `status` | text | nao | calculado pelo banco |  |
| `cronograma_id` | integer | nao |  | cronograma.id |

### `competencias`

Mes de uma unidade: aberto/fechado e se as notas foram liberadas ao publico.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `competencia` | date | sim |  |  |
| `status` | text | sim | 'aberta'::text |  |
| `resultados_publicados` | boolean | sim | false |  |
| `fechada_em` | timestamp with time zone | nao |  |  |
| `fechada_por` | uuid | nao |  | usuarios.id |
| `publicada_em` | timestamp with time zone | nao |  |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `configuracao_backup`



Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | smallint | sim | 1 |  |
| `ativo` | boolean | sim | true |  |
| `dia_do_mes` | smallint | sim | 1 |  |
| `hora` | smallint | sim | 3 |  |
| `fuso` | text | sim | 'America/Sao_Paulo'::text |  |
| `max_tentativas` | smallint | sim | 3 |  |
| `responsaveis` | text | nao |  |  |
| `destino_descricao` | text | nao |  |  |
| `solicitado_em` | timestamp with time zone | nao |  |  |
| `solicitado_por` | uuid | nao |  | usuarios.id |
| `atualizado_em` | timestamp with time zone | sim | now() |  |
| `atualizado_por` | uuid | nao |  | usuarios.id |

### `configuracao_premiacoes`



Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | setores.unidade_id, unidades.id |
| `setor_id` | integer | sim |  | setores.id |
| `classificacao` | text | sim |  |  |
| `modalidade` | text | sim |  | modalidades_premiacao.codigo |
| `periodicidade` | text | sim |  |  |
| `valor` | numeric | nao |  |  |
| `nota_minima` | numeric | nao |  |  |
| `nota_exigida` | numeric | nao |  |  |
| `exige_autoauditorias` | boolean | sim |  |  |
| `ativo` | boolean | sim | true |  |
| `vigencia_inicio` | date | sim |  |  |
| `vigencia_fim` | date | nao |  |  |
| `observacoes` | text | nao |  |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `criado_por` | uuid | nao |  | usuarios.id |
| `atualizado_em` | timestamp with time zone | sim | now() |  |

### `cronograma`

Auditoria programada: setor, mes, data, auditor, tipo, status. Um cronograma por mes.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | setores.unidade_id, unidades.id |
| `competencia` | date | sim |  |  |
| `ano` | smallint | nao | calculado pelo banco |  |
| `mes` | smallint | nao | calculado pelo banco |  |
| `setor_id` | integer | sim |  | setores.id |
| `classificacao` | text | sim |  |  |
| `data_programada` | date | sim |  |  |
| `auditor_id` | integer | sim |  | auditores.id |
| `tipo_auditoria` | text | sim | 'Auditoria do Mês'::text |  |
| `status` | text | sim | 'agendada'::text |  |
| `data_realizacao` | date | nao |  |  |
| `auditoria_id` | uuid | nao |  | auditorias.id |
| `observacoes` | text | nao |  |  |
| `reagendamentos` | smallint | sim | 0 |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `atualizado_em` | timestamp with time zone | sim | now() |  |

### `historico_backups`



Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | bigint | sim | gerado pelo banco (identidade) |  |
| `execucao_id` | uuid | sim |  |  |
| `executado_em` | timestamp with time zone | sim | now() |  |
| `concluido_em` | timestamp with time zone | nao |  |  |
| `tipo` | text | sim |  |  |
| `origem_execucao` | text | sim | 'automatico'::text |  |
| `provedor_origem` | text | sim |  |  |
| `ambiente` | text | sim | 'producao'::text |  |
| `competencia` | date | sim |  |  |
| `versao_app` | text | nao |  |  |
| `nome_arquivo` | text | nao |  |  |
| `caminho` | text | nao |  |  |
| `tamanho_bytes` | bigint | nao |  |  |
| `sha256` | text | nao |  |  |
| `status` | text | sim | 'em_andamento'::text |  |
| `resultado_validacao` | text | nao |  |  |
| `mensagem_erro` | text | nao |  |  |
| `tentativa` | smallint | sim | 1 |  |

### `historico_premiacoes`



Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | bigint | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `setor_id` | integer | sim |  | setores.id |
| `configuracao_id` | integer | nao |  | configuracao_premiacoes.id |
| `modalidade` | text | sim |  | modalidades_premiacao.codigo |
| `periodicidade` | text | sim |  |  |
| `competencia` | date | sim |  |  |
| `periodo_fim` | date | sim |  |  |
| `auditoria_id` | uuid | nao |  | auditorias.id |
| `nota` | numeric | nao |  |  |
| `criterios_atendidos` | ARRAY | sim | '{}'::text[] |  |
| `criterios_nao_atendidos` | ARRAY | sim | '{}'::text[] |  |
| `criterios_pendentes` | ARRAY | sim | '{}'::text[] |  |
| `valor` | numeric | nao |  |  |
| `status` | text | sim | 'aguardando_avaliacao'::text |  |
| `apurado_em` | timestamp with time zone | sim | now() |  |
| `validado_por` | uuid | nao |  | usuarios.id |
| `validado_em` | timestamp with time zone | nao |  |  |
| `pago_em` | date | nao |  |  |
| `pagamento_registrado_por` | uuid | nao |  | usuarios.id |
| `observacoes` | text | nao |  |  |

### `imagens`

Foto de evidencia: endereco no armazenamento, auditoria, pergunta, tamanho e legenda.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | uuid | sim | gen_random_uuid() |  |
| `auditoria_id` | uuid | sim |  | respostas.auditoria_id, auditorias.id |
| `pergunta_id` | integer | sim |  | respostas.pergunta_id |
| `setor_id` | integer | sim |  | auditorias.setor_id |
| `usuario_id` | uuid | nao |  | usuarios.id |
| `nome_arquivo` | text | sim |  |  |
| `caminho` | text | sim |  |  |
| `tamanho_bytes` | integer | nao |  |  |
| `legenda` | text | nao |  |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `modalidades_premiacao`



Chave primaria: `codigo`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `periodicidade` | text | sim |  |  |
| `tipo_premio` | text | sim |  |  |
| `valor_padrao` | numeric | nao |  |  |
| `nota_minima_padrao` | numeric | nao |  |  |
| `nota_exigida_padrao` | numeric | nao |  |  |
| `exige_autoauditorias_padrao` | boolean | sim | false |  |
| `descricao` | text | sim |  |  |
| `rotulo_nota_minima` | text | nao |  |  |
| `rotulo_nota_exigida` | text | nao |  |  |
| `ordem` | smallint | sim |  |  |

### `niveis_acesso`



Chave primaria: `codigo`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `descricao` | text | sim |  |  |
| `ordem` | smallint | sim |  |  |

### `parametros_penalizacao`

Regra de penalizacao coletiva por unidade: classificacao que dispara, nota minima, pontos e vigencia.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `classificacao` | text | sim | 'Áreas Comuns'::text |  |
| `nota_minima` | numeric | sim | 8 |  |
| `pontos` | numeric | sim | 1 |  |
| `vigencia_inicio` | date | sim |  |  |
| `vigencia_fim` | date | nao |  |  |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `penalizacao_ocorrencias`

Area que ficou abaixo da nota minima no mes (a causa da penalizacao).

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `competencia` | date | sim |  |  |
| `parametro_id` | integer | sim |  | parametros_penalizacao.id |
| `setor_id` | integer | sim |  | setores.id |
| `auditoria_id` | uuid | sim |  | auditorias.id |
| `nota` | numeric | sim |  |  |
| `nota_minima` | numeric | sim |  |  |
| `calculado_em` | timestamp with time zone | sim | now() |  |

### `penalizacoes`

Desconto aplicado a uma auditoria por causa de uma ocorrencia.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `auditoria_id` | uuid | sim |  | auditorias.id |
| `unidade_id` | smallint | sim |  | unidades.id |
| `competencia` | date | sim |  |  |
| `parametro_id` | integer | sim |  | parametros_penalizacao.id |
| `pontos` | numeric | sim |  |  |
| `calculado_em` | timestamp with time zone | sim | now() |  |

### `perguntas`

Pergunta de checklist, com versao (pergunta ja respondida nao e editada).

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `checklist` | text | sim |  |  |
| `checklist_nome` | text | sim |  |  |
| `secao` | text | sim |  |  |
| `ordem` | smallint | sim |  |  |
| `texto` | text | sim |  |  |
| `instrucao` | text | nao |  |  |
| `versao` | smallint | sim | 1 |  |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `permissoes`



Chave primaria: `codigo`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `codigo` | text | sim |  |  |
| `grupo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `descricao` | text | sim |  |  |
| `niveis` | ARRAY | sim |  |  |
| `rotulos_niveis` | jsonb | sim | '{}'::jsonb |  |
| `administrativa` | boolean | sim | false |  |
| `exclusiva` | boolean | sim | false |  |
| `nivel_maximo_agente` | text | nao |  |  |
| `ordem` | smallint | sim |  |  |

### `registro_acoes`

Historico de acessos e alteracoes (so leitura, so administradores).

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | bigint | sim | gerado pelo banco (identidade) |  |
| `usuario_id` | uuid | nao |  | usuarios.id |
| `acao` | text | sim |  |  |
| `tabela` | text | nao |  |  |
| `registro_id` | text | nao |  |  |
| `detalhes` | jsonb | nao |  |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `respostas`

Resposta de cada pergunta (C / NC / NA) com observacao.

Chave primaria: `auditoria_id, pergunta_id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `auditoria_id` | uuid | sim |  | auditorias.id |
| `pergunta_id` | integer | sim |  | perguntas.id |
| `resultado` | text | sim |  |  |
| `observacao` | text | nao |  |  |

### `setores`

Setor ou area auditada, com classificacao (Suporte, Comuns, Operacionais), checklist e se participa da penalizacao.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `codigo` | text | nao |  |  |
| `nome` | text | sim |  |  |
| `checklist` | text | sim |  |  |
| `responsavel_padrao` | text | nao |  |  |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `participa_penalizacao` | boolean | sim | true |  |
| `classificacao` | text | sim | 'Áreas Operacionais'::text |  |

### `sorteios_premiacao`



Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | integer | sim | gerado pelo banco (identidade) |  |
| `unidade_id` | smallint | sim |  | unidades.id |
| `competencia` | date | sim |  |  |
| `modalidade` | text | sim | 'trofeu_rotativo'::text | modalidades_premiacao.codigo |
| `participantes` | ARRAY | sim |  |  |
| `nota_empate` | numeric | sim |  |  |
| `vencedor_setor_id` | integer | sim |  | setores.id |
| `metodo` | text | sim |  |  |
| `realizado_em` | timestamp with time zone | sim | now() |  |
| `realizado_por` | uuid | nao |  | usuarios.id |
| `observacoes` | text | nao |  |  |

### `trocas_senha_pendentes`



Chave primaria: `usuario_id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `usuario_id` | uuid | sim |  | usuarios.id |
| `marca` | text | nao |  |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `unidades`

Unidade da empresa (Matriz, Fabril, CMS...). Tudo no sistema e separado por unidade.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | smallint | sim | gerado pelo banco (identidade) |  |
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `ativo` | boolean | sim | true |  |
| `criado_em` | timestamp with time zone | sim | now() |  |

### `usuarios`

Usuario do app (perfil, ativo). A senha fica no provedor de autenticacao, nunca aqui.

Chave primaria: `id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `id` | uuid | sim |  | auth.users.id |
| `nome` | text | sim |  |  |
| `login` | text | nao |  |  |
| `email` | text | nao |  |  |
| `perfil` | text | sim |  |  |
| `ativo` | boolean | sim | true |  |
| `trocar_senha` | boolean | sim | false |  |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `desativado_em` | timestamp with time zone | nao |  |  |
| `administrador_mestre` | boolean | sim | false |  |
| `bloqueado` | boolean | sim | false |  |
| `bloqueado_em` | timestamp with time zone | nao |  |  |
| `unidade_trabalho_id` | smallint | nao |  | setores.unidade_id, unidades.id |
| `setor_trabalho_id` | integer | nao |  | setores.id |

### `usuarios_permissoes`



Chave primaria: `usuario_id, permissao`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `usuario_id` | uuid | sim |  | usuarios.id |
| `permissao` | text | sim |  | permissoes.codigo |
| `nivel` | text | sim |  | niveis_acesso.codigo |
| `ativa` | boolean | sim | true |  |
| `concedida_em` | timestamp with time zone | sim | now() |  |
| `concedida_por` | uuid | nao |  | usuarios.id |
| `alterada_em` | timestamp with time zone | sim | now() |  |

### `usuarios_unidades`

Unidades que cada usuario pode acessar.

Chave primaria: `usuario_id, unidade_id`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `usuario_id` | uuid | sim |  | usuarios.id |
| `unidade_id` | smallint | sim |  | unidades.id |

### `versoes_sistema`



Chave primaria: `versao`

| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |
| --- | --- | --- | --- | --- |
| `versao` | text | sim |  |  |
| `lancada_em` | date | sim |  |  |
| `descricao` | text | sim |  |  |
| `migration` | text | nao |  |  |
| `registrada_em` | timestamp with time zone | sim | now() |  |

## Visoes (consultas prontas)

Usadas pelo painel, relatorios e painel publico. Sao SQL padrao (joins e agregacoes); recriar no novo banco com as mesmas colunas.

- `vw_areas_padrinho`
- `vw_auditorias`
- `vw_backup_execucoes`
- `vw_backup_situacao`
- `vw_configuracao_premiacoes`
- `vw_conformidade_perguntas`
- `vw_cronograma`
- `vw_dependencias_provedor`
- `vw_penalizacao_ocorrencias`
- `vw_penalizacoes`
- `vw_premiacoes`
- `vw_publico_setores`
- `vw_publico_unidades`
- `vw_sorteios_premiacao`
