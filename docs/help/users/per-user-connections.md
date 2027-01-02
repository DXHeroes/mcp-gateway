# Service credentials

Both editions support shared credentials and per-user credentials for capable connections. In per-user mode each person connects their own account from My Connections. A person's credential is not shared with other members. Built-in connectors that accept a key support per-user tokens; remote services may use OAuth.

In the Enterprise Edition (EE), a remote service that trusts Microsoft Entra ID can use Microsoft sign-in (OBO) instead. In per-user mode each member clicks Connect in My Connections, and the gateway then uses their own Microsoft work or school sign-in to the gateway. A new address or target scope disconnects every member, and each clicks Connect again. In shared mode someone who can edit the connection clicks Connect on its page, and everyone who can use it calls it as that person. Saving the connection never connects anyone. A change to its address, type, target scope or OpenAPI spec keeps that person only when they make it. Anyone else's change drops them, and the connection stops until someone clicks Connect again. The connected person can click Disconnect in My Connections, and the connection stops the same way. When that person's Microsoft sign-in expires or is revoked, they sign in to the gateway with Microsoft again, which they see in My Connections. When that person leaves the workspace, the connection stops until someone clicks Connect. A member who has never signed in with a Microsoft work account sees "Microsoft sign-in needed" in My Connections.

Upstream API keys and OAuth are available in CE. They authenticate the gateway to a service and are different from the EE profile API keys used by clients to access the gateway.

Renew or revoke credentials when needed. Credential recovery remains available after an EE license's grace period ends.

## Refresh the tool set

On a remote per-user connection, the discovery identity records the list of tools
available to other members. Each member can use only the tools their own account
can access on that list, subject to the connection and profile permissions.

If you see **Discovery identity updated, refresh failed**, you now hold the role.
The gateway could not confirm the new list. Check the message, then choose
**Refresh tool set**. If the connection changed, reload the page and check who
holds the role before trying again.

## Connecting a Catalog offer of your workspace

An offer your workspace prepared in the Catalog (such as Google Tasks) creates your own
connection, and you sign in with your own account. The **Profile** field puts it into `default`
or one of your own profiles that nobody else calls; shared profiles and profiles with an API key
or external callers are not listed. Need one? Create it in Profiles first. End users see no
Profile field. Your client reaches the connection through that profile's address,
`/api/mcp/<workspace-slug>/<profile-name>`, or through `/api/mcp/gateway` for your gateway
default profile.

Google may first warn that it has not verified the app; your workspace admin can tell you
whether to continue. If you cancel the sign-in, the connection waits for your credential and you
sign in later from My connections.

## Managed connector access

A workspace owner or admin can edit a managed preset from the Catalog. For a connector offer,
**Connector access** holds the token used by the gateway to access that connector. Each member
still connects their own provider account; the connector token does not replace it.

The stored token is never shown. Choose **Keep**, **Replace** or **Clear**. Existing connections
use a replacement on their next call, including on another gateway instance. Clearing it sends
no connector bearer; a connector that requires one will refuse calls until access is restored.
This credential recovery remains available after the EE license grace period ends.
