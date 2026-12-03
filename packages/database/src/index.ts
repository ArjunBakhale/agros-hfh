import postgres from "postgres";
import { drizzle } from "drizzle-orm/postgres-js";
export * from "./schema.ts";
export function connect(url: string) {
  const client = postgres(url, {
    max: 5,
    connect_timeout: 4,
    onnotice: () => {},
    ssl: ["staging", "production"].includes(process.env.ENVIRONMENT ?? "")
      ? { rejectUnauthorized: true }
      : undefined,
  });
  return { db: drizzle(client), close: () => client.end() };
}
export type Database = ReturnType<typeof connect>["db"];
