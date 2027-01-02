# Differences from OpenID Connect

This page lists where Login.gov differs from [OpenID Connect Core 1.0](https://openid.net/specs/openid-connect-core-1_0.html), and what we suggest doing about each difference.

**These are not results from the OpenID Foundation's conformance suite.** Nobody has recorded a run of the suite yet. We found these differences by reading the standard and sending requests to the application in [`standard_differences_spec.rb`](../spec/requests/openid_connect/standard_differences_spec.rb). The suite checks more than we did, so expect it to find others. [How to run it](#run-the-conformance-suite) is below.

## Differences

"Fix" means change Login.gov to follow the standard. "Keep" means the difference is deliberate. "Document" means tell partners about it in the developer guide. These are suggestions until someone on the team agrees to them.

| | What the standard says | What Login.gov does | Suggestion |
| --- | --- | --- | --- |
| D1 | `acr_values` is optional ([3.1.2.1][auth-request]). | Refuses a request without it. | **Fix.** Use the app's own settings, as a SAML request without it does. |
| D2 | `state` is recommended and `nonce` is optional for this flow ([3.1.2.1][auth-request]). | Requires both. | **Keep.** They protect the person's sign-in. Document it. |
| D3 | Sets no minimum length for `state` or `nonce`. | Requires at least 22 characters. | **Keep.** Document it. The suite sends 10 characters, so a run needs [a local change](#3-relax-two-rules-for-the-run). |
| D4 | `prompt=none` must be supported. If the person has to do something, the answer is an error such as `login_required` ([3.1.2.1][auth-request], [3.1.2.6][auth-error], [15.1][mandatory]). | Refuses it with `invalid_request`. | **Fix.** Answering `login_required` every time would be a small first step. |
| D5 | `prompt=login` must be supported ([15.1][mandatory]). | Refuses it unless the app has it turned on. | **Document.** |
| D6 | `prompt` can be a list, and `consent` is one of its values ([3.1.2.1][auth-request]). | Accepts one value: `select_account`, or `login` or `create` for apps that have them turned on. | **Document.** |
| D7 | `max_age` must be enforced ([3.1.2.1][auth-request], [15.1][mandatory]). | Ignores it. | **Fix.** Until then, a partner can compare `auth_time` in the ID token with the age it asked for. |
| D8 | The authorization endpoint must accept `POST` ([3.1.2.1][auth-request]). | Answers 404. | **Fix.** |
| D9 | The userinfo endpoint must accept `POST` ([5.3][userinfo]). | Answers 404. | **Fix.** |
| D10 | A server that doesn't support `request` or `request_uri` must answer `request_not_supported` or `request_uri_not_supported` ([6.1][request], [6.2][request-uri]). | Ignores them and continues. | **Fix.** |
| D11 | Token errors use codes such as `invalid_grant`, `invalid_client` and `unsupported_grant_type` ([3.1.3.4][token-error]). | Puts a sentence in `error` in most cases. | **Fix.** Put the code in `error` and the sentence in `error_description`. Partners may be matching the sentence, so tell them first. |
| D12 | A refused userinfo request has a `WWW-Authenticate` header ([5.3.3][userinfo-error]). | Sends it only for DPoP errors. | **Fix.** |
| D13 | The error for a `response_type` the server doesn't support is `unsupported_response_type` ([RFC 6749, 4.1.2.1][oauth-error]). | Answers `invalid_request`. | **Fix.** |

Client secrets are left out of the table. Login.gov accepts `private_key_jwt` or PKCE, and its discovery document says it supports `private_key_jwt`. The suite's basic certification plan tests client secrets, so Login.gov can't pass that plan as it is.

[auth-request]: https://openid.net/specs/openid-connect-core-1_0.html#AuthRequest
[auth-error]: https://openid.net/specs/openid-connect-core-1_0.html#AuthError
[mandatory]: https://openid.net/specs/openid-connect-core-1_0.html#ServerMTI
[userinfo]: https://openid.net/specs/openid-connect-core-1_0.html#UserInfo
[userinfo-error]: https://openid.net/specs/openid-connect-core-1_0.html#UserInfoError
[request]: https://openid.net/specs/openid-connect-core-1_0.html#RequestObject
[request-uri]: https://openid.net/specs/openid-connect-core-1_0.html#RequestUriParameter
[token-error]: https://openid.net/specs/openid-connect-core-1_0.html#TokenErrorResponse
[oauth-error]: https://www.rfc-editor.org/rfc/rfc6749#section-4.1.2.1

## What we checked that follows the standard

- `display`, `ui_locales`, `claims_locales`, `login_hint`, `id_token_hint`, unknown parameters and unknown scopes don't cause an error.
- A `redirect_uri` that isn't registered gets an error page, not a redirect.
- A code works once. The token response has `Cache-Control: no-store`.
- The ID token has the required claims and `auth_time`, and its `sub` is the same as in userinfo.
- The discovery document has the required fields, and its `issuer` is the one in ID tokens.

## Keep this list right

The spec runs with the other specs on every pull request. Each difference has an example with the same number. When a change removes a difference, its example fails: move it to the "follows the standard" group and update the table. The spec can't find differences that nobody has listed. That needs the suite.

## Run the conformance suite

These steps come from the suite's [instructions](https://gitlab.com/openid/conformance-suite/-/wikis/Developers/Build-&-Run) and source code. **Nobody has tried them with Login.gov yet.** Correct this page when you do. Everything runs on your computer. Don't use the hosted version with anything but a test app and test accounts.

You need Docker with the Compose plugin, and a working [local setup](local-development.md).

### 1. Start Login.gov over HTTPS

The suite runs in a container and needs to reach your computer by the same name that your browser uses.

1. Add this line to `/etc/hosts`:

   ```
   127.0.0.1 host.docker.internal localhost.emobix.co.uk
   ```

2. In `config/application.yml`, under `development:`, set:

   ```yaml
   domain_name: host.docker.internal:3000
   ```

3. Start the application with `HOST=0.0.0.0 make run-https`. Check that <https://host.docker.internal:3000/.well-known/openid-configuration> loads, and that `issuer` starts with `https://host.docker.internal:3000`.

### 2. Add the test app

Add this to `config/service_providers.localdev.yml` under `development:`, then run `bin/rails db:seed`. Don't commit it.

```yaml
  'urn:gov:gsa:openidconnect:sp:conformance':
    agency_id: 2
    friendly_name: 'OpenID conformance suite'
    redirect_uris:
      - 'https://localhost.emobix.co.uk:8443/test/a/login-gov/callback'
      - 'https://localhost.emobix.co.uk:8443/test/a/login-gov/callback?dummy1=lorem&dummy2=ipsum'
    certs:
      - 'saml_test_sp'
    ial: 1
    pkce: false
    allow_prompt_login: true
```

Print the app's private key as a JSON Web Key. This is the sample key from this repository. Don't use a real one.

```sh
bin/rails runner 'key = OpenSSL::PKey::RSA.new(File.read("keys/saml_test_sp.key")); puts({ keys: [JWT::JWK.new(key, { alg: "RS256", use: "sig" }).export(include_private: true)] }.to_json)'
```

### 3. Relax two rules for the run

The suite sends no `acr_values`, and a `state` and `nonce` of 10 characters. Login.gov refuses such a request (D1 and D3), so without this change almost every test stops at the first step. Make it in `app/forms/openid_connect_authorize_form.rb`, and don't commit it:

```diff
-  RANDOM_VALUE_MINIMUM_LENGTH = 22
+  RANDOM_VALUE_MINIMUM_LENGTH = 10
```

```diff
   def initialize(params)
+    params = params.to_h.with_indifferent_access
+    params[:acr_values] ||= Saml::Idp::Constants::IAL_AUTH_ONLY_ACR
```

Record D1 and D3 as failures even though the run doesn't show them.

### 4. Start the suite

In an empty folder outside this repository:

```sh
curl -O https://gitlab.com/openid/conformance-suite/-/raw/master/docker-compose-prebuilt.yml
IMAGE_TAG=<version> docker compose -f docker-compose-prebuilt.yml up
```

Choose a version from the [suite's releases](https://gitlab.com/openid/conformance-suite/-/releases) and write it down with the results. On Linux, also add `extra_hosts: ['host.docker.internal:host-gateway']` to the `server` service.

### 5. Run the plan

1. Open <https://localhost.emobix.co.uk:8443/> and create a test plan.
2. Choose "OpenID Connect Core: Comprehensive Authorization server test" (`oidcc-test-plan`). It lets you choose how the app authenticates. The certification plans don't.
3. Choose `private_key_jwt`, response type `code`, response mode `default`, and a static client.
4. Use this configuration, with the key from step 2 in place of `<jwks>`:

   ```json
   {
     "alias": "login-gov",
     "description": "Login.gov, local",
     "server": {
       "discoveryUrl": "https://host.docker.internal:3000/.well-known/openid-configuration"
     },
     "client": {
       "client_id": "urn:gov:gsa:openidconnect:sp:conformance",
       "jwks": <jwks>
     }
   }
   ```

5. Run each test and sign in with a local test account when it opens a browser window. Use a private window for the tests that say to start signed out.

### 6. Record the results

Add the date, the commit, the suite version and the plan to this page. Add a row for each failure and warning that isn't in the table. Then undo steps 1 to 3 and run `docker compose -f docker-compose-prebuilt.yml down`.
