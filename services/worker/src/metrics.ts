import { sql } from "drizzle-orm";
import { type Database } from "@agros/database";
export async function reportCallCounts(db: Database) {
  const [row] = await db.execute<{ active: number; total: number }>(
    sql`select count(*) filter (where "completedAt" is null)::int as active, count(*)::int as total from calls`,
  );
  console.log(
    JSON.stringify({
      _aws: {
        Timestamp: Date.now(),
        CloudWatchMetrics: [
          {
            Namespace: "Agros/" + process.env.ENVIRONMENT,
            Dimensions: [[]],
            Metrics: [
              { Name: "ActiveCalls", Unit: "Count" },
              { Name: "CallCount", Unit: "Count" },
            ],
          },
        ],
      },
      ActiveCalls: row.active,
      CallCount: row.total,
    }),
  );
}
