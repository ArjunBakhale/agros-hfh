import { sql } from "drizzle-orm";
import { connect } from "./index.ts";
// Executed by the schema owner after cloud migrations. Runtime roles cannot modify audit rows.
const { db, close } = connect(process.env.DATABASE_URL!);
try {
  await db.transaction(async (tx) => {
    await tx.execute(
      sql`grant usage on schema public to agros_api, agros_worker`,
    );
    await tx.execute(
      sql`grant select on organizations,calls,call_events,education_topics to agros_api`,
    );
    await tx.execute(
      sql`grant insert on calls,patient_interest,call_events,follow_up_requests,audit_events to agros_api`,
    );
    await tx.execute(sql`grant update ("completedAt") on calls to agros_api`);
    await tx.execute(sql`grant select on calls,call_events to agros_worker`);
    await tx.execute(
      sql`grant update ("publishedAt","processedAt") on call_events to agros_worker`,
    );
    await tx.execute(sql`grant insert on audit_events to agros_worker`);
  });
} finally {
  await close();
}
