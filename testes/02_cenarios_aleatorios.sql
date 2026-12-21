-- Cenarios aleatorios (reprodutiveis) para o teste de equivalencia:
-- ~360 auditorias em 2 unidades x 3 meses, com cancelamentos, Auto Auditorias,
-- varias auditorias do mesmo setor no mes e notas minimas proprias.
-- Depois: node testes/regras/equivalencia_banco.mjs
select setseed(0.42);
do $$
declare
  v_u smallint; v_m date; s record; i int; v_c int; v_nc int; v_id uuid;
  v_usuario uuid := (select id from public.usuarios order by criado_em limit 1);
  v_auditor int := (select id from public.auditores order by id limit 1);
begin
  -- regras vigentes desde agosto: areas comuns (8 / 1 ponto) e, na unidade 3,
  -- uma segunda regra por areas operacionais (7 / 0,5 ponto) para testar regras somadas
  insert into public.parametros_penalizacao (unidade_id, classificacao, nota_minima, pontos, vigencia_inicio)
  values (2, 'Áreas Comuns', 8, 1, '2026-08-01'), (3, 'Áreas Comuns', 8, 1, '2026-08-01'),
         (3, 'Áreas Operacionais', 7, 0.5, '2026-09-01');
  -- algumas areas comuns com nota minima propria
  update public.areas_comuns set nota_minima = case when random() < 0.2 then 9 else null end
   where setor_id in (select id from public.setores where unidade_id in (2, 3));
  for v_u in select unnest(array[2, 3]::smallint[]) loop
    for v_m in select generate_series('2026-08-01'::date, '2026-10-01', interval '1 month')::date loop
      insert into public.competencias (unidade_id, competencia, status) values (v_u, v_m, 'aberta')
        on conflict (unidade_id, competencia) do nothing;
      for s in select * from public.setores where unidade_id = v_u and ativo order by random() limit 40 loop
        for i in 1 .. (1 + (random() < 0.15)::int) loop
          v_c := floor(random() * 30)::int; v_nc := floor(random() * (case when random() < 0.3 then 12 else 3 end))::int;
          if v_c + v_nc = 0 then v_c := 1; end if;
          v_id := gen_random_uuid();
          insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, responsavel, data_auditoria,
                 qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final, auditor_id, competencia, criado_em)
          values (v_id, v_u, s.id, s.checklist, case when random() < 0.15 then 'Auto Auditoria' else 'Auditoria do Mês' end, v_usuario, 'Teste',
                  v_m + floor(random() * 27)::int, v_c, v_nc, 1,
                  round(v_c::numeric / (v_c + v_nc) * 10, 3), round(v_c::numeric / (v_c + v_nc) * 10, 3), v_auditor, v_m,
                  now() - random() * interval '30 days');
          if random() < 0.05 then
            update public.auditorias set cancelada_em = now(), motivo_cancelamento = 'teste' where id = v_id;
          end if;
        end loop;
      end loop;
      perform public.recalcular_penalizacao_unidade(v_u, v_m);
    end loop;
  end loop;
end $$;
select count(*) || ' auditorias de cenario aleatorio criadas' from public.auditorias where responsavel = 'Teste';
