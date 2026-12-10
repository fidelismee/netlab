#!/bin/bash
# Step 7: answer questions from /openapi.json alone, then use the site filter.
A=http://api:8000
curl -s $A/openapi.json > /tmp/openapi.json
python3 - <<'PY'
import json
d = json.load(open("/tmp/openapi.json"))
p = d["paths"]
lim = [x for x in p["/api/v1/devices"]["get"]["parameters"] if x["name"] == "limit"][0]
print("largest devices limit:", lim["schema"]["maximum"], "(default", str(lim["schema"]["default"]) + ")")
print("methods on /api/v1/acl/entries/{id}:", [m.upper() for m in p["/api/v1/acl/entries/{id}"] if m != "parameters"])
ik = [x for x in p["/api/v1/acl/entries"]["post"]["parameters"] if x["name"] == "Idempotency-Key"][0]
print("Idempotency-Key:", ik["description"])
site = [x for x in p["/api/v1/devices"]["get"]["parameters"] if x["name"] == "site"][0]
print("site filter:", site["schema"], "-", site["description"])
PY
TOKEN=$(curl -s -X POST $A/api/v1/auth/token -H 'Content-Type: application/json' -d "{\"username\": \"$VIEWER_USERNAME\", \"password\": \"$VIEWER_PASSWORD\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
echo; echo '$ curl -si "http://api:8000/api/v1/devices?site=penang&limit=50" -H "Authorization: Bearer $TOKEN"'
curl -si "$A/api/v1/devices?site=penang&limit=50" -H "Authorization: Bearer $TOKEN" | python3 -c '
import sys, json
raw = sys.stdin.read(); head, body = raw.split("\r\n\r\n", 1)
print("\n".join(l for l in head.splitlines() if l.startswith(("HTTP", "X-Total-Count"))))
d = json.loads(body)
for x in d["items"][:5]: print(" ", x["name"], x["mgmt_ip"], x["model"])
print("  ...", len(d["items"]), "on this page; next:", d["next"])'
