import { baselineCoverage, readPlan, RequestFault } from "../../lib/watch.ts";

export const config = { path: ["/api/v1/health", "/api/v1/validate", "/api/v1/coverage"] };
const reply = (data: object, status = 200, extra: Record<string, string> = {}) =>
  Response.json({ schemaVersion: 1, ...data }, { status, headers: { "Cache-Control": "no-store", ...extra } });

export default async function watchService(request: Request): Promise<Response> {
  const { pathname } = new URL(request.url);
  if (!config.path.includes(pathname)) return reply({ error: "unknown_route" }, 404);
  if (pathname === "/api/v1/health") {
    return request.method === "GET" ? reply({ service: "wake-ledger", status: "ready" }) :
      reply({ error: "method_not_allowed" }, 405, { Allow: "GET" });
  }
  if (request.method !== "POST") return reply({ error: "method_not_allowed" }, 405, { Allow: "POST" });
  try {
    const plan = await readPlan(request);
    return pathname === "/api/v1/validate" ? reply({ valid: true }) : reply({ coverage: baselineCoverage(plan) });
  } catch (error) {
    return error instanceof RequestFault ? reply({ error: error.code }, error.status) :
      reply({ error: "request_unavailable" }, 503);
  }
}
