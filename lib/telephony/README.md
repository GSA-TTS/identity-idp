# Telephony: EUM SMS sending

SMS can be sent through AWS End User Messaging (EUM) `SendTextMessage`
(`Aws::PinpointSMSVoiceV2`) instead of Pinpoint `SendMessages`, one region at a
time. EUM sends carry a configuration set, so delivery events flow to the
configuration set's event destination. EUM is **off by default**; no environment
enables it in this repository.

Voice still uses `Aws::PinpointSMSVoice`, and phone lookup (`phone_info`) still
uses Pinpoint `PhoneNumberValidate`, in every mode.

## Configuration

The `pinpoint` telephony adapter is unchanged. Each entry in the ordered
`pinpoint_sms_configs` JSON array can opt in with two fields:

```json
{
  "region": "us-west-2",
  "api": "eum",
  "configuration_set_name": "identitysandbox-gov"
}
```

This is a fragment: add the two fields to the existing regional entry and keep its
`application_id`, `credential_role_arn` and origination settings, which phone
lookup and rollback still need.

- `api` defaults to `pinpoint`. Unknown values fail at boot.
- `api: "eum"` requires a valid `configuration_set_name`. A configuration set
  name without `api: "eum"` does nothing.
- Regions are independent; a mixed list (EUM west, Pinpoint east) is supported.

Origination selection is unchanged (country sender ID, then country long-code
pool, then country short code, then default short code), and the chosen value is
passed as `OriginationIdentity`. EUM accepts an E.164 number, a phone number,
sender ID or pool ID, or an ARN; confirm each configured value is one of these
and is active in the sending region.

The app stores display-formatted numbers such as `+1 202-555-0100`. Pinpoint
accepted these; EUM rejects them, so the EUM sender normalizes the destination to
E.164 with `Phonelib`.
Destinations that cannot normalize to E.164 shape return a recipient failure
without calling AWS. This does not require numbering-plan validity in local
metadata, which can lag newly allocated numbers.

### Protect

Because every EUM send passes a configuration set, EUM applies the
**configuration set's** Protect association rather than the account default
Protect configuration. Check the association before enabling a region. In SMS
sandbox, `identitysandbox-gov` allows all countries while the account default
allows only the US. This code does not manage Protect.

## Responses and errors

`success: true` with `delivery_status: SUCCESSFUL` means EUM **accepted** the
message. Delivery is reported later through configuration-set events, and
`status_message` says so. EUM responses add `api: "eum"` and, for recognized
failures, an allowlisted `api_error_reason`.

| EUM outcome | `delivery_status` | Error class |  region failover? |
|---|---|---|---|
| Accepted (message ID) | `SUCCESSFUL` | — | — |
| `ConflictException` `DESTINATION_PHONE_NUMBER_OPTED_OUT` | `PERMANENT_FAILURE` | `OptOutError` | No |
| `ConflictException` Protect block reasons | `PERMANENT_FAILURE` | `PermanentFailureError` | No |
| `ValidationException` whose fields are only the destination number, with a recipient reason (`CANNOT_PARSE`, `FIELD_VALIDATION_FAILED`, `INVALID_PARAMETER`) | `PERMANENT_FAILURE` | `PermanentFailureError` | No |
| `ThrottlingException`, `ServiceQuotaExceededException` | `THROTTLED` | `RateLimitedError` | Yes |
| `InternalServerException`, or any other response with a status of 500 or higher | `TEMPORARY_FAILURE` | `TemporaryFailureError` | Yes |
| Destination cannot normalize to E.164 shape | `PERMANENT_FAILURE` | `PermanentFailureError` | No |
| Any other validation or conflict, access denied, resource not found, missing origination identity, missing message ID | `UNKNOWN_FAILURE` | `UnknownFailureError` | No |
| Connection establishment failure (`Net::OpenTimeout`, `Errno::ECONNREFUSED`, `SocketError`) | `TEMPORARY_FAILURE` | `TemporaryFailureError` | Yes |
| Other network error, including read/write timeout, connection reset or TLS error | `UNKNOWN_FAILURE` | `UnknownFailureError` | No |

