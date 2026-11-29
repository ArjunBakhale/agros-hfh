# Secure Twilio ↔ LiveKit SIP bootstrap

These actions change the selected provider project and can incur charges. Use a synthetic staging project with an operator-owned test destination. Confirm signatures, account scope, geography, consent and spend authorization in [cloud setup](../../docs/CLOUD_SETUP.md) first. All shell examples assume Bash, jq, Twilio CLI and LiveKit CLI 2.20.1. Never enable shell tracing.

1. **MANUAL LEGAL/ACCOUNT STEP** — Manually assign the staging number and confirm both vendor accounts. Set `TEST_DID` to that number in E.164 format and `NUMBER_SID` to its Twilio SID. Set `LIVEKIT_SIP_HOST` to the SIP endpoint from the selected LiveKit project, `TRUNK_DOMAIN` to a unique Twilio termination hostname ending in .pstn.twilio.com, and `LIVEKIT_PROJECT` to the staging alias.
2. **AUTOMATABLE TECHNICAL STEP** — List existing trunks and bindings before creating anything. Reuse matching resources on subsequent runs. Create the Elastic SIP trunk and add the LiveKit origination URI. Capture the returned trunk SID as `TRUNK_SID`. In Twilio trunk General settings confirm **Secure Trunking enabled** and **Call Recording → Do Not Record** before binding a number.

   ```sh
   twilio api trunking v1 trunks list
   twilio api trunking v1 trunks create --friendly-name agros-staging --domain-name "$TRUNK_DOMAIN" --secure
   twilio api trunking v1 trunks origination-urls create --trunk-sid "$TRUNK_SID" --friendly-name livekit-staging --sip-url "sip:$LIVEKIT_SIP_HOST;transport=tls" --weight 1 --priority 1 --enabled
   twilio api trunking v1 trunks phone-numbers create --trunk-sid "$TRUNK_SID" --phone-number-sid "$NUMBER_SID"
   ```

3. **AUTOMATABLE TECHNICAL STEP** — Create a number-scoped inbound trunk. Set `TWILIO_CIDRS_JSON` to a reviewed JSON array of current Twilio signaling ranges for the enabled edge(s), and `LAB_CALLER` to the consenting test endpoint. Check both are populated. Keep allowed addresses and allowed calling numbers restricted. No caller identifiers belong in committed JSON or room metadata.

   ```sh
   : "${TEST_DID:?}" "${LAB_CALLER:?}" "${TWILIO_CIDRS_JSON:?}"
   jq -en --argjson ips "$TWILIO_CIDRS_JSON" '$ips|length>0' >/dev/null
   jq -n --arg did "$TEST_DID" --arg caller "$LAB_CALLER" --argjson ips "$TWILIO_CIDRS_JSON" '{trunk:{name:"agros-staging-in",numbers:[$did],allowed_numbers:[$caller],allowed_addresses:$ips,media_encryption:"SIP_MEDIA_ENCRYPT_REQUIRE"}}' | lk --project "$LIVEKIT_PROJECT" sip inbound create -
   ```

4. **AUTOMATABLE TECHNICAL STEP** — Set `INBOUND_ID` to the returned ST_ identifier. Create a rule bound only to that trunk. Randomized **callee** rooms use the lab's called number and a random suffix, avoiding the default individual-room behavior that includes the caller's number. A static room could connect unrelated callers together.

   ```sh
   jq -n --arg trunk "$INBOUND_ID" '{dispatch_rule:{name:"agros-staging-education",trunk_ids:[$trunk],hide_phone_number:true,rule:{dispatch_rule_callee:{room_prefix:"demo-",randomize:true}},room_config:{agents:[{agent_name:"agros-education"}]}}}' | lk --project "$LIVEKIT_PROJECT" sip dispatch create -
   ```

5. **AUTOMATABLE TECHNICAL STEP** — In the Twilio staging trunk's Termination settings attach a dedicated Credential List under Authentication. Add a random SIP username and password using a secret manager, separate from the Twilio Auth Token. Limit permitted destinations in Voice Geo Permissions. Set `SIP_USER` locally and read the password without command-line arguments. This example passes a credential as input to jq through stdin; it is not saved in a JSON file.

   ```sh
   read -rsp 'Staging SIP password: ' sip_password
   printf '%s' "$sip_password" | jq -Rs --arg did "$TEST_DID" --arg host "$TRUNK_DOMAIN" --arg user "$SIP_USER" '{trunk:{name:"agros-staging-out",address:$host,numbers:[$did],auth_username:$user,auth_password:.,transport:"SIP_TRANSPORT_TLS",media_encryption:"SIP_MEDIA_ENCRYPT_REQUIRE"}}' | lk --project "$LIVEKIT_PROJECT" sip outbound create -
   unset sip_password
   ```

6. **MANUAL LEGAL/ACCOUNT STEP** — For inbound testing, call the staging DID from the approved lab endpoint. Ask about the demonstration, request follow-up and say goodbye. Check the synthetic detail page. Confirm the room closed and the project has no retained audio/transcript. For an explicitly approved paid outbound test, set `OUTBOUND_ID` to the ST_ identifier just created. Run once and confirm the consenting endpoint answers.

   ```sh
   lk --project "$LIVEKIT_PROJECT" sip participant create --trunk "$OUTBOUND_ID" --from "$TEST_DID" --to "$LAB_CALLER" --identity synthetic-caller --room "demo-$(uuidgen)" --agent-name agros-education --wait
   ```

   Inspect metadata in each vendor console privately. A disabled audio recording setting does not remove carrier call-detail records. Record only pass/fail, opaque correlation IDs and operator approval in the pilot evidence.

Vendor references: [Twilio Elastic SIP Trunking](https://www.twilio.com/docs/sip-trunking), [Twilio IP addresses](https://www.twilio.com/docs/sip-trunking/ip-addresses), [LiveKit Twilio setup](https://docs.livekit.io/telephony/start/providers/twilio/), [secure trunking](https://docs.livekit.io/telephony/features/secure-trunking/), [dispatch Rules](https://docs.livekit.io/telephony/accepting-calls/dispatch-rule/).
