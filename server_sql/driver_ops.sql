-- driver_ops.sql — delivery driver support for Abu Sitta (2026-12-11).
-- Applies cleanly on the live production schema.
--
-- 1) orders gains the assigned driver's live position (customer-visible via
--    my_orders while the order is out for delivery).
-- 2) driver_orders(): the signed-in delivery staff member's job list
--    (ready + out_for_delivery orders) with customer contact details.
-- 3) driver_update_location(): the driver publishes their GPS position for
--    an active delivery; rejected for anyone without the delivery role and
--    for orders that are not out_for_delivery.
-- 4) my_orders(): unchanged shape, plus deliverySlot / address / city and
--    the driver's live position (driverLat / driverLng / driverLocAt).

begin;

alter table public.orders
  add column if not exists driver_lat double precision,
  add column if not exists driver_lng double precision,
  add column if not exists driver_loc_at timestamptz;

create or replace function public.driver_orders()
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', o.id,
    'status', o.status,
    'subtotal', o.subtotal,
    'discount', o.discount,
    'delivery_fee', o.delivery_fee,
    'total', o.total,
    'payment_method', o.payment_method,
    'delivery_slot', o.delivery_slot,
    'customer_note', o.customer_note,
    'customer_name', coalesce(nullif(trim(o.address_snapshot->>'name'), ''), ''),
    'customer_phone', coalesce(nullif(trim(o.address_snapshot->>'phone'), ''), ''),
    'address_line', coalesce(nullif(trim(o.address_snapshot->>'line'), ''), ''),
    'address_city', coalesce(nullif(trim(o.address_snapshot->>'city'), ''), ''),
    'created_at', o.created_at,
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', coalesce(nullif(trim(oi.product_name_snapshot), ''), 'item'),
        'qty', coalesce(oi.actual_quantity, oi.requested_quantity),
        'unit', oi.unit,
        'price', oi.unit_price_snapshot))
      from order_items oi
      where oi.order_id = o.id
    ), '[]'::jsonb)
  )
  from orders o
  where o.status in ('ready', 'out_for_delivery')
    and exists (
      select 1 from staff_members sm
      where sm.user_id = auth.uid()
        and sm.is_active
        and sm.role = 'delivery'
    )
  order by (o.status = 'out_for_delivery') desc, o.created_at asc;
$$;

revoke execute on function public.driver_orders() from anon;
grant execute on function public.driver_orders() to authenticated;

create or replace function public.driver_update_location(
  p_order_id uuid,
  p_lat double precision,
  p_lng double precision
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'authentication_required';
  end if;
  if not exists (
    select 1 from staff_members sm
    where sm.user_id = auth.uid()
      and sm.is_active
      and sm.role = 'delivery'
  ) then
    raise exception 'delivery_role_required';
  end if;
  update orders
    set driver_lat = p_lat,
        driver_lng = p_lng,
        driver_loc_at = now()
  where id = p_order_id
    and status = 'out_for_delivery';
  if not found then
    raise exception 'order_not_active_for_delivery';
  end if;
end;
$$;

revoke execute on function public.driver_update_location(uuid, double precision, double precision) from anon;
grant execute on function public.driver_update_location(uuid, double precision, double precision) to authenticated;

create or replace function public.my_orders()
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', o.id,
    'status', o.status,
    'total', o.total,
    'subtotal', o.subtotal,
    'discount', o.discount,
    'deliveryFee', o.delivery_fee,
    'note', o.customer_note,
    'createdAt', o.created_at,
    'deliverySlot', o.delivery_slot,
    'address', coalesce(nullif(trim(o.address_snapshot->>'line'), ''), ''),
    'city', coalesce(nullif(trim(o.address_snapshot->>'city'), ''), ''),
    'driverLat', o.driver_lat,
    'driverLng', o.driver_lng,
    'driverLocAt', o.driver_loc_at,
    'items', coalesce((
      select jsonb_agg(
        to_jsonb(i) || jsonb_build_object(
          'name', coalesce(nullif(trim(p.name), ''), p.sku, 'item')
        )
      )
      from order_items i
      left join products p on p.id = i.product_id
      where i.order_id = o.id
    ), '[]'::jsonb)
  )
  from orders o
  where o.customer_id = auth.uid()
  order by o.created_at desc
  limit 50;
$$;

commit;