- Configuration problems map to `UNKNOWN_FAILURE`, not `PERMANENT_FAILURE`, so
  they stay visible to the `pinpoint-telephony-sms-failed-other` metric filter,
  which excludes permanent failures.
- Error messages keep the `Pinpoint Error: <status> - <code>` format, and opt-out
  keeps `OptOutError`, so existing callers and the SMS opt-in redirect work as
  before.
- SDK retries are disabled in legacy, standard and adaptive modes using
  `retry_limit: 0` and `max_attempts: 1`. Only the connection-establishment
  errors listed above permit network failover to the next configured region
  (EUM or Pinpoint). `SendTextMessage` has no idempotency token, so ambiguous
  network failures stop (the message may already have been accepted). Failover after a
  server error can duplicate an SMS.
- Logs exclude phone numbers, message bodies and raw SDK error text. The SDK log
  formatter omits request parameters, and `status_message` is digit-masked.

## Opt-out and opt-in

No change is needed. A STOP reply adds the number to both the SNS opt-out list
and the EUM `Default` opt-out list, and SNS `OptInPhoneNumber` (used by
`OptOutManager` from the SMS opt-in page) removes it from both. This was verified
in SMS sandbox, and prod CloudTrail shows SNS calling EUM
`DescribeOptedOutNumbers` and `DeleteOptedOutNumber` for these requests. AWS does
not document this coupling.

Opting in again is limited to once per number every 30 days.

## Enabling a region

1. In the SMS account and region, confirm the configuration set and its event
   destination, its Protect association, that each configured origination
   identity is active, and that `idp-pinpoint` allows `sms-voice:SendTextMessage`.
2. Save the current `pinpoint_sms_configs` value, then add `api` and
   `configuration_set_name` to that region's entry only.
3. Send one SMS through a normal app flow. Check the telephony log for
   `api: "eum"` and a message ID, then find the delivery events for that message
   ID in `/aws/lambda/eum_sms_voice_event_logger`:

   ```text
   fields @timestamp, messageId, eventType, isFinal, isoCountryCode, messageStatus
   | filter messageId = '<message-id>'
   | sort @timestamp asc
   ```

   Carrier outcomes can take up to 72 hours.

**Rollback:** restore the saved `pinpoint_sms_configs` value (or remove `api`)
and restart. Delivery events for messages already sent can still arrive.

Before enabling EUM in prod, also check:

- **Protect:** the prod configuration set's Protect association must not be more
  permissive than the current account default.
- **SOC:** delivery events reach the SOC in EUM format, because Pinpoint-format
  events stop for EUM sends.
- **Monitoring:** the existing Pinpoint SMS error alarms read `AWS/Pinpoint`
  metrics and will not see EUM sends. Add an EUM `send_text_message` latency
  metric (log pattern
  `[service="Aws::PinpointSMSVoiceV2::Client", status, response_time_seconds, retries, operation=send_text_message, error]`).
- **Origination types:** sandbox testing covered a US 10DLC number only. Short
  codes, toll-free numbers, Canadian two-way numbers and sender IDs in prod have
  not been exercised.

## References

- [SendTextMessage](https://docs.aws.amazon.com/pinpoint/latest/apireference_smsvoicev2/API_SendTextMessage.html)
- [Sender IDs](https://docs.aws.amazon.com/sms-voice/latest/userguide/sender-id.html)
- [Opt-out lists](https://docs.aws.amazon.com/sms-voice/latest/userguide/opt-out-list.html)
- [Protect configurations](https://docs.aws.amazon.com/sms-voice/latest/userguide/protect-configurations.html)
- [SNS SMS opt-out management](https://docs.aws.amazon.com/sns/latest/dg/sms_manage.html)
