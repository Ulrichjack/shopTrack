-- Deux défauts du mode simple web, trouvés le 20/12/2026.
--
-- 1. Une boutique SANS ligne `shop_settings` est en mode simple : c'est la
--    règle de l'Android et de la lecture web. Les trois fonctions exigeaient
--    pourtant cette ligne, et refusaient donc vente, clôture et modification
--    de prix à toute boutique qui n'avait jamais ouvert ses réglages.
-- 2. Une vente web restait possible après la clôture du jour : elle manquait
--    alors au total de la journée clôturée. Il faut d'abord rouvrir la journée.
--
-- Le reste des fonctions est inchangé. À appliquer et tester sur staging.

create or replace function public.web_update_simple_product(
  p_shop_id uuid,
  p_product_id uuid,
  p_expected_updated_at timestamptz,
  p_name text,
  p_unit text,
  p_barcode text,
  p_min_quantity integer,
  p_buy_price numeric,
  p_sell_price numeric
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  ancien public.products%rowtype;
  instant timestamptz := clock_timestamp();
  prix_changes boolean;
begin
  if (select auth.uid()) is null or not public.is_shop_owner(p_shop_id) then
    raise exception 'Seul le propriétaire peut modifier les prix.'
      using errcode = '42501';
  end if;

  if exists (
    select 1 from public.shop_settings
    where shop_id = p_shop_id
      and (sale_capture_mode <> 'realtime' or unit_mode <> 'simple')
  ) then
    raise exception 'Cette opération est réservée au mode simple.'
      using errcode = '22023';
  end if;

  if nullif(btrim(p_name), '') is null or length(btrim(p_name)) > 120
    or p_unit is not null and length(btrim(p_unit)) > 30
    or p_barcode is not null and length(btrim(p_barcode)) > 100
    or p_min_quantity is null or p_min_quantity < 0
    or p_buy_price is null or p_buy_price < 0
    or p_sell_price is null or p_sell_price < 0
    or p_buy_price <> trunc(p_buy_price)
    or p_sell_price <> trunc(p_sell_price)
  then
    raise exception 'Valeurs du produit invalides.' using errcode = '22023';
  end if;

  select * into ancien
  from public.products
  where id = p_product_id and shop_id = p_shop_id and archived_at is null
  for update;
  if not found then
    raise exception 'Produit introuvable.' using errcode = 'P0002';
  end if;
  if ancien.updated_at is distinct from p_expected_updated_at then
    raise exception 'La fiche a changé depuis son ouverture. Actualiser.'
      using errcode = '40001';
  end if;

  prix_changes := ancien.buy_price is distinct from p_buy_price
    or ancien.sell_price is distinct from p_sell_price;

  if prix_changes and not exists (
    select 1 from public.product_prices where product_id = p_product_id
  ) then
    insert into public.product_prices (
      id, shop_id, product_id, buy_price, sell_price, effective_at
    ) values (
      gen_random_uuid(), p_shop_id, p_product_id,
      ancien.buy_price, ancien.sell_price,
      least(coalesce(ancien.created_at, instant), instant)
    );
  end if;

  update public.products set
    name = btrim(p_name),
    unit = nullif(btrim(p_unit), ''),
    barcode = coalesce(nullif(btrim(p_barcode), ''), 'QR-' || p_product_id::text),
    min_quantity = p_min_quantity,
    buy_price = p_buy_price,
    sell_price = p_sell_price,
    updated_at = instant
  where id = p_product_id and shop_id = p_shop_id;

  if prix_changes then
    insert into public.product_prices (
      id, shop_id, product_id, buy_price, sell_price, effective_at
    ) values (
      gen_random_uuid(), p_shop_id, p_product_id,
      p_buy_price, p_sell_price, instant
    );
  end if;

  return p_product_id;
end;
$$;

revoke all on function public.web_update_simple_product(
  uuid, uuid, timestamptz, text, text, text, integer, numeric, numeric
) from public;
revoke all on function public.web_update_simple_product(
  uuid, uuid, timestamptz, text, text, text, integer, numeric, numeric
) from anon;
grant execute on function public.web_update_simple_product(
  uuid, uuid, timestamptz, text, text, text, integer, numeric, numeric
) to authenticated;

create or replace function public.web_create_simple_sale(
  p_shop_id uuid,
  p_sale_id uuid,
  p_items jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  ligne jsonb;
  produit public.products%rowtype;
  quantite integer;
  prix numeric;
  total numeric := 0;
  profit numeric := 0;
  deja public.sales%rowtype;
begin
  if (select auth.uid()) is null or not public.is_shop_member(p_shop_id) then
    raise exception 'Accès refusé à cette boutique.' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.shop_settings
    where shop_id = p_shop_id
      and (sale_capture_mode <> 'realtime' or unit_mode <> 'simple')
  ) then
    raise exception 'Vente réservée au mode simple.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_items) <> 'array'
    or jsonb_array_length(p_items) < 1
    or jsonb_array_length(p_items) > 100 then
    raise exception 'Panier invalide.' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) as entry(value)
    group by entry.value->>'product_id'
    having count(*) > 1
  ) then
    raise exception 'Produit présent deux fois dans le panier.'
      using errcode = '22023';
  end if;

  select * into deja from public.sales where id = p_sale_id;
  if found then
    if deja.shop_id <> p_shop_id or deja.user_id <> (select auth.uid()) then
      raise exception 'Identifiant de vente déjà utilisé.' using errcode = '23505';
    end if;
    return p_sale_id;
  end if;

  -- Après le contrôle d'identifiant : rejouer une vente déjà enregistrée doit
  -- réussir même si la journée a été clôturée entre-temps.
  if exists (
    select 1 from public.daily_closings
    where shop_id = p_shop_id and is_closed
      and closing_date = (clock_timestamp() at time zone 'Africa/Douala')::date
  ) then
    raise exception 'Journée clôturée.' using errcode = '55000';
  end if;

  -- Même ordre de verrouillage pour deux ventes concurrentes : une vente ne
  -- peut jamais faire passer le stock sous zéro ni se croiser en impasse.
  for ligne in
    select entry.value from jsonb_array_elements(p_items) as entry(value)
    order by entry.value->>'product_id'
  loop
    quantite := (ligne->>'quantity')::integer;
    prix := (ligne->>'sell_price')::numeric;
    if quantite is null or quantite <= 0 or prix is null or prix < 0
      or prix <> trunc(prix) then
      raise exception 'Quantité ou prix invalide.' using errcode = '22023';
    end if;
    select * into produit from public.products
    where id = (ligne->>'product_id')::uuid
      and shop_id = p_shop_id and archived_at is null
    for update;
    if not found or produit.quantity < quantite then
      raise exception 'Stock insuffisant ou produit introuvable.'
        using errcode = '23514';
    end if;
    total := total + prix * quantite;
    profit := profit + (prix - produit.buy_price) * quantite;
  end loop;

  insert into public.sales (
    id, shop_id, user_id, total_amount, total_profit, created_at
  ) values (
    p_sale_id, p_shop_id, (select auth.uid()), total, profit, now()
  );

  for ligne in
    select entry.value from jsonb_array_elements(p_items) as entry(value)
    order by entry.value->>'product_id'
  loop
    quantite := (ligne->>'quantity')::integer;
    prix := (ligne->>'sell_price')::numeric;
    select * into produit from public.products
    where id = (ligne->>'product_id')::uuid and shop_id = p_shop_id
    for update;
    insert into public.sale_items (
      id, sale_id, product_id, product_name, quantity,
      sell_price, buy_price, profit
    ) values (
      gen_random_uuid(), p_sale_id, produit.id, produit.name, quantite,
      prix, produit.buy_price, (prix - produit.buy_price) * quantite
    );
    perform public.apply_stock_movement(
      gen_random_uuid(), p_shop_id, produit.id, -quantite, 'sale', now()
    );
  end loop;
  return p_sale_id;
