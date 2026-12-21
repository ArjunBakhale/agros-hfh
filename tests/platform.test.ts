import { test } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import {
  connect,
  events,
  audit,
  patients,
  organizations,
  programReferrals,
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

test("Patient-linked signals and referral status are recorded and returned", async () => {
  const { db, close } = connect(process.env.DATABASE_URL!);
  const writer = randomUUID();
  const reader = randomUUID();
  const callId = randomUUID();
  const patientId = "00000000-0000-4000-8000-000000000003";
  const url = "/v1/calls/" + callId;
  const app = server(new Repository(db, demoOrg), writer, reader);
  const writeHeaders = { authorization: "Bearer " + writer };
  const detail = () =>
    app.inject({ url, headers: { authorization: "Bearer " + reader } });
  const post = (action: string, payload: Record<string, string>) =>
    app.inject({
      url: url + "/" + action,
      method: "POST",
      headers: writeHeaders,
      payload,
    });
  const signal = "medication-adherence";
  const program = "medication-management";
  try {
    assert.equal((await post("signals", { signal })).statusCode, 404);
    assert.equal(
      (
        await app.inject({
          url,
          method: "PUT",
          headers: writeHeaders,
          payload: { patientId },
        })
      ).statusCode,
      200,
    );
    const empty = await detail();
    assert.equal(empty.statusCode, 200);
    assert.deepEqual(
      {
        patientId: empty.json().patientId,
        patientExternalId: empty.json().patientExternalId,
        signals: empty.json().signals,
        referrals: empty.json().referrals,
        interests: empty.json().interests,
        followUps: empty.json().followUps,
      },
      {
        patientId,
        patientExternalId: "patient-001",
        signals: [],
        referrals: [],
        interests: [],
        followUps: [],
      },
    );
    assert.equal(
      (await post("signals", { signal: "invalid" })).statusCode,
      400,
    );
    assert.equal(
      (await post("signals", { signal, extra: "invalid" })).statusCode,
      400,
    );
    assert.equal(
      (await post("referrals", { program, signal, status: "invalid" }))
        .statusCode,
      400,
    );
    assert.equal((await post("signals", { signal })).statusCode, 204);
    assert.equal((await post("signals", { signal })).statusCode, 204);
    assert.equal(
      (await post("referrals", { program, signal })).statusCode,
      204,
    );
    assert.deepEqual((await detail()).json().referrals, [
      { program, signal, status: "recommended" },
    ]);
    assert.equal(
      (await post("referrals", { program, signal, status: "enrolled" }))
        .statusCode,
      204,
    );
    assert.equal(
      (await post("referrals", { program, signal })).statusCode,
      204,
    );
    assert.deepEqual((await detail()).json().referrals, [
      { program, signal, status: "enrolled" },
    ]);
    assert.equal(
      (await post("interest", { topic: "equipment-demo" })).statusCode,
      204,
    );
    assert.equal(
      (await post("follow-up", { reason: "clinical" })).statusCode,
      204,
    );
    assert.equal((await post("complete", {})).statusCode, 204);
    assert.equal(
      (await post("referrals", { program, signal, status: "declined" }))
        .statusCode,
      409,
    );
    const outcome = (await detail()).json();
    assert.deepEqual(outcome.signals, [signal]);
    assert.deepEqual(outcome.referrals, [
      { program, signal, status: "enrolled" },
    ]);
    assert.deepEqual(outcome.interests, ["equipment-demo"]);
    assert.deepEqual(outcome.followUps, ["clinical"]);

    const storedReferrals = await db
      .select()
      .from(programReferrals)
      .where(eq(programReferrals.callId, callId));
    assert.equal(storedReferrals.length, 1);
    assert.equal(storedReferrals[0].patientId, patientId);
    const actions = await db
      .select({ action: audit.action })
      .from(audit)
      .where(and(eq(audit.resourceId, callId), eq(audit.actor, "agent")));
    assert.ok(actions.some(({ action }) => action === "signals"));
    assert.ok(actions.some(({ action }) => action === "referrals"));
  } finally {
    await app.close();
    await close();
  }
});
