-- Homologacao da v1.9: casos para o cumprimento por auditor planejado.
-- 1) Uma auditoria de nov/2026 planejada para Bruno Auditor (id 3) foi registrada informando
--    Ana Auditora (id 2) como auditora: agendamento realizado, mas por outra pessoa.
-- 2) Um agendamento de dez/2026 de Bruno fica cancelado (nao entra na conta).
set session_replication_role = replica;
update auditorias set auditor_id = 2 where id = (select auditoria_id from cronograma where id = 97);
update cronograma set status = 'cancelada', observacoes = 'Cancelado: teste v1.9' where id = 6;
set session_replication_role = origin;
select 'Dados da v1.9: 1 agendamento feito por outro auditor, 1 cancelado';
