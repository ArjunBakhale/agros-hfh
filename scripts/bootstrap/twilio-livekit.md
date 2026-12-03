# Configure secure staging telephony

Use an isolated Twilio account or subaccount and the approved LiveKit staging project. Complete the [cloud setup](../../docs/CLOUD_SETUP.md) through the active agent's synthetic room test first. Use Twilio CLI 7.3.0 and LiveKit CLI 2.20.1. Run from the repository root, serially. The three scripts below inspect remote state on every invocation. Add `--apply` only for the approved change. After a failed command, rerun its preview to distinguish a completed operation from one that needs retrying.

1. **Manual account step.** Sign in with MFA, set the destination country restrictions, confirm contractual eligibility and manually select or purchase the dedicated voice number. Agree to one inbound and one outbound test using a consenting staff endpoint. Use Twilio's current signaling CIDRs for the selected edges. Obtain the SIP hostname from the selected LiveKit project. Keep test numbers, SIDs and credentials outside Git and logs. [Twilio SIP IP addresses](https://www.twilio.com/docs/sip-trunking/ip-addresses)
2. **Operator input.** Set `TWILIO_PROFILE`, `TWILIO_ACCOUNT_SID`, `NUMBER_SID`, `TEST_DID`, `LAB_CALLER`, `LIVEKIT_PROJECT`, `LIVEKIT_PROJECT_ID`, `LIVEKIT_SIP_HOST`, `TRUNK_DOMAIN` and `TWILIO_CIDRS_JSON` in the operator terminal. The SIP host has no scheme or path. The termination domain is a unique name ending in `.pstn.twilio.com`. Both phone numbers use E.164 format. Configure the local Twilio profile using `twilio profiles:create` if needed.
3. **Automated staging step.** Create or reuse one matching secure Elastic SIP trunk. The script checks the profile/account pair, enables TLS/SRTP for a new trunk, requires recording mode `do-not-record` and verifies the sole origination URL points to this LiveKit SIP host using TLS.

   ```sh
   python3 scripts/bootstrap/twilio-staging.py trunk
   python3 scripts/bootstrap/twilio-staging.py trunk --apply
   ```

4. **Credential setup.** In the selected Twilio trunk → Termination → Authentication, create or reuse a dedicated Credential List. Store a generated SIP username and password in the approved operator secret store, add the credential and attach the list. Set `CREDENTIAL_LIST_SID` and `SIP_USER`. Keep the account Auth Token separate. Confirm Voice Geo Permissions allows only the test country. [Twilio Elastic SIP Trunking](https://www.twilio.com/docs/sip-trunking)
5. **Automated staging step.** Reconcile the number- and caller-restricted LiveKit inbound trunk, TLS outbound trunk and dispatch rule bound to the inbound trunk. Outbound creation reads the password from a hidden prompt and sends it over stdin. Existing settings must match. A changed write-only SIP password requires intentional rotation on both vendors. Verify both trunk IDs, the dispatch agent name, recording setting and call destination before binding the number.

   ```sh
   python3 scripts/bootstrap/sip-staging.py
   python3 scripts/bootstrap/sip-staging.py --apply
   python3 scripts/bootstrap/twilio-staging.py bind
   python3 scripts/bootstrap/twilio-staging.py bind --apply
   ```

   A number attached to another trunk or a custom voice application requires separate review. The scripts report routing conflicts and preserve the existing resources. Do not resolve a conflict by clearing the number's routing automatically. [LiveKit Twilio setup](https://docs.livekit.io/telephony/start/providers/twilio/)

6. **Approved staff test.** From the consented endpoint, call the staging number, ask a synthetic education question, request follow-up and say goodbye. Open the call detail page and verify worker completion. For the single outbound test, use the verified outbound trunk ID. Keep CLI output private. A timeout can occur after dialing starts. Inspect carrier and room status before considering a retry.

   ```sh
   lk --project "$LIVEKIT_PROJECT" sip participant create --trunk "$OUTBOUND_ID" --from "$TEST_DID" --to "$LAB_CALLER" --identity synthetic-caller --room "demo-$(uuidgen)" --agent-name agros-education --wait
   ```

Record only pass/fail and opaque call IDs. Check session closure, synthetic event processing, absence of recording and transcript storage, and redacted application logs. Twilio may retain carrier call-detail metadata even when recording is disabled.
