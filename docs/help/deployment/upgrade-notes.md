# Upgrade notes

Operator-facing notes for upgrading a running gateway. Each section covers one
release and lists only what a deployment has to change; ordinary features and
fixes are in the changelog.

Read the section for every version between the one you are running and the one
you are moving to. The gateway shows its own version on the last line of the sidebar, with
build and migration details behind it, and reports it on the authenticated
`GET /api/edition` and `GET /api/diagnostics` endpoints.

## 1.9.0 — the gateway runs on Bun

Both editions now serve requests with Bun 1.4.5 instead of Node.js. The migration step still runs
on Node.js. The runtime change requires no new configuration. To verify the running version of Bun,
open **About this gateway** in the sidebar or check `bunVersion` in the authenticated response to
`GET /api/diagnostics?include=runtime`. On Bun, `nodeVersion` reports its Node.js compatibility
version. The Node.js binary that runs migrations has its own version.

**Back up the database before you upgrade.** The migrations add tables and columns and encrypt
previously unencrypted Google, Microsoft and ADFS sign-in tokens with `GATEWAY_ENCRYPTION_KEY`.
Keep that value unchanged. You need the backup to roll back to 1.8.0.

**Check Activity writes in both editions.** The gateway now requires confirmation that
PostgreSQL saved the initial Activity record before it runs a tool. If the client receives
`-32603` with `Tool call refused: could not record activity`, restore database writes before
retrying. A failure to save the result leaves the tool's response unchanged. Check the
outcome of a write at the destination before repeating it.

**Reload open tabs after the rollout.** If the web app runs 1.8.0 and the API runs 1.9.0, or
vice versa, the page can show “License status could not be refreshed” and hide
**About this gateway**. Once all replicas run the same version, reload the page. If the warning
persists, check that your proxy or CDN serves the web app and API from the same release.

**Check how you stop the gateway.** After `SIGTERM` the gateway allows up to 13.5 seconds
for calls already in progress and up to 20 seconds in total for shutdown. A shorter container
timeout can interrupt a call before its audit record is complete. Use the updated Compose
file or set `stop_grace_period: 30s` on the gateway service. With `docker run`, use
`--stop-timeout 30`. Stop the gateway before PostgreSQL.

**Check these settings if you use them:**

- **PostgreSQL read replicas.** Route all gateway queries to the writable primary.
  EE rejects profile API keys on read-only connections. If your database supports
  failover, require synchronous replication, isolate the old primary and verify that
  the replacement has applied every acknowledged commit before routing requests to it.
- **`HTTPS_PROXY` or `HTTP_PROXY` without `NODE_USE_ENV_PROXY=1`.** Before, the gateway ignored such
  a proxy. Now most outbound calls go through it. Set `NODE_USE_ENV_PROXY=1` to include
  OpenTelemetry export in EE and HTTP requests during migrations. List exceptions in `NO_PROXY`. Remove the
  proxy variables if you want all traffic to go directly to its destination.
- **Node.js flags in `NODE_OPTIONS`**, such as `--max-old-space-size`. They no longer affect the
  running gateway. Limit its memory on the container.
- **A custom command that starts the gateway with `node dist/main.js`.** Remove it, or start
  `bun dist/main.js`.
- **`preStopDrainSeconds` above 0 in the Helm chart.** A stopping pod now also fails its readiness
  probe while it keeps serving, which routers with sticky sessions need. Use the chart and the image
  of the same version: an older image stops as soon as it gets this signal. For a rollout that
  replaces one pod at a time, use `readinessProbe.periodSeconds: 2`, `readinessProbe.failureThreshold: 3`,
  `preStopDrainSeconds: 15` and `terminationGracePeriodSeconds: 45`.

**EE deployments with legacy MCP clients:** The migration adds `legacy_mcp_sessions`.
Recovery stays off until you set `MCP_SESSION_RECOVERY_ENABLED=true` on all replicas.
Allow one additional PostgreSQL connection per replica for recovery, on top of the query pool
and the edition lock.
Existing in-memory sessions cannot transfer during the upgrade. Clients must initialize
again if they receive `404`. Check the outcome of an interrupted write before retrying it.
Keep sticky routing so cancellations and replies reach the replica running the call.

### Rolling back to 1.8.0

Restore the pre-upgrade database backup together with the old image. Version 1.8.0 cannot read
the encrypted sign-in tokens and would skip workspace role updates based on Microsoft or ADFS
groups. Verify sign-in and group-to-role mappings after the restore.

## 1.8.0 — `{ fromEnv }` reads only listed variables; config plan, apply and `manage` keys need an owner or an admin; the gateway endpoint serves each person their own default profile

This release includes security fixes. Upgrade as soon as possible.

**Action required for every Enterprise Edition deployment that applies declarative configuration
documents** (`POST /api/config/plan` and `/apply`) **or whose members use management API keys.**
Community Edition has neither feature and needs no action.

