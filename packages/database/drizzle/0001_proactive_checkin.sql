CREATE TABLE "health_signals" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"callId" uuid NOT NULL,
	"signal" text NOT NULL,
	"createdAt" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "health_signals_callId_signal_unique" UNIQUE("callId","signal"),
	CONSTRAINT "valid_signal" CHECK ("health_signals"."signal" in ('medication-adherence','symptom-change','care-gap','wellness-ok'))
);
--> statement-breakpoint
CREATE TABLE "program_referrals" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"callId" uuid NOT NULL,
	"patientId" uuid,
	"program" text NOT NULL,
	"signal" text NOT NULL,
	"status" text DEFAULT 'recommended' NOT NULL,
	"createdAt" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "program_referrals_callId_program_unique" UNIQUE("callId","program"),
	CONSTRAINT "valid_referral_status" CHECK ("program_referrals"."status" in ('recommended','enrolled','declined'))
);
--> statement-breakpoint
ALTER TABLE "health_signals" ADD CONSTRAINT "health_signals_callId_calls_id_fk" FOREIGN KEY ("callId") REFERENCES "public"."calls"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "program_referrals" ADD CONSTRAINT "program_referrals_callId_calls_id_fk" FOREIGN KEY ("callId") REFERENCES "public"."calls"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "program_referrals" ADD CONSTRAINT "program_referrals_program_education_topics_topic_fk" FOREIGN KEY ("program") REFERENCES "public"."education_topics"("topic") ON DELETE no action ON UPDATE no action;