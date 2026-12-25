-- =====================================================================
-- FORESEE · banco de dados v1
-- Multi-loja: cada loja só enxerga os próprios dados (Row Level Security).
-- Pode rodar de novo sem quebrar (tabelas "if not exists", funções
-- "create or replace", regras recriadas).
-- =====================================================================

-- ---------- Tabelas -------------------------------------------------

create or replace function public.gerar_codigo_convite()
returns text language sql volatile set search_path = public as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '')
  from generate_series(1, 6);
$$;

create table if not exists public.lojas (
  id              uuid primary key default gen_random_uuid(),
  nome            text not null check (char_length(trim(nome)) between 2 and 80),
  cidade          text,
  telefone        text,
  instagram       text,
  meta_mensal     numeric(12,2) not null default 0 check (meta_mensal >= 0),
  codigo_convite  text not null unique default public.gerar_codigo_convite(),
  criado_por      uuid references auth.users(id) on delete set null,
  created_at      timestamptz not null default now()
);

create table if not exists public.membros (
  loja_id     uuid not null references public.lojas(id) on delete cascade,
  user_id     uuid not null references auth.users(id) on delete cascade,
  nome        text not null,
  papel       text not null default 'vendedor' check (papel in ('dono', 'gerente', 'vendedor')),
  created_at  timestamptz not null default now(),
  primary key (loja_id, user_id)
);

create table if not exists public.produtos (
  id          uuid primary key default gen_random_uuid(),
  loja_id     uuid not null references public.lojas(id) on delete cascade,
  nome        text not null,
  categoria   text,
  marca       text,
  custo       numeric(12,2) not null default 0 check (custo >= 0),
  preco       numeric(12,2) not null default 0 check (preco >= 0),
  ativo       boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (id, loja_id)
);

create table if not exists public.variacoes (
  id              uuid primary key default gen_random_uuid(),
  loja_id         uuid not null references public.lojas(id) on delete cascade,
  produto_id      uuid not null,
  tamanho         text not null default 'Único',
  cor             text not null default '',
  codigo          text,
  estoque         integer not null default 0,
  estoque_minimo  integer not null default 1 check (estoque_minimo >= 0),
  ativo           boolean not null default true,
  created_at      timestamptz not null default now(),
  unique (produto_id, tamanho, cor),
  unique (id, loja_id),
  foreign key (produto_id, loja_id) references public.produtos(id, loja_id) on delete cascade
);

-- Tipo do produto (v1.11): roupa, acessórios de celular e serviço. O setor sai do tipo.
alter table public.produtos add column if not exists tipo text not null default 'roupa';
alter table public.produtos drop constraint if exists produtos_tipo_check;
alter table public.produtos add constraint produtos_tipo_check
  check (tipo in ('roupa', 'celular', 'capinha', 'pelicula', 'adesivo', 'cabo', 'fonte', 'acessorio', 'servico', 'outro'));
-- Setor = negócio dentro da loja, cada um com seu dono (Roupas, Imax, Adesivos, Barbearia). Vazio = pelo tipo.
alter table public.produtos add column if not exists setor text;
-- Promoção "a cada N por R$ X" (ex.: cartela de adesivo, 3 por R$ 50) e comissão fixa por unidade (só o dono vê).
alter table public.produtos add column if not exists promo_qtd integer check (promo_qtd is null or promo_qtd >= 2);
alter table public.produtos add column if not exists promo_preco numeric(12,2) check (promo_preco is null or promo_preco >= 0);
alter table public.produtos add column if not exists comissao_un numeric(12,2) not null default 0 check (comissao_un >= 0);
alter table public.produtos drop constraint if exists produtos_setor_check;
alter table public.produtos add constraint produtos_setor_check check (setor is null or char_length(setor) between 1 and 40);

create table if not exists public.clientes (
  id          uuid primary key default gen_random_uuid(),
  loja_id     uuid not null references public.lojas(id) on delete cascade,
  nome        text not null check (char_length(trim(nome)) >= 1),
  telefone    text,
  instagram   text,
  aniversario date,
  origem      text,
  observacao  text,
  created_at  timestamptz not null default now(),
  unique (id, loja_id)
);

create table if not exists public.vendas (
  id               uuid primary key default gen_random_uuid(),
  loja_id          uuid not null references public.lojas(id) on delete cascade,
  numero           integer not null,
  data             timestamptz not null default now(),
  cliente_id       uuid,
  vendedor_id      uuid references auth.users(id) on delete set null,
  vendedor_nome    text,
  subtotal         numeric(12,2) not null default 0,
  desconto         numeric(12,2) not null default 0,
  total            numeric(12,2) not null default 0,
  custo_total      numeric(12,2) not null default 0,
  pecas            integer not null default 0,
  forma_pagamento  text not null,
  parcelas         integer not null default 1,
  status           text not null default 'concluida' check (status in ('concluida', 'cancelada')),
  observacao       text,
  cancelada_em     timestamptz,
  created_at       timestamptz not null default now(),
  unique (loja_id, numero),
  unique (id, loja_id),
  foreign key (cliente_id, loja_id) references public.clientes(id, loja_id) on delete set null (cliente_id)
);

create table if not exists public.venda_itens (
  id           uuid primary key default gen_random_uuid(),
  loja_id      uuid not null references public.lojas(id) on delete cascade,
  venda_id     uuid not null,
  produto_id   uuid,
  variacao_id  uuid,
  descricao    text not null,
  quantidade   integer not null check (quantidade > 0),
  preco_unit   numeric(12,2) not null,
  custo_unit   numeric(12,2) not null default 0,
  total        numeric(12,2) not null,
  foreign key (venda_id, loja_id)    references public.vendas(id, loja_id)    on delete cascade,
  foreign key (produto_id, loja_id)  references public.produtos(id, loja_id)  on delete set null (produto_id),
  foreign key (variacao_id, loja_id) references public.variacoes(id, loja_id) on delete set null (variacao_id)
);
alter table public.venda_itens add column if not exists comissao_item numeric(12,2) not null default 0;
alter table public.venda_itens add column if not exists sem_estoque boolean not null default false;   -- vendido com o estoque congelado: não baixou, e cancelar não devolve
alter table public.lojas add column if not exists congelar_setores text[] not null default array['Imax','Adesivos'];   -- quais setores o modo lançamento congela
alter table public.lojas add column if not exists congelar_estoque boolean not null default false;   -- modo lançamento: venda de Imax e Adesivos não mexe no estoque

create table if not exists public.movimentos_estoque (
  id           uuid primary key default gen_random_uuid(),
  loja_id      uuid not null references public.lojas(id) on delete cascade,
  variacao_id  uuid not null,
  tipo         text not null check (tipo in ('inicial', 'entrada', 'ajuste', 'venda', 'cancelamento')),
  quantidade   integer not null,
  saldo        integer,
  motivo       text,
  venda_id     uuid,
  user_id      uuid,
  created_at   timestamptz not null default now(),
  foreign key (variacao_id, loja_id) references public.variacoes(id, loja_id) on delete cascade
);

create table if not exists public.despesas (
  id          uuid primary key default gen_random_uuid(),
  loja_id     uuid not null references public.lojas(id) on delete cascade,
  data        date not null default current_date,
  descricao   text not null,
  categoria   text not null default 'Outros',
  valor       numeric(12,2) not null check (valor > 0),
  tipo        text not null default 'variavel' check (tipo in ('fixa', 'variavel')),
  created_at  timestamptz not null default now()
);

-- v1.3: papel gerente
alter table public.membros drop constraint if exists membros_papel_check;
alter table public.membros add constraint membros_papel_check check (papel in ('dono', 'gerente', 'vendedor'));

-- v1.2: vendedores com comissão
create table if not exists public.vendedores (
  id            uuid primary key default gen_random_uuid(),
  loja_id       uuid not null references public.lojas(id) on delete cascade,
  nome          text not null check (char_length(trim(nome)) >= 1),
  comissao_pct  numeric(5,2) not null default 0 check (comissao_pct >= 0 and comissao_pct <= 100),
  ativo         boolean not null default true,
  created_at    timestamptz not null default now(),
  unique (id, loja_id)
);
alter table public.vendas add column if not exists vendedor_cad_id uuid;
alter table public.vendas add column if not exists comissao numeric(12,2) not null default 0;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'vendas_vendedor_cad_fk') then
    alter table public.vendas add constraint vendas_vendedor_cad_fk
      foreign key (vendedor_cad_id, loja_id) references public.vendedores(id, loja_id) on delete set null (vendedor_cad_id);
  end if;
