import { read } from "./client";
import { z } from "zod";
export const dynamic = "force-dynamic";
export default async function Page() {
  let state = "Unavailable";
  try {
    state = (await read("/health/ready", z.object({ status: z.string() })))
      .status;
  } catch {
    /* Show dependency failure without internal details. */
  }
  return (
    <>
      <h1>Platform status</h1>
      <p>Internal API: {state}</p>
    </>
  );
}
