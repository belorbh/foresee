-- Cópia de segurança de todas as tabelas do app, antes de atualizar o banco.
-- Fica num esquema separado que o app e a API não enxergam (só o painel do Supabase).
-- Para apagar depois que tudo estiver certo: drop schema backup_20261119 cascade;
do $$
declare t text;
begin
  create schema if not exists backup_20261119;
  revoke all on schema backup_20261119 from public;
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('create table if not exists backup_20261119.%I as table public.%I', t, t);
  end loop;
end $$;
select table_name, (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from backup_20261119.%I', table_name), false, true, '')))[1]::text::int as linhas
from information_schema.tables where table_schema = 'backup_20261119' order by 1;
