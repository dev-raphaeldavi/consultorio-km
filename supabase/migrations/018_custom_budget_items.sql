begin;

alter table public.budget_items alter column service_id drop not null;

create or replace function public.save_budget(
  p_patient uuid,
  p_items jsonb,
  p_count int,
  p_due date,
  p_professional_percent numeric,
  p_clinic_percent numeric,
  p_professional uuid default null
) returns uuid
language plpgsql security definer set search_path=public as $$
declare
  b uuid; it jsonb; s services; total bigint:=0; tooth_n int; surface_n text;
  target_professional uuid; service_id_n uuid; custom_name_n text; custom_amount_n bigint;
begin
  if not can_read_patient(p_patient) then raise exception 'Paciente não autorizado'; end if;
  target_professional:=coalesce(p_professional,auth.uid());
  if target_professional<>auth.uid() and not is_admin() then raise exception 'Acesso negado'; end if;
  if not exists(select 1 from profiles where id=target_professional and active and role<>'secretary') then raise exception 'Profissional inválido'; end if;
  if p_professional_percent is null or p_clinic_percent is null or p_professional_percent<0 or p_clinic_percent<0 or p_professional_percent+p_clinic_percent<>100 then raise exception 'As porcentagens devem somar 100%%'; end if;
  if p_count is null or p_count not between 1 and 24 or p_due is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items) not between 1 and 100 then raise exception 'Orçamento inválido'; end if;

  for it in select * from jsonb_array_elements(p_items) loop
    service_id_n:=nullif(it->>'service_id','')::uuid;
    if service_id_n is not null then
      select * into s from services where id=service_id_n and active;
      if not found then raise exception 'Serviço indisponível'; end if;
      tooth_n:=nullif(it->>'tooth','')::int;
      surface_n:=nullif(it->>'tooth_surface','');
      if not exists(select 1 from clinical_entries e where e.id=nullif(it->>'clinical_entry_id','')::uuid and e.patient_id=p_patient and e.section='odontogram' and e.deleted_at is null and (e.body->>'tooth')::int=tooth_n and e.body->>'surface'=surface_n) then raise exception 'Achado inválido'; end if;
      total:=total+s.amount_cents;
    else
      custom_name_n:=btrim(coalesce(it->>'custom_name',''));
      custom_amount_n:=nullif(it->>'custom_amount_cents','')::bigint;
      if length(custom_name_n) not between 2 and 150 or custom_amount_n is null or custom_amount_n<=0 or custom_amount_n>=100000000 then raise exception 'Confira a descrição e o valor do item avulso'; end if;
      if nullif(it->>'tooth','') is not null or nullif(it->>'clinical_entry_id','') is not null then raise exception 'Item avulso não pode ser vinculado ao odontograma'; end if;
      total:=total+custom_amount_n;
    end if;
  end loop;

  if total<p_count then raise exception 'Valor insuficiente para parcelas'; end if;
  insert into budgets(patient_id,professional_id,total_cents,installment_count,first_due,professional_percent,clinic_percent)
  values(p_patient,target_professional,total,p_count,p_due,p_professional_percent,p_clinic_percent) returning id into b;

  for it in select * from jsonb_array_elements(p_items) loop
    service_id_n:=nullif(it->>'service_id','')::uuid;
    if service_id_n is not null then
      select * into s from services where id=service_id_n;
      insert into budget_items(budget_id,service_id,service_name,tooth,tooth_surface,amount_cents,clinical_entry_id)
      values(b,s.id,s.name,nullif(it->>'tooth','')::int,nullif(it->>'tooth_surface',''),s.amount_cents,nullif(it->>'clinical_entry_id','')::uuid);
    else
      insert into budget_items(budget_id,service_id,service_name,tooth,tooth_surface,amount_cents,clinical_entry_id)
      values(b,null,btrim(it->>'custom_name'),null,null,(it->>'custom_amount_cents')::bigint,null);
    end if;
  end loop;
  return b;
end $$;

create or replace function public.update_budget(
  p_id uuid,
  p_items jsonb,
  p_count int,
  p_due date,
  p_professional_percent numeric,
  p_clinic_percent numeric,
  p_professional uuid default null
) returns void
language plpgsql security definer set search_path=public as $$
declare
  b budgets; it jsonb; s services; total bigint:=0; tooth_n int; surface_n text;
  target_professional uuid; paid bigint; remaining bigint; ins record; part bigint;
  service_id_n uuid; custom_name_n text; custom_amount_n bigint;
