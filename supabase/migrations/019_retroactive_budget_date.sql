begin;

alter table public.budgets add column if not exists budget_date date;
update public.budgets set budget_date=created_at::date where budget_date is null;
alter table public.budgets alter column budget_date set default current_date;
alter table public.budgets alter column budget_date set not null;
alter table public.budgets drop constraint if exists budgets_budget_date_check;
alter table public.budgets add constraint budgets_budget_date_check check (budget_date<=current_date);

create or replace function public.save_budget(
  p_patient uuid,
  p_items jsonb,
  p_count int,
  p_due date,
  p_professional_percent numeric,
  p_clinic_percent numeric,
  p_professional uuid,
  p_budget_date date
) returns uuid
language plpgsql security definer set search_path=public as $$
declare
  b uuid;
  effective_date date:=coalesce(p_budget_date,current_date);
begin
  if effective_date>current_date or effective_date<date '2000-01-01' then
    raise exception 'Data do orçamento inválida';
  end if;
  b:=public.save_budget(p_patient,p_items,p_count,p_due,p_professional_percent,p_clinic_percent,p_professional);
  update public.budgets set budget_date=effective_date where id=b;
  return b;
end $$;

create or replace function public.update_budget(
  p_id uuid,
  p_items jsonb,
  p_count int,
  p_due date,
  p_professional_percent numeric,
  p_clinic_percent numeric,
  p_professional uuid,
  p_budget_date date
) returns void
language plpgsql security definer set search_path=public as $$
declare
  effective_date date:=coalesce(p_budget_date,current_date);
begin
  if effective_date>current_date or effective_date<date '2000-01-01' then
    raise exception 'Data do orçamento inválida';
  end if;
  perform public.update_budget(p_id,p_items,p_count,p_due,p_professional_percent,p_clinic_percent,p_professional);
  update public.budgets set budget_date=effective_date where id=p_id;
end $$;

revoke all on function public.save_budget(uuid,jsonb,int,date,numeric,numeric,uuid,date),
  public.update_budget(uuid,jsonb,int,date,numeric,numeric,uuid,date) from public,anon;
grant execute on function public.save_budget(uuid,jsonb,int,date,numeric,numeric,uuid,date),
  public.update_budget(uuid,jsonb,int,date,numeric,numeric,uuid,date) to authenticated;

create index if not exists budgets_budget_date on public.budgets(budget_date);

commit;
