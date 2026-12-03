// Print the internal contract without starting Fastify or connecting to AWS/PostgreSQL.
import { z } from "zod";
import { id, topics, startBody } from "@agros/contracts";
import { actionBodies } from "./call-service.ts";
const paths: Record<string, Record<string, unknown>> = {};
function route(
  method: string,
  path: string,
  summary: string,
  scope: "agent" | "web" | "public",
  body?: z.ZodType,
  status = 200,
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
            content: { "application/json": { schema: z.toJSONSchema(body) } },
          },
        }
      : {}),
    responses: {
      [status]: { description: "Success" },
      default: { description: "Stable error code and request correlation ID" },
    },
  };
}
route("get", "/health/live", "Liveness", "public");
route("get", "/health/ready", "Database readiness", "public");
route("get", "/v1/education/{topic}", "Approved synthetic education", "agent");
route("get", "/v1/calls", "List synthetic calls", "web");
route("get", "/v1/calls/{callId}", "Read call and completion status", "web");
route(
  "put",
  "/v1/calls/{callId}",
  "Register a synthetic call",
  "agent",
  startBody,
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
