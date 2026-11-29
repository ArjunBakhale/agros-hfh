import { z } from "zod";
export const id = z.uuid();
export const topics = z.enum(["program", "equipment-demo", "human-contact"]);
export const callParams = z.strictObject({ callId: id });
export const startBody = z.strictObject({ patientId: id.optional() });
export const interest = z.strictObject({ topic: topics });
export const reason = z.strictObject({
  reason: z.enum(["clinical", "unsupported", "requested"]),
});
export const completion = z.strictObject({
  version: z.literal(1),
  type: z.literal("call.completed"),
  eventId: id,
  callId: id,
  organizationId: id,
});
export const demoOrg = "00000000-0000-4000-8000-000000000001";
