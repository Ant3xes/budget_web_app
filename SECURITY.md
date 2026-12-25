# Sécurité

Lis ce document avant de toucher à l'authentification, aux droits, aux routes API, aux migrations ou à l'import. Le vocabulaire est dans [CONTEXT.md](CONTEXT.md). Ce document décrit le dépôt, pas l'état de la production.

## Protège ces données

- Données financières et personnelles : comptes, transactions, libellés, notes, budgets, objectifs, partages, fichiers importés.
- Identités et accès : profils, adresses des invités, appartenances aux espaces, sessions, jetons d'invitation.
- Secrets d'infrastructure. Utilise uniquement des données fictives dans les tests, issues et journaux.

## Distingue les acteurs

| Acteur | Droits attendus |
| --- | --- |
| Visiteur (`anon`) | Pages publiques, connexion, inscription, aperçu d'une invitation par son jeton. |
| Compte démo | Compte partagé, données fictives de son espace personnel, lecture seule ([ADR 0007](docs/adr/0007-compte-demo-lecture-seule.md)). |
| Membre | Données de ses espaces. Le rôle métier `owner` administre l'espace ; il n'administre pas l'infrastructure. |
| Administrateur d'infrastructure | Opère Supabase, Vercel et GitHub ; seuls les rôles privilégiés (`service_role`, SQL administratif) contournent la RLS. |

## Préserve ces invariants

### Authentification et espaces

