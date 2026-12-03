import { test } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import {
  connect,
  events,
  audit,
  patients,
  organizations,
} from "@agros/database";
import { eq, and } from "drizzle-orm";
import { demoOrg } from "@agros/contracts";
import { Repository } from "../services/api/src/repository.ts";
import { server } from "../services/api/src/server.ts";
import {
  processCompletion,
  publishPending,
} from "../services/worker/src/handler.ts";
test("API, constraints and retry-safe completion", async () => {
  assert.equal(process.env.ENVIRONMENT, "test");
  const { db, close } = connect(process.env.DATABASE_URL!);
  const writer = randomUUID(),
    reader = randomUUID(),
    id = randomUUID();
  const app = server(new Repository(db, demoOrg), writer, reader);
  const headers = { authorization: "Bearer " + writer };
  const url = "/v1/calls/" + id;
  try {
    for (const path of ["/health/live", "/health/ready"])
      assert.equal((await app.inject(path)).statusCode, 200);
    assert.equal((await app.inject("/v1/calls")).statusCode, 401);
    assert.equal(
      (
        await app.inject({
          url,
          headers: { authorization: "Bearer " + reader },
        })
      ).statusCode,
      404,
    );
    assert.equal(
      (await app.inject({ url, method: "PUT", headers, payload: {} }))
        .statusCode,
      200,
    );
    assert.equal(
      (
        await app.inject({
          url: url + "/questions",
          method: "POST",
          headers,
          payload: { reason: "synthetic-utterance" },
        })
      ).statusCode,
      400,
    );
    assert.equal(
      (await app.inject({ url: "/v1/education/program", headers })).statusCode,
      200,
    );
    for (const action of ["interest", "complete", "complete"])
      assert.equal(
        (
          await app.inject({
            url: url + "/" + action,
            method: "POST",
            headers,
            payload: action === "interest" ? { topic: "program" } : {},
          })
        ).statusCode,
        204,
      );
    const other = randomUUID();
    await db
      .insert(organizations)
      .values({ id: other, label: "Synthetic test" });
    const [patient] = await db
      .insert(patients)
      .values({ organizationId: other })
      .returning();
    await assert.rejects(
      new Repository(db, demoOrg).start(randomUUID(), patient.id),
    );
    await assert.rejects(new Repository(db, other).detail(id));
    const [event] = await db
      .select()
      .from(events)
      .where(and(eq(events.callId, id), eq(events.kind, "call.completed")));
    await assert.rejects(
      publishPending(db, async () => {
        throw new Error("queue offline");
      }),
    );
    const body = JSON.stringify({
      version: 1,
      type: "call.completed",
      callId: id,
      eventId: event.id,
      organizationId: demoOrg,
    });
    await assert.rejects(processCompletion(db, "{}"));
    await assert.rejects(processCompletion(db, body.replace(demoOrg, other)));
    await Promise.all([
      processCompletion(db, body),
      processCompletion(db, body),
    ]);
    assert.equal(
      (
        await db
          .select()
          .from(audit)
          .where(and(eq(audit.resourceId, id), eq(audit.actor, "worker")))
      ).length,
      1,
    );
  } finally {
    await app.close();
    await close();
  }
});
