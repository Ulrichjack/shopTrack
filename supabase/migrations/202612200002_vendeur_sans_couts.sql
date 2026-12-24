-- Le vendeur travaille sans jamais recevoir les coûts ni les bénéfices.
--
-- RLS filtre des lignes, pas des colonnes : lire `products` ou `sales`, c'était
-- lire `buy_price` et `total_profit` par l'API, même si l'écran les cachait.
--
-- Cette migration n'ENLÈVE aucun droit de lecture : elle pose les vues et
-- fonctions dont la nouvelle app a besoin. Elle est compatible avec les
-- téléphones déjà installés. Le verrou est dans `supabase/verrous/`, à
-- appliquer seulement quand tous les téléphones vendeurs sont à jour.

-- 1. LECTURE — mêmes colonnes que les tables, coûts remplacés par zéro.
--    Les vues contournent RLS (propriétaire postgres) : le filtre
--    d'appartenance est donc DANS la vue.
create or replace view public.vendeur_products with (security_barrier = true) as
select id, shop_id, name, 0::numeric as buy_price, sell_price, quantity,
  min_quantity, barcode, photo_url, created_at, updated_at, unit, archived_at,
  is_ingredient
from public.products where public.is_shop_member(shop_id);

create or replace view public.vendeur_sales with (security_barrier = true) as
select id, shop_id, user_id, total_amount, 0::numeric as total_profit, created_at
from public.sales where public.is_shop_member(shop_id);

create or replace view public.vendeur_sale_items with (security_barrier = true) as
select i.id, i.sale_id, i.product_id, i.product_name, i.quantity, i.sell_price,
  0::numeric as buy_price, 0::numeric as profit, i.cycle_id, i.unit_id,
  i.quantity_in_base, i.unit_sell_price, s.shop_id
from public.sale_items i join public.sales s on s.id = i.sale_id
where public.is_shop_member(s.shop_id);

create or replace view public.vendeur_daily_closings with (security_barrier = true) as
select id, shop_id, user_id, closing_date, morning_balance, total_sales,
  total_withdrawals, calculated_cash, 0::numeric as gross_profit,
  0::numeric as net_profit, physical_cash, cash_gap, is_closed, closed_at,
  note, created_at
from public.daily_closings where public.is_shop_member(shop_id);

-- SELECT et rien d'autre : une vue simple est modifiable, et écrirait dans la
-- table en contournant RLS. Supabase accorde tout par défaut aux nouvelles vues.
revoke all on public.vendeur_products, public.vendeur_sales,
  public.vendeur_sale_items, public.vendeur_daily_closings
  from public, anon, authenticated;
grant select on public.vendeur_products, public.vendeur_sales,
  public.vendeur_sale_items, public.vendeur_daily_closings to authenticated;

-- 2. VENTE d'un vendeur Android. Son téléphone ignore les coûts : le bénéfice
--    est calculé ici, au prix d'achat du moment où la vente arrive.
--    Rejouable : une vente déjà enregistrée n'est jamais réécrite.
create or replace function public.vendeur_enregistrer_vente(
  p_sale jsonb,
  p_items jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid := (p_sale->>'id')::uuid;
  v_shop uuid := (p_sale->>'shop_id')::uuid;
  v_total numeric := (p_sale->>'total_amount')::numeric;
  v_cout numeric;
begin
  if (select auth.uid()) is null or v_shop is null
      or not public.is_shop_member(v_shop) then
    raise exception 'Accès refusé à cette boutique.' using errcode = '42501';
  end if;
  if v_total is null or v_total < 0 or jsonb_typeof(p_items) <> 'array'
      or jsonb_array_length(p_items) = 0 or exists (
        select 1 from jsonb_array_elements(p_items) e(i)
        where coalesce((i->>'quantity')::integer, 0) <= 0
          or coalesce((i->>'sell_price')::numeric, -1) < 0) then
    raise exception 'Vente invalide.' using errcode = '22023';
  end if;
  if exists (select 1 from public.sales where id = v_id and shop_id <> v_shop) then
    raise exception 'Identifiant de vente déjà utilisé.' using errcode = '23505';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) e(i)
    where not exists (select 1 from public.products p
      where p.id = (i->>'product_id')::uuid and p.shop_id = v_shop)
  ) then
    raise exception 'Produit introuvable dans cette boutique.'
      using errcode = '23503';
  end if;

  select coalesce(sum(p.buy_price * (i->>'quantity')::integer), 0) into v_cout
  from jsonb_array_elements(p_items) e(i)
  join public.products p on p.id = (i->>'product_id')::uuid;

  insert into public.sales (
    id, shop_id, user_id, total_amount, total_profit, created_at
  ) values (
    v_id, v_shop, (select auth.uid()), v_total, v_total - v_cout,
    coalesce((p_sale->>'created_at')::timestamptz, now())
  ) on conflict (id) do nothing;

  insert into public.sale_items (
    id, sale_id, product_id, product_name, quantity, sell_price, buy_price,
    profit, cycle_id, unit_id, quantity_in_base, unit_sell_price
  )
  select (i->>'id')::uuid, v_id, p.id, i->>'product_name',
    (i->>'quantity')::integer, (i->>'sell_price')::numeric, p.buy_price,
    ((i->>'sell_price')::numeric - p.buy_price) * (i->>'quantity')::integer,
    (i->>'cycle_id')::uuid, (i->>'unit_id')::uuid,
    (i->>'quantity_in_base')::integer, (i->>'unit_sell_price')::numeric
  from jsonb_array_elements(p_items) e(i)
  join public.products p on p.id = (i->>'product_id')::uuid
  on conflict (id) do nothing;
  return v_id;