end $$;

-- v1.6: vendedor ligado à conta no app (vê as vendas no nome dele e a comissão)
alter table public.vendedores add column if not exists user_id uuid references auth.users(id) on delete set null;
create unique index if not exists vendedores_loja_user_idx on public.vendedores (loja_id, user_id) where user_id is not null;

-- v1.2: despesas fixas que se repetem todo mês
create table if not exists public.despesas_fixas (
  id          uuid primary key default gen_random_uuid(),
  loja_id     uuid not null references public.lojas(id) on delete cascade,
  descricao   text not null,
  categoria   text not null default 'Outros',
  valor       numeric(12,2) not null check (valor > 0),
  dia         integer not null default 1 check (dia between 1 and 31),
  inicio      date not null,
  fim         date,
  created_at  timestamptz not null default now(),
  unique (id, loja_id)
);
create table if not exists public.despesas_fixas_geradas (
  modelo_id    uuid not null references public.despesas_fixas(id) on delete cascade,
  competencia  date not null,
  primary key (modelo_id, competencia)
);
alter table public.despesas add column if not exists modelo_id uuid;
alter table public.despesas add column if not exists setor text check (setor in ('Roupas', 'Imax', 'Adesivos', 'Barbearia'));
alter table public.despesas_fixas add column if not exists setor text check (setor in ('Roupas', 'Imax', 'Adesivos', 'Barbearia'));
alter table public.despesas add column if not exists competencia date;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'despesas_modelo_fk') then
    alter table public.despesas add constraint despesas_modelo_fk
      foreign key (modelo_id, loja_id) references public.despesas_fixas(id, loja_id) on delete set null (modelo_id);
  end if;
end $$;

-- v1.1: canal da venda (loja física, Instagram, WhatsApp)
alter table public.vendas add column if not exists canal text not null default 'Loja física';

create index if not exists membros_user_idx       on public.membros (user_id);
create index if not exists produtos_loja_idx      on public.produtos (loja_id);
create index if not exists variacoes_produto_idx  on public.variacoes (produto_id);
create index if not exists variacoes_loja_idx     on public.variacoes (loja_id);
create index if not exists clientes_loja_idx      on public.clientes (loja_id);
create index if not exists vendas_loja_data_idx   on public.vendas (loja_id, data);
create index if not exists vendas_cliente_idx     on public.vendas (cliente_id);
create index if not exists venda_itens_venda_idx  on public.venda_itens (venda_id);
create index if not exists venda_itens_loja_idx   on public.venda_itens (loja_id);
create index if not exists movimentos_var_idx     on public.movimentos_estoque (variacao_id);
create index if not exists despesas_loja_data_idx on public.despesas (loja_id, data);

-- ---------- Quem é quem ----------------------------------------------

create or replace function public.eh_membro(p_loja uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.membros where loja_id = p_loja and user_id = auth.uid());
$$;

create or replace function public.meus_vendedores()
returns setof uuid language sql stable security definer set search_path = public as $$
  select id from public.vendedores where user_id = auth.uid();
$$;

create or replace function public.eh_gerente(p_loja uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.membros
                 where loja_id = p_loja and user_id = auth.uid() and papel in ('dono', 'gerente'));
$$;

create or replace function public.eh_dono(p_loja uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.membros
                 where loja_id = p_loja and user_id = auth.uid() and papel = 'dono');
$$;

-- ---------- Regras de acesso (RLS) -----------------------------------

alter table public.lojas              enable row level security;
alter table public.membros            enable row level security;
alter table public.produtos           enable row level security;
alter table public.variacoes          enable row level security;
alter table public.clientes           enable row level security;
alter table public.vendas             enable row level security;
alter table public.venda_itens        enable row level security;
alter table public.movimentos_estoque enable row level security;
alter table public.despesas           enable row level security;

drop policy if exists lojas_ver      on public.lojas;
drop policy if exists lojas_editar   on public.lojas;
create policy lojas_ver    on public.lojas for select to authenticated using (public.eh_membro(id));
create policy lojas_editar on public.lojas for update to authenticated using (public.eh_dono(id)) with check (public.eh_dono(id));

drop policy if exists membros_ver     on public.membros;
drop policy if exists membros_remover on public.membros;
create policy membros_ver     on public.membros for select to authenticated using (public.eh_membro(loja_id));
create policy membros_remover on public.membros for delete to authenticated
  using (public.eh_dono(loja_id) and user_id <> auth.uid());

-- Produtos, grade e estoque: leitura direta; gravação só pelas funções (estoque sempre registrado)
drop policy if exists produtos_ver   on public.produtos;
drop policy if exists variacoes_ver  on public.variacoes;
drop policy if exists movimentos_ver on public.movimentos_estoque;
create policy produtos_ver   on public.produtos           for select to authenticated using (public.eh_membro(loja_id));
create policy variacoes_ver  on public.variacoes          for select to authenticated using (public.eh_membro(loja_id));
create policy movimentos_ver on public.movimentos_estoque for select to authenticated using (public.eh_membro(loja_id));

-- Vendas: leitura direta; registrar/cancelar só pelas funções
drop policy if exists vendas_ver      on public.vendas;
drop policy if exists venda_itens_ver on public.venda_itens;
-- vendedor só vê as próprias vendas; dono e gerente veem todas
create policy vendas_ver      on public.vendas      for select to authenticated
  using (public.eh_gerente(loja_id) or (public.eh_membro(loja_id) and
         (vendedor_id = auth.uid() or vendedor_cad_id in (select public.meus_vendedores()))));
create policy venda_itens_ver on public.venda_itens for select to authenticated
  using (public.eh_gerente(loja_id) or exists (select 1 from public.vendas v
          where v.id = venda_id and public.eh_membro(v.loja_id)
            and (v.vendedor_id = auth.uid() or v.vendedor_cad_id in (select public.meus_vendedores()))));

-- Clientes: toda a equipe cadastra e edita
drop policy if exists clientes_tudo    on public.clientes;
drop policy if exists clientes_ver     on public.clientes;
drop policy if exists clientes_criar   on public.clientes;
drop policy if exists clientes_editar  on public.clientes;
drop policy if exists clientes_apagar  on public.clientes;
create policy clientes_ver    on public.clientes for select to authenticated using (public.eh_membro(loja_id));
create policy clientes_criar  on public.clientes for insert to authenticated with check (public.eh_membro(loja_id));
create policy clientes_editar on public.clientes for update to authenticated using (public.eh_membro(loja_id)) with check (public.eh_membro(loja_id));
create policy clientes_apagar on public.clientes for delete to authenticated using (public.eh_gerente(loja_id));   -- vendedor não apaga cliente

-- Despesas: só o dono
drop policy if exists despesas_dono on public.despesas;
alter table public.vendedores             enable row level security;
alter table public.despesas_fixas         enable row level security;
alter table public.despesas_fixas_geradas enable row level security;

drop policy if exists vendedores_ver   on public.vendedores;
drop policy if exists vendedores_dono  on public.vendedores;
create policy vendedores_ver  on public.vendedores for select to authenticated using (public.eh_membro(loja_id));
create policy vendedores_dono on public.vendedores for all to authenticated
  using (public.eh_dono(loja_id)) with check (public.eh_dono(loja_id));

drop policy if exists despesas_fixas_dono on public.despesas_fixas;
create policy despesas_fixas_dono on public.despesas_fixas for all to authenticated
  using (public.eh_dono(loja_id)) with check (public.eh_dono(loja_id));

create policy despesas_dono on public.despesas for all to authenticated
  using (public.eh_dono(loja_id)) with check (public.eh_dono(loja_id));

-- ---------- Funções: loja e equipe -----------------------------------