- **Exige une identité vérifiée côté serveur.** La redirection de navigation de [proxy.ts](proxy.ts) ne remplace pas le contrôle de chaque route API ([contexte d'espace](lib/spaces/context.ts), [entrée des routes](lib/spaces/with-space.ts)).
- **Traite l'espace actif comme un indice.** Ne fais pas confiance au cookie : retiens seulement un espace dont l'utilisateur est membre ([sélection](lib/spaces/context.ts)), puis limite chaque requête à cet espace ([exemple de filtre](app/api/accounts/route.ts)).
- **Place l'autorisation dans la base et isole chaque espace par RLS.** L'API Supabase est joignable avec la session de l'utilisateur ([client serveur](lib/supabase/server.ts)) : les contrôles des routes ou de l'interface ne suffisent pas. Toute nouvelle table ou requête doit préserver l'invisibilité et l'immuabilité des données pour un tiers ([modèle](supabase/migrations/20260924120000_spaces.sql), [test](supabase/tests/database/data_isolation_rls.test.sql), [ADR 0001](docs/adr/0001-spaces-for-shared-budgets.md)).
- **Préserve le retrait du CRUD anonyme sur les tables privées; garde l’aperçu d’invitation dans sa RPC dédiée** ([migration](supabase/migrations/20261020110000_db_hardening.sql), [test](supabase/tests/database/db_hardening.test.sql)).
- **Garde les liens dans le même espace.** Ne permets ni déplacement de ligne ni référence à un compte ou une catégorie étrangère ([triggers](supabase/migrations/20260924120000_spaces.sql)). Conserve l'auteur immuable ([migration](supabase/migrations/20261020110000_db_hardening.sql), [test](supabase/tests/database/db_hardening.test.sql)).
- **Garde les clés privilégiées hors de l'application.** Les requêtes serveur agissent avec la session utilisateur ([client serveur](lib/supabase/server.ts)).

### Invitations, droits et partages

- **Lie l'acceptation à l'adresse invitée.** Préserve aussi l'usage unique, l'expiration et la limite de membres ([RPC](supabase/migrations/20261210120000_accept_invitation_email_check.sql), [test](supabase/tests/database/accept_invitation_email.test.sql)).
- **Réserve la gestion aux rôles prévus.** Un membre ne gagne pas les droits `owner` ; la cible d'une invitation reste immuable ([policies](supabase/migrations/20260924120000_spaces.sql), [test](supabase/tests/database/spaces_rls.test.sql)).
- **Garde privée la transaction source d'un partage.** Limite la copie aux champs métier prévus (libellé, montant, devise, date, catégorie commune, payeur, répartition), sans le compte, les notes ni les données d'import de la source ; dérive montant et libellé côté base ([migration](supabase/migrations/20260925090000_shared_expenses.sql), [test](supabase/tests/database/shared_expenses_rls.test.sql), [ADR 0002](docs/adr/0002-shared-expenses-and-settlements.md)).

### Démo

- **Refuse les écritures de la démo dans la base**, y compris par RPC. Étends les restrictions à chaque nouvelle table métier ([migration](supabase/migrations/20261020100000_demo_readonly.sql), [test SQL](supabase/tests/database/demo_readonly.test.sql)).
- **Refuse aussi explicitement dans les routes d'écriture.** La RLS peut filtrer une mise à jour sans erreur ([tests API](__tests__/api/demo-read-only.test.ts)).
- **Garde les identifiants démo côté serveur** et vérifie le statut démo après connexion ([action](<app/(auth)/actions.ts>)). Laisse ce compte hors de tout espace réel.

### Import, API et erreurs

- **Traite les entrées du navigateur comme non fiables** : cookies, corps de requête, identifiants et fichiers ([route d'import](app/api/import/confirm/route.ts)).
- **Borne et valide les fichiers avant usage** : taille, type, format et nombre de lignes ([prévisualisation](app/api/import/preview/route.ts), [tests](__tests__/api/security-guards.test.ts)).
- **Revalide à la confirmation** ce que le client renvoie : schéma, comptes et cibles de partage ([route](app/api/import/confirm/route.ts)). Une prévisualisation ne vaut pas autorisation.
- **Conserve un import atomique et idempotent**, soumis à la RLS ([migration](supabase/migrations/20260928090000_import_idempotent.sql), [garde démo](supabase/migrations/20261020100000_demo_readonly.sql), [test](supabase/tests/database/import_idempotent.test.sql)).
- **Expose des erreurs sobres** et exclus des journaux le contenu des fichiers et les objets d'erreur ([traduction](lib/spaces/pg-error.ts), [journal](lib/api/log-error.ts), [tests](__tests__/api/security-guards.test.ts)).

### CI et production

- **Limite l'exposition des secrets au code proposé** ([ADR 0006](docs/adr/0006-migrations-production.md)). Les PR autorisées qui modifient les migrations lancent un [dry-run distant avec des secrets](.github/workflows/migrations-dry-run.yml) ; il est ignoré quand ils sont absents. L'[application des migrations](.github/workflows/deploy.yml) passe par l'environnement `production-migrations`.

## Connais les limites publiques

- Droits résiduels `anon` / ACL par défaut : [issue #183](https://github.com/Ant3xes/budget_web_app/issues/183). L'état de production n'est pas vérifié ici.
- CSP et limitation de débit par instance : [issue #204](https://github.com/Ant3xes/budget_web_app/issues/204). La CSP complète est en Report-Only ([ADR 0005](docs/adr/0005-csp-report-only-et-limites-d-import.md)) ; le compteur est en mémoire ([code](lib/auth/rate-limit.ts)).
- La RLS ne protège pas l'API Auth du compte démo partagé ([ADR 0007](docs/adr/0007-compte-demo-lecture-seule.md)).
- Le jeton d'invitation reste lisible par les co-membres ([ADR 0008](docs/adr/0008-durcissement-base.md), suivi non résolu).
- Les contraintes `CHECK` ajoutées en `NOT VALID` ne valident pas les anciennes lignes ([ADR 0008](docs/adr/0008-durcissement-base.md), contrôle humain).
- Vérification non couverte ici : état du déploiement, configuration Auth et sauvegardes.

## Vérifie un changement sensible en local

1. Ajoute un test positif et un refus pour chaque droit touché : visiteur, démo, membre, propriétaire, tiers selon le cas.
2. Utilise uniquement des données fictives. Lance `npm run db:start`, vérifie que la cible est l'instance Supabase locale, puis lance `npm run db:reset` et `npm run test:db` ([scripts](package.json)). La réinitialisation efface la base ciblée.
3. Après un changement de schéma, lance `npm run db:types` et relis le diff.
4. Lance `npm run check` et `npm run build`. Pour les tests navigateur (`npm run test:e2e`), confirme d'abord que l'application cible l'instance locale.
5. Rends les migrations additives et rétrocompatibles. N'utilise ni production, ni `db push`, ni option `--linked` pour tester ; la livraison suit [ADR 0006](docs/adr/0006-migrations-production.md).
6. Contrôle la [CI](.github/workflows/ci.yml), qui teste sur un Supabase local, et le [workflow sécurité](.github/workflows/security.yml). Un test vert ne prouve pas la configuration distante.

## Signale sans divulguer

Le signalement privé GitHub est désactivé. [Ouvre une issue](https://github.com/Ant3xes/budget_web_app/issues/new) **sans aucun détail technique** pour demander un canal privé. N'y joins ni preuve, ni étapes, ni capture, ni donnée. Attends qu'un canal privé soit confirmé avant de transmettre les détails.
