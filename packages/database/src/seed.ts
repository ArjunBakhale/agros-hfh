import { connect, organizations, education, calls, patients } from "./index.ts";
const { db, close } = connect(process.env.DATABASE_URL!);
const organizationId = "00000000-0000-4000-8000-000000000001";
try {
  await db.transaction(async (tx) => {
    await tx
      .insert(organizations)
      .values({ id: organizationId, label: "Synthetic pilot" })
      .onConflictDoNothing();
    await tx
      .insert(patients)
      .values({
        id: "00000000-0000-4000-8000-000000000003",
        organizationId,
        externalId: "patient-001",
      })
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
        {
          topic: "medication-management",
          answer:
            "The medication management education program covers ways to organize your medication routine and prepare questions for your care team. Would you like to enroll?",
        },
        {
          topic: "chronic-care-education",
          answer:
            "The chronic care education program covers tracking changes and preparing for conversations with your care team. Would you like to enroll?",
        },
        {
          topic: "preventive-care",
          answer:
            "The preventive care education program explains how to prepare for routine visits and discuss preventive care with your care team. Would you like to enroll?",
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
