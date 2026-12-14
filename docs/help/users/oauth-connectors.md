# OAuth connectors maintained by DX Heroes

Use these independently deployed connectors when a provider's official MCP server
does not cover the required service, operations or account types. Their source and
provider setup instructions live in [DXHeroes/mcp-servers](https://github.com/DXHeroes/mcp-servers).
The gateway connects to their HTTP endpoints; it does not install or run them.

Catalog sources, connector OAuth and managed presets are available in CE and EE.
Product integrations using managed users, connect links and the published SDK require
Enterprise Edition. See [workspace integrators](./integrators.md).

## Choose the service

The paths below belong to separate connector deployments. Use the matching package
and a catalog offer for each service, including when several offers share one image.

| Catalog offer ID | Package | Endpoint path | Account audience |
| --- | --- | --- | --- |
| `google-tasks` | `google` | `/tasks/mcp` | Personal Google and Workspace |
| `google-contacts` | `google` | `/contacts/mcp` | Personal Google and Workspace |
| `google-search-console` | `google` | `/search-console/mcp` | Google accounts with Search Console property access |
| `outlook-mail` | `outlook` | `/mail/mcp` | Personal Microsoft and work/school |
| `outlook-calendar` | `outlook` | `/calendar/mcp` | Personal Microsoft and work/school |
| `microsoft-teams` | `microsoft-teams` | `/mcp` | Work/school only |
| `slack` | `slack` | `/mcp` | Eligible internal pilot only; see below |

Tasks and writable Contacts use Google's REST APIs. The Microsoft connectors use
Graph directly to cover the required account types and operations. Slack is an
internal bridge with a separate distribution gate. For provider-operated servers,
see [official provider connectors](./official-connectors.md).

The separate `google-gmail-send` offer at `/gmail/mcp` requests `gmail.send` and
provides sending and replies. It is a limited pilot, with no mailbox reads; it does
not replace a complete Gmail integration. Keep the official Gmail/Calendar/Drive
setup in [Google Workspace](./google-workspace.md) separate from these offers.

## Deploy the connector and publish its catalog

1. Deploy the matching HTTP connector from the public repository. Use a verified
   immutable image that contains the chosen service. Follow the
   [independent deployment guide](https://github.com/DXHeroes/mcp-servers/blob/main/docs/runtime.md) for TLS,
   network access and separate connector/catalog service credentials.
2. In a built checkout of `DXHeroes/mcp-servers`, create a deployment map using
   **offer IDs**, not package aliases. For example:

   ```json
   {
     "google-tasks": "https://google-connector.example.com/tasks/mcp",
     "google-contacts": "https://google-connector.example.com/contacts/mcp",
     "google-search-console": "https://google-connector.example.com/search-console/mcp",
     "outlook-mail": "https://outlook-connector.example.com/mail/mcp",
     "outlook-calendar": "https://outlook-connector.example.com/calendar/mcp",
     "microsoft-teams": "https://teams-connector.example.com/mcp",
     "slack": "https://slack-connector.example.com/mcp"
   }
   ```

   Include only the services deployed and approved for your installation. Generate
   the manifest with `node scripts/catalog-manifest.mjs deployment.json > catalog.json`.
   The generator supplies each offer's OAuth endpoints, scopes and credential delivery.
3. Serve that manifest using the repository's catalog service and add its URL under
   the gateway's **Catalog sources**. The catalog source token authenticates catalog
   reads. It must differ from the token protecting a connector endpoint.
4. As a workspace owner or admin, create a managed preset based on the catalog offer.
   Keep **OAuth** and **Per-user**. Configure the provider client and review its scopes
   using the sections below. In **Connector access**, enter the connector service
   token; the API field is `serviceAuthToken`. This is separate from the provider's
   OAuth client secret and each user's access token.
5. Register the preset's exact `redirectUri` with the provider:
   `https://<gateway-host>/api/oauth/callback`. A product's SDK return URL belongs in
   that product's integrator allowlist; it is not the provider's OAuth callback.
6. Enable the preset, then connect each person's own account. The gateway stores and
   renews provider credentials. The connector receives only that call's access token;
   client secrets and refresh tokens stay in the gateway.

Do not install these OAuth offers as shared API-key connections, paste a user token
into Connector access, or manually replace the catalog's credential-delivery headers.
A successful catalog refresh proves that offers can be read; it does not prove that
their endpoints, provider registrations or account permissions work.

## Google Tasks and Contacts

In Google Cloud, enable **Google Tasks API** for Tasks and **People API** for Contacts.
Create a **Web application** OAuth client and register the gateway callback above.
Use an **External** consent audience for personal Google accounts and set the publishing
status to **In production**: in Testing, Google admits only listed test users and expires
their refresh tokens after seven days. Set this client on each relevant managed preset.

An unverified app In production with a sensitive scope works with limits: Google shows each
member a warning that it has not verified the app before the consent screen, and caps the
app at 100 new users in total ([unverified apps](https://support.google.com/cloud/answer/7454865)).
Tell members to expect that warning (see [Per-user connections](./per-user-connections.md#connecting-a-catalog-offer-of-your-workspace)).
A Google Workspace domain can also block sign-ins to third-party apps: its admin allows
the app under the domain's third-party app access settings, otherwise Workspace accounts
cannot connect while personal Gmail accounts can.

| Service | Requested scope | Classification |
| --- | --- | --- |
| Tasks read/write | `https://www.googleapis.com/auth/tasks` | Sensitive |
| Contacts read/write | `https://www.googleapis.com/auth/contacts` | Sensitive |
| Optional Workspace directory, separate `google-directory` offer | `https://www.googleapis.com/auth/directory.readonly` | Sensitive; Workspace directory only |
| Optional Gmail Send pilot | `https://www.googleapis.com/auth/gmail.send` | Sensitive |

The Tasks and Contacts write scopes already include their corresponding reads.
Gmail Send does not grant mailbox reads. Do not add directory
permissions to a personal Contacts connection. The generated Google offers request
offline access and consent so the gateway can refresh credentials.

Recheck classifications in your project's **Google Auth Platform → Data Access**;
that console is authoritative for sensitive-scope indicators. Complete the applicable
verification before public rollout. Tasks, Contacts and Gmail Send do not themselves
request restricted scopes; other grants on the same OAuth app need their own review.
These instructions do not establish app verification or a production rollout approval.

References: [Google scope reference](https://developers.google.com/identity/protocols/oauth2/scopes),
[connector setup and tools](https://github.com/DXHeroes/mcp-servers/blob/main/connectors/google/README.md).

## Google Search Console

Enable **Google Search Console API** in the Google Cloud project for your Web OAuth
client. Register the gateway callback and map the `google-search-console` offer to the
deployed `/search-console/mcp` endpoint. Use a per-user OAuth preset and set
**Connector access** to the connector’s service bearer. The gateway requests `openid` to identify
the Google account and `https://www.googleapis.com/auth/webmasters.readonly` for
the six read tools. It requests offline access so it can refresh the user’s token.
Each account needs access to its Search Console properties.
[Google’s property permissions guide](https://support.google.com/webmasters/answer/7687615)

Use the **External** consent audience for personal accounts or accounts from different
Workspace organizations. In **Testing**, add the intended accounts as test users.
Google expires these grants, including refresh tokens, after seven days.
[Google’s app audience guide](https://support.google.com/cloud/answer/15549945)

For two accounts in a profile, create two connections with distinct prefixes, such as
`gsc-work` and `gsc-personal`. Select the intended account at sign-in and run each
prefixed `search_console_list_properties` tool to verify which properties it can access. A property accessible only to one account
should return a permission error through the other connection.

### Tools and property identifiers

Start with `search_console_list_properties`. For an existing property, copy the exact
`siteUrl` from its result, including the prefix and trailing slash where present
(e.g. `sc-domain:example.com` or `https://example.com/blog/`).

| Read tool | Inputs and result |
| --- | --- |
| `search_console_list_properties` | No inputs. Lists properties and the connected account’s permission level for each. |
| `search_console_get_property` | `siteUrl`. Reads the account’s permission level for one property. |
| `search_console_list_sitemaps` | `siteUrl` and optional `sitemapIndex` URL. Lists submissions for the property or children of the specified index. |
| `search_console_get_sitemap` | `siteUrl` and `feedpath` (the absolute sitemap URL). Reads details of one submission. |
| `search_console_query_analytics` | `siteUrl`, `startDate` and `endDate` (inclusive Pacific dates). Returns one page of search performance data. |
| `search_console_inspect_url` | `siteUrl`, an absolute `inspectionUrl` inside that property and optional `languageCode`. Reads Google’s indexed version of that URL. |

For example, to get daily performance use
`{"siteUrl":"sc-domain:example.com","startDate":"2026-10-01","endDate":"2026-10-07","dimensions":["date"]}`.
The analytics query accepts the following optional fields.

- `dimensions` groups rows by unique dimensions, including `date`, `hour`, `query`, `page`, `country`, `device`, `searchAppearance` and `brandedClassification`.
- `type` selects the search type. The connector also accepts Google’s deprecated alias `searchType`. Use `aggregationType` to select aggregation and `dataState` to request `final`, `all` or `hourly_all` data.
- `dimensionFilterGroups` supports AND groups with `filters` by dimension, operator and expression, plus `filterLists` for country or device. Google determines which combinations apply to a report.
- `rowLimit` accepts 1–25,000 rows per call and defaults to 10. Use the zero-based `startRow` for pagination. Google can return an empty report and limits which rows are available. [Search Analytics query](https://developers.google.com/webmaster-tools/v1/searchanalytics/query)

Each call has a 20-second deadline. The connector accepts MCP request bodies up to 2 MiB and
reads up to 2 MiB per successful Google response. An oversized response returns
`RESPONSE_TOO_LARGE` without partial rows. Retry an analytics read with a smaller
`rowLimit` or narrower query. Invalid inputs return `INVALID_ARGUMENTS`. For
`PERMISSION_DENIED`, check the property grant and API enablement. For `RATE_LIMITED`,
observe `retryAfterMs` when supplied and check the applicable site, user or project
quota. [Google’s usage limits](https://developers.google.com/webmaster-tools/limits)

### Enable property and sitemap management

In **My connections**, choose **Enable Search Console management** on the existing
Search Console connection. Select the same Google account and grant
`openid` and `https://www.googleapis.com/auth/webmasters`. Google still enforces
that account’s permissions on each property. The other connections in the profile
keep their own grants.

| Management tool | Inputs and effect |
| --- | --- |
| `search_console_add_property` | `siteUrl`. Adds the property to the connected account. |
| `search_console_delete_property` | `siteUrl`. Removes the property from the connected account. |
| `search_console_submit_sitemap` | `siteUrl` and `feedpath`. Submits the sitemap to Google. |
| `search_console_delete_sitemap` | `siteUrl` and `feedpath`. Removes the sitemap submission from Search Console. |

The gateway checks the Google account identifier on the current credential and the new
grant before accepting management consent. If you cancel, choose another account, or
Google returns insufficient permissions or unverifiable identity, the gateway keeps the
previous credential. An older grant may lack the identity information needed for this
check. Use **Reconnect** with the original account to establish a fresh read-only grant,
then choose **Enable Search Console management**. A successful ordinary **Reconnect**
also returns a management-enabled connection to read-only access.

For a shared per-user connection, the discovery identity sets the tool list available
to other members. To make management tools available to them, that identity must enable
management and record the expanded list. Use **Refresh tool set** if needed. Each
member still needs their own management consent and the relevant tool permissions.

#### Deployment and rollback

1. Deploy the updated Google connector first. Its existing read-only connections
   work without attestation configuration.
2. Configure the Gateway's protected Ed25519 private key in
   `CREDENTIAL_ATTESTATION_KEY` (base64 PKCS8 DER) and its public origin in
   `PUBLIC_URL`. Give the connector operator only the public verification material.
   Keep the connector service bearer configured on both sides.
3. Set `MCP_SEARCH_CONSOLE_TRUST_FILE` to an operator-controlled JSON file mounted
   read-only in the connector, or set `MCP_SEARCH_CONSOLE_TRUST` directly.
   Set `producer` to the Gateway origin, `audience` to the exact configured connector
   URL (including the route), and `serverIds` to the Gateway MCP server IDs permitted
   to deliver management grants to this route. Set `publicKey` to the base64 Ed25519
   SPKI DER public key and `keyId` to the lowercase SHA-256 hex digest of those DER bytes.
   Restart the connector to load the pins.
4. Deploy the updated Gateway, then enable management on the selected connection.
   Before storing the new token the Gateway lists tools with that token and its signed,
   short-lived evidence. A failed check preserves the stored credential.
5. Before rolling back either component, use the updated Gateway's **Reconnect** with
   the original Google account on each management-enabled connection to restore a
   read-only grant. Verify a property read and the absence of management tools for
   each account. Refresh shared discovery tool sets. Only then roll back the Gateway
   and connector. Older Gateways cannot decode management credential metadata.

### Reports available only in Google’s web interface

Sign in to Google Search Console with access to the property and select it before
opening either report. The connector exposes neither report through MCP, including
after management consent.

- **Exact property-wide count for “Discovered – currently not indexed”**. Open **Indexing → Pages** and read the affected page count for that reason. Example URLs can be incomplete. URL Inspection describes one URL at a time and cannot establish the property total. [Page indexing report](https://support.google.com/webmasters/answer/7440203)
- **Crawl stats**. For a root-level property, open **Settings → Crawl stats** to read total crawl requests, total download size and average response time for the displayed period. [Crawl Stats report](https://support.google.com/webmasters/answer/9679690)

## Outlook mail and calendar

Register an Entra application supporting **accounts in any organizational directory
and personal Microsoft accounts**. Add the exact gateway callback as a **Web** redirect
and create a client secret for the gateway. Use delegated Graph permissions, with
separate presets requesting only their own service's scopes:

| Offer | Delegated permissions |
| --- | --- |
| `outlook-mail` | `User.Read`, `offline_access`, `Mail.ReadWrite`, `Mail.Send`, `MailboxSettings.Read` |
| `outlook-calendar` | `User.Read`, `offline_access`, `Calendars.ReadWrite` |

Both offers use the `common` authority:
`https://login.microsoftonline.com/common/oauth2/v2.0/authorize` and
`https://login.microsoftonline.com/common/oauth2/v2.0/token`. They use registered
clients, without DCR. A tenant-only app cannot serve personal Outlook.com accounts.
Tenant consent policies and publisher-verification requirements still apply.

### Register both offers in a workspace

1. Deploy the Outlook connector and a dedicated catalog service. Use the connector
   image and manifest generator from matching releases. Connector release `0.1.1`
   supports discovery of both services. Replace `outlook.example.com` below with the
   host reachable from your gateway, and save this as `outlook-deployment.json`:

   ```json
   {
     "outlook-mail": "https://outlook.example.com/mail/mcp",
     "outlook-calendar": "https://outlook.example.com/calendar/mcp"
   }
   ```

2. From the built connector checkout, run
   `node scripts/catalog-manifest.mjs outlook-deployment.json > catalog.json`.
   Mount the result at the catalog service's `MCP_CATALOG_MANIFEST` path. As a
   workspace owner or admin, open **Catalog sources** in the intended workspace.
   Add the catalog's `/catalog/v1/servers` URL with its source token and a stable
   key such as `outlook`. If the source already exists, refresh it. On an
   authenticated `GET /api/catalog-sources`, expect `serverCount: 2` and
   `stale: false` on this source. In `GET /api/mcp-servers/presets`, match its
   `sourceId` and check for `outlook-mail` and `outlook-calendar` at the end of
   the two catalog IDs.
3. Create and enable one managed preset per catalog offer. Set the Entra client
   and connector service token on each preset as described above. Confirm each
   authorization request asks for the scopes in its own row. If tenant policy
   requires an administrator, give the administrator the tenant, client ID and
   that offer's explicit scopes. Entra's `/.default` requests the app's full
   configured permission set. Use separate app registrations for Mail and
   Calendar when their tenant-wide grants must be independently revocable.
   [Microsoft's admin consent guide](https://learn.microsoft.com/en-us/entra/identity-platform/v2-admin-consent)

### Verify two work tenants

Use an authorized account with a provisioned Exchange Online mailbox in each
work tenant. Connect both presets as tenant A, then both as tenant B, selecting
the intended account in Microsoft's picker each time. Assign all four connections
to one profile. For example, use `mail-a`, `cal-a`, `mail-b` and `cal-b` as their
tool prefixes. The following checks use one page per read.

| Check | Run through each tenant's prefix | Expected result |
| --- | --- | --- |
| Mail identity and folders | Run `mail_list_folders` with `{"top":5}`. Compare a returned folder ID with a known folder from that account. | Each prefix matches its own mailbox. Common folder names such as Inbox occur in both tenants. |
| Calendar identity | Call `calendar_get_free_busy` for a 15-minute UTC interval with `startDateTime` and `endDateTime`. Omit `schedules` to resolve the connected account. | `scheduleId` in the returned schedule matches the intended account. |
| Calendar read | Call `calendar_list_events` on the default calendar with explicit UTC `startDateTime` and `endDateTime` seven days apart, `top: 5` and `select: "id"`. | A page of up to five event IDs or an empty page for a quiet week. |

Reconnect tenant A's existing connections, select A again and repeat the reads
through both sets of prefixes. For each environment, record the offer, tenant alias,
operation, identity match and outcome. Keep message contents, event IDs and tokens
out of the record.

| Where the check stopped | What to verify |
| --- | --- |
| Offer missing or stale | Check the workspace, source URL/token, last refresh and generated map. |
| MCP connection fails, or the connector returns HTTP 401 | Verify the endpoint path and reachability from the gateway, then the service token in **Connector access**. |
| Microsoft sign-in asks for approval or refuses consent | Record the Entra error code for that tenant and offer. Have the tenant administrator review consent policy, scopes and publisher requirements. |
| Graph refuses the mailbox read | Confirm the signed-in account has an active Exchange Online mailbox accessible to Graph. A connector build containing the [mailbox diagnostic](https://github.com/DXHeroes/mcp-servers/pull/22) returns `mailbox_rest_unavailable` for recognized mailbox-specific 404s. Release `0.1.1` returns a generic provider error for those responses. A generic 404 alone cannot establish the cause. |

See the [Outlook registration and tool guide](https://github.com/DXHeroes/mcp-servers/blob/main/connectors/outlook/README.md)
for image verification and tool parameters. The [Microsoft 365 guide](./microsoft-365.md)
covers the vendor presets.

## Microsoft Teams

Teams uses work/school accounts and the `organizations` authority:
`https://login.microsoftonline.com/organizations/oauth2/v2.0/authorize` and
`https://login.microsoftonline.com/organizations/oauth2/v2.0/token`. A shared Entra
registration can serve Outlook and Teams when it has the combined account audience
above; keep each preset's authority and scopes separate. Personal Microsoft accounts
cannot use this Teams route.

Request delegated `User.Read`, `offline_access`, `Chat.ReadWrite`,
`ChannelMessage.Read.All`, `ChannelMessage.Send`, `Team.ReadBasic.All`,
`Channel.ReadBasic.All` and `User.ReadBasic.All`. **ChannelMessage.Read.All requires
administrator consent**; tenant policy can require approval for other permissions
too. Use the user's own accessible chats/channels for testing, with separate approval
for posting and cleanup. The connector does not create chats or channels.

References: [Teams registration guide](https://github.com/DXHeroes/mcp-servers/blob/main/connectors/microsoft-teams/README.md),
[Graph permission reference](https://learn.microsoft.com/en-us/graph/permissions-reference).
Real-account consent and read/write acceptance must be verified in your tenant.

## Slack internal bridge

The `slack` catalog offer calls Slack's Web API directly. It is an **internal pilot**;
the final public route targets the [official Slack MCP server](./slack.md). A successful
home-workspace installation does not prove eligibility or acceptance in another workspace.
Establish the app's distribution eligibility and history limits before external use.

Register the callback on your Slack app and configure these **User Token Scopes**:

```text
channels:read     channels:history     groups:read     groups:history
im:read           im:history           users:read      chat:write
reactions:write   search:read
```

The offer uses `https://slack.com/oauth/v2_user/authorize` and
`https://slack.com/api/oauth.v2.user.access`, with `scope` and no bot scopes.
Use a client configured for the gateway's PKCE flow. Review Slack's
[PKCE requirements](https://docs.slack.dev/authentication/using-pkce/) before changing
an app: enabling it changes the client type, cannot be undone without Slack support,
and changes refresh-token lifetime. Do not change an existing production app just
to run a test. The bridge does not require the official server's MCP enablement or
its additional user scopes.

An installation limit or admin-approval page is a provider setup refusal. Resolve
it with the workspace owner before retrying; do not remove another app or start a
paid trial as an automatic repair. The bridge provides no message edit/delete tools;
plan any approved synthetic-message cleanup in Slack itself.

See the [bridge's scopes, rate limits and distribution boundary](https://github.com/DXHeroes/mcp-servers/blob/main/connectors/slack/README.md).

## Verify access and recovery

Test the connected account and one bounded read before granting writes. For a bound
product, enable the explicit per-preset `integratorWrites` grant under
[Integrators](./integrators.md); the preset's legacy write switch applies only to
unbound legacy service keys. Provider consent and gateway write policy both apply.

Use the published `@dxheroes/mcp-gateway-sdk`: `connections.createLink`,
`parseConnectReturn`, `confirm`, then `connections.mcpEndpoint`. Keep the returned
connection ID. Reconnect that ID through a new connect link when the gateway returns
`credential_required`, `credential_expired` or `credential_refused`. A connector's
service-authentication failure needs its service token repaired instead of asking
the user to reconnect their provider account.

Before rollout, record actual read/write readback, two-account isolation, revoked-token
recovery, latency and cleanup for the chosen deployment. After SDK `disconnect`, verify
that the old endpoint is refused; provider-side OAuth grants may need separate cleanup.
Published source, a catalog entry and local tests do not prove those live checks.
