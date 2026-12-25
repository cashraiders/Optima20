import { createHash } from "node:crypto";
import { cp, mkdir, readFile, writeFile } from "node:fs/promises";
await mkdir(".site", { recursive: true });
for (const name of ["api", "index.html", "privacy.html", "_redirects"]) {
  await cp(name, ".site/" + name, { recursive: true });
}
// A static Drop serves the original JSON bytes, whereas the function serves a compact encoding.
const bytes = await readFile("api/v1/ports.json");
const digest = createHash("sha256").update(bytes).digest("base64");
const headers = (await readFile("_headers", "utf8")).replace(/^  Content-Digest:.*\n?/gm, "").trimEnd();
const portsBlock = "/api/v1/ports.json\n  Content-Type: application/json; charset=utf-8\n  Cache-Control: public, max-age=0, must-revalidate";
const staged = headers.includes(portsBlock)
  ? headers.replace(portsBlock, portsBlock + "\n  Content-Digest: sha-256=:" + digest + ":")
  : headers + "\n  Content-Digest: sha-256=:" + digest + ":";
await writeFile(".site/_headers", staged + "\n");
