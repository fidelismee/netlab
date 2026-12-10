#!/bin/bash
# Steps 1-2: HTTP by hand and every status code on purpose. The token lives only in a shell variable.
A=http://api:8000/api/v1
echo '$ curl -i $A/vlans   (no token)'; curl -si $A/vlans; echo
TOKEN=$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
echo '$ curl -i $A/vlans -H "Authorization: Bearer $TOKEN"'; curl -si $A/vlans -H "Authorization: Bearer $TOKEN"
