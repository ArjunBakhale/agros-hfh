import "./check-env.mjs";
import { createServer } from "node:https";
import next from "next";
import { targetTls } from "@agros/config/task-tls";
const app = next({
  dir: new URL(".", import.meta.url).pathname,
  dev: false,
  hostname: "0.0.0.0",
  port: 3000,
});
await app.prepare();
const server = createServer(targetTls(), app.getRequestHandler());
server.listen(3000, "0.0.0.0");
process.once("SIGTERM", () =>
  server.close(() => {
    void app.close();
  }),
);