end;
$$;

-- 3. CLÔTURE d'un vendeur Android, y compris en retard.
create or replace function public.vendeur_cloturer(p_cloture jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid := (p_cloture->>'shop_id')::uuid;
  v_jour date := (p_cloture->>'closing_date')::date;
  v_marge numeric;
  v_depenses numeric;
begin
  if (select auth.uid()) is null or v_shop is null
      or not public.is_shop_member(v_shop) then
    raise exception 'Accès refusé à cette boutique.' using errcode = '42501';
  end if;
  if coalesce((p_cloture->>'is_closed')::boolean, false) is not true then
    raise exception 'Seul le propriétaire peut rouvrir une journée.'
      using errcode = '42501';
  end if;
  -- Le téléphone connaît les dépenses, pas la marge : on garde les premières
  -- (l'écart entre ses deux bénéfices) et on calcule la seconde.
  v_depenses := coalesce((p_cloture->>'gross_profit')::numeric, 0)
    - coalesce((p_cloture->>'net_profit')::numeric, 0);
  select coalesce(sum(total_profit), 0) into v_marge from public.sales
  where shop_id = v_shop
    and created_at >= v_jour::timestamp at time zone 'Africa/Douala'
    and created_at < (v_jour + 1)::timestamp at time zone 'Africa/Douala';

  insert into public.daily_closings as c (
    id, shop_id, user_id, closing_date, morning_balance, total_sales,
    total_withdrawals, calculated_cash, gross_profit, net_profit,
    physical_cash, cash_gap, is_closed, closed_at, note
  ) values (
    (p_cloture->>'id')::uuid, v_shop, (select auth.uid()), v_jour,
    (p_cloture->>'morning_balance')::numeric,
    (p_cloture->>'total_sales')::numeric,
    (p_cloture->>'total_withdrawals')::numeric,
    (p_cloture->>'calculated_cash')::numeric, v_marge, v_marge - v_depenses,
    (p_cloture->>'physical_cash')::numeric, (p_cloture->>'cash_gap')::numeric,
    true, (p_cloture->>'closed_at')::timestamptz, p_cloture->>'note'
  )
  on conflict (shop_id, closing_date) do update set
    user_id = excluded.user_id, morning_balance = excluded.morning_balance,
    total_sales = excluded.total_sales,
    total_withdrawals = excluded.total_withdrawals,
    calculated_cash = excluded.calculated_cash,
    gross_profit = excluded.gross_profit, net_profit = excluded.net_profit,
    physical_cash = excluded.physical_cash, cash_gap = excluded.cash_gap,
    is_closed = true, closed_at = coalesce(excluded.closed_at, c.closed_at),
    note = excluded.note;
end;
$$;

revoke all on function public.vendeur_enregistrer_vente(jsonb, jsonb) from public, anon;
revoke all on function public.vendeur_cloturer(jsonb) from public, anon;
grant execute on function public.vendeur_enregistrer_vente(jsonb, jsonb) to authenticated;
grant execute on function public.vendeur_cloturer(jsonb) to authenticated;

-- 4. Un vendeur ne rouvre pas une journée et n'efface pas un écart constaté.
--    Recompter reste permis (deux téléphones peuvent clôturer hors ligne),
--    mais l'ancien comptage s'inscrit dans la note.
create or replace function public.proteger_cloture()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  ancienne text := coalesce(old.note, '');
  nouvelle text := coalesce(new.note, '');
begin
  -- Sans utilisateur : administration directe de la base.
  if (select auth.uid()) is null or public.is_shop_owner(old.shop_id) then
    return new;
  end if;
  if old.is_closed and new.is_closed is not true then
    raise exception 'Seul le propriétaire peut rouvrir une journée.'
      using errcode = '42501';
  end if;
  if position(nouvelle in ancienne) > 0 or nouvelle = '' then
    nouvelle := ancienne;
  elsif position(ancienne in nouvelle) = 0 then
    nouvelle := ancienne || E'\n' || nouvelle;
  end if;
  if old.is_closed and old.physical_cash is not null
      and new.physical_cash is distinct from old.physical_cash then
    nouvelle := concat_ws(E'\n', nullif(nouvelle, ''), format(
      'Recomptée le %s (comptage précédent : %s F — écart : %s F)',
      to_char(now() at time zone 'Africa/Douala', 'DD/MM à HH24:MI'),
      old.physical_cash, coalesce(old.cash_gap, 0)));
  end if;
  new.note := nullif(nouvelle, '');
  return new;
end;
$$;

drop trigger if exists proteger_cloture_before_update on public.daily_closings;
create trigger proteger_cloture_before_update
before update on public.daily_closings
for each row execute function public.proteger_cloture();
