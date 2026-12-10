#!/bin/bash
# E3: produce the four evidence files. Run on the laptop, from week7/, with the credentials
# already in the environment (never in this file):
#     export LAB_USERNAME=... LAB_PASSWORD=...
#     bash evidence/run_evidence.sh
# Each experiment restarts the API fresh, exactly as in Step 0, then runs sync.py in the client container.
set -u
export MSYS_NO_PATHCONV=1   # Git Bash on Windows: don't rewrite /lab into a Windows path
LAB="${LAB_DIR:-$PWD}"
: "${LAB_USERNAME:?export LAB_USERNAME first}" "${LAB_PASSWORD:?export LAB_PASSWORD first}"

fresh_api() {  # extra labapi.py options, e.g. --token-ttl 3 --rate 2
  docker rm -f api >/dev/null 2>&1
  docker run -d --name api --network apilab -v "$LAB:/lab" -w /lab python:3.12 python3 labapi.py --id 1945 "$@" >/dev/null
  sleep 2
  docker logs api
}
in_client() {  # run a shell line in the client, credentials passed through from this environment
  docker exec -e LAB_USERNAME -e LAB_PASSWORD client bash -c "$1"
}
show() { echo; echo "\$ $1"; in_client "$1"; }
A=http://api:8000/api/v1
CHAOS='{"lose_responses": 0.3, "errors_503": 0.2}'

{ echo "### dry-run.txt — sync.py --dry-run against a fresh API, then the audit: no writes"; date -u
  fresh_api
  show "python3 -u sync.py intent.yaml --dry-run"
  show "curl -s $A/lab/audit"
} > evidence/dry-run.txt 2>&1

{ echo "### apply.txt — fresh API, chaos on, one run of sync.py, then audit and state"; date -u
  fresh_api
  show "curl -s -X PUT $A/lab/chaos -H 'Content-Type: application/json' -d '$CHAOS'"
  show "python3 -u sync.py intent.yaml"
  show "curl -s $A/lab/audit"
  show "curl -s $A/vlans -H \"Authorization: Bearer \$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d \"{\\\"username\\\": \\\"\$LAB_USERNAME\\\", \\\"password\\\": \\\"\$LAB_PASSWORD\\\"}\" | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"token\"])')\" --retry 5 --retry-all-errors"
  show "curl -s $A/acl/entries -H \"Authorization: Bearer \$(curl -s -X POST $A/auth/token -H 'Content-Type: application/json' -d \"{\\\"username\\\": \\\"\$LAB_USERNAME\\\", \\\"password\\\": \\\"\$LAB_PASSWORD\\\"}\" | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"token\"])')\" --retry 5 --retry-all-errors"
} > evidence/apply.txt 2>&1

{ echo "### second-run.txt — same API as apply.txt, chaos still on: run sync.py again"; date -u
  show "curl -s $A/lab/chaos"
  show "curl -s $A/lab/audit | python3 -c 'import json,sys; print(\"audit writes before:\", json.load(sys.stdin)[\"writes\"])'"
  show "python3 -u sync.py intent.yaml"
  show "curl -s $A/lab/audit | python3 -c 'import json,sys; print(\"audit writes after:\", json.load(sys.stdin)[\"writes\"])'"
} > evidence/second-run.txt 2>&1

{ echo "### expiry.txt — fresh API, tokens last 3 s, 2 requests/s: sync.py must log in again and converge"; date -u
  fresh_api --token-ttl 3 --rate 2
  show "python3 -u sync.py intent.yaml"
  show "curl -s $A/lab/audit"
  show "python3 -u sync.py intent.yaml"
} > evidence/expiry.txt 2>&1
echo done
