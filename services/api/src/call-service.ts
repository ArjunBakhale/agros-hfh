import { z } from "zod";
import { interest, reason, referralBody, signalBody } from "@agros/contracts";
import type { Repository } from "./repository.ts";

const empty = z.strictObject({});
export const actionBodies = {
  interest,
  questions: reason,
  "follow-up": reason,
  signals: signalBody,
  referrals: referralBody,
  complete: empty,
};
export type Action = keyof typeof actionBodies;
export type CallCommand =
  | { action: "interest"; topic: z.infer<typeof interest>["topic"] }
  | {
      action: "questions" | "follow-up";
      reason: z.infer<typeof reason>["reason"];
    }
  | ({ action: "signals" } & z.infer<typeof signalBody>)
  | ({ action: "referrals" } & z.infer<typeof referralBody>)
  | { action: "complete" };

export function recordAction(
  repo: Repository,
  id: string,
  action: Action,
  body: unknown,
) {
  switch (action) {
    case "interest":
      return repo.record(id, { action, ...interest.parse(body) });
    case "questions":
    case "follow-up":
      return repo.record(id, { action, ...reason.parse(body) });
    case "signals":
      return repo.record(id, { action, ...signalBody.parse(body) });
    case "referrals":
      return repo.record(id, { action, ...referralBody.parse(body) });
    case "complete":
      empty.parse(body);
      return repo.record(id, { action });
  }
}
