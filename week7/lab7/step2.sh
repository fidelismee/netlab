#!/bin/bash
A=http://api:8000/api/v1
TOKEN=$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
VIEWER=$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$VIEWER_USERNAME\", \"password\": \"$VIEWER_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
H="Authorization: Bearer $TOKEN"; J='Content-Type: application/json'
run() { echo "\$ $1"; eval "$1"; echo; echo "----"; sleep 0.3; }
run "curl -si $A/vlans/77 -H \"\$H\""
run "curl -si -X POST $A/vlans/10 -H \"\$H\" -H '$J' -d '{\"name\": \"users\"}'"
run "curl -si -X POST $A/vlans -H \"\$H\" -H '$J' -d '{\"id\": 30, \"name\": guest}'"
run "curl -si -X PUT $A/vlans/5000 -H \"\$H\" -H '$J' -d '{\"name\": \"toobig\"}'"
run "curl -si -X POST $A/vlans -H \"\$H\" -H '$J' -d '{\"id\": 10, \"name\": \"users\"}'"
run "curl -si -X PUT $A/vlans/30 -H \"Authorization: Bearer \$VIEWER\" -H '$J' -d '{\"name\": \"guests\"}'"
echo '$ for i in $(seq 10); do curl -s -o /dev/null -w "%{http_code} " $A/vlans -H "$H"; done'
for i in $(seq 10); do curl -s -o /dev/null -w "%{http_code} " $A/vlans -H "$H"; done; echo
