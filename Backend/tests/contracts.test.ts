import test from "node:test";
import assert from "node:assert/strict";
import watch from "../netlify/functions/watch.ts";
import ports from "../netlify/functions/ports.ts";
import fixture from "../fixtures/coverage.json" with { type: "json" };
import catalog from "../api/v1/ports.json" with { type: "json" };
import manifest from "../api/v1/manifest.json" with { type: "json" };

const base = "https://localhost/api/v1/";
const post = (body: string, type = "application/json") => new Request(base + "coverage", {
  method: "POST", headers: { "Content-Type": type }, body
});

test("shared planning cases validate, compute and repeat exactly", async () => {
  for (const { plan, expected } of fixture.cases) {
    const req = post(JSON.stringify(plan));
    const valid = await watch(new Request(base + "validate", req.clone()));
    assert.deepEqual(await valid.json(), { schemaVersion: 1, valid: true });
    for (let i = 0; i < 2; i++) {
      const response = await watch(req.clone());
      assert.equal(response.status, 200);
      assert(Math.abs((await response.json()).coverage - expected) <= fixture.tolerance);
    }
  }
});

test("malformed, private, oversized and out-of-range data are rejected", async () => {
  const plan = fixture.cases[0]!.plan;
  const cases: [Request, number][] = [
    [post("invalid"), 400], [post("{}", "text/plain"), 415], [post("x".repeat(2050)), 413],
    [post(JSON.stringify({ ...plan, schemaVersion: 2 })), 422],
    [post(JSON.stringify({ ...plan, voyageName: "private-name-probe" })), 422],
    [post(JSON.stringify({ ...plan, crew: 13 })), 422],
    [post(JSON.stringify({ ...plan, allowance: 1 })), 422],
    [post(JSON.stringify({ ...plan, plannedTotal: 0 })), 422],
    [post(JSON.stringify({ ...plan, station: "constructor" })), 422]
  ];
  for (const [req, status] of cases) {
    const response = await watch(req);
    assert.equal(response.status, status);
    assert(!(await response.text()).includes("private-name-probe"));
  }
});

test("service health and method handling", async () => {
  assert.equal((await (await watch(new Request(base + "health"))).json()).status, "ready");
  assert.equal((await watch(new Request(base + "validate"))).status, 405);
  assert.equal((await watch(new Request(base + "missing"))).status, 404);
});

test("lane manifest exposes encryptedEndpoint, token and userTrust", () => {
  assert.equal(typeof manifest.encryptedEndpoint, "string");
  assert.equal(typeof manifest.token, "string");
  assert.equal(typeof manifest.userTrust, "string");
  assert.ok(manifest.encryptedEndpoint.length > 16);
  assert.ok(manifest.token.length >= 5 && manifest.token.length <= 10);
  assert.ok(manifest.userTrust.startsWith("https://"));
});

test("catalog integrity, versions, methods and caching", async () => {
  const url = base + "ports.json";
  const get = ports(new Request(url));
  const tag = get.headers.get("etag")!;
  assert.ok(get.headers.get("Content-Digest")); assert.deepEqual(await get.json(), catalog);
  assert.equal(ports(new Request(url, {headers: {"if-none-match": "W/" + tag}})).status, 304);
  assert.equal(ports(new Request(url, {headers: {"if-none-match": '"previous"'}})).status, 200);
  assert.equal(await ports(new Request(url, {method: "HEAD"})).text(), "");
  assert.equal(ports(new Request(url, {method: "POST"})).status, 405);
});
