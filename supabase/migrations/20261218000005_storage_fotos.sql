-- =====================================================================
-- 05. Storage: fotos das nao conformidades
-- Bucket privado. Caminho: <unidade_id>/<auditoria_uuid>/<pergunta_id>.jpg
-- Limite de 1 MB por foto (o app comprime antes de enviar).
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 1048576, array['image/jpeg', 'image/webp'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Envia foto: so quem registra auditorias naquela unidade, no formato certo
create policy fotos_enviar on storage.objects for insert to authenticated
  with check (
    bucket_id = 'fotos'
    and public.unidade_do_caminho(name) is not null
    and public.pode_registrar(public.unidade_do_caminho(name))
  );

-- Ve foto: so quem ve o detalhe da unidade (o usuario "consulta" nao ve)
create policy fotos_ver on storage.objects for select to authenticated
  using (
    bucket_id = 'fotos'
    and public.unidade_do_caminho(name) is not null
    and public.pode_ver_unidade(public.unidade_do_caminho(name))
  );

-- Apaga foto: so administrador
create policy fotos_apagar on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and public.e_admin());

-- Sem politica de UPDATE: foto enviada nao pode ser trocada.
