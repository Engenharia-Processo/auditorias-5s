-- =====================================================================
-- 17. CONFIGURACAO DOS INDICADORES NOVOS (v1.9.0)
--  * Uma linha por indicador novo (Gestao e Relatorios): visivel, ordem
--    e opcoes (faixas e cores, quantidades, valores nas barras).
--  * Valores iniciais = comportamento de hoje (faixas 9/7 das notas e
--    90%/70% do cumprimento), guardados tambem em "padrao" para o
--    botao Restaurar padrao.
--  * Leitura: qualquer usuario com login. Gravacao: so pelas funcoes,
--    com a permissao nova indicadores.editar (administrativa: so o
--    Administrador Mestre concede). Cada alteracao vai para o Registro
--    de acoes.
-- So acrescenta: nenhuma tabela, visao, regra ou formula existente muda.
-- =====================================================================

insert into public.permissoes (codigo, grupo, nome, descricao, niveis, rotulos_niveis, administrativa, exclusiva, nivel_maximo_agente, ordem) values
  ('indicadores', 'Administração', 'Indicadores: configurar',
   'Mostrar, ocultar e ordenar os indicadores novos da Gestão e dos Relatórios e definir faixas, cores e quantidades. Não muda fórmulas nem regras.',
   array['editar'], '{"editar": "configurar a exibição dos indicadores (Admin › Indicadores)"}', true, false, null, 53);

create table public.configuracao_indicadores (
  codigo         text primary key,
  aba            text not null,
  nome           text not null,
  visivel        boolean not null default true,
  ordem          smallint not null default 1 check (ordem between 1 and 99),
  opcoes         jsonb not null default '{}'::jsonb check (jsonb_typeof(opcoes) = 'object'),
  padrao         jsonb not null,
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid references public.usuarios (id)
);
comment on table public.configuracao_indicadores is
  'Exibicao dos indicadores novos da v1.9 (Admin > Indicadores). Nao guarda formulas: so visivel, ordem e opcoes de apresentacao.';
alter table public.configuracao_indicadores enable row level security;
revoke all on public.configuracao_indicadores from anon, authenticated;
grant select on public.configuracao_indicadores to authenticated;
create policy configuracao_indicadores_leitura on public.configuracao_indicadores for select to authenticated using (true);

-- Faixas: lista de {de, fundo, texto}; a nota (ou %) cai na primeira faixa com valor >= de.
insert into public.configuracao_indicadores (codigo, aba, nome, ordem, opcoes, padrao)
select codigo, aba, nome, ordem, opcoes, jsonb_build_object('visivel', true, 'ordem', ordem, 'opcoes', opcoes)
from (values
  ('gestao_trimestres', 'Gestão', 'Aba Trimestres', 1, '{"posicao": "depois_semestres"}'::jsonb),
  ('gestao_comparativo', 'Gestão › Notas setoriais', 'Comparativo completo (mapa de calor)', 1,
   '{"faixas": [{"de": 9, "fundo": "#E3F4EC", "texto": "#1E8A5A"}, {"de": 7, "fundo": "#FDF3E1", "texto": "#B7791F"}, {"de": 0, "fundo": "#FBE7E6", "texto": "#C2362F"}],
     "destaque": 3, "ordenacao": "nota_desc", "media_original": true}'::jsonb),
  ('gestao_cumprimento_auditor', 'Gestão › Auditores', 'Cumprimento do cronograma por auditor planejado', 1,
   '{"faixas": [{"de": 90, "fundo": "#E3F4EC", "texto": "#1E8A5A"}, {"de": 70, "fundo": "#FDF3E1", "texto": "#B7791F"}, {"de": 0, "fundo": "#FBE7E6", "texto": "#C2362F"}]}'::jsonb),
  ('relatorio_nc_mes', 'Relatórios', 'Não conformidades por mês', 1, '{"cor": "#C0504D", "valores": true}'::jsonb),
  ('relatorio_nc_trimestre', 'Relatórios', 'Não conformidades por trimestre', 2, '{"cor": "#C0504D", "valores": true}'::jsonb),
  ('relatorio_setores_nc', 'Relatórios', 'Setores com mais NC (quantidade)', 3, '{"cor": "#C0504D", "valores": true, "quantidade": 15}'::jsonb),
  ('relatorio_setores_taxa', 'Relatórios', 'Setores com maior taxa de NC (NC ÷ itens avaliados)', 4, '{"cor": "#E8A000", "valores": true, "quantidade": 15}'::jsonb)
) as v (codigo, aba, nome, ordem, opcoes);

