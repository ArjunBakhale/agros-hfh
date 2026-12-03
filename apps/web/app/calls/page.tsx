import { read, call } from "../client";
export const dynamic = "force-dynamic";
export default async function Page() {
  const rows = await read("/v1/calls", call.array());
  return (
    <>
      <h1>Synthetic calls</h1>
      <ul>
        {rows.map((row) => (
          <li key={row.id}>
            <a href={"/calls/" + row.id}>{row.id}</a> ·{" "}
            {row.completedAt ? "Completed" : "Started"}
          </li>
        ))}
      </ul>
    </>
  );
}
