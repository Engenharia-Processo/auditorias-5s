-- =====================================================================
-- 11. ACESSO INDIVIDUAL DOS AUDITORES + AREAS PADRINHO
--
-- Auditor (perfil "auditor") passa a ver SOMENTE o que e dele, em qualquer unidade:
--   * cronograma: so os agendamentos atribuidos ao seu cadastro de auditor
--   * auditorias, respostas, fotos e indicadores: so as auditorias que ele fez
--   * Auditoria do Mes: so pode ser feita se estiver programada para ele no mes
--   * agendamento de outro auditor: nao pode iniciar nem realizar
--   * Auto Auditoria sem agendamento continua permitida nas suas unidades
-- A identificacao e pelo ID (usuarios.id -> auditores.usuario_id), nunca pelo nome.
-- Administradores, gestores e leitores continuam como antes.
--
-- Areas_Padrinho: cadastro administrativo independente por unidade.
-- =====================================================================

-- Perfil auditor so enxerga registros do proprio cadastro de auditor
create or replace function public.auditor_pode_ver(p_auditor integer)
returns boolean language sql stable set search_path = ''
as $$ select public.meu_papel() <> 'auditor' or p_auditor is not distinct from public.meu_auditor() $$;
comment on function public.auditor_pode_ver(integer) is
  'Perfil auditor: so o proprio auditor (por ID). Demais perfis: sem restricao adicional.';

-- ---------------------------------------------------------------------
-- POLITICAS DAS TABELAS (leitura)
-- ---------------------------------------------------------------------
alter policy auditorias_ler on public.auditorias
  using (public.pode_ver_unidade(unidade_id) and public.auditor_pode_ver(auditor_id));
alter policy respostas_ler on public.respostas
  using (exists (select 1 from public.auditorias a where a.id = respostas.auditoria_id
                 and public.pode_ver_unidade(a.unidade_id) and public.auditor_pode_ver(a.auditor_id)));
alter policy imagens_ler on public.imagens
  using (exists (select 1 from public.auditorias a where a.id = imagens.auditoria_id
                 and public.pode_ver_unidade(a.unidade_id) and public.auditor_pode_ver(a.auditor_id)));
alter policy cronograma_ler on public.cronograma
  using (public.pode_ver_unidade(unidade_id) and public.auditor_pode_ver(auditor_id));

