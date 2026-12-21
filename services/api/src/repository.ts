import { log } from "@agros/logging";
import { and, eq, desc, sql } from "drizzle-orm";
import {
  calls,
  events,
  education,
  patients,
  healthSignals,
  programReferrals,
  interests,
  followups,
  audit,
  type Database,
} from "@agros/database";
import type { CallCommand } from "./call-service.ts";
export class DomainError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
  ) {
    super(code);
  }
}
export class Repository {
  constructor(
    private db: Database,
    private org: string,
  ) {}
  async ready() {
    await this.db.execute(sql`select id from organizations limit 1`);
  }
  async list() {
    return this.db
      .select()
      .from(calls)
      .where(eq(calls.organizationId, this.org))
      .orderBy(desc(calls.startedAt))
      .limit(100);
  }
  async detail(id: string) {
    const [row] = await this.db
      .select({
        call: calls,
        patientExternalId: patients.externalId,
      })
      .from(calls)
      .leftJoin(
        patients,
        and(
          eq(calls.patientId, patients.id),
          eq(calls.organizationId, patients.organizationId),
        ),
      )
      .where(and(eq(calls.id, id), eq(calls.organizationId, this.org)));
    if (!row) throw new DomainError(404, "CALL_NOT_FOUND");
    const [[event], signals, referrals, interestRows, followUpRows] =
      await Promise.all([
        this.db
          .select({ processedAt: events.processedAt })
          .from(events)
          .where(and(eq(events.callId, id), eq(events.kind, "call.completed"))),
        this.db
          .select({ signal: healthSignals.signal })
          .from(healthSignals)
          .where(eq(healthSignals.callId, id))
          .orderBy(healthSignals.createdAt, healthSignals.signal),
        this.db
          .select({
            program: programReferrals.program,
            signal: programReferrals.signal,
            status: programReferrals.status,
          })
          .from(programReferrals)
          .where(eq(programReferrals.callId, id))
          .orderBy(programReferrals.createdAt, programReferrals.program),
        this.db
          .select({ topic: interests.topic })
          .from(interests)
          .where(eq(interests.callId, id))
          .orderBy(interests.topic),
        this.db
          .select({ reason: followups.reason })
          .from(followups)
          .where(eq(followups.callId, id))
          .orderBy(followups.reason),
      ]);
    return {
      ...row.call,
      patientExternalId: row.patientExternalId,
      processedAt: event?.processedAt ?? null,
      signals: signals.map(({ signal }) => signal),
      referrals,
      interests: interestRows.map(({ topic }) => topic),
      followUps: followUpRows.map(({ reason }) => reason),
    };
  }
  async content(topic: string) {
    const [row] = await this.db
      .select()
      .from(education)
      .where(eq(education.topic, topic));
    if (!row) throw new DomainError(404, "TOPIC_NOT_FOUND");
    return row;
  }
  async start(id: string, patientId?: string) {
    await this.db
      .insert(calls)
      .values({ id, patientId, organizationId: this.org })
      .onConflictDoNothing();
    return this.detail(id);
  }
  async record(id: string, command: CallCommand) {
    const { action } = command;
    const duration = await this.db.transaction(async (tx) => {
      const [call] = await tx
        .select()
        .from(calls)
        .where(and(eq(calls.id, id), eq(calls.organizationId, this.org)))
        .for("update");
      if (!call) throw new DomainError(404, "CALL_NOT_FOUND");
      if (call.completedAt) {
        if (action === "complete") return;
        throw new DomainError(409, "CALL_CLOSED");
      }
      if (action === "interest")
        await tx
          .insert(interests)
          .values({ callId: id, topic: command.topic })
          .onConflictDoNothing();
      if (action === "follow-up")
        await tx
          .insert(followups)
          .values({ callId: id, reason: command.reason })
          .onConflictDoNothing();
      if (action === "questions")
        await tx
          .insert(events)
          .values({ callId: id, kind: "question." + command.reason })
          .onConflictDoNothing();
      if (action === "signals")
        await tx
          .insert(healthSignals)
          .values({ callId: id, signal: command.signal })
          .onConflictDoNothing();
      if (action === "referrals")
        await tx
          .insert(programReferrals)
          .values({
            callId: id,
            patientId: call.patientId,
            program: command.program,
            signal: command.signal,
            status: command.status,
          })
          .onConflictDoUpdate({
            target: [programReferrals.callId, programReferrals.program],
            set: {
              status:
                command.status === "recommended"
                  ? sql`${programReferrals.status}`
                  : command.status,
            },
          });
      if (action === "complete") {
        await tx
          .update(calls)
          .set({ completedAt: new Date() })
          .where(eq(calls.id, id));
        await tx.insert(events).values({ callId: id, kind: "call.completed" });
      }
      await tx.insert(audit).values({
        actor: "agent",
        action,
        resourceType: "call",
        resourceId: id,
        result: "success",
      });
      if (action === "complete") return Date.now() - call.startedAt.getTime();
    });
    if (duration !== undefined)
      log("call.completed", { call_id: id, duration_ms: duration });
  }
}