**Action required for every deployment whose members use the gateway endpoint**
(`/api/mcp/gateway` or `/api/mcp/<workspace-slug>/gateway`), in both editions: see
[The gateway endpoint serves each person their own default profile](#the-gateway-endpoint-serves-each-person-their-own-default-profile).

**Action required only for Enterprise Edition Helm deployments whose own policies let the
migration Job reach the database by the app's labels:** see
[Helm chart: migration pods carry their own labels](#helm-chart-migration-pods-carry-their-own-labels).

**Action required in both editions** if your `PUBLIC_URL` uses HTTP on a non-loopback host,
your custom MCP clients hard-code `/api/auth/mcp/*` endpoints, or you use Microsoft sign-in.
See [Sign-in and MCP client authorization in both editions](#sign-in-and-mcp-client-authorization-in-both-editions).

### Sign-in and MCP client authorization in both editions

MCP clients discover the new OAuth endpoints and ask for consent on first authorization.
New grants require an HTTPS `PUBLIC_URL` or HTTP on a loopback host. An installation on
plain HTTP at another host keeps serving the UI and existing credentials. Configure HTTPS
before connecting or reauthorizing an MCP client there.
Clients with an existing grant can keep using it through its original expiry.
If `AUTH_REQUIRE_MFA` covers a password account, MCP access tokens (including pre-upgrade tokens),
refreshes and consent are refused until the user completes enrollment. Unexpired grants then work again.
Refreshing an existing grant keeps its original deadline. After expiry, reconnect the client once.
Custom clients with hard-coded endpoints must read OAuth discovery metadata before starting a new authorization.
The registered ADFS callback address stays valid.

Before upgrading a deployment with Microsoft sign-in, back up the database and verify the
migration on a copy. Better Auth now identifies Microsoft users by their directory object ID.
Migration 008 verifies stored Microsoft ID tokens against the tenant signing keys and the
configured `MICROSOFT_CLIENT_ID` before mapping an account. For Enterprise Helm upgrades,
set `config.microsoftClientId` to the existing sign-in application's client ID. The migration
Job needs outbound HTTPS (TCP 443) to `login.microsoftonline.com` to fetch the tenant signing
keys. If egress is restricted, allow that traffic and the database connection in
`networkPolicy.egress.migrateRules` or in the inherited `networkPolicy.egress.extraRules`. If it cannot verify a mapping, it rolls
back and reports the affected account row. Pause Microsoft sign-in and linking, match that
row to a trusted Entra directory export, update its account ID and retry the migration.
Check that signing in reaches the same user and memberships. Email addresses alone do not
establish this mapping.

### Workspace integrators (Enterprise Edition managedUsers)

Roll out the supporting backend to **every serving replica before issuing bound service keys**.
Older binaries do not understand integrator bindings. Keep managed users in single-workspace
mode. Existing unbound keys and users retain the isolated legacy namespace and existing
operator catalog/return/write settings; the migration does not assign products or move
credentials. Create each product under Workspace → Integrators, grant its presets and exact
return URLs, then issue a key bound to it. Rotate only within the same binding.

Before a production migration, take a fresh database backup and run the change against a copy
of real data. Record workspace, server, profile, profile-assignment and credential counts before
and after, then count again after deployment. Synthetic acceptance does not replace that gate.
See [integrator operations](../users/integrators.md).

### Synchronous integrator MCP calls use a 20-second execution budget

Enterprise Edition product calls made with a service key now share one 20-second gateway
execution budget across profile lookup, credential renewal, the provider operation and its one
permitted replay. Previously an upstream call could use its longer remote-server timeout.
Ordinary member MCP clients and the connector's `bounded_60m` policy retain their existing limits.
Community Edition has no integrator service-key calls and needs no action.

**If you do nothing,** a synchronous product call that exceeds this budget receives a JSON-RPC
`-32603` timeout rather than continuing to wait. It is not a credential failure and should not
prompt a reconnect. Check products that rely on long-running synchronous tools, and add a
20-second cancellation signal around the complete client operation, including connection setup
and network time. A timeout cannot prove whether a write took effect; check provider state before
retrying a write. A refresh grant already sent before cancellation may finish storing a rotated
token, but the cancelled call starts no subsequent tool or grant.

### `{ fromEnv }` reads only the names in `CONFIG_FROM_ENV_ALLOWLIST`

**If you do nothing,** every plan or apply of a document with `{ fromEnv }` fails with 400 and writes
nothing. Connections already stored keep working; only the next plan or apply is refused:

```
Server "crm" apiKey: "CRM_API_KEY" is not in CONFIG_FROM_ENV_ALLOWLIST; ask the gateway operator to add it.
```

List the names your documents read (`grep -rn fromEnv` over them), comma-separated, in the gateway's
environment: Helm `extraEnv`, or the `.env` of a compose installation.

```bash
CONFIG_FROM_ENV_ALLOWLIST=CRM_API_KEY,ISSUE_TRACKER_TOKEN
```

The list cannot name a variable of the gateway itself
([environment variables](./environment-variables.md)). Such an entry stops the gateway from
starting, and the error names the entry to remove.

For a secret you cannot list, put it in the connection: `{ value }` injected by the pipeline, or the
secret entered once in the connection form and `{ configured: true }` in the document.

**With `WORKSPACE_MODE=multi` `{ fromEnv }` is off**, because one environment serves every
workspace: a non-empty list refuses the boot, and a document with `{ fromEnv }` gets 400. Replace each
one with `{ value }` or `{ configured: true }`
([workspace modes](./workspace-modes.md#declarative-config-reads-no-environment-variables)).

### Plan, apply and `manage` keys need the owner or the admin role

**If you do nothing,** a pipeline whose management key a member created gets 403 from plan and
apply, and so does any session or key of a person who is not an owner or an admin:

```
Only an owner or an admin can plan or apply a configuration document; ask one of them.
```

Have an owner or an admin create a new key for the pipeline and swap it in, or make the key's creator
an admin. A member can no longer create a `manage` key (403): the **Generate management key** dialog
offers a member Read-only only, and an API client that creates keys for a member must send
`"scope": "read"`, because an omitted scope means `manage`. Existing `manage` keys of members keep
working on every route except plan and apply.

### The gateway endpoint serves each person their own default profile

The default gateway profile used to be one setting for the whole instance: whoever nominated a
profile changed what the gateway endpoint served everyone, and the nominated profile was shared
with the whole workspace. Now the gateway endpoint is one address that serves **each person their
own default profile**. Everyone chooses theirs under **Profiles → Gateway endpoint**, any role
included; the choice shares nothing and changes nothing for anyone else. Until a person chooses,
the endpoint serves their profile named `default`, else their oldest profile, and creates an empty
`default` for someone who has no profile at all (not while an expired Enterprise license blocks
configuration changes; such a person is refused until they own a profile). The old setting is no
longer read.

**If you do nothing,** no one has chosen a default yet, so the gateway endpoint serves every person
their own `default` profile, else their oldest. That includes whoever nominated the old default:
if they nominated a profile with another name, their own clients switch too. A member who relied on
a profile someone else nominated gets their own `default` profile instead, which is often empty, so
their client lists no tools. Have each person choose their own default, or share the team's
profile with the workspace and point the clients at that profile's own address
(`/api/mcp/<workspace-slug>/<profile-name>`).

**People in several workspaces use the workspace address.** `/api/mcp/gateway` names no
workspace, so it now serves only someone who belongs to exactly one; anyone in several gets an
error that points to `/api/mcp/<workspace-slug>/gateway`, the address the Dashboard shows. A
single-workspace deployment (`WORKSPACE_MODE=single`, the default) is not affected. In a
multi-workspace deployment, move every client of such a person to the workspace address.

**The gateway endpoint serves only the caller's own profile.** A profile shared with the caller is
never served there, only at its own address.

**Workspace shares made by earlier nominations stay.** Earlier releases shared the nominated
profile with the whole workspace when it was nominated, and once on the upgrade that introduced the
share. This release shares nothing, on upgrade either. Existing shares are not removed: the profile
stays reachable at its own address for every member. Its owner reviews them in the profile's
**Share** dialog and removes any that were not meant.

**External identity-provider tokens (Enterprise Edition) are refused on the gateway endpoint**
with a 404, because such a caller has no profile of its own. Move every such caller to the address
of the profile it uses, `/api/mcp/<workspace-slug>/<profile-name>`, before you upgrade.
`MCP_EXTERNAL_JWT_ORG_SLUG` no longer chooses a workspace for the gateway endpoint; it still names
the workspace whose owners and admins administer external identities.

**Profile API keys (Enterprise Edition) on the gateway endpoint** now work only when the key's
profile is the one the endpoint serves its creator: their chosen default, else their profile named
`default`, else their oldest. Any other key is refused there (HTTP 401 on the `/info` route, a JSON-RPC error on MCP requests), including a key on a profile
someone else shared with its creator; before, a key on the nominated profile worked for everyone.
Have the creator choose that profile as their default, or point the client at the profile's own
address, `/api/mcp/<workspace-slug>/<profile-name>`, where the key keeps working.

**API and declarative configuration.** `GET /api/settings/default-gateway-profile` needs an active
workspace and answers the caller's own default (`profileName` is `null` when they own no profile
there). `PUT` chooses the caller's own default. `GET /api/settings` no longer lists
`default_gateway_profile`. In a configuration document, `settings.defaultGatewayProfile` sets the
applying user's own default, and export writes it only when that user chose one.

### Helm chart: migration pods carry their own labels

**Action required only for Enterprise Edition Helm deployments whose own policies let the
migration Job reach the database by the app's labels.**

The migration pods now carry these labels:

- `app.kubernetes.io/name: <name>-migrate` (for example `mcp-gateway-migrate`)
- `app.kubernetes.io/instance: <release>`
- `app.kubernetes.io/component: migrate`

Before you upgrade, add them to every policy of yours that lets the migration reach the database.
Otherwise `helm upgrade` fails. If a required anti-affinity rule of yours matches only
`app.kubernetes.io/instance`, add `app.kubernetes.io/name` to it, or the migration pod cannot
schedule on nodes that run the gateway.

With `networkPolicy.enabled: true` you need to do nothing. The chart gives the migration pods
their own NetworkPolicy: DNS plus `networkPolicy.egress.migrateRules`, or
`networkPolicy.egress.extraRules` while `migrateRules` is empty. The first migration attempt can
fail while the policy takes effect; Kubernetes retries it.

A failed migration Job stays for its logs. After `helm uninstall`, delete it with
`kubectl delete job <fullname>-migrate`.

### REST API (OpenAPI) connections are open to every member (informational)

From 1.8.0 the owner, admin and member roles can create REST API (OpenAPI) connections; before,
only the owner could. This needs no action. To keep connections away from internal hosts, set
`MCP_ALLOW_PRIVATE_NETWORK_TARGETS=false` (it applies to all connection types). See [Outbound network policy](./security-model.md#5-outbound-network-policy-ssrf).

### SIEM export: only a real collector reply counts as delivered (informational, Enterprise Edition)

Before 1.8.0, the SIEM export counted any HTTP `2xx` answer as delivered. Now only a reply from an
OpenTelemetry collector or a Splunk HTTP Event Collector counts. No action is needed.

If the export card shows an error after the upgrade, check the export address. Something else
answers there, and your SIEM did not get those records. Once the address is fixed, recent records
are sent again. See
[Configure the per-organization SIEM export](./logging-and-telemetry.md#2-configure-the-per-organization-siem-export-path-2).

## 1.5.0 — `toolPrefix` no longer accepts the underscore; the gateway reports itself as `mcp-gateway`

Two changes need action. The tool prefix applies to every deployment whose declarative config or
API clients set a prefix containing `_`; the rename applies wherever something outside the
gateway selects on the names it reports. Both are made in the same upgrade.

### `toolPrefix` no longer accepts the underscore

**Action required for every deployment whose declarative config or API clients set a tool name
prefix containing `_`.** A prefix may now contain only letters, digits and hyphens. The rule is
enforced in four places: the server form, `POST /api/mcp-servers`, `PATCH /api/mcp-servers/:id`
and the declarative document applied through `POST /api/config/apply`.

The underscore is the separator the gateway puts between the prefix and the tool name
(`TOOL_PREFIX_SEPARATOR = '_'`, with `__` still accepted as the legacy spelling), so a prefix
`my_server` exposed `my_server_search` — a name that also reads as prefix `my`, tool
`server_search`. Which one a client resolved depended on where the split was attempted.

**Stored servers are renamed on the first boot.** Data migration
`007_tool-prefix-underscore-to-hyphen` rewrites every `_` in a stored prefix to `-`
(`my_server` → `my-server`), and every tool the server exposes is renamed with it
(`my_server_search` → `my-server_search`). Clients that pinned tool names need updating, so
schedule the upgrade with them rather than into a quiet window. To see which rows it will touch,
run this before the upgrade:

```sql
SELECT id, name, tool_prefix FROM mcp_servers WHERE strpos(tool_prefix, '_') > 0;
```

The one exception is a rename that would give the server the same prefix as another server in a
profile they share (`a_b` next to an existing `a-b`), because both would then expose the same tool
names. That row is left unchanged and named in the migration log (`Left N prefix(es) unchanged …`).
It keeps working, but the edit form refuses to save it until an admin gives it a prefix without
the underscore.

The migration renames stored rows, not the files you apply. Rename every affected prefix in your
declarative documents and API clients too, with the same `_` → `-` rewrite so an apply does not
rename the tools a second time:

```yaml
# before
servers:
  - name: figma
    toolPrefix: my_server
# after
servers:
  - name: figma
    toolPrefix: my-server
```

What happens if you do not:

- **GitOps / `config apply`** fails the whole document with an error naming the offending server
  (`Server "figma": toolPrefix "my_server" may only contain letters, digits and hyphens …`).
  `config export` round-trips the stored prefix, so an export taken before the upgrade and applied
  after it fails the same way.
- **Deleting the `toolPrefix` line is not the smaller fix it looks like.** `config apply` sends a
  prefix for every server it writes, so an omitted line is applied as *no prefix* and the stored
  one is cleared — which renames every tool of that server a second time. Use the hyphenated
  prefix the migration wrote instead.

### The gateway reports itself as `mcp-gateway`

**Action required wherever a dashboard, saved query, alert rule, log filter or access rule selects
on the names below.** Nothing inside the gateway stops working, and its database, data and
endpoints do not change. What changes is the name it reports to other systems, so anything there
written against the old name stops matching at the upgrade: a dashboard shows the gateway going
quiet, and an alert that fires on missing data fires.

| Where the name appears | Before | After | To keep the old value |
|---|---|---|---|
| OpenTelemetry `service.name`, global export (Path 1) | `local-mcp-gateway` | `mcp-gateway` | `OTEL_SERVICE_NAME=local-mcp-gateway` |
| OpenTelemetry `service.name`, per-organization SIEM export (Path 2) | `local-mcp-gateway`, whatever `OTEL_SERVICE_NAME` said | `mcp-gateway`, or `OTEL_SERVICE_NAME` when set | `OTEL_SERVICE_NAME=local-mcp-gateway` |
| OpenTelemetry meter and logger scope (Path 1) | `local-mcp-gateway.proxy` | `mcp-gateway.proxy` | not configurable |
| OpenTelemetry scope (Path 2) | `local-mcp-gateway.observability` | `mcp-gateway.observability` | not configurable |
| MCP `clientInfo` sent to remote MCP servers, in their logs | `local-mcp-gateway`, version `1.0.0` | `mcp-gateway`, version of the last stable release | not configurable |
| MCP `serverInfo` the gateway answers its own MCP clients with | the previous product name, version `0.16.0` | `mcp-gateway`, title `DXH Gateway`, the gateway's own version | not configurable |
| PostgreSQL `application_name` of the built-in `postgres` server, in `pg_stat_activity` | `local-mcp-gateway` | `mcp-gateway` | not configurable |
| OAuth Dynamic Client Registration `client_name`, new registrations only | the previous product name | `mcp-gateway` | the connection's **DCR client name** field |

**`OTEL_SERVICE_NAME` now applies to the SIEM export too.** Path 2 used to report
`local-mcp-gateway` regardless of the variable, so a deployment that already sets it sees Path 2
move to that value with this upgrade, not to `mcp-gateway`. Setting
`OTEL_SERVICE_NAME=local-mcp-gateway` keeps both paths on the old `service.name`; the scope names
identify the instrumentation rather than the deployment and follow the rename either way.

**MCP clients see a new server identity.** A client that displays `serverInfo.title` shows
DXH Gateway, one that displays only `name` shows `mcp-gateway`. A modern-era client that caches
responses per server identity starts that cache over once with the upgrade, and again with every
release, because the version is now the gateway's own rather than a fixed `0.16.0`.

**A new OAuth registration is made under `mcp-gateway`.** A connection that already has a
registered client keeps it and is not affected: the gateway sends a `client_name` only when it
registers. A provider that admits registrations only from allowlisted client names, and admitted
the previous one, refuses a new registration under `mcp-gateway`. Allowlist the new name there, or
enter the name the provider shows for the gateway's existing registrations in the connection's
**DCR client name** field before you click **Authorize**.

### The product is called DXH Gateway wherever a person reads its name

**No action required.** The browser tab, the help, the invitation text the UI offers to copy and
the title of the Management API document say DXH Gateway. Two of these leave the gateway:

- **The invitation email sender** is `DXH Gateway <noreply@example.com>` when `RESEND_FROM` is
  not set. A deployment that sets `RESEND_FROM` is unaffected.
- **The authenticator app label** for two-factor authentication is DXH Gateway for a user who
  enrolls after the upgrade. Entries enrolled earlier keep their label and keep working: the label
  is not part of the secret.

A client generated from the OpenAPI document that derives a name from its title gets a new one on
regeneration; the paths and schemas are unchanged.

### New installations default to the database `mcp_gateway`

**No action required — and do not change your `DATABASE_URL`.** The install guides, both compose
files, `.env.example` and the chart's development values now name the default database
`mcp_gateway` instead of `local_mcp_gateway`. A running deployment keeps the database its
`DATABASE_URL` names; nothing is renamed or migrated.

**Do not paste the new default over an existing installation.** At startup the gateway creates the
database `DATABASE_URL` names when it does not exist. Point it at `mcp_gateway` while your data is
in `local_mcp_gateway`, and the gateway starts healthy on a new, empty database with no
workspaces, MCP servers or profiles. Nothing is lost: set `DATABASE_URL` back to
`local_mcp_gateway` and restart. The same happens when an `.env` is replaced with a fresh copy of
`.env.example`. `POSTGRES_DB` in the compose files is read only when the PostgreSQL volume is
created, so on an existing volume changing it does nothing.

### The catalog discovery schema no longer declares `$id`

**No action required for a deployment.** `catalog-discovery.schema.json` used to declare
`"$id": "https://local-mcp-gateway.dev/schemas/catalog-discovery-v1.json"`, a URL the schema was
never published at. A catalog producer that references the schema by that URI must reference the
file itself instead; the schema's content is unchanged.

## 1.3.0 — REST API tools carry their full description

**REST API (OpenAPI) connections report changed operations once. No action required.** A tool's
description used to be the operation's `summary` alone, and the longer `description` was dropped
whenever a summary existed. It is now both, summary first. The description is part of the value
the gateway compares to detect spec changes, so every operation that has both fields shows up as
**changed** on its next re-import, and a URL-sourced server with the periodic check on shows the
*"Spec changed, review"* banner once. Review and apply the re-import to serve the fuller
descriptions; until then the server keeps serving the old ones. Your tool selections, renames,
rewritten descriptions and permission settings survive the re-import.

## 1.2.0 — `WORKSPACE_MODE` defaults to single

**Action required for every deployment that never set the mode.** `WORKSPACE_MODE=single` is now
the default for both editions. Until this release the default was the opposite, and the first boot
of any earlier version recorded it in `gateway_settings.tenancy_mode` — so a database carrying that
recorded multi-workspace mode refuses to start until an operator chooses explicitly, **even when it
holds a single workspace**. Set `WORKSPACE_MODE=multi` to keep things exactly as they are, or
deliberately consolidate to one workspace with the deployment-only variables below:

```bash
WORKSPACE_MODE=single
WORKSPACE_CONSOLIDATE_KEEP_ID=<immutable-workspace-id>
WORKSPACE_CONSOLIDATE_CONFIRM=DELETE_OTHER_WORKSPACES
```

Find and copy the survivor ID from the Workspace page before the deployment. Consolidation moves
members of deleted workspaces to the survivor as `member` and repoints their active sessions. It
deletes the non-survivor workspaces and their workspace-scoped data; **MCP connections, profiles and
user credentials in the surviving workspace are not touched**. It runs in one transaction; an
unknown survivor or one with no owner aborts without deleting data. Remove both
`WORKSPACE_CONSOLIDATE_*` variables after the successful boot: consolidation is re-evaluated on
**every** boot and the variables never clear themselves, so a pair left behind would consolidate
again after any later restart — including one that follows a restore from backup. `WORKSPACE_CONSOLIDATE_KEEP_SLUG`
is an alternative selector when the target is known by slug; never set it together with the ID.
`TENANCY_MODE` remains a deprecated
compatibility alias; do not set it to a conflicting mode.

**Coming from 0.2.x or earlier?** Apply the sections in order: 0.3.0, then 0.4.0, then 0.6.0, then
0.7.0. 0.5.0 needs no action. Start with the 0.3.0 image rename below — before 0.3.0 the image was
`devdxheroes/mcp-gateway` and carried moving `latest` and `stable` tags, neither of which exists
any more, so the first thing to fix is the image reference itself.

## 1.0.0 — the compatibility promise starts here

**No action required.** Nothing in a running deployment changes: no variable, no migration step,
no image name. 1.0.0 is the same product as 0.7.x with a promise attached.

From this release on, every release that needs an operator action has its own section in this
file, and no release changes a deployment silently. That is the promise the version number
carries — read it as "nothing changes without being written down here", not as "a minor is
always safe to take unread". **1.2.0, 1.5.0 and 1.8.0 above are minors that need an action**: 1.2.0
defaults `WORKSPACE_MODE` to `single`, and a deployment that never set the mode refuses to start
until it sets one; 1.5.0 renames every stored tool prefix that contains `_`, and with it every tool
that server exposes, and changes the name the gateway reports to telemetry, upstream servers,
PostgreSQL, OAuth providers and its own MCP clients; 1.8.0 refuses a `{ fromEnv }` name the operator
has not listed, lets only owners and admins plan, apply or create `manage` keys, serves each
person their own default profile on the gateway endpoint, and gives the Helm migration pods labels
of their own. New MCP grants require HTTPS outside loopback, custom MCP OAuth clients must
discover endpoints, and Microsoft sign-in accounts need a verified directory mapping.
Before 1.0.0 the same was true of 0.3.0, 0.4.0, 0.6.0 and 0.7.0.

That is what makes the moving tags safe to pin:

| You want | Pin |
|---|---|
| A deployment that never changes until you change it | the digest from `release.json`, or `v1.2.3` |
| Every release of the major, as it comes | `v1` |
| Only patches of one minor | `v1.2` |

`v1` and `v1.2` move to the newest release of their line and resolve to a digest you can verify
exactly as before — but a moving tag can carry a deployment across a release that needs an
action, so read the sections above before you let it. A deployment nobody is watching belongs on
a digest or an exact version. There is still no `latest`, and no `v0`: before 1.0.0 a minor could break
compatibility, so that line was never published. The Helm chart carries the same lines without
the `v` (`--version 1`).

## 0.7.0 — `AUTH_SECRET` replaces `BETTER_AUTH_SECRET`; the Helm chart becomes `mcp-gateway`

Two changes need action. `AUTH_SECRET` applies to every deployment; the chart rename applies to
Helm installations only, and both are made in the same upgrade.

### `AUTH_SECRET` replaces `BETTER_AUTH_SECRET`

**Action required for every deployment.** Rename `BETTER_AUTH_SECRET` to
`AUTH_SECRET` and **keep its value**. A gateway that still sets only
`BETTER_AUTH_SECRET` refuses to start with a message naming the variable to
rename, and so does one that sets both to different values.

It does not fall back silently, because the fallback would do damage. Without
the key the gateway generates a random one at every start. That signs every user
out, and since the same key encrypts every enrolled TOTP secret and backup code,
nobody with two-factor authentication could sign in again. With
`AUTH_REQUIRE_MFA` set, that is every password user.

| Before | After |
|---|---|
| `BETTER_AUTH_SECRET=<value>` | `AUTH_SECRET=<the same value>` |
| Secret key `BETTER_AUTH_SECRET` (Helm `secret.existingSecret`) | Secret key `AUTH_SECRET` |
| Helm `secret.values.BETTER_AUTH_SECRET` (dev only) | Helm `secret.values.AUTH_SECRET` |

The old name said which library reads the key, not what it is for. The new one
sits next to the other sign-in settings (`AUTH_EMAIL_PASSWORD`,
`AUTH_REQUIRE_MFA`, `AUTH_SIGNUP_MODE`). Startup messages name the variables but
never print their values.

While both names are set **to the same value**, the gateway starts and logs a
warning that the old one is no longer read. Older versions ignore
`AUTH_SECRET`, so you can add it before you upgrade and remove the old name
afterwards.

### Docker / Docker Compose

In `.env`, or wherever the container gets its environment:

```diff
-BETTER_AUTH_SECRET=<value>
+AUTH_SECRET=<value>
```

If you deploy the published `compose.yaml`, take the 0.7.0 version of it
together with the image. The older file passes only `BETTER_AUTH_SECRET` into
the container, so a 0.7.0 image started from it refuses to start. The new file
requires `AUTH_SECRET` in `.env`, and `docker compose up` stops before starting
anything if it is missing.

### Coolify and other dashboards

Add `AUTH_SECRET` with the value currently in `BETTER_AUTH_SECRET`, redeploy,
then delete `BETTER_AUTH_SECRET`. If Coolify deploys the published compose file,
the new file makes Coolify list an empty `AUTH_SECRET`. Fill it in before the
first deployment of 0.7.0.

### Helm: rename the Secret key

The chart turns every key of the Secret into an environment variable of the
same name (`envFrom`), so rename the key in the Secret you reference in
`secret.existingSecret`. With plain Kubernetes Secrets, copy the key first,
upgrade, then remove the old one:

```bash
# OpenShift: oc ... | Kubernetes: kubectl ...
oc -n mcp-gateway patch secret mcp-gateway-secrets --type merge -p \
  "{\"data\":{\"AUTH_SECRET\":\"$(oc -n mcp-gateway get secret mcp-gateway-secrets \
  -o jsonpath='{.data.BETTER_AUTH_SECRET}')\"}}"

helm upgrade ...

oc -n mcp-gateway patch secret mcp-gateway-secrets --type json \
  -p '[{"op":"remove","path":"/data/BETTER_AUTH_SECRET"}]'
```

With Vault or External Secrets Operator, rename the target key in the
`ExternalSecret` (or its template) and leave the stored value alone. A Secret
change does not restart the pods, so run the `rollout restart` from the chart's
install notes if you change the key without upgrading.

### Rolling back

Reverting to 0.6.x requires `BETTER_AUTH_SECRET` again. If you keep both names
with the same value until you are sure about the upgrade, a rollback is a plain
image change. No data or schema migration is involved.

### The Helm chart is renamed to `mcp-gateway` and published

**Action required for Helm installations only.** The chart that was `local-mcp-gateway` is now
`mcp-gateway`, and every stable release publishes it, signed, as the public OCI artifact
`oci://registry-1.docker.io/dxheroes/mcp-gateway` (chart version `0.7.0` for `v0.7.0`; Helm
versions carry no `v`). The chart name feeds the `app.kubernetes.io/name` label and the resource
names. Kubernetes does not let a Deployment change its selector, so upgrading an existing
release to the renamed chart without the setting below fails.

Add this to every upgrade of a release installed before 0.7.0, once and for good (put it in your
values file):

```yaml
nameOverride: local-mcp-gateway
```

With it, the renamed chart renders the same resource names and selectors as before; only the
`helm.sh/chart` label and the config checksum differ, which rolls the pods once as any upgrade
does.

```bash
helm upgrade mcp-gateway oci://registry-1.docker.io/dxheroes/mcp-gateway --version 0.7.0 \
  -n mcp-gateway --reuse-values --set nameOverride=local-mcp-gateway
```

A new installation needs nothing. Docker Compose, Coolify and other non-Helm deployments are not
affected. `charts/catalog-stack` keeps its values key `local-mcp-gateway:` and its names: it
depends on the renamed chart under that alias. Its `Chart.lock` is no longer committed; run
`helm dependency build charts/catalog-stack` as before.

## 0.6.0 — EE images move to `dxheroes/mcp-gateway-ee`

**Action required for EE only, before you pull 0.6.0.** From 0.6.0 on, the EE image is
published only as `docker.io/dxheroes/mcp-gateway-ee`. The old repository
`devdxheroes/mcp-gateway-ee` keeps every tag up to `v0.5.0` and receives nothing newer, so a
deployment that only changes the tag to `v0.6.0` fails with `not found`. Nothing inside the
gateway changes: no variable, no migration step.

| Where | Before | After |
|---|---|---|
| Docker / Compose | `image: devdxheroes/mcp-gateway-ee:v0.5.0` | `image: dxheroes/mcp-gateway-ee:v0.6.0` |
| Coolify and other dashboards | image `devdxheroes/mcp-gateway-ee` | image `dxheroes/mcp-gateway-ee` |
| Helm | `image.repository: devdxheroes/mcp-gateway-ee` | `image.repository: dxheroes/mcp-gateway-ee` |
| Air-gapped mirror | `docker pull devdxheroes/mcp-gateway-ee:<version>` | `docker pull dxheroes/mcp-gateway-ee:<version>` |

The image is still private. Log in with the user name of the account your read-only access
token belongs to, not with the repository's namespace: the tokens issued so far belong to the
`devdxheroes` account, so `docker login -u devdxheroes` with the same token as before. If
pulling the new name answers `pull access denied`, ask DX Heroes for access to the new
repository; do not work around it by staying on the old name, which will not receive security
fixes.

CE needs no change **if you pull from GHCR**. Its canonical image stays
`ghcr.io/dxheroes/mcp-gateway-ce`, and the same signed digest is now also public on Docker Hub as
`docker.io/dxheroes/mcp-gateway-ce`. If you pinned the Docker Hub name instead, the namespace moved
for CE too: the published compose file defaulted to `docker.io/devdxheroes/mcp-gateway-ce` up to
`v0.5.0` and to `docker.io/dxheroes/mcp-gateway-ce` from `v0.6.0`. Update your own compose file or
`GATEWAY_IMAGE` accordingly.

Both editions are now also published as `vX.Y.Z-beta.N` and a moving `beta` tag, built from
every change to the development branch. Those are for trying a fix before its release, not for
production: keep pinning `vX.Y.Z` or, better, a digest.

## 0.5.0 — CE accepts its terms without `GATEWAY_CE_USE`

**No action required.** CE terms version `2026-09-18.1` drop the separate
production/evaluation declaration: accepting the terms already confirms that the
use is eligible. The gateway no longer reads `GATEWAY_CE_USE`, so you can delete
it (in Helm, `config.ceUse` is now ignored). An installation that accepted
`2026-09-17.1` keeps starting unchanged. To move to the current terms, read
`LICENSE-CE.txt` and set `GATEWAY_CE_TERMS_ACCEPTED=2026-09-18.1`. EE is not
affected.

## 0.4.0 — `GATEWAY_LICENSE` replaces `GATEWAY_LICENSE_FILE`

**Action required for EE only.** An EE gateway that still sets
`GATEWAY_LICENSE_FILE` without `GATEWAY_LICENSE` refuses to start with a message
naming the variable to rename. It does not fall back silently: without its
license an EE gateway keeps serving traffic but refuses every configuration
change, and nothing would point at the renamed variable. CE never read the
license and needs no change.

### What changed

`GATEWAY_LICENSE` takes the same file path as before **or** the license content
itself. A value starting with `{` is the content (a license is a JSON document);
anything else is a path.

| Before | After |
|---|---|
| `GATEWAY_LICENSE_FILE=/run/gateway-license/license.json` | `GATEWAY_LICENSE=/run/gateway-license/license.json` |
| file mount + `GATEWAY_LICENSE_FILE` | or: `GATEWAY_LICENSE={"keyId":…}` with no mount |
| Helm `config.licenseFile` | Helm `config.license` (path), or `GATEWAY_LICENSE` in the Secret (content) |

Renewal differs by form. A mounted file is re-read on every check, so replacing
it atomically takes effect without a restart, as before. Inline content is an
environment variable, so a renewed license needs the variable updated and the
gateway restarted.

The license is a credential. Keep inline content in your secret store, not in a
committed `.env` or a ConfigMap. Startup messages name the variables but never
print their values.

### Docker / Docker Compose

```diff
     environment:
-      GATEWAY_LICENSE_FILE: /run/gateway-license/license.json
+      GATEWAY_LICENSE: /run/gateway-license/license.json
```

To drop the mount instead, put the content of the issued `.license.json` file
into `GATEWAY_LICENSE` and remove the license volume.

### Coolify and other dashboards

Add `GATEWAY_LICENSE`, redeploy, then delete `GATEWAY_LICENSE_FILE`. While both
are set, the gateway starts and logs a warning that the old one is no longer
read, so add the new variable **before** moving to the new image. The value can
be the existing path or the content of the license file; with the content, the
file storage is no longer needed. After the redeploy, check that the license
page (or `GET /api/edition`) reports the license as valid.

### Helm

```diff
 config:
-  licenseFile: /run/gateway-license/license.json
+  license: /run/gateway-license/license.json
```

A values file still setting `config.licenseFile` is refused by the chart's
values schema, so `helm upgrade` fails before anything is applied:

```
Error: values don't meet the specifications of the schema(s) in the following chart(s):
local-mcp-gateway:
- at '/config': additional properties 'licenseFile' not allowed
```

`config.license` accepts a path only; the schema rejects license content there,
because the chart renders it into a ConfigMap. To pass the content, add it to
the Secret named by `secret.existingSecret` under the key `GATEWAY_LICENSE`.

In 0.3.0 the chart rendered `config.licenseFile`, `config.ceTermsAccepted` and
`config.ceUse` into the ConfigMap's metadata instead of its data, so none of
them reached the gateway. That is fixed: they are now passed to the container.

### Rolling back

Reverting to 0.3.x requires putting `GATEWAY_LICENSE_FILE` back, and that
version only accepts a path: inline content has to be written to a mounted file
again. No data or schema migration is involved.

## 0.3.0 — one public URL replaces `BETTER_AUTH_URL` and `FRONTEND_URL`; the EE image is renamed

Two changes need action. The image rename applies to EE only; `PUBLIC_URL` applies to every
deployment.

### The EE image is renamed, and `latest` / `stable` are gone

**Action required for EE, before you pull 0.3.0.** The image was renamed from
`devdxheroes/mcp-gateway` to `devdxheroes/mcp-gateway-ee` when the Community Edition was
introduced and the two editions needed separate repositories. (It moved again in 0.6.0 — if you
are upgrading past that release, go straight to `dxheroes/mcp-gateway-ee` and read the 0.6.0
section.)

| Where | Before | After |
|---|---|---|
| Docker / Compose | `image: devdxheroes/mcp-gateway:<tag>` | `image: dxheroes/mcp-gateway-ee:vX.Y.Z` |
| Helm | `image.repository: devdxheroes/mcp-gateway` | `image.repository: dxheroes/mcp-gateway-ee` |

At the same time the moving tags **`latest` and `stable` stopped being published**. Only
`vX.Y.Z` releases exist (and, from 0.6.0, `vX.Y.Z-beta.N` plus a moving `beta`). A deployment
that referenced `:latest` or `:stable` keeps running the image it already pulled and silently
stops receiving updates; a fresh pull fails with `manifest unknown`. Pin an explicit `vX.Y.Z`,
or better the digest from that release's `release.json`.

There is no `latest` by design: a moving tag would hand you a breaking configuration change —
of which this file lists several — with no warning.

### One public URL replaces `BETTER_AUTH_URL` and `FRONTEND_URL`

**Action required.** A gateway that still sets `BETTER_AUTH_URL` or
`FRONTEND_URL` without `PUBLIC_URL` refuses to start with a message naming the
variable to rename. It does not fall back silently: those variables decided
every OAuth redirect, invitation link and CORS origin, so ignoring them would
move all of them to the gateway's own loopback address and surface hours later
as a login that cannot complete.

### What changed

| Before | After |
|---|---|
| `BETTER_AUTH_URL=https://gateway.example.com` | `PUBLIC_URL=https://gateway.example.com` |
| `FRONTEND_URL=https://gateway.example.com` | remove — `PUBLIC_URL` covers it |
| Helm `config.betterAuthUrl` | Helm `config.publicUrl` |
| Helm `config.frontendUrl` | remove |

In the production image the backend serves the built UI, so the two variables
always held the same value typed twice — `FRONTEND_URL` even defaulted to the
backend origin. `PUBLIC_URL` is that one value, and its name describes what it
is for rather than which library reads it.

`CORS_ORIGINS` is unchanged, and still unions in the gateway's own public origin
automatically.

### Docker / Docker Compose

```diff
-      BETTER_AUTH_URL: https://gateway.example.com
-      FRONTEND_URL: https://gateway.example.com
+      PUBLIC_URL: https://gateway.example.com
```

If you deploy the published compose file, `PUBLIC_URL` was already the single
variable you set in `.env` — it now reaches the gateway directly instead of
being fanned out into the two removed names. No change to your `.env`.

### Coolify and other dashboards

Add `PUBLIC_URL` with the value currently in `BETTER_AUTH_URL`, redeploy, then
delete `BETTER_AUTH_URL` and `FRONTEND_URL`. Adding the new variable before
removing the old ones keeps the rollout to a single restart; while both are
set, the gateway starts and logs a warning that the old ones are no longer
read.

### Helm

```diff
 config:
-  betterAuthUrl: https://gateway.example.com
-  frontendUrl: https://gateway.example.com
+  publicUrl: https://gateway.example.com
```

A values file still setting `config.betterAuthUrl` is refused by the chart's
values schema, so `helm upgrade` fails before anything is applied:

```
Error: values don't meet the specifications of the schema(s) in the following chart(s):
local-mcp-gateway:
- at '/config': additional properties 'betterAuthUrl' not allowed
```

### Validation added

`PUBLIC_URL` is now checked at boot and must be an absolute `http`/`https` URL.
Previously an unparseable value threw from inside CORS setup with no indication
of which variable was at fault.

### Rolling back

Reverting to 0.2.x requires putting `BETTER_AUTH_URL` (and, for split-Vite
development, `FRONTEND_URL`) back. No data or schema migration is involved, so a
rollback is otherwise a plain image change.
