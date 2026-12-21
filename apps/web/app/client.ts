import { z } from "zod";
export const call = z.object({
  id: z.uuid(),
  startedAt: z.string(),
  completedAt: z.string().nullable(),
});
export const callDetail = call.extend({
  patientId: z.uuid().nullable(),
  patientExternalId: z.string().nullable(),
  processedAt: z.string().nullable(),
  signals: z.array(z.string()),
  referrals: z.array(
    z.object({ program: z.string(), signal: z.string(), status: z.string() }),
  ),
  followUps: z.array(z.string()),
});
export async function read<T>(path: string, schema: z.ZodType<T>) {
  const base = z.url().parse(process.env.API_INTERNAL_BASE_URL);
  const token = z.string().min(32).parse(process.env.WEB_READ_TOKEN);
  const res = await fetch(new URL(path, base), {
    headers: { authorization: "Bearer " + token },
    cache: "no-store",
  });
  if (!res.ok) throw new Error("API unavailable");
  return schema.parse(await res.json());
}
