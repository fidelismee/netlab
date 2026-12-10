#!/bin/bash
# Step 3: idempotency by hand. Each change twice; then the audit.
A=http://api:8000/api/v1
TOKEN=$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
H="Authorization: Bearer $TOKEN"; J='Content-Type: application/json'
ACL='{"action": "deny", "src": "10.45.30.0/24", "dst": "10.45.20.0/24", "protocol": "tcp", "port": 22, "description": "guests-no-ssh"}'
st() { curl -s -o /dev/null -D - "$@" | grep -iE '^(HTTP|Idempotent-Replayed)' | tr -d '\r' | tr '\n' ' '; echo; sleep 0.3; }
for n in 1 2; do echo -n "PUT vlans/30 #$n: ";    st -X PUT $A/vlans/30 -H "$H" -H "$J" -d '{"name": "guests"}'; done
for n in 1 2; do echo -n "DELETE vlans/99 #$n: "; st -X DELETE $A/vlans/99 -H "$H"; done
for n in 1 2; do echo -n "POST acl #$n: ";        st -X POST $A/acl/entries -H "$H" -H "$J" -d "$ACL"; done
for n in 1 2; do echo -n "POST acl + Idempotency-Key guests-no-ssh-1 #$n: "; st -X POST $A/acl/entries -H "$H" -H "$J" -H 'Idempotency-Key: guests-no-ssh-1' -d "$ACL"; done
echo; echo '$ curl -s http://api:8000/api/v1/lab/audit'; curl -s $A/lab/audit
