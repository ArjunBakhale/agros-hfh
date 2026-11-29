import { read, call } from "../../client";
import { notFound } from "next/navigation";
import { z } from "zod";
export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  if (!z.uuid().safeParse(id).success) notFound();
  const row = await read(
    "/v1/calls/" + id,
    call.extend({ processedAt: z.string().nullable() }),
  );
  return (
    <>
      <h1>Call detail</h1>
      <dl>
        <dt>Call ID</dt>
        <dd>{row.id}</dd>
        <dt>Started</dt>
        <dd>{row.startedAt}</dd>
        <dt>Completed</dt>
        <dd>{row.completedAt ?? "In progress"}</dd>
        <dt>Completion event</dt>
        <dd>{row.processedAt ? "Worker processed" : "Pending"}</dd>
      </dl>
    </>
  );
}
