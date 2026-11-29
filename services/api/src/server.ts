import Fastify from "fastify";
import { timingSafeEqual, createHash, randomUUID } from "node:crypto";
import { z } from "zod";
import {
  callParams,
  startBody,
  topics,
  interest,
  reason,
} from "@agros/contracts";
import { log } from "@agros/logging";
import { Repository, DomainError } from "./repository.ts";
function matches(header: string | undefined, token: string) {
  const hash = (s: string) => createHash("sha256").update(s).digest();
  return timingSafeEqual(hash(header ?? ""), hash("Bearer " + token));
}
export function server(
  repo: Repository,
  writeToken: string,
  readToken: string,
) {
  const app = Fastify({
    logger: false,
    genReqId: () => randomUUID(),
    bodyLimit: 4096,
  });
  app.addHook("onRequest", async (req, reply) => {
    reply.header("x-request-id", req.id);
    if (req.routeOptions.url?.startsWith("/v1/")) {
      const read =
        req.method === "GET" && req.routeOptions.url.startsWith("/v1/calls");
      if (!matches(req.headers.authorization, read ? readToken : writeToken))
        throw new DomainError(401, "UNAUTHORIZED");
    }
  });
  app.addHook("onResponse", async (req, reply) =>
    log("http.request", {
      request_id: req.id,
      route: req.routeOptions.url ?? "unmatched",
      status: reply.statusCode,
      method: req.method,
      duration_ms: Math.round(reply.elapsedTime),
    }),
  );
  app.setErrorHandler((err, req, reply) => {
    const status =
      err instanceof DomainError
        ? err.status
        : err instanceof z.ZodError
          ? 400
          : err instanceof Error &&
              "statusCode" in err &&
              [400, 413, 415].includes(Number(err.statusCode))
            ? Number(err.statusCode)
            : 500;
    if (status === 500) log("api.failure", { request_id: req.id }, "error");
    reply.code(status).send({
      code:
        err instanceof DomainError
          ? err.code
          : status >= 500
            ? "INTERNAL_ERROR"
            : "INVALID_REQUEST",
      request_id: req.id,
    });
  });
  app.setNotFoundHandler((_r, reply) =>
    reply.code(404).send({ code: "NOT_FOUND" }),
  );
  app.get("/health/live", async () => ({ status: "ok" }));
  app.get("/health/ready", async () => {
    try {
      await repo.ready();
    } catch {
      throw new DomainError(503, "DATABASE_UNAVAILABLE");
    }
    return { status: "ready" };
  });
  app.get("/v1/education/:topic", (req) =>
    repo.content(z.strictObject({ topic: topics }).parse(req.params).topic),
  );
  app.get("/v1/calls", () => repo.list());
  app.get("/v1/calls/:callId", (req) =>
    repo.detail(callParams.parse(req.params).callId),
  );
  app.put("/v1/calls/:callId", (req) =>
    repo.start(
      callParams.parse(req.params).callId,
      startBody.parse(req.body).patientId,
    ),
  );
  for (const action of [
    "interest",
    "questions",
    "follow-up",
    "complete",
  ] as const) {
    app.post("/v1/calls/:callId/" + action, async (req, reply) => {
      const id = callParams.parse(req.params).callId;
      const value =
        action === "interest"
          ? interest.parse(req.body).topic
          : action === "complete"
            ? (z.strictObject({}).parse(req.body), undefined)
            : reason.parse(req.body).reason;
      await repo.record(id, action, value);
      return reply.code(204).send();
    });
  }
  return app;
}
