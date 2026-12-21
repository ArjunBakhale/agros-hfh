// Print the internal contract without starting Fastify or connecting to AWS/PostgreSQL.
import { z } from "zod";
import {
  id,
  topics,
  startBody,
  healthSignal,
  referralStatus,
  reason,
} from "@agros/contracts";
import { actionBodies } from "./call-service.ts";
const paths: Record<string, Record<string, unknown>> = {};
function route(
  method: string,
  path: string,
  summary: string,
  scope: "agent" | "web" | "public",
  body?: z.ZodType,
  status = 200,
  response?: z.ZodType,
) {
  const params = path.includes("{callId}")
    ? [["callId", id] as const]
    : path.includes("{topic}")
      ? [["topic", topics] as const]
      : [];
  (paths[path] ??= {})[method] = {
    summary,
    security: scope === "public" ? [] : [{ [scope]: [] }],
    parameters: params.map(([name, type]) => ({
      name,
      in: "path",
      required: true,
      schema: z.toJSONSchema(type),
    })),
    ...(body
      ? {
          requestBody: {
            required: true,
            content: {
              "application/json": {
                schema: z.toJSONSchema(body, { io: "input" }),
              },
            },
          },
        }
      : {}),
    responses: {
      [status]: {
        description: "Success",
        ...(response
          ? {
              content: {
                "application/json": { schema: z.toJSONSchema(response) },
              },
            }
          : {}),
      },
      default: { description: "Stable error code and request correlation ID" },
    },
  };
}
route("get", "/health/live", "Liveness", "public");
route("get", "/health/ready", "Database readiness", "public");
route("get", "/v1/education/{topic}", "Approved synthetic education", "agent");
route("get", "/v1/calls", "List synthetic calls", "web");
const callDetail = z.strictObject({
  id,
  organizationId: id,
  patientId: id.nullable(),
  patientExternalId: z.string().nullable(),
  startedAt: z.iso.datetime(),
  completedAt: z.iso.datetime().nullable(),
  processedAt: z.iso.datetime().nullable(),
  signals: healthSignal.array(),
  referrals: z
    .strictObject({
      program: topics,
      signal: healthSignal,
      status: referralStatus,
    })
    .array(),
  interests: topics.array(),
  followUps: reason.shape.reason.array(),
});
route(
  "get",
  "/v1/calls/{callId}",
  "Read call and check-in outcomes",
  "web",
  undefined,
  200,
  callDetail,
);
route(
  "put",
  "/v1/calls/{callId}",
  "Register a synthetic call",
  "agent",
  startBody,
  200,
  callDetail,
);
for (const [action, body] of Object.entries(actionBodies))
  route("post", "/v1/calls/{callId}/" + action, action, "agent", body, 204);
console.log(
  JSON.stringify(
    {
      openapi: "3.1.0",
      info: { title: "Agros internal API", version: "1" },
      paths,
      components: {
        securitySchemes: {
          agent: { type: "http", scheme: "bearer" },
          web: { type: "http", scheme: "bearer" },
        },
      },
    },
    null,
    2,
  ),
);
