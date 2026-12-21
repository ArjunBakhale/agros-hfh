import {
  pgTable,
  uuid,
  text,
  timestamp,
  unique,
  foreignKey,
  index,
  check,
} from "drizzle-orm/pg-core";
import { sql } from "drizzle-orm";
const pk = () => uuid("id").defaultRandom().primaryKey();
const time = (name: string) =>
  timestamp(name, { withTimezone: true }).defaultNow().notNull();
export const organizations = pgTable("organizations", {
  id: pk(),
  label: text().notNull(),
});
export const patients = pgTable(
  "patients",
  {
    id: pk(),
    organizationId: uuid()
      .notNull()
      .references(() => organizations.id),
    externalId: text(),
  },
  (t) => [
    unique().on(t.organizationId, t.externalId),
    unique().on(t.organizationId, t.id),
  ],
);
export const calls = pgTable(
  "calls",
  {
    id: pk(),
    organizationId: uuid()
      .notNull()
      .references(() => organizations.id),
    patientId: uuid(),
    startedAt: time("startedAt"),
    completedAt: timestamp("completedAt", { withTimezone: true }),
  },
  (t) => [
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
    }),
    index().on(t.organizationId, t.startedAt),
  ],
);
export const education = pgTable("education_topics", {
  topic: text().primaryKey(),
  answer: text().notNull(),
});
export const healthSignals = pgTable(
  "health_signals",
  {
    id: pk(),
    callId: uuid()
      .notNull()
      .references(() => calls.id),
    signal: text().notNull(),
    createdAt: time("createdAt"),
  },
  (t) => [
    unique().on(t.callId, t.signal),
    check(
      "valid_signal",
      sql`${t.signal} in ('medication-adherence','symptom-change','care-gap','wellness-ok')`,
    ),
  ],
);
export const programReferrals = pgTable(
  "program_referrals",
  {
    id: pk(),
    callId: uuid()
      .notNull()
      .references(() => calls.id),
    patientId: uuid(),
    program: text()
      .notNull()
      .references(() => education.topic),
    signal: text().notNull(),
    status: text().default("recommended").notNull(),
    createdAt: time("createdAt"),
  },
  (t) => [
    unique().on(t.callId, t.program),
    check(
      "valid_referral_status",
      sql`${t.status} in ('recommended','enrolled','declined')`,
    ),
  ],
);
export const interests = pgTable(
  "patient_interest",
  {
    id: pk(),
    callId: uuid()
      .notNull()
      .references(() => calls.id),
    topic: text()
      .notNull()
      .references(() => education.topic),
  },
  (t) => [unique().on(t.callId, t.topic)],
);
export const followups = pgTable(
  "follow_up_requests",
  {
    id: pk(),
    callId: uuid()
      .notNull()
      .references(() => calls.id),
    reason: text().notNull(),
  },
  (t) => [
    unique().on(t.callId, t.reason),
    check(
      "valid_reason",
      sql`${t.reason} in ('clinical','requested','unsupported')`,
    ),
  ],
);
export const events = pgTable(
  "call_events",
  {
    id: pk(),
    callId: uuid()
      .notNull()
      .references(() => calls.id),
    kind: text().notNull(),
    createdAt: time("createdAt"),
    publishedAt: timestamp("publishedAt", { withTimezone: true }),
    processedAt: timestamp("processedAt", { withTimezone: true }),
  },
  (t) => [unique().on(t.callId, t.kind), index().on(t.kind, t.publishedAt)],
);
export const audit = pgTable("audit_events", {
  id: pk(),
  actor: text().notNull(),
  action: text().notNull(),
  resourceType: text().notNull(),
  resourceId: uuid().notNull(),
  result: text().notNull(),
  at: time("at"),
});
