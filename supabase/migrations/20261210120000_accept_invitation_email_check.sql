-- accept_space_invitation : l'e-mail du compte doit correspondre à l'e-mail invité.
-- Définition reprise de 20261020100000_demo_readonly.sql (garde démo conservée) ;
-- seul le contrôle d'e-mail est ajouté. Comparaison insensible à la casse.
create or replace function public.accept_space_invitation(p_token text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inv public.invitations%rowtype;
  v_members integer;
  v_email text;
begin
  if public.is_demo_user() then
    raise exception 'demo account is read-only' using errcode = '42501';
  end if;

  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;

  select * into v_inv from public.invitations
  where token = p_token and space_id is not null
  for update;

  if not found then
    raise exception 'invitation not found' using errcode = 'P0002';
  end if;
  if v_inv.status <> 'pending' then
    raise exception 'invitation no longer valid' using errcode = '22023';
  end if;
  if v_inv.expires_at < timezone('utc', now()) then
    raise exception 'invitation expired' using errcode = '22023';
  end if;

  select email into v_email from auth.users where id = auth.uid();
  if v_email is null or lower(btrim(v_email)) <> lower(btrim(v_inv.invitee_email)) then
    raise exception 'invitation is for another email address' using errcode = '42501';
  end if;

  -- Serialize acceptances per space so two concurrent invitations cannot both
  -- squeeze past the member cap.
  perform 1 from public.spaces where id = v_inv.space_id for update;
  select count(*) into v_members from public.space_members where space_id = v_inv.space_id;
  if v_members >= 6 then
    raise exception 'space is full' using errcode = '22023';
  end if;

  insert into public.space_members (space_id, user_id, role)
  values (v_inv.space_id, auth.uid(), 'member')
  on conflict do nothing;

  update public.invitations
  set status = 'accepted', accepted_by_user_id = auth.uid(), accepted_at = timezone('utc', now())
  where id = v_inv.id;

  return v_inv.space_id;
end;
$$;
