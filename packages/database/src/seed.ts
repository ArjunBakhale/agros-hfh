import { connect, organizations, education, calls } from "./index.ts";
const { db, close } = connect(process.env.DATABASE_URL!);
const organizationId = "00000000-0000-4000-8000-000000000001";
try {
  await db.transaction(async (tx) => {
    await tx
      .insert(organizations)
      .values({ id: organizationId, label: "Synthetic pilot" })
      .onConflictDoNothing();
    await tx
      .insert(education)
      .values([
        {
          topic: "program",
          answer:
            "This demonstration explains how to request educational materials.",
        },
        {
          topic: "equipment-demo",
          answer: "You can request a demonstration of the sample equipment.",
        },
        {
          topic: "human-contact",
          answer:
            "You may ask for a follow-up from a member of the demonstration team.",
        },
      ])
      .onConflictDoNothing();
    await tx
      .insert(calls)
      .values({ id: "00000000-0000-4000-8000-000000000002", organizationId })
      .onConflictDoNothing();
  });
} finally {
  await close();
}
