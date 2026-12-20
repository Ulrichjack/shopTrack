-- VERROU : retire aux vendeurs la lecture directe des tables à coûts.
--
-- ⚠️ PAS dans `supabase/migrations/`, exprès : un téléphone vendeur resté sur
-- l'ancienne app ne pourrait plus envoyer ses ventes. Conditions dans
-- `supabase/verrous/README.md`.
begin;

drop policy if exists shoptrack_products_member_read on public.products;

drop policy if exists shoptrack_sales_members on public.sales;
drop policy if exists shoptrack_sales_owner_all on public.sales;
create policy shoptrack_sales_owner_all on public.sales
for all to authenticated
using (public.is_shop_owner(shop_id)) with check (public.is_shop_owner(shop_id));

drop policy if exists shoptrack_sale_items_members on public.sale_items;
drop policy if exists shoptrack_sale_items_owner_all on public.sale_items;
create policy shoptrack_sale_items_owner_all on public.sale_items
for all to authenticated
using (exists (select 1 from public.sales s
  where s.id = sale_id and public.is_shop_owner(s.shop_id)))
with check (exists (select 1 from public.sales s
  where s.id = sale_id and public.is_shop_owner(s.shop_id)));

drop policy if exists shoptrack_closings_member_read on public.daily_closings;
drop policy if exists shoptrack_closings_seller_insert on public.daily_closings;
drop policy if exists shoptrack_closings_seller_update on public.daily_closings;

-- Cette règle passait par `products`, que le vendeur ne lit plus.
drop policy if exists shoptrack_product_units_member_read on public.product_units;
create policy shoptrack_product_units_member_read on public.product_units
for select to authenticated
using (exists (select 1 from public.vendeur_products p where p.id = product_id));

commit;
