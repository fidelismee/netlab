#!/bin/bash
# Step 4: retry_naive.py with half of all write responses lost.
A=http://api:8000/api/v1
curl -s -X PUT $A/lab/chaos -H 'Content-Type: application/json' -d '{"lose_responses": 0.5}'; echo
curl -s -X DELETE $A/lab/audit
export LAB_API_TOKEN=$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
for run in 1 2 3; do echo "== run $run: python3 retry_naive.py 1945"; python3 retry_naive.py 1945; sleep 1; done
echo '$ curl -s http://api:8000/api/v1/lab/audit'; curl -s $A/lab/audit | python3 -c 'import json,sys; d=json.load(sys.stdin); print("writes:", d["writes"]); [print(" ", i["seq"], i["method"], i["change"]) for i in d["items"]]'
