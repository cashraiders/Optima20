/** Service targets in crew members and dollars per watch; parity is checked against the iOS domain. */
const targets = { cabins: [7, 850], dining: [7, 900], pools: [5, 550], entertainment: [5, 600], crew: [4, 500] } as const;

export interface WatchInput {
  schemaVersion: 1;
  station: keyof typeof targets;
  crew: number;
  allowance: number;
  reserve: number;
  plannedTotal: number;
}

export class RequestFault extends Error {
  readonly status: number;
  readonly code: string;
  constructor(status: number, code: string) { super(code); this.status = status; this.code = code; }
}

/** Limit even chunked bodies. Never persist or log submitted parameters. */
export async function readPlan(request: Request): Promise<WatchInput> {
  if (request.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !== "application/json")
    throw new RequestFault(415, "json_required");
  const limit = 2048;
  if (Number(request.headers.get("content-length")) > limit) throw new RequestFault(413, "body_too_large");
  const stream = request.body?.getReader();
  if (!stream) throw new RequestFault(400, "invalid_json");
  const bytes = new Uint8Array(limit);
  let length = 0;
  try {
    for (;;) {
      const { done, value } = await stream.read();
      if (done) break;
      if (length + value.length > limit) { await stream.cancel(); throw new RequestFault(413, "body_too_large"); }
      bytes.set(value, length);
      length += value.length;
    }
  } finally { stream.releaseLock(); }
  let raw: unknown;
  try { raw = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, length))); }
  catch { throw new RequestFault(400, "invalid_json"); }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw new RequestFault(422, "invalid_plan");
  const data = raw as Record<string, unknown>;
  if (data.schemaVersion !== 1) throw new RequestFault(422, "unsupported_schema");
  if (Object.keys(data).sort().join(",") !== "allowance,crew,plannedTotal,reserve,schemaVersion,station")
    throw new RequestFault(422, "invalid_fields");
  const integer = (field: unknown, maximum: number): field is number =>
    typeof field === "number" && Number.isSafeInteger(field) && field >= 0 && field <= maximum;
  if (typeof data.station !== "string" || !Object.hasOwn(targets, data.station) ||
      !integer(data.crew, 12) || !integer(data.allowance, 2000) || data.allowance % 50 !== 0 ||
      !integer(data.reserve, 56000) || !integer(data.plannedTotal, 4000) || data.plannedTotal % 50 !== 0 ||
      data.allowance > data.plannedTotal) throw new RequestFault(422, "invalid_plan");
  return data as unknown as WatchInput;
}

export function baselineCoverage(plan: WatchInput): number {
  const [crewTarget, budgetTarget] = targets[plan.station];
  const funded = Math.min(1, plan.reserve / Math.max(1, plan.plannedTotal));
  return Math.min(1, plan.crew / crewTarget) * 0.6 + Math.min(1, plan.allowance * funded / budgetTarget) * 0.4;
}