begin
  select * into b from budgets where id=p_id for update;
  if not found then raise exception 'Orçamento não encontrado'; end if;
  if b.status='cancelled' then raise exception 'Orçamento excluído'; end if;
  if not is_active() or (not is_admin() and (b.professional_id<>auth.uid() or b.status<>'draft')) then raise exception 'Acesso negado'; end if;
  target_professional:=case when is_admin() then coalesce(p_professional,b.professional_id) else b.professional_id end;
  if not exists(select 1 from profiles where id=target_professional and active and role<>'secretary') then raise exception 'Profissional inválido'; end if;
  if p_professional_percent is null or p_clinic_percent is null or p_professional_percent<0 or p_clinic_percent<0 or p_professional_percent+p_clinic_percent<>100 then raise exception 'As porcentagens devem somar 100%%'; end if;
  if p_count is null or p_count not between 1 and 24 or p_due is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items) not between 1 and 100 then raise exception 'Orçamento inválido'; end if;

  for it in select * from jsonb_array_elements(p_items) loop
    service_id_n:=nullif(it->>'service_id','')::uuid;
    if service_id_n is not null then
      select * into s from services where id=service_id_n and active;
      if not found then raise exception 'Serviço indisponível'; end if;
      tooth_n:=nullif(it->>'tooth','')::int;
      surface_n:=nullif(it->>'tooth_surface','');
      if not exists(select 1 from clinical_entries e where e.id=nullif(it->>'clinical_entry_id','')::uuid and e.patient_id=b.patient_id and e.section='odontogram' and e.deleted_at is null and (e.body->>'tooth')::int=tooth_n and e.body->>'surface'=surface_n) then raise exception 'Achado inválido'; end if;
      total:=total+s.amount_cents;
    else
      custom_name_n:=btrim(coalesce(it->>'custom_name',''));
      custom_amount_n:=nullif(it->>'custom_amount_cents','')::bigint;
      if length(custom_name_n) not between 2 and 150 or custom_amount_n is null or custom_amount_n<=0 or custom_amount_n>=100000000 then raise exception 'Confira a descrição e o valor do item avulso'; end if;
      if nullif(it->>'tooth','') is not null or nullif(it->>'clinical_entry_id','') is not null then raise exception 'Item avulso não pode ser vinculado ao odontograma'; end if;
      total:=total+custom_amount_n;
    end if;
  end loop;

  if total<p_count then raise exception 'Valor insuficiente para parcelas'; end if;
  if b.status<>'draft' then
    select coalesce(sum(p.amount_cents),0) into paid from payments p join installments i on i.id=p.installment_id where i.budget_id=p_id and p.voided_at is null;
    if total<paid then raise exception 'Total menor que o recebido. Estorne a diferença antes de editar'; end if;
    if p_count<>b.installment_count then raise exception 'Mantenha o parcelamento existente neste orçamento fechado'; end if;
    remaining:=total-paid;
    for ins in select i.id,i.number,coalesce(sum(p.amount_cents) filter(where p.voided_at is null),0) received from installments i left join payments p on p.installment_id=i.id where i.budget_id=p_id group by i.id order by i.number loop
      part:=remaining/p_count+case when ins.number<=remaining%p_count then 1 else 0 end;
      if ins.received+part<=0 then raise exception 'Parcela sem valor. Ajuste os recebimentos antes de reduzir o total'; end if;
      update installments set amount_cents=ins.received+part,due_date=(p_due+(ins.number-1)*interval '1 month')::date where id=ins.id;
    end loop;
  end if;

  delete from budget_items where budget_id=p_id;
  for it in select * from jsonb_array_elements(p_items) loop
    service_id_n:=nullif(it->>'service_id','')::uuid;
    if service_id_n is not null then
      select * into s from services where id=service_id_n;
      insert into budget_items(budget_id,service_id,service_name,tooth,tooth_surface,amount_cents,clinical_entry_id)
      values(p_id,s.id,s.name,nullif(it->>'tooth','')::int,nullif(it->>'tooth_surface',''),s.amount_cents,nullif(it->>'clinical_entry_id','')::uuid);
    else
      insert into budget_items(budget_id,service_id,service_name,tooth,tooth_surface,amount_cents,clinical_entry_id)
      values(p_id,null,btrim(it->>'custom_name'),null,null,(it->>'custom_amount_cents')::bigint,null);
    end if;
  end loop;

  update budgets set professional_id=target_professional,total_cents=total,installment_count=p_count,first_due=p_due,
    professional_percent=p_professional_percent,clinic_percent=p_clinic_percent,accounting_status='pending',reviewed_at=null,reviewed_by=null,review_note=null
  where id=p_id;
end $$;

revoke all on function public.save_budget(uuid,jsonb,int,date,numeric,numeric,uuid),public.update_budget(uuid,jsonb,int,date,numeric,numeric,uuid) from public,anon;
grant execute on function public.save_budget(uuid,jsonb,int,date,numeric,numeric,uuid),public.update_budget(uuid,jsonb,int,date,numeric,numeric,uuid) to authenticated;

commit;
