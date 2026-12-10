"""Regression checks for Week 7 sync.py: intent validation and the create/change/delete plan."""
import copy
import sys
import unittest
from pathlib import Path

WEEK7 = Path(__file__).resolve().parent.parent / "week7"
sys.path.insert(0, str(WEEK7))

from sync import acl_entry, check_intent, idempotency_key, load_intent, make_plan, plan_size  # noqa: E402

FRESH_VLANS = {1: "default", 10: "users", 20: "servers", 99: "old-guest"}


def api_acl(intent, start=1):
    """The intent's ACL as the API would list it: with ids, in order."""
    return [{"id": n, **acl_entry(e)} for n, e in enumerate(intent["acl"], start)]


class IntentTests(unittest.TestCase):
    def setUp(self):
        self.intent = load_intent(WEEK7 / "intent.yaml")

    def test_own_intent_is_valid(self):
        self.assertEqual(check_intent(self.intent), [])
        self.assertEqual(self.intent["student_id_last4"], "1945")

    def test_rejects_bad_intents(self):
        cases = {
            "vlan 1": lambda i: i["vlans"].append({"id": 1, "name": "x"}),
            "duplicate vlan": lambda i: i["vlans"].append(dict(i["vlans"][0])),
            "bad name": lambda i: i["vlans"][0].update(name="has space"),
            "outside block": lambda i: i["acl"][0].update(src="10.7.0.0/16"),
            "host bits": lambda i: i["acl"][0].update(src="10.45.60.1/24"),
            "port on icmp": lambda i: i["acl"][0].update(port=7),
            "duplicate entry": lambda i: i["acl"].append(dict(i["acl"][0])),
            "too few vlans": lambda i: i.update(vlans=i["vlans"][:5]),
            "no deny": lambda i: i.update(acl=[e for e in i["acl"] if e["action"] == "permit"]),
        }
        for name, change in cases.items():
            bad = copy.deepcopy(self.intent)
            change(bad)
            self.assertTrue(check_intent(bad), name)


class PlanTests(unittest.TestCase):
    def setUp(self):
        self.intent = load_intent(WEEK7 / "intent.yaml")

    def test_fresh_api(self):
        plan = make_plan(FRESH_VLANS, [], self.intent)
        puts = {v["id"]: v["old"] for v in plan["vlan_put"]}
        self.assertEqual(puts, {10: "users", 30: None, 40: None, 50: None, 60: None})  # 20 is already right
        self.assertEqual([v["id"] for v in plan["vlan_delete"]], [99])
        self.assertEqual([c["position"] for c in plan["acl_create"]], [1, 2, 3, 4, 5, 6])

    def test_matching_api_plans_nothing(self):
        vlans = {1: "default", **{v["id"]: v["name"] for v in self.intent["vlans"]}}
        self.assertEqual(plan_size(make_plan(vlans, api_acl(self.intent, 7), self.intent)), 0)

    def test_vlan_1_is_never_deleted(self):
        plan = make_plan({1: "renamed-default"}, [], self.intent)
        self.assertNotIn(1, [v["id"] for v in plan["vlan_delete"]])

    def test_duplicates_and_strays_are_deleted_and_order_restored(self):
        acl = api_acl(self.intent)
        stray = {"id": 50, "action": "permit", "src": "10.45.0.0/16", "dst": "10.45.0.0/16",
                 "protocol": "any", "port": None, "description": "stray"}
        dup = dict(acl[1], id=51)
        current = acl[:2] + [dup, stray] + acl[2:]
        plan = make_plan({}, current, self.intent)
        self.assertEqual([e["id"] for e in plan["acl_delete"]], [51, 50])
        self.assertEqual(plan["acl_create"], [])

        swapped = [acl[1], acl[0]] + acl[2:]
        plan = make_plan({}, swapped, self.intent)
        kept = [acl_entry(e) for e in swapped if e not in plan["acl_delete"]]
        final = kept + [c["entry"] for c in plan["acl_create"]]
        self.assertEqual(final, [acl_entry(e) for e in self.intent["acl"]])

    def test_idempotency_keys(self):
        e = acl_entry(self.intent["acl"][0])
        self.assertEqual(idempotency_key("run1", 1, e), idempotency_key("run1", 1, e))  # retries: same key
        self.assertNotEqual(idempotency_key("run1", 1, e), idempotency_key("run2", 1, e))  # new run: new key
        self.assertNotEqual(idempotency_key("run1", 1, e), idempotency_key("run1", 2, e))


if __name__ == "__main__":
    unittest.main()