end;
$$;

revoke all on function public.web_create_simple_sale(uuid, uuid, jsonb)
  from public;
revoke all on function public.web_create_simple_sale(uuid, uuid, jsonb)
  from anon;
grant execute on function public.web_create_simple_sale(uuid, uuid, jsonb)
  to authenticated;

create or replace function public.web_close_simple_day(
  p_shop_id uuid,
  p_closing_id uuid,
  p_physical_cash numeric,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  instant timestamptz := clock_timestamp();
  jour date := (clock_timestamp() at time zone 'Africa/Douala')::date;
  debut_jour timestamptz;
  derniere public.daily_closings%rowtype;
  courante public.daily_closings%rowtype;
  origine timestamptz := '-infinity'::timestamptz;
  base numeric := 0;
  checkpoint public.cash_movements%rowtype;
  montant_ventes numeric := 0;
  marge numeric := 0;
  entrees numeric := 0;
  sorties numeric := 0;
  ajustements_sortants numeric := 0;
  depenses numeric := 0;
  caisse_calculee numeric;
begin
  if (select auth.uid()) is null or not public.is_shop_member(p_shop_id) then
    raise exception 'Accès refusé à cette boutique.' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.shop_settings
    where shop_id = p_shop_id
      and (sale_capture_mode <> 'realtime' or unit_mode <> 'simple')
  ) then
    raise exception 'Clôture réservée au mode simple.' using errcode = '22023';
  end if;
  if p_physical_cash is null or p_physical_cash < 0
      or p_physical_cash <> trunc(p_physical_cash)
      or length(coalesce(p_note, '')) > 500 then
    raise exception 'Montant ou note invalide.' using errcode = '22023';
  end if;

  -- Une journée rouverte sur Android conserve son identifiant et sa note.
  select * into courante from public.daily_closings
  where shop_id = p_shop_id and closing_date = jour for update;
  if found then
    if courante.id <> p_closing_id then
      raise exception 'Utiliser l''identifiant de la journée existante.'
        using errcode = '23505';
    end if;
    if courante.is_closed then return p_closing_id; end if;
  elsif exists (select 1 from public.daily_closings
      where id = p_closing_id) then
    raise exception 'Identifiant de clôture déjà utilisé.' using errcode = '23505';
  end if;
  debut_jour := jour::timestamp at time zone 'Africa/Douala';
  select * into derniere from public.daily_closings
  where shop_id = p_shop_id and is_closed and closing_date < jour
  order by closing_date desc limit 1;
  if found then
    base := coalesce(derniere.physical_cash, derniere.calculated_cash, 0);
    origine := coalesce(
      derniere.closed_at,
      (derniere.closing_date + 1)::timestamp at time zone 'Africa/Douala'
    );
  end if;

  -- Rejouer les événements jusqu'à minuit pour obtenir le fonds d'ouverture.
  select * into checkpoint from public.cash_movements
  where shop_id = p_shop_id and type = 'morning_balance'
    and created_at >= origine and created_at < debut_jour
  order by created_at desc, id desc limit 1;
  if found then
    base := checkpoint.amount;
    origine := checkpoint.created_at;
  elsif derniere.id is null and not exists (
    select 1 from public.cash_movements
    where shop_id = p_shop_id and type = 'morning_balance'
  ) then
    raise exception 'Définir le solde initial avant de clôturer.'
      using errcode = '22023';
  end if;
  select base + coalesce(sum(total_amount), 0) into base
  from public.sales where shop_id = p_shop_id
    and created_at >= origine and created_at < debut_jour;
  select base +
      coalesce(sum(case when type in ('incoming', 'adjustment_in') then amount
                        when type in ('withdrawal', 'adjustment_out') then -amount
                        else 0 end), 0)
    into base
  from public.cash_movements where shop_id = p_shop_id
    and created_at >= origine and created_at < debut_jour;

  -- Un solde saisi ce matin devient le nouveau point de départ de la journée.
  select * into checkpoint from public.cash_movements
  where shop_id = p_shop_id and type = 'morning_balance'
    and created_at >= debut_jour and created_at <= instant
  order by created_at desc, id desc limit 1;
  if found then
    base := checkpoint.amount;
    origine := checkpoint.created_at;
  else
    origine := debut_jour;
  end if;

  select coalesce(sum(total_amount), 0), coalesce(sum(total_profit), 0)
    into montant_ventes, marge
  from public.sales where shop_id = p_shop_id
    and created_at >= origine and created_at <= instant;
  select
    coalesce(sum(case when type in ('incoming', 'adjustment_in') then amount else 0 end), 0),
    coalesce(sum(case when type = 'withdrawal' then amount else 0 end), 0),
    coalesce(sum(case when type = 'adjustment_out' then amount else 0 end), 0),
    coalesce(sum(case when type = 'withdrawal' and
      coalesce(category, '') not in
      ('Versement banque', 'Retrait patron', 'Remise à la patronne',
       'Remboursement commande', 'Entrée depuis un compte')
      then amount else 0 end), 0)
    into entrees, sorties, ajustements_sortants, depenses
  from public.cash_movements where shop_id = p_shop_id
    and created_at >= origine and created_at <= instant;
  caisse_calculee := base + montant_ventes + entrees - sorties - ajustements_sortants;

  if courante.id is null then
    insert into public.daily_closings (
    id, shop_id, user_id, closing_date, morning_balance, total_sales,
    total_withdrawals, calculated_cash, gross_profit, net_profit,
    physical_cash, cash_gap, is_closed, closed_at, note
  ) values (
    p_closing_id, p_shop_id, (select auth.uid()), jour, base, montant_ventes,
    sorties, caisse_calculee, marge, marge - depenses,
    p_physical_cash, p_physical_cash - caisse_calculee, true, instant,
    nullif(btrim(p_note), '')
    );
  else
    update public.daily_closings set
      user_id = (select auth.uid()),
      morning_balance = base,
      total_sales = montant_ventes,
      total_withdrawals = sorties,
      calculated_cash = caisse_calculee,
      gross_profit = marge,
      net_profit = marge - depenses,
      physical_cash = p_physical_cash,
      cash_gap = p_physical_cash - caisse_calculee,
      is_closed = true,
      closed_at = instant,
      note = nullif(concat_ws(E'\n', nullif(btrim(courante.note), ''),
          nullif(btrim(p_note), '')), '')
    where id = p_closing_id and shop_id = p_shop_id;
  end if;
  return p_closing_id;
end;
$$;

revoke all on function public.web_close_simple_day(uuid, uuid, numeric, text)
  from public;
revoke all on function public.web_close_simple_day(uuid, uuid, numeric, text)
  from anon;
grant execute on function public.web_close_simple_day(uuid, uuid, numeric, text)
  to authenticated;
