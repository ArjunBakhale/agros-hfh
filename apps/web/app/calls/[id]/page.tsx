import { read, callDetail } from "../../client";
import { notFound } from "next/navigation";
import { z } from "zod";
export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  if (!z.uuid().safeParse(id).success) notFound();
  const row = await read("/v1/calls/" + id, callDetail);
  return (
    <>
      <h1>Call detail</h1>
      <dl>
        <dt>Call ID</dt>
        <dd>{row.id}</dd>
        <dt>Patient</dt>
        <dd>{row.patientExternalId ?? row.patientId ?? "Not linked"}</dd>
        <dt>Started</dt>
        <dd>{row.startedAt}</dd>
        <dt>Completed</dt>
        <dd>{row.completedAt ?? "In progress"}</dd>
        <dt>Completion event</dt>
        <dd>{row.processedAt ? "Worker processed" : "Pending"}</dd>
        <dt>Health signals</dt>
        <dd>{row.signals.join(", ") || "None recorded"}</dd>
        <dt>Education program referrals</dt>
        <dd>
          {row.referrals.length ? (
            <ul>
              {row.referrals.map(({ program, signal, status }) => (
                <li key={program}>
                  {program} · {signal} · {status}
                </li>
              ))}
            </ul>
          ) : (
            "None recorded"
          )}
        </dd>
        <dt>Follow-up requests</dt>
        <dd>{row.followUps.join(", ") || "None recorded"}</dd>
      </dl>
    </>
  );
}