-- Fotos no armazenamento: auditor so ve fotos das proprias auditorias
-- (fotos ainda nao vinculadas a uma auditoria enviada continuam visiveis na unidade:
--  o caminho tem um identificador aleatorio da auditoria em andamento)
create or replace function public.foto_liberada_para_auditor(p_caminho text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.meu_papel() <> 'auditor'
      or case when split_part(p_caminho, '/', 2) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
           not exists (select 1 from public.auditorias a where a.id = split_part(p_caminho, '/', 2)::uuid
                         and a.auditor_id is distinct from public.meu_auditor())
         else false end
$$;
revoke all on function public.foto_liberada_para_auditor(text) from public, anon;
grant execute on function public.foto_liberada_para_auditor(text) to authenticated;
alter policy fotos_ver on storage.objects
  using (bucket_id = public.bucket_fotos() and public.unidade_do_caminho(name) is not null
         and public.pode_ver_unidade(public.unidade_do_caminho(name)) and public.foto_liberada_para_auditor(name));

-- ---------------------------------------------------------------------
-- REGRAS NO SERVIDOR (valem para qualquer caminho, inclusive chamadas diretas)
-- ---------------------------------------------------------------------
create or replace function public.tg_auditorias_regra_auditor()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_dono integer;
begin
  if public.meu_papel() <> 'auditor' then return new; end if;
  if new.cronograma_id is not null then
    select c.auditor_id into v_dono from public.cronograma c where c.id = new.cronograma_id;
    if v_dono is distinct from public.meu_auditor() then
      raise exception 'Esta auditoria está programada para outro auditor.' using errcode = '42501';
    end if;
  elsif new.tipo_auditoria = 'Auditoria do Mês' then
    raise exception 'A Auditoria do Mês só pode ser feita quando estiver programada para você no cronograma.' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger auditorias_regra_auditor before insert on public.auditorias
  for each row execute function public.tg_auditorias_regra_auditor();

create or replace function public.tg_cronograma_regra_auditor()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if public.meu_papel() = 'auditor' and old.auditor_id is distinct from public.meu_auditor()
     and current_setting('app.sistema', true) is distinct from 'sim' then
    raise exception 'Este agendamento é de outro auditor.' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger cronograma_regra_auditor before update on public.cronograma
  for each row execute function public.tg_cronograma_regra_auditor();

revoke execute on function public.tg_auditorias_regra_auditor(), public.tg_cronograma_regra_auditor() from public, anon, authenticated;
revoke execute on function public.auditor_pode_ver(integer) from public, anon;
grant execute on function public.auditor_pode_ver(integer) to authenticated;

-- ---------------------------------------------------------------------
-- VIEWS DE GESTAO: mesma definicao da migration 07 + restricao do auditor
-- ---------------------------------------------------------------------
create or replace view public.vw_auditorias
with (security_invoker = false, security_barrier = true)
as
select a.id, a.numero,
       a.unidade_id, u.nome as unidade,
       a.setor_id, s.nome as setor, s.classificacao,
       a.checklist,
       (select p.checklist_nome from public.perguntas p where p.checklist = a.checklist order by p.ativo desc, p.id limit 1) as checklist_nome,
       a.tipo_auditoria, a.auditor_id, au.nome as auditor,
       a.responsavel, a.data_auditoria, a.competencia,
       a.competencia as mes,
       extract(year from a.competencia)::int as ano,
       case when extract(month from a.competencia) <= 6 then 1 else 2 end as semestre,
       a.status, a.cronograma_id,
       a.qtd_conforme, a.qtd_nao_conforme, a.qtd_na,
       a.nota, a.penalizacao, a.nota_final,
       c.status as competencia_status, c.resultados_publicados,
       a.criado_em
from public.auditorias a
join public.unidades u on u.id = a.unidade_id
join public.setores s on s.id = a.setor_id
join public.auditores au on au.id = a.auditor_id
left join public.competencias c on c.unidade_id = a.unidade_id and c.competencia = a.competencia
where a.cancelada_em is null and public.pode_consultar(a.unidade_id) and public.auditor_pode_ver(a.auditor_id);

create or replace view public.vw_conformidade_perguntas
with (security_invoker = false, security_barrier = true)
as
select a.unidade_id, u.nome as unidade, a.setor_id, s.nome as setor, s.classificacao,
       a.checklist, a.tipo_auditoria, a.auditor_id, a.competencia, a.competencia as mes,
       p.id as pergunta_id, p.ordem, p.secao, p.texto as pergunta,
       count(*) filter (where r.resultado = 'C')  as qtd_conforme,
       count(*) filter (where r.resultado = 'NC') as qtd_nao_conforme,
       count(*) filter (where r.resultado = 'NA') as qtd_na
from public.respostas r
join public.auditorias a on a.id = r.auditoria_id
join public.perguntas p on p.id = r.pergunta_id
join public.unidades u on u.id = a.unidade_id
join public.setores s on s.id = a.setor_id
where a.cancelada_em is null and public.pode_consultar(a.unidade_id) and public.auditor_pode_ver(a.auditor_id)
group by a.unidade_id, u.nome, a.setor_id, s.nome, s.classificacao, a.checklist, a.tipo_auditoria, a.auditor_id,
         a.competencia, p.id, p.ordem, p.secao, p.texto;

create or replace view public.vw_penalizacoes
with (security_invoker = false, security_barrier = true)
as
select pe.id, pe.auditoria_id, a.numero, pe.unidade_id, u.nome as unidade, pe.competencia,
       a.setor_id, s.nome as setor, s.classificacao,
       a.nota as nota_original, pe.pontos, a.nota_final,
       pp.classificacao as classificacao_gatilho, pp.nota_minima as nota_minima_regra,
       (select string_agg(so.nome || ' (' || replace(trim(to_char(o.nota, '990D000')), '.', ',') || ')', ', ' order by o.nota)
          from public.penalizacao_ocorrencias o join public.setores so on so.id = o.setor_id
         where o.unidade_id = pe.unidade_id and o.competencia = pe.competencia and o.parametro_id = pe.parametro_id) as causas,
       c.status as competencia_status
from public.penalizacoes pe
join public.auditorias a on a.id = pe.auditoria_id
join public.setores s on s.id = a.setor_id
join public.unidades u on u.id = pe.unidade_id
join public.parametros_penalizacao pp on pp.id = pe.parametro_id
left join public.competencias c on c.unidade_id = pe.unidade_id and c.competencia = pe.competencia
where a.cancelada_em is null and public.pode_consultar(pe.unidade_id) and public.auditor_pode_ver(a.auditor_id);

create or replace view public.vw_cronograma
with (security_invoker = false, security_barrier = true)
as
select c.id, c.unidade_id, u.nome as unidade, c.competencia, c.ano, c.mes,
       c.setor_id, s.nome as setor, c.classificacao, c.data_programada,
       c.auditor_id, au.nome as auditor, c.tipo_auditoria, c.status,
       case
         when c.status = 'realizada' then 'Realizada'
         when c.status = 'cancelada' then 'Cancelada'
         when c.status = 'em_andamento' then 'Em andamento'
         when c.data_programada < (now() at time zone 'America/Sao_Paulo')::date then 'Atrasada'
         else 'Pendente'
       end as situacao,
       c.data_realizacao, c.auditoria_id, c.observacoes, c.reagendamentos,
       a.nota, a.nota_final
from public.cronograma c
join public.unidades u on u.id = c.unidade_id
join public.setores s on s.id = c.setor_id
join public.auditores au on au.id = c.auditor_id
left join public.auditorias a on a.id = c.auditoria_id
where public.pode_ver_unidade(c.unidade_id) and public.auditor_pode_ver(c.auditor_id);

-- ---------------------------------------------------------------------
-- AREAS_PADRINHO
-- ---------------------------------------------------------------------
create table public.areas_padrinho (
  id             integer generated always as identity primary key,
  unidade_id     smallint not null references public.unidades (id),
  nome           text not null check (char_length(btrim(nome)) between 2 and 120),
  setor_id       integer,
  descricao      text check (char_length(descricao) <= 1000),
  responsavel    text check (char_length(responsavel) <= 120),
  ativo          boolean not null default true,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now(),
  desativado_em  timestamptz,
  constraint areas_padrinho_setor_fk foreign key (setor_id, unidade_id) references public.setores (id, unidade_id)
);
create unique index areas_padrinho_nome_uk on public.areas_padrinho (unidade_id, lower(btrim(nome)));
create index areas_padrinho_unidade_idx on public.areas_padrinho (unidade_id, ativo);
comment on table public.areas_padrinho is 'Areas_Padrinho: cadastro administrativo por unidade (consulta dos auditores).';

create or replace function public.tg_areas_padrinho_atualiza()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.nome := btrim(new.nome);
  new.responsavel := nullif(btrim(coalesce(new.responsavel, '')), '');
  new.descricao := nullif(btrim(coalesce(new.descricao, '')), '');
  new.atualizado_em := now();
  new.desativado_em := case when new.ativo then null else coalesce(new.desativado_em, now()) end;
  return new;
end $$;
create trigger areas_padrinho_atualiza before insert or update on public.areas_padrinho
  for each row execute function public.tg_areas_padrinho_atualiza();
create trigger registrar_areas_padrinho after insert or update or delete on public.areas_padrinho
  for each row execute function public.tg_registrar_alteracao();

alter table public.areas_padrinho enable row level security;
revoke all on public.areas_padrinho from anon, authenticated;
grant select, insert, update on public.areas_padrinho to authenticated;
-- Leitura: quem tem acesso a unidade ve as ativas; o administrador da unidade ve todas
create policy areas_padrinho_ler on public.areas_padrinho for select to authenticated
  using (public.e_admin_unidade(unidade_id) or (ativo and public.pode_ver_unidade(unidade_id)));
create policy areas_padrinho_inserir on public.areas_padrinho for insert to authenticated with check (public.e_admin_unidade(unidade_id));
create policy areas_padrinho_alterar on public.areas_padrinho for update to authenticated
  using (public.e_admin_unidade(unidade_id)) with check (public.e_admin_unidade(unidade_id));
revoke execute on function public.tg_areas_padrinho_atualiza() from public, anon, authenticated;

create or replace view public.vw_areas_padrinho
with (security_invoker = true)
as
select ap.id, ap.unidade_id, u.nome as unidade, ap.nome, ap.setor_id, s.nome as setor, s.classificacao,
       ap.descricao, ap.responsavel, ap.ativo, ap.criado_em, ap.atualizado_em, ap.desativado_em
from public.areas_padrinho ap
join public.unidades u on u.id = ap.unidade_id
left join public.setores s on s.id = ap.setor_id;
revoke all on public.vw_areas_padrinho from anon, public;
grant select on public.vw_areas_padrinho to authenticated;

update public.versoes_sistema
   set descricao = descricao || ' Acesso individual dos auditores (só as próprias auditorias), Painel Público ampliado (mensal e trimestral) e Áreas Padrinho.',
       migration = '20261222000011'
 where versao = '1.3.0';
