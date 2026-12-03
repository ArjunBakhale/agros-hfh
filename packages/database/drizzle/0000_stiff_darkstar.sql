CREATE TABLE "audit_events" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"actor" text NOT NULL,
	"action" text NOT NULL,
	"resourceType" text NOT NULL,
	"resourceId" uuid NOT NULL,
	"result" text NOT NULL,
	"at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "calls" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"organizationId" uuid NOT NULL,
	"patientId" uuid,
	"startedAt" timestamp with time zone DEFAULT now() NOT NULL,
	"completedAt" timestamp with time zone
);
--> statement-breakpoint
CREATE TABLE "education_topics" (
	"topic" text PRIMARY KEY NOT NULL,
	"answer" text NOT NULL
);
--> statement-breakpoint
CREATE TABLE "call_events" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"callId" uuid NOT NULL,
	"kind" text NOT NULL,
	"createdAt" timestamp with time zone DEFAULT now() NOT NULL,
	"publishedAt" timestamp with time zone,
	"processedAt" timestamp with time zone,
	CONSTRAINT "call_events_callId_kind_unique" UNIQUE("callId","kind")
);
--> statement-breakpoint
CREATE TABLE "follow_up_requests" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"callId" uuid NOT NULL,
	"reason" text NOT NULL,
	CONSTRAINT "follow_up_requests_callId_reason_unique" UNIQUE("callId","reason"),
	CONSTRAINT "valid_reason" CHECK ("follow_up_requests"."reason" in ('clinical','requested','unsupported'))
);
--> statement-breakpoint
CREATE TABLE "patient_interest" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"callId" uuid NOT NULL,
	"topic" text NOT NULL,
	CONSTRAINT "patient_interest_callId_topic_unique" UNIQUE("callId","topic")
);
--> statement-breakpoint
CREATE TABLE "organizations" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"label" text NOT NULL
);
--> statement-breakpoint
CREATE TABLE "patients" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"organizationId" uuid NOT NULL,
	"externalId" text,
	CONSTRAINT "patients_organizationId_externalId_unique" UNIQUE("organizationId","externalId"),
	CONSTRAINT "patients_organizationId_id_unique" UNIQUE("organizationId","id")
);
--> statement-breakpoint
ALTER TABLE "calls" ADD CONSTRAINT "calls_organizationId_organizations_id_fk" FOREIGN KEY ("organizationId") REFERENCES "public"."organizations"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "calls" ADD CONSTRAINT "calls_organizationId_patientId_patients_organizationId_id_fk" FOREIGN KEY ("organizationId","patientId") REFERENCES "public"."patients"("organizationId","id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "call_events" ADD CONSTRAINT "call_events_callId_calls_id_fk" FOREIGN KEY ("callId") REFERENCES "public"."calls"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "follow_up_requests" ADD CONSTRAINT "follow_up_requests_callId_calls_id_fk" FOREIGN KEY ("callId") REFERENCES "public"."calls"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "patient_interest" ADD CONSTRAINT "patient_interest_callId_calls_id_fk" FOREIGN KEY ("callId") REFERENCES "public"."calls"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "patient_interest" ADD CONSTRAINT "patient_interest_topic_education_topics_topic_fk" FOREIGN KEY ("topic") REFERENCES "public"."education_topics"("topic") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "patients" ADD CONSTRAINT "patients_organizationId_organizations_id_fk" FOREIGN KEY ("organizationId") REFERENCES "public"."organizations"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "calls_organizationId_startedAt_index" ON "calls" USING btree ("organizationId","startedAt");--> statement-breakpoint
CREATE INDEX "call_events_kind_publishedAt_index" ON "call_events" USING btree ("kind","publishedAt");