-- Registro de acoes so a partir daqui: a carga inicial acima nao e uma alteracao de ninguem
create trigger registrar_configuracao_indicadores after insert or update or delete on public.configuracao_indicadores
  for each row execute function public.tg_registrar_alteracao();

-- Confere as opcoes enviadas pela tela: cores #RRGGBB, ate 6 faixas, numeros dentro do limite.
create or replace function public.validar_opcoes_indicador(p_codigo text, p_opcoes jsonb)
returns void language plpgsql immutable set search_path = ''
as $$
declare f jsonb; v_max numeric := case when p_codigo = 'gestao_cumprimento_auditor' then 100 else 10 end; v_ant numeric := null;
begin
  if p_opcoes is null or jsonb_typeof(p_opcoes) <> 'object' then
    raise exception 'Opções inválidas.' using errcode = '22023';
  end if;
  if p_opcoes ? 'faixas' then
    if jsonb_typeof(p_opcoes -> 'faixas') <> 'array' or jsonb_array_length(p_opcoes -> 'faixas') not between 1 and 6 then
      raise exception 'Use de 1 a 6 faixas.' using errcode = '22023';
    end if;
    for f in select * from jsonb_array_elements(p_opcoes -> 'faixas') loop
      if jsonb_typeof(f -> 'de') <> 'number' or (f ->> 'de')::numeric not between 0 and v_max then
        raise exception 'O início de cada faixa deve ficar entre 0 e %.', v_max using errcode = '22023';
      end if;
      if v_ant is not null and (f ->> 'de')::numeric >= v_ant then
        raise exception 'As faixas devem estar em ordem, da maior para a menor, sem repetir valores.' using errcode = '22023';
      end if;
      v_ant := (f ->> 'de')::numeric;
      if coalesce(f ->> 'fundo', '') !~ '^#[0-9A-Fa-f]{6}$' or coalesce(f ->> 'texto', '') !~ '^#[0-9A-Fa-f]{6}$' then
        raise exception 'Cor inválida: use o formato #RRGGBB.' using errcode = '22023';
      end if;
    end loop;
    if v_ant <> 0 then raise exception 'A última faixa deve começar em 0, para toda nota ter cor.' using errcode = '22023'; end if;
  end if;
  if p_opcoes ? 'cor' and coalesce(p_opcoes ->> 'cor', '') !~ '^#[0-9A-Fa-f]{6}$' then
    raise exception 'Cor inválida: use o formato #RRGGBB.' using errcode = '22023';
  end if;
  if p_opcoes ? 'quantidade' and (jsonb_typeof(p_opcoes -> 'quantidade') <> 'number' or (p_opcoes ->> 'quantidade')::numeric not between 1 and 50
     or (p_opcoes ->> 'quantidade')::numeric <> trunc((p_opcoes ->> 'quantidade')::numeric)) then
    raise exception 'A quantidade deve ser um número inteiro de 1 a 50.' using errcode = '22023';
  end if;
  if p_opcoes ? 'destaque' and (jsonb_typeof(p_opcoes -> 'destaque') <> 'number' or (p_opcoes ->> 'destaque')::numeric not between 0 and 10
     or (p_opcoes ->> 'destaque')::numeric <> trunc((p_opcoes ->> 'destaque')::numeric)) then
    raise exception 'O destaque deve ser um número inteiro de 0 a 10.' using errcode = '22023';
  end if;
  if p_opcoes ? 'ordenacao' and coalesce(p_opcoes ->> 'ordenacao', '') not in ('nota_desc', 'nota_asc', 'nome') then
    raise exception 'Ordenação inválida.' using errcode = '22023';
  end if;
  if (p_opcoes ? 'valores' and jsonb_typeof(p_opcoes -> 'valores') <> 'boolean')
     or (p_opcoes ? 'media_original' and jsonb_typeof(p_opcoes -> 'media_original') <> 'boolean') then
    raise exception 'Opção inválida.' using errcode = '22023';
  end if;
