#!/bin/bash
# Step 4: retry_safe.py, chaos still losing half the responses. One change per run expected.
A=http://api:8000/api/v1
echo '$ curl -s http://api:8000/api/v1/lab/chaos'; curl -s $A/lab/chaos; echo
curl -s -X DELETE $A/lab/audit
export LAB_API_TOKEN=$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
for run in 1 2 3 4; do echo "== run $run: python3 retry_safe.py 1945"; python3 retry_safe.py 1945; sleep 1; done
echo '$ curl -s http://api:8000/api/v1/lab/audit'; curl -s $A/lab/audit
echo '$ curl -s -X PUT http://api:8000/api/v1/lab/chaos -d {}'; curl -s -X PUT $A/lab/chaos -H 'Content-Type: application/json' -d '{}'
