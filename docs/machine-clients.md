# Machine clients (client_credentials pilot)

This is a scoped pilot. It lets an agency register a **machine client**, a service account
for an automated system, that gets a short-lived access token from the token endpoint with
the OAuth 2.0 `client_credentials` grant ([RFC 6749 §4.4][rfc6749-4.4]). The request has no
browser, password, MFA or reCAPTCHA step, because no person signs in.

The case it covers is an agency's automated system calling another agency's service. Today some
integrations do that by having a headless browser sign in to a shared human account. Bot
detection rightly blocks that, and a Login.gov account belongs to one person. A machine client
gives one place to register, scope, audit and revoke machine access.

## Non-goals

**A machine client has no rights over people's Login.gov accounts.** A Login.gov account
belongs to the person. A machine token:

- names the client, never a person: `sub` is the client's own identifier;
- carries no user claims, and the grant returns no ID token and no refresh token;
- can't be used at the `userinfo` endpoint or for token exchange, and can't read, change or act
  as any user;
- can't carry a scope that names a person's data or delegation (`openid`, `email`, `profile`,
  `token_exchange`, ...). Those are dropped from a client's registration even if listed.

The code path for the grant doesn't load or write any user, identity, session or return log.
Agency admin rights over people's accounts are explicitly out of scope, now and as a
follow-up.

## How it works

```
POST /api/openid_connect/token
Content-Type: application/x-www-form-urlencoded

grant_type=client_credentials
&client_id=<issuer>
&client_assertion_type=urn:ietf:params:oauth:client-assertion-type:jwt-bearer
&client_assertion=<private key JWT signed with the client's registered key>
&scope=records:read                  (optional; defaults to all registered scopes)
&audience=https://api.example.gov    (optional when one audience is registered; `resource` also accepted)
```

The client authenticates with `private_key_jwt` ([RFC 7523][rfc7523]), the same assertion
validation as the authorization code flow (`OpenidConnectClientAssertionValidator`), signed
RS256 with a certificate registered for the client. For this grant, `exp` and a single-use `jti`
are always required, whatever `validate_private_key_jwt_exp_and_jti` is set to. A reused `jti`
is refused while the assertion could still be accepted (`ReplayGuard`, Redis).

A successful response:

```json
{ "access_token": "<JWT>", "token_type": "Bearer", "expires_in": 300, "scope": "records:read" }
```

The access token is a JWT in the [RFC 9068][rfc9068] shape, signed RS256 with the IdP's OIDC
signing key, so it verifies against the published JWKS (`/api/openid_connect/certs`):

| Claim | Value |
| --- | --- |
| header `typ` | `at+jwt` |
| header `kid` | the IdP signing key |
| `iss` | the IdP issuer (discovery `issuer`) |
| `sub`, `client_id` | the machine client's issuer |
| `aud` | the single audience (resource server) the token is for |
| `scope` | the granted scopes, space-separated |
| `iat`, `nbf`, `exp` | issue time and expiry, `client_credentials_token_ttl_seconds` apart (default 300) |
| `jti` | unique per token, logged at issuance |

Tokens aren't stored: a resource server verifies them offline.

### Errors

Per [RFC 6749 §5.2][rfc6749-5.2]:

| Error | Status | When |
| --- | --- | --- |
| `unsupported_grant_type` | 400 | the pilot flag is off |
| `invalid_client` | 401 | missing or bad assertion (signature, `aud`, `exp`, `iat`, missing or replayed `jti`), unknown or inactive client |
| `unauthorized_client` | 400 | an authenticated client that is not registered for the grant (not listed, public PKCE client, no machine scopes or audiences) |
| `invalid_target` | 400 | the audience isn't registered for the client, or several are registered and none was named ([RFC 8707][rfc8707]) |
| `invalid_scope` | 400 | a requested scope isn't registered for the client |

The client is authenticated before the endpoint says anything about its registration.

## Configuration

| Key | Default | Purpose |
| --- | --- | --- |
| `feature_client_credentials_enabled` | `false` | Turns the grant on. When off, the token endpoint answers `unsupported_grant_type` and discovery doesn't advertise the grant. |
| `client_credentials_clients` | `[]` | The clients allowed to use the grant, with their scopes and audiences (below). |
| `client_credentials_token_ttl_seconds` | `300` | Lifetime of a machine token. |
| `client_credentials_requests_per_client_id_limit` | `60` | Token requests allowed per client per period. Only requests that the client signed count. Above it, the answer is a 429 with `temporarily_unavailable`. |
| `client_credentials_requests_per_client_id_period` | `60` | The period, in seconds. |

A client opts in through `client_credentials_clients`, the same allowlist-in-config pattern as
token exchange actors and DPoP clients:

```json
[
  {
    "issuer": "urn:gov:gsa:openidconnect.profiles:sp:sso:agency:machine",
    "scopes": ["records:read", "records:write"],
    "audiences": ["https://api.example.gov"]
  }
]
```

The issuer must also be an active `ServiceProvider` that isn't a PKCE-only client, with at
least one certificate. A token carries only the scopes that are both requested and registered,
and exactly one registered audience.

### Scope model

Scopes are opaque strings agreed between the calling agency and the resource server (for
example `records:read`). Login.gov checks only that a requested scope is registered for the
client; it doesn't interpret them. They are deliberately a separate namespace from the OIDC
user-attribute scopes, which are never granted to a machine client.

## Audit and revocation

Every request to the grant, issued or refused, is logged as
`openid_connect_client_credentials_token` with the client, audience, scopes, token `jti`,
lifetime and OAuth error code. Secrets, assertions and tokens are never logged. This is the
audit trail.

In the pilot, removing the client from `client_credentials_clients`, deactivating it, or
removing its certificate stops new tokens at once. Tokens already issued expire within
`client_credentials_token_ttl_seconds`.

## Guidance for resource servers

A resource server accepting a machine token should:

1. fetch and cache the JWKS from the `jwks_uri` in discovery and verify the signature (RS256);
2. require header `typ` = `at+jwt`, so an ID token can't be passed off as an access token;
3. require `iss` = the Login.gov issuer and `aud` = its own audience identifier;
4. check `exp` and `nbf`, with a small clock-skew allowance;
5. authorize on `client_id` and `scope`, never on the presence of a token alone.

## Follow-ups

- Registration in the partner portal (identity-dashboard), with the client's scopes and
  audiences stored on the service provider record rather than in config.
- Ownership of machine clients by an agency team, and certificate rotation in the portal.
- Token introspection ([RFC 7662][rfc7662]) and a revocation list, for revoking a token before
  it expires.
- Interagency agreement terms covering machine access.
- A published guide for relying parties verifying machine tokens, and JWKS caching and
  audience-naming guidance.
- Sender-constrained machine tokens (DPoP or mTLS), so a leaked token can't be replayed.

[rfc6749-4.4]: https://www.rfc-editor.org/rfc/rfc6749#section-4.4
[rfc6749-5.2]: https://www.rfc-editor.org/rfc/rfc6749#section-5.2
[rfc7523]: https://www.rfc-editor.org/rfc/rfc7523
[rfc7662]: https://www.rfc-editor.org/rfc/rfc7662
[rfc8707]: https://www.rfc-editor.org/rfc/rfc8707
[rfc9068]: https://www.rfc-editor.org/rfc/rfc9068
