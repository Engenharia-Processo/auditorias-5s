-- DADOS DE TESTE da homologacao v1.7.0 (somente homologacao; nunca em producao).
-- 1) Analistas para os testes de permissao (entram so com Gestao: Visualizar na Matriz;
--    as permissoes de conferencia sao liberadas pelo Administrador Mestre na tela):
--      fabio.semconsulta · helena.consulta · igor.respostas · joana.historico · kleber.combinado
-- 2) Respostas reais (pergunta por pergunta) nas Auditorias do Mes da Matriz em dez/2026 (mes
--    aberto) e na Limpeza em nov/2026 (mes fechado), para corrigir alternativas pela tela.
--    O Banheiro Feminino 1º Andar fica com UMA nao conformidade a mais que o limite de 8,000:
--    gera a penalizacao coletiva de 1 ponto nas demais areas da Matriz.
\set ON_ERROR_STOP 1
insert into auth.users (id, email, encrypted_password, created_at) values
 ('77777777-0000-0000-0000-000000000001', 'fabio.semconsulta@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('77777777-0000-0000-0000-000000000002', 'helena.consulta@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('77777777-0000-0000-0000-000000000003', 'igor.respostas@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('77777777-0000-0000-0000-000000000004', 'joana.historico@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('77777777-0000-0000-0000-000000000005', 'kleber.combinado@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now());
insert into usuarios (id, nome, login, perfil) values
 ('77777777-0000-0000-0000-000000000001', 'Fabio Sem Consulta', 'fabio.semconsulta', 'analista'),
 ('77777777-0000-0000-0000-000000000002', 'Helena Consulta', 'helena.consulta', 'analista'),
 ('77777777-0000-0000-0000-000000000003', 'Igor Respostas', 'igor.respostas', 'analista'),
 ('77777777-0000-0000-0000-000000000004', 'Joana Histórico', 'joana.historico', 'analista'),
 ('77777777-0000-0000-0000-000000000005', 'Kleber Combinado', 'kleber.combinado', 'analista');
insert into usuarios_unidades select u.id, un.id from usuarios u cross join unidades un where u.id::text like '77777777-%' and un.nome = 'Matriz';
insert into usuarios_permissoes (usuario_id, permissao, nivel) select id, 'gestao', 'visualizar' from usuarios where id::text like '77777777-%';

create or replace function pg_temp.refazer_respostas(p_aud uuid, p_nc int) returns void language plpgsql as $$
declare v_c int; v_nc int; v_na int; begin
  delete from public.respostas where auditoria_id = p_aud;
  insert into public.respostas (auditoria_id, pergunta_id, resultado, observacao)
  select p_aud, p.id, case when p.rn <= p_nc then 'NC' else 'C' end,
         case when p.rn <= p_nc then 'Não conformidade de homologação no item ' || p.ordem end
  from (select p.*, row_number() over (order by p.ordem) rn from public.perguntas p
        join public.auditorias a on a.checklist = p.checklist where a.id = p_aud and p.ativo) p;
  select count(*) filter (where resultado = 'C'), count(*) filter (where resultado = 'NC'), count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na from public.respostas where auditoria_id = p_aud;
  update public.auditorias set qtd_conforme = v_c, qtd_nao_conforme = v_nc, qtd_na = v_na,
         nota = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3), nota_registrada = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3),
         nota_final = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3) where id = p_aud;
end $$;

select pg_temp.refazer_respostas(a.id,
         case when s.nome = 'Banheiro Feminino 1º Andar'
              then (select floor(count(*) * 0.2)::int + 1 from perguntas p where p.checklist = a.checklist and p.ativo)
              else 2 end)
from auditorias a join setores s on s.id = a.setor_id join unidades u on u.id = a.unidade_id
where u.nome = 'Matriz' and a.competencia = '2026-12-01' and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null;
select pg_temp.refazer_respostas(a.id, 3)
from auditorias a join setores s on s.id = a.setor_id join unidades u on u.id = a.unidade_id
where u.nome = 'Matriz' and a.competencia = '2026-11-01' and s.nome = 'Limpeza' and a.tipo_auditoria = 'Auditoria do Mês';
select recalcular_penalizacao_unidade((select id from unidades where nome = 'Matriz'), '2026-12-01');
set app.ajuste_nota = 'sim';
select recalcular_penalizacao_unidade((select id from unidades where nome = 'Matriz'), '2026-11-01');
reset app.ajuste_nota;
select 'Dados da v1.7: ' || count(*) || ' auditorias com respostas por pergunta; penalizadas em dez/2026: '
       || (select count(*) from penalizacoes where competencia = '2026-12-01' and unidade_id = (select id from unidades where nome = 'Matriz'))
from auditorias a where exists (select 1 from respostas r where r.auditoria_id = a.id);
