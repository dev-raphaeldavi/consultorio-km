-- Edição e exclusão segura de despesas pela administradora.
begin;

create or replace function public.manage_expense(
 p_id uuid,
 p_action text,
 p_description text default null,
 p_amount bigint default null,
 p_paid_on date default null
) returns void
language plpgsql security definer set search_path=public as $$
declare e public.expenses;
begin
 if not public.is_admin() then raise exception 'Somente a administradora pode alterar despesas'; end if;
 select * into e from public.expenses where id=p_id for update;
 if not found then raise exception 'Despesa não encontrada'; end if;

 if p_action='update' then
  if p_description is null or length(trim(p_description)) not between 2 and 180 then raise exception 'Descrição inválida'; end if;
  if p_amount is null or p_amount<=0 or p_amount>=100000000 then raise exception 'Valor inválido'; end if;
  if p_paid_on is null or p_paid_on>current_date then raise exception 'Data inválida'; end if;
  update public.expenses
     set description=trim(p_description),amount_cents=p_amount,paid_on=p_paid_on
   where id=p_id;
 elsif p_action='delete' then
  insert into public.audit_logs(actor_id,action,entity,record_id)
  values(auth.uid(),'DELETE','expenses',p_id::text);
  delete from public.expenses where id=p_id;
 else
  raise exception 'Ação inválida';
 end if;
end $$;

revoke all on function public.manage_expense(uuid,text,text,bigint,date) from public,anon;
grant execute on function public.manage_expense(uuid,text,text,bigint,date) to authenticated;

commit;