end $$;

create or replace function public.salvar_configuracao_indicador(p_codigo text, p_visivel boolean, p_ordem smallint, p_opcoes jsonb)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_antes public.configuracao_indicadores;
begin
  if not public.tem_permissao('indicadores.editar') then
    raise exception 'Sem permissão para configurar os indicadores.' using errcode = '42501';
  end if;
  select * into v_antes from public.configuracao_indicadores c where c.codigo = p_codigo for update;
  if v_antes.codigo is null then raise exception 'Indicador não encontrado.' using errcode = '22023'; end if;
  if p_visivel is null or p_ordem is null or p_ordem not between 1 and 99 then
    raise exception 'Informe se o indicador aparece e a ordem (1 a 99).' using errcode = '22023';
  end if;
  -- so as chaves que o indicador ja tem podem ser trocadas
  if exists (select 1 from jsonb_object_keys(p_opcoes) k where not (v_antes.padrao -> 'opcoes') ? k) then
    raise exception 'Opção que não existe para este indicador.' using errcode = '22023';
  end if;
  perform public.validar_opcoes_indicador(p_codigo, p_opcoes);
  update public.configuracao_indicadores c
     set visivel = p_visivel, ordem = p_ordem, opcoes = (v_antes.padrao -> 'opcoes') || p_opcoes,
         atualizado_em = now(), atualizado_por = public.usuario_atual()
   where c.codigo = p_codigo;
  perform public.registrar_acao('alterou a configuração do indicador', 'configuracao_indicadores', p_codigo,
    jsonb_build_object('antes', jsonb_build_object('visivel', v_antes.visivel, 'ordem', v_antes.ordem, 'opcoes', v_antes.opcoes),
                       'depois', jsonb_build_object('visivel', p_visivel, 'ordem', p_ordem, 'opcoes', (v_antes.padrao -> 'opcoes') || p_opcoes)));
end $$;

create or replace function public.restaurar_configuracao_indicador(p_codigo text)
returns void language plpgsql security definer set search_path = ''
as $$
declare v public.configuracao_indicadores;
begin
  if not public.tem_permissao('indicadores.editar') then
    raise exception 'Sem permissão para configurar os indicadores.' using errcode = '42501';
  end if;
  select * into v from public.configuracao_indicadores c where c.codigo = p_codigo for update;
  if v.codigo is null then raise exception 'Indicador não encontrado.' using errcode = '22023'; end if;
  update public.configuracao_indicadores c
     set visivel = (v.padrao ->> 'visivel')::boolean, ordem = (v.padrao ->> 'ordem')::smallint, opcoes = v.padrao -> 'opcoes',
         atualizado_em = now(), atualizado_por = public.usuario_atual()
   where c.codigo = p_codigo;
  perform public.registrar_acao('restaurou o padrão do indicador', 'configuracao_indicadores', p_codigo,
    jsonb_build_object('antes', jsonb_build_object('visivel', v.visivel, 'ordem', v.ordem, 'opcoes', v.opcoes)));
end $$;

revoke all on function public.validar_opcoes_indicador(text, jsonb) from public, anon, authenticated;
revoke all on function public.salvar_configuracao_indicador(text, boolean, smallint, jsonb), public.restaurar_configuracao_indicador(text) from public, anon;
grant execute on function public.salvar_configuracao_indicador(text, boolean, smallint, jsonb), public.restaurar_configuracao_indicador(text) to authenticated;

insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.9.0', date '2026-12-28', 'Gestão: aba Trimestres, Comparativo completo (mapa de calor com faixas configuráveis) e cumprimento do cronograma por '
   || 'auditor planejado (só conta o que ele mesmo fez). Relatórios: 4 gráficos de não conformidades. Admin › Indicadores.', '20261228000017')
on conflict (versao) do nothing;
