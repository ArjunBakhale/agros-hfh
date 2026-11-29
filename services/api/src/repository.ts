import { log } from "@agros/logging";
import { and, eq, desc, sql } from "drizzle-orm";
import {
  calls,
  events,
  education,
  interests,
  followups,
  audit,
  type Database,
} from "@agros/database";
import type { topics, reason } from "@agros/contracts";
import type { z } from "zod";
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
      .select()
      .from(calls)
      .where(and(eq(calls.id, id), eq(calls.organizationId, this.org)));
    if (!row) throw new DomainError(404, "CALL_NOT_FOUND");
    const [event] = await this.db
      .select({ processedAt: events.processedAt })
      .from(events)
      .where(and(eq(events.callId, id), eq(events.kind, "call.completed")));
    return { ...row, processedAt: event?.processedAt ?? null };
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
  async record(
    id: string,
    action: "interest" | "questions" | "follow-up" | "complete",
    value?: z.infer<typeof topics> | z.infer<typeof reason>["reason"],
  ) {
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
          .values({ callId: id, topic: value! })
          .onConflictDoNothing();
      if (action === "follow-up")
        await tx
          .insert(followups)
          .values({ callId: id, reason: value! })
          .onConflictDoNothing();
      if (action === "questions")
        await tx
          .insert(events)
          .values({ callId: id, kind: "question." + value })
          .onConflictDoNothing();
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