create or replace function public.criar_loja(p_nome text, p_cidade text, p_seu_nome text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Faça login novamente.'; end if;
  if coalesce(trim(p_nome), '') = '' then raise exception 'Informe o nome da loja.'; end if;
  if (select count(*) from membros where user_id = auth.uid() and papel = 'dono') >= 10 then
    raise exception 'Limite de lojas atingido.';
  end if;
  insert into lojas (nome, cidade, criado_por)
    values (trim(p_nome), nullif(trim(p_cidade), ''), auth.uid())
    returning id into v_id;
  insert into membros (loja_id, user_id, nome, papel)
    values (v_id, auth.uid(), coalesce(nullif(trim(p_seu_nome), ''), 'Dono'), 'dono');
  return v_id;
end $$;

-- Tentativas erradas de código de convite (trava quem tenta adivinhar o código de outra loja)
create table if not exists public.convite_tentativas (
  user_id  uuid not null references auth.users(id) on delete cascade,
  momento  timestamptz not null default now()
);
create index if not exists convite_tentativas_idx on public.convite_tentativas (user_id, momento);
alter table public.convite_tentativas enable row level security;   -- sem regra: só as funções do banco mexem

-- Código errado devolve null (o app mostra "código inválido"): assim a tentativa fica registrada.
create or replace function public.entrar_com_convite(p_codigo text, p_seu_nome text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_loja uuid;
begin
  if auth.uid() is null then raise exception 'Faça login novamente.'; end if;
  if (select count(*) from convite_tentativas where user_id = auth.uid() and momento > now() - interval '1 hour') >= 10 then
    raise exception 'Muitas tentativas com código errado. Espere 1 hora e peça o código de novo para o dono da loja.';
  end if;
  select id into v_loja from lojas where codigo_convite = upper(trim(p_codigo));
  if v_loja is null then
    insert into convite_tentativas (user_id) values (auth.uid());
    delete from convite_tentativas where momento < now() - interval '1 day';
    return null;
  end if;
  insert into membros (loja_id, user_id, nome, papel)
    values (v_loja, auth.uid(), left(coalesce(nullif(trim(p_seu_nome), ''), 'Vendedor'), 60), 'vendedor')
    on conflict (loja_id, user_id) do nothing;
  return v_loja;
end $$;

create or replace function public.novo_codigo_convite(p_loja uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_codigo text;
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono pode trocar o código.'; end if;
  update lojas set codigo_convite = gerar_codigo_convite() where id = p_loja
    returning codigo_convite into v_codigo;
  return v_codigo;
end $$;

-- ---------- Funções: produtos e estoque ------------------------------

create or replace function public.salvar_produto(p_loja uuid, p_produto jsonb, p_variacoes jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id      uuid := nullif(p_produto->>'id', '')::uuid;
  v_item    jsonb;
  v_var_id  uuid;
  v_ids     uuid[] := '{}';
  v_tam     text;
  v_cor     text;
  v_cod     text;
  v_min     integer;
  v_ini     integer;
  v_saldo   integer;
  v_tipo    text := coalesce(nullif(trim(p_produto->>'tipo'), ''), 'roupa');
begin
  if not eh_gerente(p_loja) then raise exception 'Só dono ou gerente cadastram produtos.'; end if;
  if v_tipo not in ('roupa', 'celular', 'capinha', 'pelicula', 'adesivo', 'cabo', 'fonte', 'acessorio', 'servico', 'outro') then
    raise exception 'Tipo de produto inválido.';
  end if;
  if coalesce(trim(p_produto->>'nome'), '') = '' then raise exception 'Dê um nome ao produto.'; end if;

  if v_id is null then
    insert into produtos (loja_id, nome, categoria, marca, custo, preco, tipo, setor, promo_qtd, promo_preco, comissao_un)
    values (p_loja, trim(p_produto->>'nome'),
            nullif(trim(p_produto->>'categoria'), ''), nullif(trim(p_produto->>'marca'), ''),
            coalesce((p_produto->>'custo')::numeric, 0), coalesce((p_produto->>'preco')::numeric, 0), v_tipo, nullif(trim(p_produto->>'setor'), ''),
            nullif(p_produto->>'promo_qtd', '')::int, nullif(p_produto->>'promo_preco', '')::numeric,
            case when eh_dono(p_loja) then coalesce(nullif(p_produto->>'comissao_un', '')::numeric, 0) else 0 end)
    returning id into v_id;
  else
    update produtos set
      nome = trim(p_produto->>'nome'),
      categoria = nullif(trim(p_produto->>'categoria'), ''),
      marca = nullif(trim(p_produto->>'marca'), ''),
      custo = case when eh_dono(p_loja) and p_produto ? 'custo' then coalesce((p_produto->>'custo')::numeric, 0) else custo end,  -- gerente não vê nem muda o custo
      preco = coalesce((p_produto->>'preco')::numeric, 0),
      tipo = case when p_produto ? 'tipo' then v_tipo else tipo end,
      setor = case when p_produto ? 'setor' then nullif(trim(p_produto->>'setor'), '') else setor end,
      promo_qtd = case when p_produto ? 'promo_qtd' then nullif(p_produto->>'promo_qtd', '')::int else promo_qtd end,
      promo_preco = case when p_produto ? 'promo_preco' then nullif(p_produto->>'promo_preco', '')::numeric else promo_preco end,
      comissao_un = case when eh_dono(p_loja) and p_produto ? 'comissao_un' then coalesce(nullif(p_produto->>'comissao_un', '')::numeric, 0) else comissao_un end,
      ativo = true,
      updated_at = now()
    where id = v_id and loja_id = p_loja;
    if not found then raise exception 'Produto não encontrado.'; end if;
  end if;

  if p_variacoes is null or jsonb_typeof(p_variacoes) <> 'array' or jsonb_array_length(p_variacoes) = 0 then
    p_variacoes := '[{"tamanho":"Único","cor":""}]'::jsonb;
  end if;

  for v_item in select * from jsonb_array_elements(p_variacoes) loop
    v_tam := coalesce(nullif(trim(v_item->>'tamanho'), ''), 'Único');
    v_cor := coalesce(trim(v_item->>'cor'), '');
    v_cod := nullif(trim(v_item->>'codigo'), '');
    v_min := greatest(coalesce((v_item->>'estoque_minimo')::int, 1), 0);
    v_ini := greatest(coalesce((v_item->>'estoque_inicial')::int, 0), 0);
    v_var_id := nullif(v_item->>'id', '')::uuid;

    if v_var_id is not null then
      update variacoes set tamanho = v_tam, cor = v_cor, codigo = v_cod, estoque_minimo = v_min, ativo = true
        where id = v_var_id and produto_id = v_id;
      if not found then raise exception 'Variação inválida.'; end if;
    else
      select id into v_var_id from variacoes where produto_id = v_id and tamanho = v_tam and cor = v_cor;
      if v_var_id is null then
        insert into variacoes (loja_id, produto_id, tamanho, cor, codigo, estoque, estoque_minimo)
          values (p_loja, v_id, v_tam, v_cor, v_cod, 0, v_min)
          returning id into v_var_id;
      else
        update variacoes set ativo = true, codigo = coalesce(v_cod, codigo), estoque_minimo = v_min
          where id = v_var_id;
      end if;
      if v_ini > 0 then
        update variacoes set estoque = estoque + v_ini where id = v_var_id returning estoque into v_saldo;
        insert into movimentos_estoque (loja_id, variacao_id, tipo, quantidade, saldo, motivo, user_id)
          values (p_loja, v_var_id, 'inicial', v_ini, v_saldo, 'Cadastro do produto', auth.uid());
      end if;
    end if;
    v_ids := v_ids || v_var_id;
  end loop;

  update variacoes set ativo = false where produto_id = v_id and not (id = any (v_ids));
  return v_id;
end $$;

create or replace function public.arquivar_produto(p_produto uuid, p_ativo boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_loja uuid;
begin
  select loja_id into v_loja from produtos where id = p_produto;
  if v_loja is null or not eh_gerente(v_loja) then raise exception 'Só dono ou gerente alteram produtos.'; end if;
  update produtos set ativo = p_ativo, updated_at = now() where id = p_produto;
end $$;

create or replace function public.movimentar_estoque(p_variacao uuid, p_tipo text, p_quantidade integer, p_motivo text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v       record;
  v_delta integer;
  v_saldo integer;
begin
  select * into v from variacoes where id = p_variacao for update;
  if not found or not eh_gerente(v.loja_id) then raise exception 'Só dono ou gerente mexem no estoque.'; end if;
  if p_tipo = 'entrada' then
    if p_quantidade is null or p_quantidade <= 0 then raise exception 'Informe quantas peças chegaram.'; end if;
    v_delta := p_quantidade;
  elsif p_tipo = 'ajuste' then
    if p_quantidade is null or p_quantidade < 0 then raise exception 'Informe a quantidade contada.'; end if;
    v_delta := p_quantidade - v.estoque;
  else
    raise exception 'Tipo de movimento inválido.';
  end if;
  if v_delta = 0 then return v.estoque; end if;
  update variacoes set estoque = estoque + v_delta where id = p_variacao returning estoque into v_saldo;
  insert into movimentos_estoque (loja_id, variacao_id, tipo, quantidade, saldo, motivo, user_id)
    values (v.loja_id, p_variacao, p_tipo, v_delta, v_saldo, nullif(trim(p_motivo), ''), auth.uid());
  return v_saldo;
end $$;

-- ---------- Funções: vendas ------------------------------------------

-- versão antiga (sem data e canal)
drop function if exists public.registrar_venda(uuid, jsonb, text, numeric, integer, uuid, text);
drop function if exists public.registrar_venda(uuid, jsonb, text, numeric, integer, uuid, text, timestamptz, text);

create or replace function public.registrar_venda(
  p_loja      uuid,
  p_itens     jsonb,
  p_forma     text,
  p_desconto  numeric default 0,
  p_parcelas  integer default 1,
  p_cliente   uuid default null,
  p_obs       text default null,
  p_data      timestamptz default null,
  p_canal     text default null,
  p_vendedor  uuid default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid       uuid := auth.uid();
  v_nome      text;
  v_numero    integer;
  v_venda     uuid;
  v_item      jsonb;
  v_var       record;
  v_cong      boolean;
  v_cset      text[];
  v_sem       boolean;
  v_qtd       integer;
  v_preco     numeric(12,2);
  v_subtotal  numeric(12,2) := 0;
  v_custo     numeric(12,2) := 0;
  v_pecas     integer := 0;
  v_desc      numeric(12,2) := round(coalesce(p_desconto, 0), 2);
  v_saldo     integer;
  v_data      timestamptz := coalesce(p_data, now());
  v_canal     text := coalesce(nullif(trim(p_canal), ''), 'Loja física');
  v_pct       numeric := 0;
  v_comis     numeric(12,2);
  v_total_it  numeric(12,2);
  v_pu        integer;      -- unidades que entram na promoção nesta linha
  v_rest      jsonb := '{}'::jsonb;   -- unidades de promoção ainda livres, por produto (vale somando todas as linhas do produto)
  v_ini       record;
begin
  if v_uid is null then raise exception 'Faça login novamente.'; end if;
  if v_data > now() + interval '10 minutes' then raise exception 'A data da venda não pode ser no futuro.'; end if;
  if v_data < now() - interval '1 year' then raise exception 'A data da venda é muito antiga.'; end if;
  select nome into v_nome from membros where loja_id = p_loja and user_id = v_uid;
  if not found then raise exception 'Sem acesso a esta loja.'; end if;
  select congelar_estoque, congelar_setores into v_cong, v_cset from lojas where id = p_loja;
  v_cong := coalesce(v_cong, false) and eh_dono(p_loja);   -- o congelamento vale só para as vendas lançadas pelo dono; vendedor e gerente seguem normal
  if p_vendedor is null then
    -- quem está logado e tem cadastro de vendedor: a venda já sai no nome dele (com comissão)
    select id into p_vendedor from vendedores where loja_id = p_loja and user_id = v_uid and ativo;
  end if;
  if p_vendedor is not null then
    select nome, comissao_pct into v_nome, v_pct from vendedores where id = p_vendedor and loja_id = p_loja;
    if not found then raise exception 'Vendedor não encontrado.'; end if;
  end if;
  if p_itens is null or jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) = 0 then
    raise exception 'A venda precisa de pelo menos 1 peça.';
  end if;
  if coalesce(trim(p_forma), '') = '' then raise exception 'Escolha a forma de pagamento.'; end if;
  if p_cliente is not null and not exists (select 1 from clientes where id = p_cliente and loja_id = p_loja) then
    raise exception 'Cliente não encontrado.';
  end if;

  perform 1 from lojas where id = p_loja for update;   -- numeração sem repetir
  select coalesce(max(numero), 0) + 1 into v_numero from vendas where loja_id = p_loja;

  insert into vendas (loja_id, numero, data, canal, vendedor_cad_id, cliente_id, vendedor_id, vendedor_nome, forma_pagamento, parcelas, observacao)
    values (p_loja, v_numero, v_data, v_canal, p_vendedor, p_cliente, v_uid, v_nome, trim(p_forma),
            greatest(coalesce(p_parcelas, 1), 1), nullif(trim(p_obs), ''))
    returning id into v_venda;

  -- promoção "a cada N por R$ X": conta as unidades do mesmo produto somando todas as linhas (estampas diferentes valem juntas)
  for v_ini in
    select p.id as pid, p.promo_qtd, sum(case when coalesce((e->>'sem_promocao')::boolean, false) then 0 else (e->>'quantidade')::int end) as q
      from jsonb_array_elements(p_itens) e
      join variacoes va on va.id = nullif(e->>'variacao_id', '')::uuid and va.loja_id = p_loja
      join produtos p on p.id = va.produto_id
     where p.promo_qtd is not null and p.promo_preco is not null
     group by p.id, p.promo_qtd
  loop
    v_rest := v_rest || jsonb_build_object(v_ini.pid::text, (v_ini.q / v_ini.promo_qtd) * v_ini.promo_qtd);
  end loop;

  for v_item in select * from jsonb_array_elements(p_itens) loop
    v_qtd := (v_item->>'quantidade')::integer;
    if v_qtd is null or v_qtd <= 0 then raise exception 'Quantidade inválida.'; end if;

    select va.id, va.produto_id, va.tamanho, va.cor, va.estoque, p.nome, p.preco, p.custo, p.tipo, p.setor, p.promo_qtd, p.promo_preco, p.comissao_un
      into v_var
      from variacoes va join produtos p on p.id = va.produto_id
      where va.id = nullif(v_item->>'variacao_id', '')::uuid and va.loja_id = p_loja
      for update of va;
    if not found then raise exception 'Peça não encontrada nesta loja.'; end if;
    v_sem := coalesce(v_cong, false) and setor_do_produto(v_var.tipo, v_var.setor) = any(coalesce(v_cset, array['Imax','Adesivos']));
    if v_var.tipo <> 'servico' and not v_sem and v_var.estoque < v_qtd then
      raise exception 'Só tem % peça(s) de % · % em estoque.', greatest(v_var.estoque, 0), v_var.nome,
        v_var.tamanho || case when v_var.cor <> '' then ' · ' || v_var.cor else '' end;
    end if;

    v_preco := round(coalesce((v_item->>'preco_unit')::numeric, v_var.preco), 2);
    if v_preco < 0 then raise exception 'Preço inválido.'; end if;

    v_total_it := v_qtd * v_preco;
    v_comis := v_qtd * v_var.comissao_un;
    v_pu := 0;
    if v_var.promo_qtd is not null and v_var.promo_preco is not null and v_preco = round(v_var.preco, 2)
       and not coalesce((v_item->>'sem_promocao')::boolean, false) then   -- o dono pode cancelar a promoção numa venda (sem_promocao)   -- preço mudado à mão: sem promoção
      v_pu := least(v_qtd, coalesce((v_rest->>(v_var.produto_id::text))::int, 0));
      v_rest := v_rest || jsonb_build_object(v_var.produto_id::text, coalesce((v_rest->>(v_var.produto_id::text))::int, 0) - v_pu);
      if v_pu > 0 then
        v_total_it := round(v_pu * v_var.promo_preco / v_var.promo_qtd + (v_qtd - v_pu) * v_preco, 2);
        -- em cada grupo da promoção, uma unidade não rende comissão (ex.: 3 por 50: comissão só de 2)
        v_comis := round((v_qtd - v_pu::numeric / v_var.promo_qtd) * v_var.comissao_un, 2);
      end if;
    end if;

    insert into venda_itens (loja_id, venda_id, produto_id, variacao_id, descricao, quantidade, preco_unit, custo_unit, total, comissao_item, sem_estoque)
      values (p_loja, v_venda, v_var.produto_id, v_var.id,
              v_var.nome || ' · ' || v_var.tamanho || case when v_var.cor <> '' then ' · ' || v_var.cor else '' end,
              v_qtd, round(v_total_it / v_qtd, 2), v_var.custo, v_total_it, v_comis, v_sem);

    if v_var.tipo <> 'servico' and not v_sem then   -- serviço (ex.: aplicação de película) e venda com estoque congelado não mexem no estoque
      update variacoes set estoque = estoque - v_qtd where id = v_var.id returning estoque into v_saldo;
      insert into movimentos_estoque (loja_id, variacao_id, tipo, quantidade, saldo, venda_id, user_id)
        values (p_loja, v_var.id, 'venda', -v_qtd, v_saldo, v_venda, v_uid);
    end if;

    v_subtotal := v_subtotal + v_total_it;
    v_custo    := v_custo + v_qtd * v_var.custo;
    v_pecas    := v_pecas + v_qtd;
  end loop;

  if v_desc > v_subtotal or v_desc < -v_subtotal * 5 - 1000 then raise exception 'Desconto ou acréscimo inválido.'; end if;   -- negativo = acréscimo

  update vendas set subtotal = v_subtotal, desconto = v_desc, total = v_subtotal - v_desc,
                    custo_total = v_custo, pecas = v_pecas
    where id = v_venda;
  if p_vendedor is not null then   -- comissão do vendedor: só sobre as peças de Roupas
    update vendas set comissao = comissao_vendedor(v_venda, v_pct) where id = v_venda;
  end if;

  return jsonb_build_object('id', v_venda, 'numero', v_numero, 'total', v_subtotal - v_desc);
end $$;

create or replace function public.cancelar_venda(p_venda uuid, p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v       record;
  it      record;
  v_saldo integer;
begin
  select * into v from vendas where id = p_venda for update;
  if not found or not eh_membro(v.loja_id) then raise exception 'Venda não encontrada.'; end if;
  if not eh_dono(v.loja_id) then raise exception 'Só o dono da loja pode cancelar vendas.'; end if;
  if v.status = 'cancelada' then raise exception 'Esta venda já foi cancelada.'; end if;

  for it in select i.* from venda_itens i left join produtos pr on pr.id = i.produto_id
             where i.venda_id = p_venda and i.variacao_id is not null and not i.sem_estoque and coalesce(pr.tipo, 'roupa') <> 'servico' loop
    update variacoes set estoque = estoque + it.quantidade where id = it.variacao_id returning estoque into v_saldo;
    insert into movimentos_estoque (loja_id, variacao_id, tipo, quantidade, saldo, venda_id, motivo, user_id)
      values (v.loja_id, it.variacao_id, 'cancelamento', it.quantidade, v_saldo, p_venda,
              nullif(trim(p_motivo), ''), auth.uid());
  end loop;

  update vendas set status = 'cancelada', cancelada_em = now(),
         observacao = concat_ws(' | ', observacao, 'Cancelada' || coalesce(': ' || nullif(trim(p_motivo), ''), ''))
    where id = p_venda;
end $$;

-- ---------- Painel (números do Início, calculados no banco) ----------

create or replace function public.painel(
  p_loja        uuid,
  p_tz          text,
  p_hoje        timestamptz,
  p_inicio      timestamptz,
  p_fim         timestamptz,
  p_inicio_ant  timestamptz,
  p_fim_ant     timestamptz
) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_dono    boolean;
  v_mes     jsonb;
  v_ant     jsonb;
  v_hoje    jsonb;
  v_dias    jsonb;
  v_formas  jsonb;
  v_vend    jsonb;
  v_top     jsonb;
  v_desp    jsonb;
  v_est     jsonb;
  v_par     jsonb;
  v_canais  jsonb;
begin
  if not eh_gerente(p_loja) then raise exception 'Sem acesso ao painel.'; end if;
  v_dono := eh_dono(p_loja);

  select jsonb_build_object(
           'faturamento', coalesce(sum(total), 0), 'vendas', count(*), 'pecas', coalesce(sum(pecas), 0),
           'desconto', coalesce(sum(desconto), 0), 'subtotal', coalesce(sum(subtotal), 0),
           'custo', case when v_dono then coalesce(sum(custo_total), 0) end,
           'comissao', case when v_dono then coalesce(sum(comissao), 0) end,
           'com_cliente', count(cliente_id))
    into v_mes
    from vendas where loja_id = p_loja and status = 'concluida' and data >= p_inicio and data < p_fim;

  select jsonb_build_object(
           'faturamento', coalesce(sum(total), 0), 'vendas', count(*), 'pecas', coalesce(sum(pecas), 0),
           'com_cliente', count(cliente_id))
    into v_ant
    from vendas where loja_id = p_loja and status = 'concluida' and data >= p_inicio_ant and data < p_fim_ant;

  select jsonb_build_object(
           'faturamento', coalesce(sum(total), 0), 'vendas', count(*), 'pecas', coalesce(sum(pecas), 0))
    into v_hoje
    from vendas where loja_id = p_loja and status = 'concluida' and data >= p_hoje;

  select coalesce(jsonb_agg(jsonb_build_object('dia', dia, 'total', total, 'vendas', n) order by dia), '[]'::jsonb)
    into v_dias
    from (select (data at time zone p_tz)::date as dia, sum(total) as total, count(*) as n
            from vendas where loja_id = p_loja and status = 'concluida' and data >= p_inicio and data < p_fim
           group by 1) d;

  select coalesce(jsonb_agg(jsonb_build_object('forma', forma_pagamento, 'total', total, 'vendas', n) order by total desc), '[]'::jsonb)
    into v_formas
    from (select forma_pagamento, sum(total) as total, count(*) as n
            from vendas where loja_id = p_loja and status = 'concluida' and data >= p_inicio and data < p_fim
           group by 1) f;

  select coalesce(jsonb_agg(jsonb_build_object('canal', canal, 'total', total, 'vendas', n) order by total desc), '[]'::jsonb)
    into v_canais
    from (select canal, sum(total) as total, count(*) as n
            from vendas where loja_id = p_loja and status = 'concluida' and data >= p_inicio and data < p_fim
           group by 1) c;

  select coalesce(jsonb_agg(jsonb_build_object('nome', nome, 'total', total, 'vendas', n, 'comissao', case when v_dono then com end) order by total desc), '[]'::jsonb)
    into v_vend
    from (select coalesce(vendedor_nome, '—') as nome, sum(total) as total, count(*) as n, sum(comissao) as com
            from vendas where loja_id = p_loja and status = 'concluida' and data >= p_inicio and data < p_fim
           group by 1) x;

  select coalesce(jsonb_agg(jsonb_build_object('produto_id', produto_id, 'nome', nome, 'pecas', pecas, 'total', total)
                            order by pecas desc, total desc), '[]'::jsonb)
    into v_top
    from (select i.produto_id, coalesce(p.nome, split_part(i.descricao, ' · ', 1)) as nome,
                 sum(i.quantidade) as pecas, sum(i.total) as total
            from venda_itens i
            join vendas v on v.id = i.venda_id
            left join produtos p on p.id = i.produto_id
           where i.loja_id = p_loja and v.status = 'concluida' and v.data >= p_inicio and v.data < p_fim
           group by 1, 2
           order by pecas desc, total desc
           limit 5) t;

  if v_dono then
    select jsonb_build_object(
             'total', coalesce(sum(valor), 0),
             'fixas', coalesce(sum(valor) filter (where tipo = 'fixa'), 0),
             'categorias', coalesce((select jsonb_agg(jsonb_build_object('categoria', categoria, 'total', t) order by t desc)
                                       from (select categoria, sum(valor) as t from despesas
                                              where loja_id = p_loja
                                                and data >= (p_inicio at time zone p_tz)::date
                                                and data <  (p_fim at time zone p_tz)::date
                                              group by 1) c), '[]'::jsonb))
      into v_desp
      from despesas
     where loja_id = p_loja
       and data >= (p_inicio at time zone p_tz)::date
       and data <  (p_fim at time zone p_tz)::date;
  end if;

  select jsonb_build_object(
           'pecas', coalesce(sum(greatest(va.estoque, 0)), 0),
           'valor_custo', case when v_dono then coalesce(sum(greatest(va.estoque, 0) * p.custo), 0) end,
           'valor_venda', coalesce(sum(greatest(va.estoque, 0) * p.preco), 0),
           'baixo', count(*) filter (where va.estoque > 0 and va.estoque <= va.estoque_minimo),
           'zerado', count(*) filter (where va.estoque <= 0),
           'produtos', count(distinct p.id))
    into v_est
    from variacoes va join produtos p on p.id = va.produto_id
   where va.loja_id = p_loja and va.ativo and p.ativo and p.tipo <> 'servico';

  select jsonb_build_object(
           'produtos', count(*),
           'pecas', coalesce(sum(est), 0),
           'valor_custo', case when v_dono then coalesce(sum(est * custo), 0) end,
           'exemplos', coalesce((jsonb_agg(nome order by est * custo desc) filter (where nome is not null)), '[]'::jsonb))
    into v_par
    from (select p.id, p.nome, p.custo, sum(greatest(va.estoque, 0)) as est
            from produtos p
            join variacoes va on va.produto_id = p.id and va.ativo
           where p.loja_id = p_loja and p.ativo and p.created_at < now() - interval '30 days'
           group by p.id, p.nome, p.custo
          having sum(greatest(va.estoque, 0)) > 0) x
   where not exists (select 1 from venda_itens i join vendas v on v.id = i.venda_id
                      where i.produto_id = x.id and v.status = 'concluida'
                        and v.data >= now() - interval '30 days');

  return jsonb_build_object('dono', v_dono, 'mes', v_mes, 'anterior', v_ant, 'hoje', v_hoje,
                            'dias', v_dias, 'formas', v_formas, 'vendedores', v_vend, 'top', v_top,
                            'despesas', v_desp, 'estoque', v_est, 'parados', v_par,
                            'canais', v_canais);
end $$;

create or replace function public.clientes_resumo(p_loja uuid)
returns table (cliente_id uuid, compras bigint, total numeric, ultima timestamptz)
language sql stable security definer set search_path = public as $$
  select v.cliente_id, count(*), sum(v.total), max(v.data)
    from vendas v
   where v.loja_id = p_loja and v.status = 'concluida' and v.cliente_id is not null
     and public.eh_membro(p_loja)
   group by v.cliente_id;
$$;

-- ---------- v1.4: notificações de venda (push) ---------------------
-- Chaves do push: só o servidor (Edge Function) lê; ninguém pelo app.
create table if not exists public.push_config (
  id           integer primary key check (id = 1),
  public_key   text not null,
  private_key  text not null
);
-- Aparelhos que recebem notificação de venda
create table if not exists public.push_inscricoes (
  endpoint    text not null,
  loja_id     uuid not null references public.lojas(id) on delete cascade,
  user_id     uuid not null references auth.users(id) on delete cascade,
  p256dh      text not null,
  auth        text not null,
  aparelho    text,
  created_at  timestamptz not null default now(),
  primary key (endpoint, loja_id)
);
alter table public.push_config     enable row level security;
alter table public.push_inscricoes enable row level security;
drop policy if exists push_proprias on public.push_inscricoes;
create policy push_proprias on public.push_inscricoes for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and public.eh_membro(loja_id));

-- ---------- Papel na equipe ----------------------------------------

create or replace function public.definir_papel(p_loja uuid, p_user uuid, p_papel text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono muda o acesso da equipe.'; end if;
  if p_papel not in ('gerente', 'vendedor') then raise exception 'Acesso inválido.'; end if;
  update membros set papel = p_papel where loja_id = p_loja and user_id = p_user and papel <> 'dono';
  if not found then raise exception 'Pessoa não encontrada na equipe.'; end if;
end $$;

-- ---------- Comissão do vendedor: só nas vendas de Roupas -----------------
-- O vendedor ganha a % dele apenas sobre as peças do setor Roupas (nada em Imax, Barbearia e Adesivos).
-- O desconto/acréscimo da venda é dividido entre os itens, pelo valor de cada um.
create or replace function public.comissao_vendedor(p_venda uuid, p_pct numeric)
returns numeric language plpgsql stable set search_path = public as $$
begin
  return (select round(coalesce(sum(i.total * case when v.subtotal > 0 then (v.subtotal - v.desconto) / v.subtotal else 1 end), 0)
               * coalesce(p_pct, 0) / 100, 2)
    from venda_itens i
    join vendas v on v.id = i.venda_id
    left join produtos p on p.id = i.produto_id
   where i.venda_id = p_venda
     and setor_do_produto(coalesce(p.tipo, 'roupa'), p.setor) = 'Roupas');
end $$;
revoke execute on function public.comissao_vendedor(uuid, numeric) from public, anon, authenticated;

-- ---------- Vendedor da venda (dono corrige depois) -----------------

create or replace function public.definir_vendedor_venda(p_venda uuid, p_vendedor uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v record; vd record;
begin
  select * into v from vendas where id = p_venda;
  if not found or not eh_dono(v.loja_id) then raise exception 'Só o dono pode trocar o vendedor.'; end if;
  if p_vendedor is null then
    update vendas set vendedor_cad_id = null, comissao = 0,
           vendedor_nome = coalesce((select nome from membros where loja_id = v.loja_id and user_id = v.vendedor_id), vendedor_nome)
     where id = p_venda;
  else
    select * into vd from vendedores where id = p_vendedor and loja_id = v.loja_id;
    if not found then raise exception 'Vendedor não encontrado.'; end if;
    update vendas set vendedor_cad_id = vd.id, vendedor_nome = vd.nome,
           comissao = comissao_vendedor(p_venda, vd.comissao_pct)
     where id = p_venda;
  end if;
end $$;

-- ---------- Editar venda (dono e gerente) --------------------------
-- Mexe nos dados da venda (data, canal, pagamento, cliente, desconto, vendedor, observação).
-- Peças e preços não mudam aqui: pra isso, cancela a venda (o estoque volta) e lança de novo.
create or replace function public.editar_venda(
  p_venda uuid, p_data timestamptz, p_canal text, p_forma text, p_parcelas integer,
  p_cliente uuid, p_desconto numeric, p_obs text, p_mudar_vendedor boolean, p_vendedor uuid
) returns void language plpgsql security definer set search_path = public as $$
declare v record; vd record; v_desc numeric(12,2); v_total numeric(12,2); v_cad uuid; v_nome text; v_pct numeric := 0;
begin
  select * into v from vendas where id = p_venda for update;
  if not found or not eh_gerente(v.loja_id) then raise exception 'Só o dono ou o gerente pode editar a venda.'; end if;
  if v.status <> 'concluida' then raise exception 'Venda cancelada não pode ser editada.'; end if;
  if p_data is not null then
    if p_data > now() + interval '10 minutes' then raise exception 'A data da venda não pode ser no futuro.'; end if;
    if p_data < now() - interval '1 year' then raise exception 'A data da venda é muito antiga.'; end if;
  end if;
  if coalesce(trim(p_forma), '') = '' then raise exception 'Escolha a forma de pagamento.'; end if;
  if p_cliente is not null and not exists (select 1 from clientes where id = p_cliente and loja_id = v.loja_id) then
    raise exception 'Cliente não encontrado.';
  end if;
  v_desc := round(coalesce(p_desconto, 0), 2);
  if v_desc > v.subtotal or v_desc < -v.subtotal * 5 - 1000 then raise exception 'O desconto não pode ser maior que o valor da venda.'; end if;
  v_total := v.subtotal - v_desc;
  v_cad := v.vendedor_cad_id; v_nome := v.vendedor_nome;
  if p_mudar_vendedor then
    if p_vendedor is null then
      v_cad := null;
      v_nome := coalesce((select nome from membros where loja_id = v.loja_id and user_id = v.vendedor_id), v.vendedor_nome);
    else
      select * into vd from vendedores where id = p_vendedor and loja_id = v.loja_id;
      if not found then raise exception 'Vendedor não encontrado.'; end if;
      v_cad := vd.id; v_nome := vd.nome;
    end if;
  end if;
  if v_cad is not null then select comissao_pct into v_pct from vendedores where id = v_cad; end if;
  update vendas set
    data = coalesce(p_data, data),
    canal = coalesce(nullif(trim(p_canal), ''), canal),
    forma_pagamento = trim(p_forma),
    parcelas = case when trim(p_forma) = 'Crédito' then greatest(coalesce(p_parcelas, 1), 1) else 1 end,
    cliente_id = p_cliente,
    desconto = v_desc, total = v_total,
    observacao = nullif(trim(p_obs), ''),
    vendedor_cad_id = v_cad, vendedor_nome = v_nome,
    comissao = 0
  where id = p_venda;
  if v_cad is not null then update vendas set comissao = comissao_vendedor(p_venda, v_pct) where id = p_venda; end if;   -- só roupas
end $$;

-- ---------- Despesas fixas (repetem todo mês) ----------------------

create or replace function public.gerar_despesas_fixas(p_loja uuid, p_mes date)
returns integer language plpgsql security definer set search_path = public as $$
declare
  m   date := date_trunc('month', p_mes)::date;
  f   record;
  n   integer := 0;
  ult integer := extract(day from (date_trunc('month', p_mes) + interval '1 month - 1 day'))::int;
begin
  if not eh_dono(p_loja) then return 0; end if;
  if m > (date_trunc('month', now()) + interval '24 months')::date then return 0; end if;
  for f in select * from despesas_fixas
            where loja_id = p_loja and inicio <= m and (fim is null or fim >= m) loop
    insert into despesas_fixas_geradas (modelo_id, competencia) values (f.id, m) on conflict do nothing;
    if found then
      insert into despesas (loja_id, data, descricao, categoria, valor, tipo, modelo_id, competencia, setor)
        values (p_loja, m + (least(f.dia, ult) - 1), f.descricao, f.categoria, f.valor, 'fixa', f.id, m, f.setor);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

drop function if exists public.criar_despesa_fixa(uuid, text, text, numeric, date);
create or replace function public.criar_despesa_fixa(p_loja uuid, p_descricao text, p_categoria text, p_valor numeric, p_data date, p_setor text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; m date := date_trunc('month', p_data)::date;
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono lança despesas.'; end if;
  if coalesce(p_valor, 0) <= 0 then raise exception 'Digite o valor.'; end if;
  insert into despesas_fixas (loja_id, descricao, categoria, valor, dia, inicio, setor)
    values (p_loja, coalesce(nullif(trim(p_descricao), ''), p_categoria), coalesce(nullif(trim(p_categoria), ''), 'Outros'),
            round(p_valor, 2), extract(day from p_data)::int, m, nullif(p_setor, ''))
    returning id into v_id;
  while m <= greatest(date_trunc('month', p_data)::date, date_trunc('month', now())::date) loop
    perform gerar_despesas_fixas(p_loja, m);
    m := (m + interval '1 month')::date;
  end loop;
  return v_id;
end $$;

create or replace function public.tornar_despesa_fixa(p_despesa uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare d record; v_id uuid; m date;
begin
  select * into d from despesas where id = p_despesa;
  if not found or not eh_dono(d.loja_id) then raise exception 'Despesa não encontrada.'; end if;
  if d.modelo_id is not null then return d.modelo_id; end if;
  m := date_trunc('month', d.data)::date;
  insert into despesas_fixas (loja_id, descricao, categoria, valor, dia, inicio)
    values (d.loja_id, d.descricao, d.categoria, d.valor, extract(day from d.data)::int, m)
    returning id into v_id;
  insert into despesas_fixas_geradas (modelo_id, competencia) values (v_id, m);
  update despesas set modelo_id = v_id, competencia = m, tipo = 'fixa' where id = p_despesa;
  m := (m + interval '1 month')::date;
  while m <= date_trunc('month', now())::date loop
    perform gerar_despesas_fixas(d.loja_id, m);
    m := (m + interval '1 month')::date;
  end loop;
  return v_id;
end $$;

create or replace function public.atualizar_despesa_fixa(p_despesa uuid)
returns void language plpgsql security definer set search_path = public as $$
declare d record;
begin
  select * into d from despesas where id = p_despesa;
  if not found or not eh_dono(d.loja_id) or d.modelo_id is null then raise exception 'Despesa fixa não encontrada.'; end if;
  update despesas_fixas set descricao = d.descricao, categoria = d.categoria, valor = d.valor, setor = d.setor where id = d.modelo_id;
  update despesas set descricao = d.descricao, categoria = d.categoria, valor = d.valor, setor = d.setor
   where modelo_id = d.modelo_id and competencia > d.competencia;
end $$;

create or replace function public.parar_despesa_fixa(p_despesa uuid)
returns void language plpgsql security definer set search_path = public as $$
declare d record;
begin
  select * into d from despesas where id = p_despesa;
  if not found or not eh_dono(d.loja_id) or d.modelo_id is null then raise exception 'Despesa fixa não encontrada.'; end if;
  update despesas_fixas set fim = d.competencia where id = d.modelo_id;
  delete from despesas where modelo_id = d.modelo_id and competencia > d.competencia;
end $$;

-- ---------- Contador de pessoas (câmera na porta) ---------------------
-- A câmera detecta pessoa na porta e manda um e-mail. Um robô grátis do Google (Apps Script)
-- lê esses e-mails e chama registrar_entradas com o código secreto da loja.
-- O banco guarda só o horário de cada passagem: nenhuma imagem.
alter table public.lojas add column if not exists contador_modo text not null default 'ida_volta';
do $$ begin
  alter table public.lojas add constraint lojas_contador_modo_chk check (contador_modo in ('ida_volta', 'so_entrada'));
exception when duplicate_object then null; end $$;

create table if not exists public.contadores (
  loja_id      uuid primary key references public.lojas(id) on delete cascade,
  token        text not null unique,
  ultimo_sinal timestamptz,
  created_at   timestamptz not null default now()
);

create table if not exists public.entradas_loja (
  id       bigint generated always as identity primary key,
  loja_id  uuid not null references public.lojas(id) on delete cascade,
  momento  timestamptz not null,
  origem   text not null default 'camera',
  unique (loja_id, momento, origem)
);
create index if not exists entradas_loja_momento_idx on public.entradas_loja (loja_id, momento);

alter table public.contadores    enable row level security;
alter table public.entradas_loja enable row level security;
drop policy if exists contadores_ver on public.contadores;
drop policy if exists entradas_ver   on public.entradas_loja;
create policy contadores_ver on public.contadores    for select to authenticated using (public.eh_dono(loja_id));        -- o código secreto: só o dono
create policy entradas_ver   on public.entradas_loja for select to authenticated using (public.eh_gerente(loja_id));     -- dono e gerente

-- Gera (ou troca) o código secreto do robô. O código antigo para de funcionar.
create or replace function public.gerar_codigo_contador(p_loja uuid)
returns text language plpgsql security definer set search_path = public as $$
declare t text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono pode configurar o contador.'; end if;
  insert into contadores (loja_id, token) values (p_loja, t)
    on conflict (loja_id) do update set token = excluded.token;
  return t;
end $$;

-- Chamado pelo robô (sem login): só aceita quem tem o código secreto da loja.
create or replace function public.registrar_entradas(p_token text, p_momentos jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare c record; n integer;
begin
  if p_token is null or length(p_token) < 32 then raise exception 'Código do contador inválido.'; end if;
  select * into c from contadores where token = p_token;
  if not found then raise exception 'Código do contador inválido.'; end if;
  if p_momentos is null or jsonb_typeof(p_momentos) <> 'array' then raise exception 'Lista de horários inválida.'; end if;
  if jsonb_array_length(p_momentos) > 500 then raise exception 'Muitos registros de uma vez (máximo 500).'; end if;
  insert into entradas_loja (loja_id, momento, origem)
    select c.loja_id, (x #>> '{}')::timestamptz, 'camera'
      from jsonb_array_elements(p_momentos) x
     where (x #>> '{}')::timestamptz between now() - interval '14 days' and now() + interval '10 minutes'
    on conflict do nothing;
  get diagnostics n = row_count;
  update contadores set ultimo_sinal = now() where loja_id = c.loja_id;
  return n;
end $$;

-- ---------- Link da bio (contagem de visitas e cliques) ----------------
-- A página do link da bio da loja avisa o banco a cada visita e a cada clique num botão.
-- O banco guarda só contadores por dia: nenhum dado de visitante. O código da loja na página
-- NÃO é segredo (só serve para somar +1); quem lê os números é gerente e dono, com login.
create table if not exists public.bio_links (
  loja_id    uuid primary key references public.lojas(id) on delete cascade,
  codigo     text not null unique,
  created_at timestamptz not null default now()
);
create table if not exists public.bio_cliques (
  loja_id uuid not null references public.lojas(id) on delete cascade,
  dia     date not null,
  origem  text not null,
  botao   text not null,
  qtd     integer not null default 0,
  primary key (loja_id, dia, origem, botao)
);
alter table public.bio_links   enable row level security;
alter table public.bio_cliques enable row level security;
drop policy if exists bio_links_ver   on public.bio_links;
drop policy if exists bio_cliques_ver on public.bio_cliques;
create policy bio_links_ver   on public.bio_links   for select to authenticated using (public.eh_dono(loja_id));
create policy bio_cliques_ver on public.bio_cliques for select to authenticated using (public.eh_gerente(loja_id));

-- O código que vai na página da bio (cria se ainda não existir). Só o dono.
create or replace function public.codigo_bio(p_loja uuid)
returns text language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono vê o código do link da bio.'; end if;
  insert into bio_links (loja_id, codigo) values (p_loja, substr(replace(gen_random_uuid()::text, '-', ''), 1, 20))
    on conflict (loja_id) do nothing;
  select codigo into c from bio_links where loja_id = p_loja;
  return c;
end $$;

-- Chamado pela página da bio (sem login): soma +1. Nunca devolve erro nem diz se o código existe.
create or replace function public.registrar_bio(p_codigo text, p_origem text, p_botao text)
returns void language plpgsql security definer set search_path = public as $$
declare l uuid; o text; d date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if p_codigo is null or length(p_codigo) < 16 or length(p_codigo) > 64 then return; end if;
  if lower(coalesce(p_botao, '')) not in ('visitas', 'whats', 'vip', 'loja', 'barbeiro', 'site') then return; end if;
  select loja_id into l from bio_links where codigo = p_codigo;
  if l is null then return; end if;
  o := case when lower(coalesce(p_origem, '')) in ('instagram', 'tiktok') then lower(p_origem) else 'outro' end;
  insert into bio_cliques as b (loja_id, dia, origem, botao, qtd) values (l, d, o, lower(p_botao), 1)
    on conflict (loja_id, dia, origem, botao) do update set qtd = b.qtd + 1 where b.qtd < 100000;
end $$;

-- Toda loja nova já nasce com o código do link da bio.
create or replace function public.bio_codigo_loja_nova()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into bio_links (loja_id, codigo) values (new.id, substr(replace(gen_random_uuid()::text, '-', ''), 1, 20))
    on conflict (loja_id) do nothing;
  return new;
end $$;
drop trigger if exists bio_codigo_loja_nova on public.lojas;
create trigger bio_codigo_loja_nova after insert on public.lojas for each row execute function public.bio_codigo_loja_nova();

-- Lojas que já existem ganham o código agora.
insert into public.bio_links (loja_id, codigo)
  select id, substr(replace(gen_random_uuid()::text, '-', ''), 1, 20) from public.lojas
  on conflict (loja_id) do nothing;

-- ---------- Vendas por setor (v1.11) ----------
-- Cada setor é um negócio com dono (Roupas, Imax, Adesivos, Barbearia). Lucro só para o dono da loja.
create or replace function public.setor_do_produto(p_tipo text, p_setor text)
returns text language sql immutable set search_path = public as $$
  select coalesce(nullif(trim(p_setor), ''),
                  case p_tipo when 'roupa' then 'Roupas' when 'outro' then 'Roupas'
                              when 'adesivo' then 'Adesivos' else 'Imax' end)
$$;

drop function if exists public.vendas_por_setor(uuid, timestamptz, timestamptz);
create or replace function public.vendas_por_setor(p_loja uuid, p_inicio timestamptz, p_fim timestamptz)
returns table (setor text, vendido numeric, itens bigint, lucro numeric, comissao numeric)
language plpgsql security definer set search_path = public as $$
declare v_dono boolean := eh_dono(p_loja);
begin
  if not eh_gerente(p_loja) then raise exception 'Sem acesso.'; end if;
  return query
    select setor_do_produto(coalesce(pr.tipo, 'roupa'), pr.setor) as setor,
           -- desconto da venda dividido entre os itens, pelo valor de cada um
           round(sum(i.total * case when v.subtotal > 0 then (v.subtotal - v.desconto) / v.subtotal else 1 end), 2) as vendido,
           sum(i.quantidade)::bigint as itens,
           case when v_dono then round(sum(i.total * case when v.subtotal > 0 then (v.subtotal - v.desconto) / v.subtotal else 1 end
                                           - i.quantidade * i.custo_unit), 2) end as lucro,
           case when v_dono then round(sum(i.comissao_item), 2) end as comissao
      from venda_itens i
      join vendas v on v.id = i.venda_id
      left join produtos pr on pr.id = i.produto_id
     where i.loja_id = p_loja and v.loja_id = p_loja and v.status = 'concluida'
       and v.data >= p_inicio and v.data < p_fim
     group by 1
     order by 2 desc;
end $$;

-- ---------- Modo lançamento: congela o estoque de Imax e Adesivos (só o dono liga e desliga) ----------
create or replace function public.definir_congelar_estoque(p_loja uuid, p_ligado boolean)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono liga o modo lançamento.'; end if;
  update lojas set congelar_estoque = coalesce(p_ligado, false) where id = p_loja;
  return coalesce(p_ligado, false);
end $$;


-- ---------- Custos (só o dono) -----------------------------------------
-- O custo das peças é escondido de gerente e vendedor nas consultas diretas (veja Permissões).
-- O dono pega por aqui.
drop function if exists public.custos_produtos(uuid);
create or replace function public.custos_produtos(p_loja uuid)
returns table (produto_id uuid, custo numeric, comissao_un numeric) language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_dono(p_loja) then raise exception 'Só o dono vê o custo das peças.'; end if;
  return query select p.id, p.custo, p.comissao_un from produtos p where p.loja_id = p_loja;
end $$;

-- ---------- Permissões -----------------------------------------------

revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to service_role;  -- servidor (notificações)

revoke execute on all functions in schema public from public;
revoke execute on all functions in schema public from anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.registrar_entradas(text, jsonb) to anon;   -- o robô do contador entra sem login
grant execute on function public.registrar_bio(text, text, text) to anon;      -- a página do link da bio soma sem login

-- Custo e lucro: nenhuma consulta direta lê essas colunas (nem o dono; ele usa custos_produtos e o painel).
-- Isso fecha a brecha de gerente ou vendedor verem o custo pela API, mesmo sem o botão na tela.
revoke select on public.produtos    from authenticated;
revoke select on public.vendas      from authenticated;
revoke select on public.venda_itens from authenticated;
grant select (id, loja_id, nome, categoria, marca, preco, ativo, tipo, setor, promo_qtd, promo_preco, created_at, updated_at) on public.produtos to authenticated;
grant select (id, loja_id, numero, data, canal, cliente_id, vendedor_id, vendedor_cad_id, vendedor_nome, comissao,
              subtotal, desconto, total, pecas, forma_pagamento, parcelas, status, observacao, cancelada_em, created_at)
  on public.vendas to authenticated;
grant select (id, loja_id, venda_id, produto_id, variacao_id, descricao, quantidade, preco_unit, total) on public.venda_itens to authenticated;
