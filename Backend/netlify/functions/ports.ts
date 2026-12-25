import { createHash } from "node:crypto";
import directory from "../../api/v1/ports.json" with { type: "json" };

export const config = { path: "/api/v1/ports.json" };

// Compute once per function instance so every client gets the same public edition.
const body = JSON.stringify(directory);
const etag = '"' + createHash("sha256").update(body).digest("base64url") + '"';
const headers = {
  "Content-Digest": "sha-256=:" + createHash("sha256").update(body).digest("base64") + ":",
  "Cache-Control": "public, max-age=0, must-revalidate",
  "Content-Type": "application/json; charset=utf-8",
  "ETag": etag,
  "X-Content-Type-Options": "nosniff"
};

export default function servePortEdition(request: Request) {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return Response.json({ error: "The directory accepts GET and HEAD requests." }, {
      status: 405,
      headers: { Allow: "GET, HEAD", "Cache-Control": "no-store" }
    });
  }

  const tags = request.headers.get("If-None-Match") ?? "";
  const matches = tags.split(",").some(value => {
    const tag = value.trim();
    return tag === "*" || tag.replace(/^W\//, "") === etag;
  });
  if (matches) {
    return new Response(null, { status: 304, headers });
  }

  return new Response(request.method === "HEAD" ? null : body, {
    headers: { ...headers, "Content-Length": String(Buffer.byteLength(body)) }
  });
}
