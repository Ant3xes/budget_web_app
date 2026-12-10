-- accept_space_invitation : contrôle de l'e-mail invité + garde démo.
-- A crée l'espace partagé, B est invité (e-mail saisi avec une autre casse),
-- C est un tiers qui connaît un jeton, D est le compte démo invité.
begin;
select plan(8);

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-0000000000a1', 'a-inv@test.local'),
  ('bbbbbbbb-0000-0000-0000-0000000000b1', 'b-inv@test.local'),
  ('cccccccc-0000-0000-0000-0000000000c1', 'c-inv@test.local'),
  ('dddddddd-0000-0000-0000-0000000000d1', 'd-inv@test.local');
insert into public.demo_users values ('dddddddd-0000-0000-0000-0000000000d1');

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select set_config('t.shared', public.create_shared_space('Foyer invite')::text, true);
insert into public.invitations (inviter_user_id, space_id, invitee_email, token) values
  ('aaaaaaaa-0000-0000-0000-0000000000a1', current_setting('t.shared')::uuid, 'B-Inv@Test.LOCAL', 'tok-mail-b'),
  ('aaaaaaaa-0000-0000-0000-0000000000a1', current_setting('t.shared')::uuid, 'd-inv@test.local', 'tok-mail-d');

set local role authenticated;

-- Tiers : jeton valide mais e-mail différent.
select set_config('request.jwt.claims', '{"sub":"cccccccc-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
select throws_ok(
  $$select public.accept_space_invitation('tok-mail-b')$$,
  '42501', 'invitation is for another email address', 'another account cannot accept the invitation');

-- Compte démo : refusé même avec l'e-mail invité.
select set_config('request.jwt.claims', '{"sub":"dddddddd-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
select throws_ok(
  $$select public.accept_space_invitation('tok-mail-d')$$,
  '42501', 'demo account is read-only', 'demo account cannot accept, even with the invited email');

-- L'invité légitime (casse différente) accepte.
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
select is(
  public.accept_space_invitation('tok-mail-b'),
  current_setting('t.shared')::uuid, 'invited account accepts (case-insensitive match)');

reset role;
select is(
  (select count(*)::int from public.space_members
    where space_id = current_setting('t.shared')::uuid
      and user_id = 'bbbbbbbb-0000-0000-0000-0000000000b1'),
  1, 'invited account is now a member');
select is(
  (select count(*)::int from public.space_members
    where space_id = current_setting('t.shared')::uuid
      and user_id in ('cccccccc-0000-0000-0000-0000000000c1', 'dddddddd-0000-0000-0000-0000000000d1')),
  0, 'refused accounts did not join');
select is(
  (select status from public.invitations where token = 'tok-mail-b'),
  'accepted', 'accepted invitation is marked accepted');
select is(
  (select status from public.invitations where token = 'tok-mail-d'),
  'pending', 'refused invitation stays pending');

-- Compte sans e-mail : refusé.
insert into auth.users (id, email) values ('eeeeeeee-0000-0000-0000-0000000000e1', null);
select set_config('request.jwt.claims', '{"sub":"eeeeeeee-0000-0000-0000-0000000000e1","role":"authenticated"}', true);
set local role authenticated;
select throws_ok(
  $$select public.accept_space_invitation('tok-mail-d')$$,
  '42501', 'invitation is for another email address', 'account without email is refused');
reset role;

select * from finish();
rollback;
