import { z } from "zod";
const common = z.object({
  ENVIRONMENT: z.enum(["local", "test", "staging", "production"]),
  DATABASE_URL: z.url(),
  LOG_LEVEL: z.enum(["info", "warn", "error"]).default("info"),
});
export function apiConfig() {
  return common
    .extend({
      API_SERVICE_TOKEN: z.string().min(32),
      WEB_READ_TOKEN: z.string().min(32),
      ORGANIZATION_ID: z.uuid(),
      PORT: z.coerce.number().int().positive().default(8080),
    })
    .refine((c) => c.API_SERVICE_TOKEN !== c.WEB_READ_TOKEN)
    .parse(process.env);
}
export function workerConfig() {
  return common
    .extend({
      AWS_REGION: z.string().min(1),
      QUEUE_URL: z.url(),
      SQS_ENDPOINT: z.url().optional(),
    })
    .parse(process.env);
}
