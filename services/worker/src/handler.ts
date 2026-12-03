import { and, eq, isNull } from "drizzle-orm";
import { completion } from "@agros/contracts";
import { events, calls, audit, type Database } from "@agros/database";
export async function processCompletion(db: Database, body: string) {
  const msg = completion.parse(JSON.parse(body));
  await db.transaction(async (tx) => {
    const [event] = await tx
      .select({ id: events.id, processed: events.processedAt })
      .from(events)
      .innerJoin(calls, eq(events.callId, calls.id))
      .where(
        and(
          eq(events.id, msg.eventId),
          eq(events.callId, msg.callId),
          eq(calls.organizationId, msg.organizationId),
          eq(events.kind, msg.type),
        ),
      )
      .for("update", { of: events });
    if (!event) throw new Error("UNKNOWN_EVENT");
    if (event.processed) return;
    await tx.insert(audit).values({
      actor: "worker",
      action: "call.completed",
      resourceType: "call",
      resourceId: msg.callId,
      result: "success",
    });
    await tx
      .update(events)
      .set({ processedAt: new Date() })
      .where(eq(events.id, msg.eventId));
  });
}
export async function publishPending(
  db: Database,
  send: (body: string) => Promise<void>,
) {
  const rows = await db
    .select({
      eventId: events.id,
      callId: calls.id,
      organizationId: calls.organizationId,
    })
    .from(events)
    .innerJoin(calls, eq(events.callId, calls.id))
    .where(and(eq(events.kind, "call.completed"), isNull(events.publishedAt)))
    .limit(25);
  for (const row of rows) {
    await send(
      JSON.stringify(
        completion.parse({ ...row, type: "call.completed", version: 1 }),
      ),
    );
    await db
      .update(events)
      .set({ publishedAt: new Date() })
      .where(eq(events.id, row.eventId));
  }
}
